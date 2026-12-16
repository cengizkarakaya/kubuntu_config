# WMM wallpaper manager

WMM (https://github.com/makimanson/wmm) is an approved optional KDE Plasma
wallpaper manager. It was tested on a dual-monitor Wayland desktop with
a 6000 × 1440 spanning image. No private images or settings are tracked.

Fresh installation: from an active KDE session, run
`python3 scripts/sysup-wmm.py --install` and select Install in the upstream
manager. Normal `sysup` automatically checks and upgrades installed WMM;
it does not reinstall removed WMM. Background `sysup auto` skips WMM because
upstream can restart Plasma Shell. No WMM-specific sysup commands are needed.

The helper retrieves the official stable release tag and verifies that the
checkout changelog matches it, then uses the upstream upgrade path, which
preserves user data. Upstream Linux releases have no published asset digest;
Git HTTPS/tag provenance is used, not a signed or independently verified
artifact. Missing dependencies during unattended upgrade cause a failure
rather than accepting prompts. Verify the wallpaper and settings on the host
after an upgrade. WMM is GPL-3.0-or-later; no upstream code is vendored.
