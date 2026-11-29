#!/usr/bin/python3
"""Early, interactive Ubuntu hardware provisioning; never flash device firmware."""
import argparse
import os
import platform
import re
import subprocess
import sys
import tempfile
from pathlib import Path

PACKAGE = re.compile(r"[a-z0-9][a-z0-9+.-]*(?::[a-z0-9-]+)?")
NVIDIA = re.compile(r"nvidia-driver-([0-9]+)(-server)?(-open)?")
KERNEL = re.compile(r"linux-(?:(?:image|headers)-)?(?:generic|lowlatency|virtual|oem)(?:-[a-z0-9.]+)*")
ENV = {"LC_ALL": "C", "PATH": "/usr/sbin:/usr/bin:/sbin:/bin",
       "HOME": str(Path.home()), "TERM": os.environ.get("TERM", "dumb")}
BUSES = ("pci", "usb", "platform", "acpi", "i2c", "spi", "hid", "virtio",
         "sdio", "mmc", "auxiliary", "serio", "thunderbolt", "soundwire",
         "pnp", "amba", "mdio", "firewire", "vmbus")
APT = ["/usr/bin/apt-get", "-o", "APT::Get::AllowUnauthenticated=false",
       "-o", "Acquire::AllowInsecureRepositories=false",
       "-o", "Acquire::AllowDowngradeToInsecureRepositories=false"]


def run(args, capture=True):
    return subprocess.run(args, env=ENV, text=True, check=False,
                          stdout=subprocess.PIPE if capture else None,
                          stderr=subprocess.PIPE if capture else None,
                          timeout=60 if capture else None)


def checked(args):
    result = run(args)
    if result.returncode:
        raise RuntimeError(f"{args[0]} failed (exit {result.returncode}); review locally")
    return result.stdout


def read(path):
    try:
        return path.read_text().strip()
    except OSError:
        return ""


def available_module(alias):
    """Resolve aliases using the running kernel without loading a module."""
    if not re.fullmatch(r"[a-zA-Z0-9_:.*?+\-]+", alias):
        return False
    result = run(["/usr/sbin/modprobe", "--resolve-alias", "--", alias])
    return result.returncode == 0 and bool(result.stdout.strip())


def inventory(root=Path("/sys"), resolve=available_module):
    """Use kernel enumeration; never print serials, MACs, UUIDs or bus paths."""
    reviews = []
    graphics = []
    resolved = {}
    for bus in BUSES:
        devices = root / "bus" / bus / "devices"
        if not devices.is_dir():
            continue
        count = bound = aliases = unbound_match = unbound_unknown = 0
        for dev in sorted(devices.iterdir()):
            alias = read(dev / "modalias")
            driver = (dev / "driver").resolve().name if (dev / "driver").is_symlink() else ""
            count += 1
            bound += bool(driver)
            aliases += bool(alias)
            if alias and not driver:
                if alias not in resolved:
                    resolved[alias] = resolve(alias)
                if resolved[alias]:
                    unbound_match += 1
                else:
                    unbound_unknown += 1
            if bus == "pci":
                vendor = read(dev / "vendor")
                product = read(dev / "device")
                cls = read(dev / "class")
                if not all(re.fullmatch(r"0x[0-9a-fA-F]+", x) for x in (vendor, product, cls)):
                    continue
                if cls.startswith("0x03"):
                    graphics.append((vendor, product, driver))
                if alias and not driver and not cls.startswith(("0x06", "0x08")):
                    reviews.append(f"PCI {vendor}:{product} class {cls}: no bound driver")
        print(f"{bus}: {count} enumerated, {bound} driver-bound, {aliases} modaliases")
        if unbound_match or unbound_unknown:
            print(f"  unbound aliases: {unbound_match} with kernel match, {unbound_unknown} without")
        if unbound_match:
            reviews.append(f"{bus}: {unbound_match} unbound devices with matching kernel module (may be intentional)")
    for name in ("block", "net", "sound", "bluetooth", "drm", "hwmon", "video4linux",
                 "input", "power_supply", "tpm"):
        directory = root / "class" / name
        if directory.is_dir():
            print(f"class {name}: {len(list(directory.iterdir()))} entries")
    for vendor, product, driver in graphics:
        print(f"GPU {vendor}:{product}: {driver or 'UNBOUND'}")
    return graphics, reviews


def recommendations(output):
    """Parse Ubuntu's recommended flags per modalias, never pick biggest branch."""
    groups = re.split(r"(?m)^==.*==\s*$", output)
    selected = set()
    for group in groups:
        candidates = []
        for line in group.splitlines():
            if not re.match(r"\s*driver\s*:", line):
                continue
            value = line.split(":", 1)[1].strip()
            pkg = value.split()[0] if value else ""
            if not PACKAGE.fullmatch(pkg):
                raise RuntimeError("Unrecognized ubuntu-drivers package output")
            if re.search(r"\brecommended\s*$", value):
                candidates.append(pkg)
        if len(set(candidates)) > 1:
            raise RuntimeError("Ambiguous Ubuntu driver recommendations; review manually")
        selected.update(candidates)
    return selected


def official(version, codename):
    pockets = {codename, codename + "-updates", codename + "-security"}
    origins = [o for o in version.origins if o.archive != "now"]
    return bool(origins) and all(o.trusted and o.origin == "Ubuntu"
                                 and o.archive in pockets and official_site(o.site) for o in origins)


def official_site(site):
    return bool(re.fullmatch(r"(?:[a-z]{2}\.)?archive\.ubuntu\.com|security\.ubuntu\.com|ports\.ubuntu\.com", site or ""))


def get_candidate(cache, name, codename, compare):
    if name not in cache or cache[name].candidate is None:
        raise RuntimeError(f"No APT candidate for {name}; review Ubuntu repositories")
    pkg = cache[name]
    candidate = pkg.candidate
    if not official(candidate, codename):
        raise RuntimeError(f"{name}: candidate is not exclusively from trusted Ubuntu release pockets")
    if pkg.installed and compare(candidate.version, pkg.installed.version) < 0:
        raise RuntimeError(f"{name}: automatic downgrade prohibited")
    return pkg


def simulation_changes(output):
    """Fail closed on removals or an unrecognized APT install record."""
    changes = {}
    for line in output.splitlines():
        if line.startswith(("Remv ", "Purg ")):
            raise RuntimeError("APT would remove packages; manual migration required")
        if not line.startswith("Inst "):
            continue
        match = re.match(r"^Inst (\S+)(?: \[[^\]]+\])? \((\S+)", line)
        if not match or not PACKAGE.fullmatch(match[1]) or match[1] in changes:
            raise RuntimeError("Unrecognized or duplicate APT simulation record")
        changes[match[1]] = match[2]
    return changes


def simulate(targets, cache, codename, compare, secure_boot="unknown"):
    result = run(APT + ["-s", "--no-remove", "install"] + targets)
    if result.returncode:
        raise RuntimeError("APT no-removal simulation failed; review conflicts locally (including NVIDIA branch migrations)")
    changes = simulation_changes(result.stdout)
    for name, version in changes.items():
        if secure_boot != "disabled" and ("-dkms" in name or name.startswith("dkms")):
            raise RuntimeError("DKMS change with Secure Boot enabled/unknown requires manual review")
        pkg = get_candidate(cache, name, codename, compare)
        if pkg.candidate.version != version:
            raise RuntimeError(f"{name}: simulated version differs from verified candidate")
        if pkg.installed and compare(version, pkg.installed.version) < 0:
            raise RuntimeError(f"{name}: simulated downgrade prohibited")
    return changes


def select_nvidia(cache, graphics, recommended, codename, compare):
    """Keep an already active, verified Ubuntu package family; never migrate implicitly."""
    nvidia_devices = [driver for vendor, _, driver in graphics if vendor == "0x10de"]
    if not nvidia_devices:
        return recommended, []
    requested = {name for name in recommended if NVIDIA.fullmatch(name)}
    installed = {pkg.name for pkg in cache if pkg.installed and NVIDIA.fullmatch(pkg.name)}
    if not installed:
        if "nvidia" in nvidia_devices:
            raise RuntimeError("Active NVIDIA module without packaged driver metapackage; manual provenance review required")
        return recommended, []
    if len(installed) != 1:
        raise RuntimeError("Multiple installed NVIDIA driver families; manual review required")
    active = next(iter(installed))
    if requested == installed:
        return recommended, []
    if any(driver != "nvidia" for driver in nvidia_devices):
        raise RuntimeError("Existing NVIDIA package does not bind every NVIDIA GPU; manual migration required")
    get_candidate(cache, active, codename, compare)
    failures = verify_graphics(graphics, installed, cache)
    if failures:
        raise RuntimeError("Existing NVIDIA runtime not verified; manual review required")
    print(f"Existing NVIDIA driver family: {active}; retained instead of changing driver family")
    return (recommended - requested) | installed, [
        "Existing NVIDIA driver family differs from Ubuntu recommendation; verify vendor support and security locally before any branch migration"
    ]


def choose_packages(cache, graphics, recommended, foreign_arches):
    names = {"linux-firmware"} | recommended
    cpu = read(Path("/proc/cpuinfo"))
    if "GenuineIntel" in cpu:
        names.add("intel-microcode")
    if "AuthenticAMD" in cpu:
        names.add("amd64-microcode")
    # Keep the installed kernel flavor and its signed Ubuntu update channel.
    for pkg in cache:
        name = pkg.name
        if pkg.installed and (KERNEL.fullmatch(name) or name.startswith("linux-firmware-")):
            names.add(name)
    if any(v in ("0x8086", "0x1002") for v, _, _ in graphics):
        names.update(("libgl1-mesa-dri", "libglx-mesa0", "libegl-mesa0", "mesa-vulkan-drivers"))
        if "i386" in foreign_arches:
            names.update(("libgl1-mesa-dri:i386", "libglx-mesa0:i386",
                          "libegl-mesa0:i386", "mesa-vulkan-drivers:i386"))
    nvidia = {p for p in recommended if NVIDIA.fullmatch(p)}
    if len(nvidia) > 1:
        raise RuntimeError("Multiple NVIDIA driver families recommended; manual compatibility review required")
    for name in nvidia:
        match = NVIDIA.fullmatch(name)
        if "i386" in foreign_arches:
            branch = match[1] + (match[2] or "")
            names.update(f"libnvidia-{lib}-{branch}:i386" for lib in
                         ("gl", "compute", "decode", "encode", "fbc1"))
    return sorted(names), nvidia


def signed_module_targets(cache, nvidia, state, kernel):
    if state == "disabled":
        return []
    names = []
    for driver in nvidia:
        name = "linux-modules-nvidia-" + driver.removeprefix("nvidia-driver-") + "-" + kernel
        if name not in cache or cache[name].candidate is None:
            raise RuntimeError("No Ubuntu prebuilt NVIDIA module for running kernel; manual Secure Boot review required")
        names.append(name)
    return names


def verify_graphics(graphics, nvidia, cache):
    failures = []
    for vendor, product, driver in graphics:
        if vendor == "0x10de" and nvidia and driver != "nvidia":
            failures.append(f"NVIDIA {product}: recommended proprietary/open NVIDIA module not active")
        elif vendor == "0x1002" and driver not in ("amdgpu", "radeon"):
            failures.append(f"AMD {product}: expected native graphics driver not active")
        elif vendor == "0x8086" and driver not in ("i915", "xe"):
            failures.append(f"Intel {product}: expected native graphics driver not active")
        elif not driver:
            failures.append(f"GPU {vendor}:{product}: no bound driver")
    if nvidia:
        result = run(["/usr/bin/nvidia-smi", "--query-gpu=driver_version", "--format=csv,noheader"])
        package = next(iter(nvidia))
        expected = cache[package].installed.version.split(":")[-1].split("-")[0]
        versions = result.stdout.splitlines()
        if result.returncode or not versions or any(v.strip() != expected for v in versions):
            failures.append("NVIDIA userspace/kernel driver version not verified")
        if package.endswith("-open"):
            license_info = run(["/usr/sbin/modinfo", "-F", "license", "nvidia"])
            if license_info.returncode or "GPL" not in license_info.stdout:
                failures.append("Recommended NVIDIA open kernel module not verified")
    return failures


def confirm(message):
    if not sys.stdin.isatty():
        raise RuntimeError("Interactive human review required; no automatic approval")
    sys.stdout.write(message + " Type YES to continue: ")
    sys.stdout.flush()
    if sys.stdin.readline().strip() != "YES":
        raise RuntimeError("Hardware plan declined; bootstrap stopped")


def save_marker(marker, boot):
    marker.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=marker.parent, delete=False) as handle:
        handle.write(boot + "\n")
        temporary = Path(handle.name)
    temporary.replace(marker)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--plan", action="store_true")
    modes.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    if os.geteuid() == 0:
        raise RuntimeError("Run as the desktop user, never root")
    info = platform.freedesktop_os_release()
    codename = info.get("VERSION_CODENAME", "")
    if info.get("ID") != "ubuntu" or not codename:
        raise RuntimeError("Ubuntu-based Kubuntu required")
    boot = read(Path("/proc/sys/kernel/random/boot_id"))
    marker = Path.home() / ".local/state/kubuntu-config/hardware-reboot"
    if not boot:
        raise RuntimeError("Cannot determine current boot")
    if args.apply and (not sys.stdin.isatty() or not sys.stdout.isatty()):
        raise RuntimeError("Use a private interactive terminal; do not pipe hardware output into logs")
    if args.apply and (read(marker) == boot or Path("/run/reboot-required").exists()):
        raise RuntimeError("Reboot before proceeding with hardware provisioning")
    if args.apply and marker.exists():
        marker.unlink()
    if checked(["/usr/bin/dpkg", "--audit"]).strip():
        raise RuntimeError("Incomplete dpkg transaction; repair before provisioning")

    import apt
    import apt_pkg

    graphics, reviews = inventory()
    print("CPU microcode, installed kernel flavor, Linux firmware and applicable graphics packages will be checked.")
    sb = checked(["/usr/bin/mokutil", "--sb-state"]) if Path("/sys/firmware/efi").exists() else "Legacy BIOS"
    state = "enabled" if "SecureBoot enabled" in sb else "disabled" if "SecureBoot disabled" in sb else "disabled" if sb == "Legacy BIOS" else "unknown"
    print(f"Secure Boot: {state}; never disable it. DKMS/MOK enrollment may require physical interaction.")
    output = checked(["/usr/bin/ubuntu-drivers", "devices"])
    recommended = recommendations(output)
    print("Ubuntu recommended packages:", ", ".join(sorted(recommended)) or "none")
    if any(v == "0x10de" for v, _, _ in graphics) and not any(NVIDIA.fullmatch(p) for p in recommended):
        reviews.append("NVIDIA GPU has no Ubuntu-recommended NVIDIA package; inspect legacy/native support")
    cache = apt.Cache()
    if cache.broken_count:
        raise RuntimeError("APT reports broken dependencies")
    recommended, driver_reviews = select_nvidia(cache, graphics, recommended, codename, apt_pkg.version_compare)
    reviews.extend(driver_reviews)
    foreign = checked(["/usr/bin/dpkg", "--print-foreign-architectures"]).split()
    names, nvidia = choose_packages(cache, graphics, recommended, foreign)
    changing = {n for n in nvidia if n not in cache or not cache[n].installed
                or not cache[n].candidate or cache[n].installed.version != cache[n].candidate.version}
    names = sorted(set(names) | set(signed_module_targets(cache, changing, state, os.uname().release)))
    targets = []
    for name in names:
        pkg = get_candidate(cache, name, codename, apt_pkg.version_compare)
        installed = pkg.installed.version if pkg.installed else None
        candidate = pkg.candidate.version
        print(f"{name}: installed={installed or 'missing'}; Ubuntu candidate={candidate}")
        if installed != candidate:
            targets.append(f"{name}={candidate}")
    if reviews:
        print("Manual review items (unbound PCI may be intentional):")
        for item in reviews:
            print("  " + item)
    print("Device BIOS/SSD/UEFI firmware: report/manual only; use fwupdmgr get-updates privately if available.")
    if targets:
        changes = simulate(targets, cache, codename, apt_pkg.version_compare, state)
        if not changes:
            raise RuntimeError("APT produced no changes for missing/outdated targets")
        for name, version in sorted(changes.items()):
            print(f"  Proposed: {name}={version}")
        if not args.apply:
            print("PLAN ONLY: no packages changed; live verification pending.")
            return 0
        confirm("Review the entire no-removal package plan, Secure Boot/MOK and recovery access.")
        fresh = apt.Cache()
        if simulate(targets, fresh, codename, apt_pkg.version_compare, state) != changes:
            raise RuntimeError("APT plan changed since review; retry")
        # Pin every changed package version, and let APT independently refuse removals.
        pinned = sorted(set(targets) | {f"{n}={v}" for n, v in changes.items()})
        if simulate(pinned, fresh, codename, apt_pkg.version_compare, state) != changes:
            raise RuntimeError("Pinned APT transaction differs from reviewed plan")
        save_marker(marker, boot)
        result = run(["/usr/bin/sudo"] + APT + ["--no-remove", "install"] + pinned, capture=False)
        if result.returncode:
            raise RuntimeError("Hardware APT transaction failed; inspect dpkg before reboot/retry")
        after = apt.Cache()
        for name, version in changes.items():
            if name not in after or not after[name].installed or after[name].installed.version != version:
                raise RuntimeError(f"Post-install package verification failed: {name}")
        print("Hardware packages installed. Reboot, complete any MOK enrollment, then rerun bootstrap.")
        return 75

    failures = verify_graphics(graphics, nvidia, cache)
    journal = run(["/usr/bin/journalctl", "-k", "-b", "--no-pager", "-o", "cat"])
    if journal.returncode or not journal.stdout.strip():
        reviews.append("Kernel journal unavailable to desktop user; inspect privileged journal locally")
    else:
        firmware_errors = sum(bool(re.search(r"(?i)(?:firmware.*(?:failed to load|load.*failed)|failed to load.*firmware)", line))
                              for line in journal.stdout.splitlines())
        if firmware_errors:
            reviews.append(f"{firmware_errors} possible firmware load failures in current kernel journal; inspect locally")
    if nvidia and state == "enabled":
        signer = run(["/usr/sbin/modinfo", "-F", "signer", "nvidia"])
        if signer.returncode or not signer.stdout.strip():
            failures.append("Secure Boot enabled but NVIDIA module signer not verified")
    if reviews:
        print("Remaining hardware review items:")
        for item in reviews:
            print("  " + item)
    for item in failures:
        print("UNVERIFIED: " + item)
    if args.apply and failures:
        raise RuntimeError("GPU runtime verification failed; fix before software provisioning")
    if args.apply and reviews:
        confirm("Review unresolved hardware items locally before continuing.")
    elif reviews:
        print("PLAN ONLY: manual review remains; no packages changed.")
    print("No selected package changes required. Graphics binding checks complete; physical device, Vulkan/OpenGL, Wi-Fi, audio and peripheral tests remain required.")
    return 1 if failures else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, OSError, EOFError, KeyboardInterrupt, subprocess.TimeoutExpired, ImportError) as error:
        print(f"[HARDWARE STOP] {error}", file=sys.stderr)
        sys.exit(1)
