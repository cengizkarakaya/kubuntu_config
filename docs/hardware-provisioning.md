# Hardware provisioning

Run on a freshly installed, supported Kubuntu desktop before workstation apps.
The normal bootstrap (including core-only) refreshes signed APT metadata,
requires the minimal Ubuntu detection tools, then runs the hardware gate.
If absent, review and install `ubuntu-drivers-common`, `python3-apt`, `mokutil`
and `kmod` from the official Ubuntu archive before retrying. The hardware gate
writes directly to the local terminal, not the general bootstrap log.
No AI agent may bypass the gate or answer its human confirmation prompts.

Standalone read-only plan (after the detector prerequisites are installed and
APT metadata is current):

```bash
/usr/bin/python3 scripts/hardware-provision.py --plan
```

For an existing workstation do not rerun the full bootstrap solely for drivers.
Install detector prerequisites from trusted Ubuntu APT after reviewing the
transaction, refresh with `sudo apt-get update --error-on=any`, then run
`/usr/bin/python3 scripts/hardware-provision.py --apply` interactively.
Do not run concurrent APT, sysup or bootstrap operations.

## Selection and safety

- Enumerate kernel buses and device classes, including all visible PCI GPUs.
  Resolve unbound device modaliases against the running kernel without loading
  modules; report aggregate matching and unknown counts. The report contains
  generic vendor/device IDs and driver bindings, not raw
  serials, MACs, UUIDs or a full journal. Unbound PCI endpoints are review items.
- Ubuntu's ubuntu-drivers device recommendations select additional drivers,
  including NVIDIA, rather than guessing the highest driver branch. The
  recommended packages are not hardcoded to the reference workstation.
  On an existing system, a different installed NVIDIA package family with a
  verified active runtime and a trusted Ubuntu candidate is retained rather
  than silently migrating or downgrading branches. Differences require local
  vendor support/security review; runtime success does not prove optimality.
  Broken or ambiguous installed families block automatic migration.
- Maintain the installed kernel metapackage flavor, CPU microcode, Linux firmware
  packages and Mesa for Intel/AMD GPUs; preserve i386 graphics support when
  that architecture is already enabled. Do not enable new architectures.
- Use the APT candidate only if its published origins are trusted Ubuntu
  release, updates or security pockets on official Ubuntu archive hosts.
  Other mirrors require separate review. Reject proposed, PPAs, mixed origins,
  downgrades, broken dependencies and ambiguous recommendations. APT metadata
  trust depends on the host's correctly configured sources and keyrings.
- Review exact simulated packages including dependencies, require interactive
  human approval, re-simulate, pin versions and disallow all package removals.
  A NVIDIA branch change that requires removing conflicting old packages stops
  for a separately reviewed manual migration. Do not use NVIDIA .run files.
- Never flash BIOS, SSD or other device firmware, change Secure Boot settings,
  partitions, GRUB or EFI manually, or enroll a MOK automatically. Ubuntu's
  package maintainer scripts may update initramfs/boot entries normally.
  With Secure Boot enabled or unknown, changed NVIDIA driver packages require
  an available Ubuntu prebuilt module for the running kernel; DKMS changes stop
  for manual review. Verify actual signatures and boot after installation.
  Check vendor firmware separately (fwupdmgr get-updates where supported).
- Any hardware package changes stop bootstrap before application setup. Reboot,
  complete physical MOK enrollment if prompted, then rerun the same bootstrap
  command. A private boot marker prevents same-boot continuation.
- If the recommended GPU driver does not bind or NVIDIA userspace does not
  report the expected installed version after reboot, stop for manual diagnosis.
  For the open NVIDIA module check its license; with Secure Boot enabled check
  the module signer. Inspect available kernel journal firmware failure counts
  without displaying raw journal data.

## Verification and limitations

This is a conservative distribution-first implementation, not a universal
hardware compatibility oracle. Kernel-native drivers cannot generally be
updated independently; Ubuntu's kernel and Mesa packages are the supported
update path. Devices with no modalias, missing firmware, unsupported devices,
USB peripherals, printers, proprietary vendor drivers, unusual OEM kernels
and devices requiring external repositories can need individual diagnosis.
A bound kernel driver does not establish full functionality.

After the early gate, verify actual Wi-Fi, Ethernet, Bluetooth, audio, storage,
USB, suspend/resume, displays, OpenGL/Vulkan and CUDA where applicable. Review
kernel messages for firmware failures, module signing, and DKMS status locally.
See [hardware diagnostics](hardware-diagnostics.md) and
`bash scripts/gpu-diagnostics.sh`. Keep raw diagnostics, firmware identifiers
and any local reports out of this public repository. CI tests synthetic
inventory and policy, not a physical PC or real GPU driver installation.

For AI-assisted installation, compare the Ubuntu recommendation with official
vendor supported stable releases and compatibility matrices, and document any
difference. Never install upstream drivers just because a version is newer.
Unresolved hardware must be reported explicitly; do not claim it is verified.
