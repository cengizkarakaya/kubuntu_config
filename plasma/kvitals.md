# KVitals panel widget (optional)

KVitals is a user-installed Plasma 6 widget, not an APT or Flatpak application.
The reviewed upstream release is [v3.4.0](https://github.com/yassine20011/kvitals/tree/d8eef578dcd7f00799daa3c9567ed59a18738d71)
(GPL-3.0, plugin ID `org.kde.plasma.kvitals`). The tag resolves to commit
`d8eef578dcd7f00799daa3c9567ed59a18738d71`. This is a Git object pin,
not an independently verified SHA-256 package digest or signature.
The installed metadata does not establish package provenance.

## Recovery

Keep the existing working installation. For a fresh installation, use
the [official KDE Store instructions](https://kvitals.dev/installation/)
and review the displayed version and publisher. To reproduce exactly the
reviewed source instead, fetch the immutable commit and inspect its
metadata and contents before installing. Do not pipe a remote script
into Bash or execute the upstream overwrite installer.

```bash
(
  set -Eeuo pipefail
  id=org.kde.plasma.kvitals
  commit=d8eef578dcd7f00799daa3c9567ed59a18738d71
  dest="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/$id"
  test ! -e "$dest" && test ! -L "$dest"
  test ! -e "/usr/share/plasma/plasmoids/$id"
  work="$(mktemp -d)"
  trap 'rm -rf -- "$work"' EXIT
  git -C "$work" init -q
  git -C "$work" fetch --depth=1 https://github.com/yassine20011/kvitals.git "$commit"
  test "$(git -C "$work" rev-parse FETCH_HEAD)" = "$commit"
  mkdir "$work/package"
  git -C "$work" archive "$commit" metadata.json contents | tar -x -C "$work/package"
  jq -e --arg id "$id" '.KPlugin.Id == $id and .KPlugin.Version == "3.4.0" and .KPackageStructure == "Plasma/Applet"' "$work/package/metadata.json"
  kpackagetool6 --type Plasma/Applet --install "$work/package"
)
```

Run only as the desktop user, after inspecting the existing installation
and reviewing the pinned upstream code. This source-package installation
procedure requires actual host testing; it is not run by bootstrap or sysup.
If a package already exists, do not use these commands to overwrite it.
Review releases before upgrading; use the existing provider (KDE Store
if installed there). A version mismatch is an advisory review item.

In Plasma edit mode, choose the intended bottom panel, add KVitals once,
and configure the Default profile. Do not hard-code containment or applet
IDs, create extra panels, or replace the complete Plasma configuration.
If KVitals is already placed, leave it in place. Log out and back in if
the freshly installed widget is not discovered; do not forcibly restart
the active shell.

## Portable display preferences

- Horizontal icon mode, 12 px icons, monospace font at system default size.
- Merge related metrics, show separators, default background, zero panel padding.
- Two-second update interval; RAM in GB, temperatures in Celsius.
- Pin in order: CPU usage, RAM percentage, system temperature, CPU temperature,
  network up/down, desired GPU usage/temperature, disk space, uptime.
- Automatic network interface and temperature selection; do not show network IP.
- Select the desired GPU and disk on the target host; sensor identifiers and
  availability may change. Review battery, disk, fan and uptime visibility
  in the live profile rather than inferring it from pinned entries alone.
- Leave custom and threshold colors disabled.

The widget manages its own profile IDs and migration. Do not inject old
profile JSON or copy the entire applet configuration over live Plasma.
For exact personal layout recovery, keep the complete
`plasma-org.kde.plasma.desktop-appletsrc` in an encrypted private backup,
not in Git. Capture the saved file after a normal logout (from another
session or offline recovery environment), and review it privately before
restoration. Prefer manual placement on a different monitor layout.

## Verification

```bash
bash plasma/kvitals.sh --check
bash verify.sh
```

The read-only check validates user package metadata and exactly one recorded
panel instance. It does not prove source provenance, screen position,
profile settings, active GUI state or sensor availability. Inspect the
bottom panel, popup, and the selected GPU manually. No UUID, host sensor
path, display geometry or live profile JSON is committed.
