"""Read-only disk and user-volume summary for the interactive shell."""

import argparse
import json
import os
import re
import subprocess
import sys
import unicodedata

LSBLK = [
    "/usr/bin/lsblk",
    "--json",
    "--bytes",
    "--exclude", "1,7",
    "--output",
    "NAME,TYPE,MODEL,TRAN,SIZE,FSTYPE,LABEL,PARTTYPE,FSAVAIL,FSUSE%,MOUNTPOINTS",
]
SYSTEM_PARTITIONS = {
    "c12a7328-f81f-11d2-ba4b-00a0c93ec93b",  # EFI
    "e3c9e316-0b5c-4db8-817d-f92df00215ae",  # Microsoft reserved
    "de94bba4-06d1-4d40-a16a-bfd50179d6ac",  # Windows recovery
    "0xef", "0x27",  # MBR EFI and Windows recovery
}
CONTAINER_TYPES = {
    "swap", "crypto_luks", "lvm2_member", "linux_raid_member", "zfs_member", "bitlocker"
}


def clean(value):
    """Keep external labels on one line and strip terminal control characters."""
    return " ".join(
        "".join(" " if unicodedata.category(c).startswith("C") else c for c in str(value or "")).split()
    )


def amount(value):
    try:
        size = int(value)
    except (TypeError, ValueError):
        return "—"
    if size < 0:
        return "—"
    unit = "B"
    for unit in ("B", "KiB", "MiB", "GiB", "TiB", "PiB"):
        if size < 1024 or unit == "PiB":
            break
        size /= 1024
    return f"{size:.1f} {unit}".replace(".", ",") if unit != "B" else f"{size} B"


def is_disk(device):
    return device.get("type") == "disk" and not re.match(
        r"(?:ram|zram|nbd|rbd)\d", str(device.get("name", ""))
    )


def volumes(device, seen):
    if str(device.get("parttype") or "").lower() in SYSTEM_PARTITIONS:
        return
    mounts = [m for m in (device.get("mountpoints") or []) if isinstance(m, str)]
    if mounts and all(m in {"/boot", "/boot/efi", "/efi", "[SWAP]"} for m in mounts):
        return
    fstype = str(device.get("fstype") or "")
    name = device.get("name")
    if fstype and fstype.lower() not in CONTAINER_TYPES and name not in seen:
        seen.add(name)
        place = next((m for m in mounts if m not in {"/boot", "/boot/efi", "/efi"}), "")
        label = "Kubuntu (/)" if "/" in mounts else clean(device.get("label") or place or fstype)
        yield label, place, device.get("fsavail"), device.get("fsuse%")
    for child in device.get("children") or []:
        yield from volumes(child, seen)


def paint(text, code, color):
    return f"\x1b[{code}m{text}\x1b[0m" if color else text


def usage(value, color):
    try:
        percent = int(str(value).removesuffix("%"))
    except ValueError:
        return paint("Doluluk bilinmiyor", "90", color)
    if not 0 <= percent <= 100:
        return paint("Doluluk bilinmiyor", "90", color)
    full = (percent + 2) // 5
    if 0 < percent < 100:
        full = min(19, max(1, full))
    tone = "92" if percent < 75 else "93" if percent < 90 else "91"
    bar = paint("█" * full, tone, color) + paint("░" * (20 - full), "90", color)
    return f"{bar}  {paint(f'%{percent} dolu', tone, color)}"


def show(devices, color):
    count = 0
    for disk in filter(is_disk, devices):
        if count:
            print()
        count += 1
        title = clean(disk.get("model")) or clean(disk.get("name")) or "Disk"
        transport = " [USB]" if disk.get("tran") == "usb" else ""
        print(f"{paint(title + transport, '1;38;2;183;243;255', color)}  {amount(disk.get('size'))} toplam")
        found = False
        for label, place, free, percent in volumes(disk, set()):
            found = True
            label = paint(label, "1", color)
            if not place:
                print(f"  {label}  ·  {paint('Bağlı değil, boş alan bilinmiyor', '90', color)}")
            else:
                print(f"  {label}  ·  {amount(free)} boş  ·  {usage(percent, color)}")
        if not found:
            print("  Tanınan kullanıcı bölümü yok.")
    if not count:
        print("Fiziksel disk bulunamadı.")


def main():
    parser = argparse.ArgumentParser(description="Fiziksel diskleri ve kullanıcı alanlarının doluluğunu göster.")
    parser.add_argument("--color", choices=("auto", "always", "never"), default="auto")
    args = parser.parse_args()
    color = args.color == "always" or (
        args.color == "auto" and sys.stdout.isatty() and os.environ.get("TERM") != "dumb"
        and not os.environ.get("NO_COLOR")
    )
    try:
        result = subprocess.run(
            LSBLK, check=True, capture_output=True, text=True, encoding="utf-8",
            env={**os.environ, "LC_ALL": "C.UTF-8"}, timeout=10,
        )
        devices = json.loads(result.stdout)["blockdevices"]
    except (OSError, subprocess.SubprocessError, ValueError, KeyError) as exc:
        print(f"diskler: Disk bilgisi lsblk üzerinden okunamadı ({type(exc).__name__}).", file=sys.stderr)
        return 1
    show(devices, color)
    return 0


if __name__ == "__main__":
    sys.exit(main())
