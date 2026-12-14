# Workstation reference — Kubuntu_Config

A KDE Plasma port of [Arch_Config](https://github.com/cengizkarakaya/Arch_Config)
(reference commit `56c882afbd385a905b419193aa72520a688d56ea`).
Designed for Kubuntu 26.04+ with **Plasma Wayland** (26.10 preferred for testing).
No partitioning, UEFI/GRUB, kernel, NVIDIA driver or firmware mutation.

## Install on a fresh Kubuntu desktop

Log in as your **normal user**, select **Plasma (Wayland)** at the login screen,
back up personal configurations, ensure at least 8 GiB of free disk space, and use
a reliable network. Do not run the bootstrap with sudo.

```bash
sudo apt-get update && sudo apt-get install -y git
git clone https://github.com/cengizkarakaya/kubuntu_config.git
cd kubuntu_config
bash bootstrap.sh --plan       # read-only preview of the chosen profile
bash bootstrap.sh --core-only   # fast first stage: Brave for ChatGPT
bash bootstrap.sh               # install/update core packages, theme and native KDE settings
bash bootstrap.sh --with-science # OPTIONAL: signed scientific/electronics package profile
bash verify.sh
```

`bootstrap.sh` is **fail-fast**: if a required APT/Flatpak/Rust/theme/component
cannot be installed or verified, it exits nonzero and names the failed stage.
Rerun the same command after resolving the error. It uses an exclusive lock to
prevent concurrent bootstraps. Run logs and APT availability diagnostics go to
`~/.local/state/kubuntu-config/`; no silent missing-app success.

To preserve existing Plasma settings during troubleshooting, use
`bash bootstrap.sh --skip-plasma` and `bash verify.sh --skip-plasma`.
The default installation uses native KWin without an automatic tiler.
`--core-only` is deliberately limited to prerequisites and Brave.

## What is installed

- `packages/apt.txt`: CLI and terminal emulators (Alacritty plus optional-use Cool Retro Term), KDE (including `kde-spectacle`), graphic/engineering (including LabPlot and Cantor), desktop and virtualization applications
- `scripts/install-helix.sh`: newest verified official stable Helix release with runtime assets (not available as Kubuntu 26.10 APT package)
- `scripts/install-bottom.sh`: newest verified official stable Bottom (btm) release (not available as Kubuntu 26.10 APT package)
- `packages/flatpak.tsv`: Obsidian, Zotero, OrcaSlicer, LocalSend, KStars, Anki, FreeCAD, Qalculate! Qt and Betterbird
- `scripts/install-rust.sh`: stable Rust via existing or APT-provided rustup; missing rustup is a hard error with manual recovery guidance
- `scripts/setup-yazi-apt.sh`: official signed stable Yazi APT source (Yazi is not in the default Kubuntu archive)
- `scripts/install-herdr.sh`: newest official STABLE Herdr Linux release, verified against GitHub-published SHA-256
- `dotfiles/`: portable Alacritty, Bat, Bottom, Fastfetch, Git, Helix, Readline, Starship, Yazi; installed by GNU Stow without overwriting existing files
- `scripts/install-yazi-plugins.sh`: restores all 10 Arch Yazi plugins and the pinned Nord flavor through `ya pkg install`; `scripts/yazi-rg` restores search hotkey functionality
- `shell/interactive.bash`: Arch-like aliases sourced from `~/.bashrc`
- `themes/`: BreezeDark KDE colors (KubuntuNord alternate retained), KDE general interface font at **12 pt** (FiraCode Nerd Font), unchanged 10 pt monospace/GTK fonts, and newest stable SHA-256-verified Nerd Font
- `plasma/`: preserves the KDE virtual desktops and shortcuts; removes legacy user-installed Polonium when migrating to native KWin
- `scripts/sysup`: interactive and detached systemd-supervised maintenance; per-stage checkpoint/retry/error reports, firmware *report only*
- `scripts/configure-sddm-numlock.sh`: enables Num Lock on the SDDM login screen (X11 and KWin/Wayland greeters)
- `verify.sh`: local package inventory, dotfile links, native KWin state and add-on policy
- `scripts/version-audit.sh`: fail-fast online check against current APT candidates, Flathub stable commits and GitHub release versions

**Cool Retro Term:** The standard Kubuntu APT manifest installs
`cool-retro-term` alongside Alacritty. This is an optional-use retro
CRT-styled terminal (phosphor glow, scanlines, screen curvature), not a
replacement for Alacritty or Bash. The Ubuntu 26.10 repository currently
packages stable `1.2.0+ds2-4.1`; the upstream 2.0 series is beta, so
do not switch to prereleases or add external repositories automatically.
Start with `cool-retro-term` or find **Cool Retro Term** in the KDE
Application Launcher. Configure its visual effects through the terminal's
context menu. Its shell uses the existing Bash configuration.

LabPlot and Cantor are requested together through APT; verify application launch locally.

**Yazi is the only exception to the no-optional-add-ons policy.**
Its 10 pinned plugins, Nord flavor, Lua setup, search helper and shortcuts
are restored from Arch_Config. Other optional application/editor extensions
remain disabled. Previously installed user extensions are not uninstalled.
Required system dependencies and Flatpak runtimes may still be installed.
No third-party automatic KWin tiling script is installed. See `applications/README.md`.

### FreeCAD

FreeCAD is installed from Flathub in **user** scope. The existing Flatpak
installer, version audit and `sysup apply` handle it through
`packages/flatpak.tsv`. To install and verify FreeCAD on an existing workstation

```bash
flatpak install --user flathub org.freecad.FreeCAD
flatpak info --user org.freecad.FreeCAD
flatpak run --user org.freecad.FreeCAD
```

An existing APT copy can be removed with `sudo apt remove freecad` after
confirming that the Flatpak opens your projects and that any required
workbenches, such as KiCad StepUp, work in the Flatpak. The repository
does not remove the APT package automatically.

### Anki (spaced-repetition learning)

Anki is tracked as `net.ankiweb.Anki` in `packages/flatpak.tsv`. It uses
Flathub's Linux packaging (distinct from the developer's direct Linux download),
installed in **user** scope. Existing Flatpak install, audit and `sysup`
maintenance workflows handle it automatically. To install only Anki on an
existing workstation, **without rerunning the desktop bootstrap**:

```bash
flatpak install --user flathub net.ankiweb.Anki
flatpak run net.ankiweb.Anki
flatpak info --user net.ankiweb.Anki
```

KDE Application Launcher category: **Education** (adjust in KMenuEdit if
necessary). This manifest tracks the application, **not** private flashcards,
profiles or media; back up user data separately. A GitHub manifest change
alone does not install software on the workstation.

### Qalculate! Qt

Qalculate! Qt uses the stable Flathub app `io.github.Qalculate.qalculate-qt` in
**user** scope. The shared manifest drives installation, `verify.sh`,
`scripts/version-audit.sh` (installed versus remote commit), and normal
`sysup apply` updates. The Flathub release may lag the upstream release.

On an existing workstation, without rerunning full bootstrap:

```bash
flatpak install --user flathub io.github.Qalculate.qalculate-qt
flatpak info --user io.github.Qalculate.qalculate-qt
flatpak run --user io.github.Qalculate.qalculate-qt
```

Check saved calculations, settings and numerical results before removing
the old native GUI. Back up application data privately; Flatpak and native
configuration paths can differ. Preserve the native CLI and Cantor backend:

```bash
apt-get -s --no-remove install qalc cantor-backend-qalculate
sudo apt-get --no-remove install qalc cantor-backend-qalculate
apt-get -s remove qalculate-qt
```

Only if the removal simulation lists **only** `qalculate-qt`, and the new
GUI works, explicitly run `sudo apt remove qalculate-qt`. Do not run
autoremove as part of this migration. Keep the APT-managed Qalculate!
library and data dependencies; do not pin an ABI-specific library name
in the portable manifest. Neither bootstrap nor sysup removes the old GUI.

Check the physical Calculator key after migration. The full bootstrap requests
its Flatpak mapping; for an existing workstation use the targeted procedure in
[Qalculate! Calculator key](../plasma/shortcuts.md#qalculate-calculator-key).
Do not restore a native launcher with an obsolete Exec command over the Flatpak.

```bash
qalc '2+2'
dpkg-query -W qalc cantor-backend-qalculate
flatpak info --user io.github.Qalculate.qalculate-qt
bash verify.sh
bash scripts/version-audit.sh
sysup check
```

Open Cantor's Qalculate! backend and evaluate `2+2` on the target host.
The APT CLI/backend and Flatpak GUI are separate channels and may report
different versions. A Git change or static CI does not prove host migration.

## ROS 2 Lyrical Docker development (opt-in)

The optional ROS 2 Lyrical development container is described in [robotics/ros2/README.md](../robotics/ros2/README.md). Validate the image and publisher/subscriber communication on each target.

```bash
bash scripts/ros2-env.sh plan     # read-only Docker Compose check
bash scripts/ros2-env.sh up       # build and start, requires sudo for daemon
bash scripts/ros2-env.sh check    # validate ROS, colcon and workspace writes
bash scripts/ros2-env.sh shell    # interactive non-root ROS 2 Bash
bash scripts/ros2-env.sh down     # stop, preserve host projects
```

Projects persist in `~/Workspaces/Robotics/{tio_ws,rova_ws}/src`, outside
the config repository. This optional profile is **not** installed by
`bootstrap.sh`; it does not alter host ROS, NVIDIA drivers or KDE. Gazebo,
RViz2, ROS navigation, Rust ROS nodes and device/network passthrough remain
separate stages.

## ROS 2 rqt, PlotJuggler and KDE Robotics launchers (opt-in)

The GPU-enabled ROS 2 GUI image now includes `rqt`, `rqt_graph`,
`rqt_console`, `rqt_image_view`, `rqt_plot`, and PlotJuggler 3.
The ROS-specific PlotJuggler plugin is unavailable for Lyrical as a binary
APT package; use rqt Plot for live ROS data in the meantime.
**These GUI additions require a new on-host Docker image build.**
Run:

```bash
bash scripts/ros2-env.sh rviz-stop
bash scripts/ros2-env.sh rviz-up
bash scripts/ros2-env.sh rviz-check
python3 scripts/install-ros2-launchers.py --check
python3 scripts/install-ros2-launchers.py --install
```

The installer adds eight desktop launchers to the existing user **Robotics**
KMenuEdit group without overwriting its Webots entry. It uses Alacritty to
keep the Docker sudo prompt visible. **After a new login, start the GUI
service** using the Robotics menu entry before launching its applications.
KDE menu modifications are backed up privately before writing.
See [docs/ros2-gui-launchers.md](ros2-gui-launchers.md) for details.

## TIO's first ROS 2 visual model (opt-in)

A provisional `robotics/tio_description/` package introduces four wheels,
front pan/tilt camera, recessed LiDAR, IMU and TF in the existing Lyrical
development environment. Initial sizes are **not measured**. It can be
copied once to the host's TIO workspace without overwriting later edits.

```bash
bash scripts/ros2-env.sh rviz-stop
bash scripts/ros2-env.sh up
bash scripts/ros2-env.sh check
bash scripts/ros2-env.sh rviz-up
bash scripts/ros2-env.sh rviz-check
bash scripts/ros2-tio.sh plan
bash scripts/ros2-tio.sh init
bash scripts/ros2-tio.sh build
bash scripts/ros2-tio.sh run # terminal 1, stays open
bash scripts/ros2-env.sh rviz # terminal 2
```

For RViz settings, dimensions and limitations see
[robotics/tio_description/README.md](../robotics/tio_description/README.md).

## Optional NVIDIA RViz2 viewer

RViz2 preferences are now kept on the host at
`~/Workspaces/Robotics/rviz2-config/` and migrated from the previous
container on first `rviz-up`. These private settings are not committed to
GitHub; back them up separately before formatting.

After Docker NVIDIA GPU access is confirmed, the RViz2 GUI can be installed
in a separate opt-in Compose service. It leaves the base ROS dev workflow
unchanged until explicitly selected. Execute:

```bash
bash scripts/ros2-env.sh rviz-plan
bash scripts/ros2-env.sh rviz-up
bash scripts/ros2-env.sh rviz-check
bash scripts/ros2-env.sh rviz
```

See [robotics/ros2/README.md](../robotics/ros2/README.md) for XWayland
authentication, GPU and ROS namespace details. RViz2's actual GUI and
OpenGL renderer remain to be tested on the workstation.

## Post-format recovery: KDE menu, science tools, Firefox default

Recovery procedures are documented in
[**post-format restore guide**](reinstall-2026.md) and
[**Application Launcher category suggestions**](application-launcher-layout.md).

Before formatting, capture the current KMenuEdit entries and prepare a private
portable copy:

```bash
bash scripts/menu-backup.sh --capture
bash scripts/menu-backup.sh --prepare-private
```

Review and back up both state directories outside Git. Recover the private
portable directory before using `--plan-restore` and `--restore`.
See [private menu recovery](../backups/application-launcher/README.md).
This is not a backup of Firefox profiles, passwords or monitor settings.

The optional `packages/science-apt.txt` profile covers recent APT applications
(QGIS, Octave, Stellarium, LAMMPS, Quantum ESPRESSO + SSSP,
QElectroTech, PulseView, SimulIDE and related tools).
Use `bash scripts/install-science.sh --plan` for a transaction simulation
or `bash bootstrap.sh --with-science` for an explicit full install.
Large KiCad 3D packages, OpenFOAM, ROS 2 and externally built applications
are **not** installed automatically. KStars is in the user Flatpak manifest.

**Firefox is preferred as the default browser when a valid Firefox desktop
entry exists.** Brave remains an installed optional browser (legacy core
prerequisite); the setup no longer resets the default to Brave.

## Astronomical universe simulators (optional)

Celestia, Gaia Sky and OpenSpace have a separate, explicitly opt-in
[installation and KDE launcher guide](astronomy-simulators.md).
Gaia Sky is installed/updated through the user Flathub; Celestia and OpenSpace
have pinned upstream stable source-build options with on-machine verification.
None are added to the default bootstrap or system update routine.

```bash
bash scripts/install-astronomy-gaia.sh --plan
bash scripts/install-astronomy-gaia.sh --install
bash scripts/build-celestia-stable.sh --plan
bash scripts/build-openspace.sh --plan
python3 scripts/install-astronomy-launchers.py --check
python3 scripts/install-astronomy-launchers.py --install
```

The last command adds **only already-installed** programs to the existing
Astronomy KMenuEdit submenu, retaining Stellarium and KStars; it saves a
private backup before modifying the live menu. Source builds require separate
explicit `--build` invocations and are not presumed successful.


## Scientific and engineering applications (optional)

Optional scientific applications may require separately managed installation. To **check or create KDE Application Launcher entries** for software
already installed on the machine:

```bash
bash scripts/setup-scientific-launchers.sh --check
bash scripts/setup-scientific-launchers.sh --install
```

This user-scoped script avoids duplicate system/Flatpak entries and does not
overwrite existing custom shortcuts. CLI-only solvers receive interactive
terminal entries, not imaginary GUIs. The script **does not install** scientific
software; large source builds and Conda environments are not part of the
default `bootstrap.sh` or `sysup` workflows unless the opt-in
`--with-science` APT profile is explicitly requested. See
[scientific software inventory and launcher details](scientific-software.md)
for generic installation guidance, validation commands and reproduction limits.

## Native KWin and Arch key bindings

The workstation uses KDE's built-in floating windows, quick tiling and
optional native tiling editor. Automatic Polonium tiling was removed after
causing window placement and focus issues on the dual-monitor setup.

On existing systems, `bash plasma/disable-polonium.sh` backs up
`~/.config/kwinrc`, disables Polonium and removes only the user-installed
Polonium KWin script if present. It does not restart KWin, change monitor
settings or touch NVIDIA drivers. Sign out and back in after migration.

`plasma/shortcuts.sh` retains application shortcuts Meta+Enter, Meta+B,
Meta+E, Meta+M, desktop switching and Meta+Q. Meta+F now maximizes
while keeping the KDE panel visible; Meta+Shift+F enters true fullscreen.
Borderless Alacritty windows can be moved with Meta+left mouse drag or
resized with Meta+right mouse drag. Previously provided H/J/K/L tiling
shortcuts are no longer installed. Configure any replacements
in **System Settings > Keyboard > Shortcuts**. See `plasma/shortcuts.md`.

## SDDM login-screen Num Lock

Full bootstrap enables Num Lock at the SDDM password screen using the
following configuration:

- `/etc/sddm.conf` -> `[General] Numlock=on`
- `/var/lib/sddm/.config/kcminputrc` -> `[Keyboard] NumLock=0`

The script uses `kwriteconfig6` to preserve unrelated configuration,
runs the second write as the `sddm` account, verifies both values and
never restarts SDDM or KWin. Rerun it standalone with
`bash scripts/configure-sddm-numlock.sh` (as a regular user; sudo is
invoked only for the relevant configuration writes). The greeter must be
tested on a real login screen; static CI cannot confirm keyboard state.

## Latest stable version policy (important)

The bootstrap no longer treats "already installed" as "latest":

- **APT apps (including Brave and VS Code):** `apt-get update`, install/upgrade
  every manifest package to the newest **candidate in the configured signed
  Kubuntu or vendor repository**; compare installed version with `apt-cache
  policy` and fail if outdated.
- **Flathub apps:** install or upgrade every app even when already installed;
  compare installed and remote stable commits.
- **Herdr / Nerd Font:** resolve latest official *stable* GitHub
  release **at install time**. Require SHA-256 asset digest, download over
  HTTPS, verify its contents/version before replacing existing software.
- **Rust:** update the stable toolchain and selected components.
- **Yazi:** install newest signed stable Yazi package, **preserve the exact
  ten Arch_Config plugins and Nord flavor with locked revisions**, per your
  existing preference. Other app add-ons stay disabled.
- **Nordic GTK/Nordzy icons:** existing selected and pinned source snapshots
  are kept intentionally to preserve the specified Nord appearance.

**Limitation:** the newest package inside Ubuntu's supported APT archive is
not necessarily the newest upstream release. Without changing distro,
introducing unverified PPAs, installing conflicting AppImages/Flatpaks or
building everything from source, no script can safely guarantee "absolute
upstream latest" for every KDE and creative app. AI agents MUST check official
vendor release information before promising that, and report discrepancies.
Do not silently substitute third-party repositories or beta builds.

Installation-time signature and checksum checks still fail closed.
Local verification and the private installed-version report are separate from
`scripts/version-audit.sh`, which strictly compares the installation against
currently available versions in the configured channels. A rate limit, network
outage or newly published version during the online audit does not undo the
local verification result. See [version policy](version-policy.md).

VS Code and Brave are installed from their official signed repositories.
Flatpak apps use the Flathub remote in **user** scope. GitHub release assets (Herdr and FiraCode) are resolved at runtime
and checked against their published SHA-256. Nordic GTK/icon source snapshots
remain deliberately pinned to preserve your existing look. This does not establish a third-party
security audit of all npm packages or visual plugins.

```bash
sysup check          # inspect pending updates
sysup apply          # interactive maintenance, leave terminal open
sysup auto           # detached, noninteractive systemd service
sysup status         # progress and last stage result
sysup logs           # recent terminal logs and system journal
bash verify.sh       # read-only inventory verification
bash scripts/dualboot-diagnostics.sh
```

After each completed `sysup apply` or `sysup auto` run, the terminal/status
summary now shows **verified before/after changes** for APT packages, user
Flatpaks (including runtimes and same-version commit changes), Snap revisions,
Rust toolchains, Helix, Bottom, Herdr and Codex. A successful stage with no
version changes is explicitly reported as such; missing inventory data is
labeled unavailable, not misreported as zero updates. Ubuntu's
`/run/reboot-required` marker is also checked (it describes system state,
not necessarily updates from that run). The firmware stage remains report-only.

Ctrl+C during interactive maintenance requests cancellation at the next stage
boundary. The supervisor keeps the shared bootstrap lock until the worker
exits, and package commands do not receive the terminal interrupt.
`sysup cancel` sends the same request to a running detached supervisor.
Refresh APT metadata on every resume, while keeping completed upgrade
checkpoints; a failed refresh blocks APT downloads and installation.
The interactive APT preview still uses cached metadata. After confirmation,
sysup authenticates once and renews the existing sudo credentials every two
minutes during the run, without prompting or changing sudoers. A failed
renewal is reported and never falls back to an unattended password prompt.
Package configuration uses dpkg's default choice or keeps existing files.
The private summary lists new or changed `.dpkg-dist` files found under
`/etc` on its filesystem during the APT install, without reading their
contents or replacing current configuration files. A repeated Ctrl+C
confirms the pending cancellation and never forces a package interruption.

The **KULLANICI PROGRAMLARI** summary section lists applications that were
previously observed but are no longer installed. It covers user Flatpak apps
(not runtimes), manually installed APT packages, Snap apps, and the CLI tools
managed by this repo. A prior local bootstrap version report, if present,
supplies evidence about previously installed components. With no prior record,
an absent repo-listed Flatpak or CLI is labeled **KURULU DEĞİL, ÖNCEKİ KAYIT YOK**,
not assumed removed. Unavailable inventories are not treated as removals.
An enrolled ComfyUI checkout that is missing is also reported. Flatpaks,
Snaps and APT retain normal package-manager upgrade behavior; sysup doesn't
explicitly reinstall a missing app. Standalone installer stages run only for
installed, managed tools. Explicit bootstrap still installs requested software.

The latest `summary.json` is **replaced**, not appended to. The before/after
version inventories are private temporary files removed at the end; the
persistent user-app history contains only identifiers, not versions or paths,
and is kept in the desktop user's local state with mode 0600. `events.jsonl` retains up to 20 runs; at most 10 sysup transaction
logs are kept. Other applications' logs are untouched. After a repository
`git pull`, update the installed `sysup` executable without rerunning the
entire bootstrap:

```bash
cd ~/kubuntu_config
git pull --ff-only
bash -n scripts/sysup
python3 -m py_compile scripts/sysup-report.py
install -Dm755 scripts/sysup "$HOME/.local/bin/sysup"
sysup summary  # previous runs cannot be reconstructed retroactively
```

NVIDIA installation and CUDA remain **outside bootstrap**. Run
`bash scripts/gpu-diagnostics.sh` for safe, read-only NVIDIA/Vulkan/OpenGL
inventory. This is not a real Blender OptiX, CUDA, NVENC or multimonitor
stability test; validate these in the applications manually. Static checks do not prove application-level GPU acceleration.

## Host constraints and dual boot

Keep the actual hardware inventory and monitor geometry privately. Neither
operating-system disk is modified by the core setup. Configure displays in KDE
System Settings. See [optional host configuration](../hosts/README.md).
The optional native Alacritty placement tool requires explicit local geometry
and rule UUID; it is never run by bootstrap or sysup.

After Windows is installed, use the read-only diagnostics first. The
`scripts/configure-dualboot.sh` command is dry-run by default and only
allows GRUB OS probing after verifying Windows and an explicit typed
confirmation. It never installs GRUB or modifies partitions. Always back up
EFI and personal data before editing boot settings.

### Optional compact Windows 11 Pro GRUB menu

This manual opt-in configuration is an alternative to
`scripts/configure-dualboot.sh --apply`, which enables automatic probing.
Never run it as part of bootstrap or sysup. Keep real UUIDs and EFI backups
outside the public checkout. Verify that both OSes boot via the firmware
menu and that Windows uses its own EFI System Partition (ESP). Back up
personal data and EFI configuration privately; save the BitLocker recovery
key privately if encryption is enabled.

Read-only discovery:

```bash
lsblk -o NAME,SIZE,MODEL,FSTYPE,UUID,PARTUUID,MOUNTPOINTS
sudo efibootmgr
sudo os-prober
sudo grep -nE 'GRUB_DISABLE_MEMTEST' /etc/grub.d/*memtest*
ls -l /etc/grub.d/
```

Identify the Windows ESP by disk model, partition type, and Microsoft loader.
Use its filesystem UUID, not PARTUUID or the Linux device name. Stop if
ambiguous. Back up the affected configuration files privately, outside the
generator directory. Preserve unrelated settings and custom entries.

Using sudoedit, set these values in /etc/default/grub without duplicate
assignments:

```ini
GRUB_DEFAULT=0
GRUB_TIMEOUT_STYLE=menu
GRUB_TIMEOUT=10
GRUB_DISABLE_OS_PROBER=true
GRUB_DISABLE_MEMTEST=true
```

Use the memtest setting only if the installed generator supports it.
Review overrides in /etc/default/grub.d/, including any previous optional
OS-prober configuration. Do not disable unrelated generators.

Create a new root-owned /etc/grub.d/25_windows with sudoedit (stop if an
unexpected file already exists). Replace the UUID placeholder locally:

```sh
#!/bin/sh
exec tail -n +3 "$0"
menuentry 'Windows 11 Pro' --class windows --class os --id windows11-pro {
    insmod part_gpt
    insmod fat
    search --no-floppy --fs-uuid --set=root <WINDOWS_ESP_FS_UUID>
    chainloader /EFI/Microsoft/Boot/bootmgfw.efi
}
```

Remove only the duplicate Windows entry from /etc/grub.d/40_custom if
present, preserving its header and unrelated entries. Then:

```bash
sudo chmod 755 /etc/grub.d/25_windows
sudo update-grub
sudo grub-script-check /boot/grub/grub.cfg
sudo grep -E '^[[:space:]]*(menuentry|submenu) ' /boot/grub/grub.cfg
```

Stop on errors; restore the reviewed backups, remove the newly created
generator if appropriate, and regenerate GRUB. Never edit generated
grub.cfg directly or reinstall GRUB for this menu change.

The intended top-level order is Kubuntu, Advanced options for Kubuntu,
Windows 11 Pro, and UEFI Firmware Settings. Other legitimate firmware
entries may appear. The distribution Linux generator emits the main entry
and advanced submenu together; preserving that order avoids modifying
distribution-owned scripts. Kernel and recovery entries remain available.

Verify Kubuntu is first in firmware boot order using current boot IDs,
then test both OSes via GRUB, the default selection, and 10-second timeout.
The firmware menu remains the fallback. If the Windows ESP is reformatted,
rediscover its filesystem UUID. Syntax validation is not a boot test;
the compact menu has not been boot-tested by repository CI.

Ventoy is a manually installed, portable multiboot USB tool. See
[Ventoy installation and safe USB preparation](ventoy.md) before
preparing Windows 11 or rescue media. Neither bootstrap nor sysup writes to USB disks.

## Hardware diagnostics (inxi, rasdaemon and ddcutil)

The core APT manifest includes `inxi`, `rasdaemon` and `ddcutil`. These are updated through
normal APT/sysup maintenance and covered by the existing manifest verification.
See [hardware diagnostics](hardware-diagnostics.md) for service activation,
read-only checks and interpretation. No stress tests or hardware settings changes
are performed automatically.

## Reliable sysup maintenance (interactive and detached)

After updating this repository, refresh the installed command **without running
the full desktop bootstrap**:

```bash
cd ~/kubuntu_config
git pull --ff-only
bash -n scripts/sysup
install -Dm755 scripts/sysup ~/.local/bin/sysup
sysup doctor
sysup check
```

The standard `sysup` or `sysup apply` remains **interactive**: it shows the
cached APT upgrade simulation, asks for approval on the controlling TTY, and
allows configuration questions. **Keep that terminal open.** If the terminal
is closed, the interactive process may be interrupted; use the detached mode
when this is a concern.

```bash
sysup auto             # one explicit noninteractive run, detached under systemd
sysup status           # colored stage summary and live unit state
sysup summary          # colored final summary (also after terminal closes)
sysup logs             # latest interactive log, automatic unit journal (sudo)
sysup cancel           # request stop after the CURRENT stage completes
sysup resume --auto    # retry only incomplete/failed automatic stages
sysup resume           # same approach for interactive runs
```

`sysup auto` authenticates with sudo, copies the supervisor to the
**root-owned** `/usr/local/libexec/kubuntu-sysup`, and launches a **transient
system systemd service**. It survives closing Alacritty (but not shutdown).
Root-managed APT and Snap run with system privileges; Flatpak, Rustup and
GitHub-based installers run under the desktop user's UID and HOME. No timers
or unattended recurring updates are installed. Each run has an exclusive
maintenance lock shared with `bootstrap.sh` (using `flock --close` to
prevent inherited lock handles).

Automatic APT uses Debconf's noninteractive frontend and retains existing
conffiles in ambiguous cases; some third-party maintainer scripts can still
fail. **Neither `sysup cancel` nor retry forcibly terminates APT/dpkg**:
cancellation is deferred to a stage boundary. An administrator forcing
`systemctl stop`, logging out of the interactive session, rebooting or
losing power during a package operation is not guaranteed safe. If an APT
transaction was interrupted, inspect `sysup doctor` and repair the package
manager manually before resuming. Never delete dpkg lockfiles.

A network preflight resolves each service's DNS name with a 15-second limit
and bounded 5/15/30-second retries. APT metadata and package downloads use
`Acquire::Retries=5` and HTTP/HTTPS timeouts of 30 seconds per connection
(not a whole-stage deadline). Package downloads run as a separate
`--download-only` stage; only after it succeeds does `--no-download`
installation run. A download failure prevents installation and reports up to
eight validated Debian archive filenames in the summary when available;
raw server errors remain in the protected logs. APT installation is **never
blindly repeated**. Resume checks the download cache again if installation
has not completed. No missing packages are silently ignored, no removals
are allowed, and phased updates remain unchanged. Independent ecosystems
continue even if another fails, with a nonzero overall result.
Flatpak warnings that indicate unresolved remote references are not reported
as clean success. Standard Ubuntu **phased updates remain phased**; the
script does not override the distribution rollout policy.

At the end of an interactive update, sysup prints an aligned, color-coded
**final summary**: each stage's success, failure or skip, elapsed time,
overall outcome, warning/failure counts and log location. When updates run
under systemd, the service journal intentionally contains the same summary
**without ANSI color codes**. Use `sysup summary` to read the latest saved
summary in color from Alacritty after closing the original terminal.
`sysup status` shows the colored summary for finished runs and also queries
the systemd unit state; while a run is active it shows live JSON status.
Automatic summaries are written to a user-readable `summary.json` in the
root-owned system state directory; package-manager logs remain separately
protected. A successful stage means its command completed successfully; it
does not prove that any package actually changed version.

Checkpoint files and JSONL events reside under
`~/.local/state/kubuntu-config/` for interactive runs and
`/var/lib/kubuntu-sysup/uid-<UID>/` for detached runs. Automatic execution
logs are also available in the system journal. `resume` first runs
`dpkg --audit` and reuses only stages recorded successful; it does **not**
resume a half-executed dpkg transaction. The `doctor` command performs
read-only checks of package configuration, process state, DNS, and snapshot
capabilities. **Automatic rollback is intentionally not implemented.**
Btrfs/Timeshift snapshots require separate backup configuration and a tested
manual restore plan before they can be relied on.

`bash tests/test-sysup.sh` exercises error isolation, checkpoint resume and
safe deferred cancellation with mocked package-manager commands, without
performing actual updates. GitHub CI cannot test a real Kubuntu systemd
session, package maintainer scripts, DNS outages or full filesystem rollback.
Verify the detached mode on the target desktop before relying on it.

## CI, limitations and recovery

GitHub Actions checks shell syntax, failure modes, GitHub release signatures/digests,
latest stable Herdr assets, native KWin policy, and the Yazi add-on inventory.
It **does not** run a genuine Kubuntu 26.10 Wayland login with the installed
NVIDIA driver. Actual KWin behavior, Flatpak portals, plugins from previous
installations, and application rendering still need target-machine smoke tests.

On failures read `~/.local/state/kubuntu-config/bootstrap-*.log`.
Stow refuses unmanaged files rather than replacing them. KDE shortcut
config has backups under `~/.local/state/kubuntu-config/backups/`.
Run `bash bootstrap.sh` again when the failed dependency is resolved.

## Arch configuration parity

Arch_Config baseline is pinned at commit
`56c882afbd385a905b419193aa72520a688d56ea`.
Alacritty, Bat, Bottom, Git, Helix, Readline and Starship dotfiles are
byte-for-byte identical. Herdr replaces Zellij; Zellij's KDL config is not migrated. Yazi's `init.lua`, `keymap.toml`,
`package.toml` and `theme.toml` are byte-for-byte identical.
Yazi's `yazi.toml` differs only by using `hx` in place of
`/usr/bin/helix` (Ubuntu executable compatibility); its functional settings
are preserved. The `yazi-rg` script likewise uses `hx` with `helix`
fallback instead of assuming the Arch path.
Fastfetch differs only in the OS logo `arch` -> `ubuntu`.
Hyprland, Waybar, Fuzzel and other compositor/desktop-specific settings
cannot be copied verbatim into KWin/Plasma. Zathura's Arch config is
not part of the present installed-app manifest; no unrelated app was added.
See `docs/arch-parity.md`.

## eza, zoxide, interactive Bash and Alacritty quick test

The Alacritty TOML (Nord palette, FiraCode Nerd Font Mono, window padding,
cursor and selection) remains **unchanged from Arch_Config**.
It intentionally uses `[window] decorations = "None"`. In KDE,
hold **Meta** and drag with the **left mouse button** anywhere in the window
to move it without a titlebar; use `decorations = "Full"` only if a visible
titlebar is preferred.
The Bash integration now includes all original eza aliases
(`ls`, `ll`, `la`, `lt`, `tree`), `zoxide init bash` for `z`/`zi`,
and the full Nord FZF color and symbol preferences.

**Bash autosuggestions (ble.sh):** The `ble.sh` package is in the APT
manifest for fresh installations. The interactive Bash integration loads
`~/.local/share/blesh/ble.sh` first if the user already installed it
there (preserving the working user-local version); otherwise it loads
`/usr/share/blesh/ble.sh` from Ubuntu. It only activates on a real
terminal. The installer preserves a syntax-checked existing user-local provider;
verification and version audit warn that it is outside managed APT versions. A
fresh installation without that provider uses signed APT. No development build
is installed or upgraded automatically. The integration enables `complete_auto_complete=1` with a 100 ms delay, and
shows suggestions in grey (`fg=242`). The obsolete
`complete_auto_history` setting is intentionally not used.
This is Bash behavior, not an Alacritty setting. After a repository pull,
run `bash scripts/setup-shell.sh` and open a **new Alacritty terminal**.
Check `echo "$BLE_VERSION"`, `echo "${BLE_ATTACHED:-0}"`, and
`bleopt complete_auto_complete`. Typing the start of a previously used
command should show its suggested remainder; the right arrow accepts it.
No existing `~/.bashrc` or `~/.blerc` settings are overwritten.

After pulling repo updates, **do not rerun the full bootstrap** merely
to refresh Bash aliases. Run:

```bash
bash scripts/setup-shell.sh
bash scripts/check-shell-terminal.sh
```

The second command actually starts an interactive Bash subprocess to check
that `~/.bashrc` loads the aliases and zoxide functions, validates the
Alacritty TOML, font, launcher and recorded Meta+Return binding. A **real
key press** in Plasma is still required to confirm global shortcut activation.
See `plasma/shortcuts.md`.

## Network traffic monitoring (opt-in, Kubuntu 26.10)

Sniffnet (graphical packet/traffic analysis), RustNet (terminal process-level
network monitor), iperf3 (LAN throughput), and NetAlertX (Docker-based LAN
asset discovery) are installed through a **separate** explicit profile, not
the full workstation bootstrap:

```bash
git pull --ff-only
bash scripts/install-network-monitoring.sh plan
bash scripts/netalertx.sh plan
bash scripts/install-network-monitoring.sh install
bash scripts/install-network-monitoring.sh verify
```

The two official Linux .deb releases are selected at execution time from
stable GitHub releases and verified against their published SHA-256 digests.
iperf3 uses signed Ubuntu APT. NetAlertX uses rootful Docker with host networking
(required for discovery), a localhost web interface and persistent named volume.
**This is not a workstation-side installation until the commands above have
been run on Kubuntu.** Re-run `bash scripts/install-network-monitoring.sh update`
for GitHub release and Docker image updates; `sysup apply` handles iperf3 APT
updates but does not pull those upstream packages/images.

Setup, security limitations, LAN scanner configuration, CLI controls, backup
considerations and troubleshooting:
[docs/network-monitoring.md](network-monitoring.md).

When UFW is inactive, the NetAlertX GraphQL API may remain reachable on
TCP/20212. A separate, opt-in **nftables host guard** persists a narrow
non-loopback block without enabling the global UFW/nftables firewall or
changing other host firewall rules:

```bash
bash scripts/netalertx-api-guard.sh plan
bash scripts/netalertx-api-guard.sh enable
bash scripts/netalertx-api-guard.sh check
```

See the network monitoring guide for security implications and how to disable
the guard. Git pulls alone never activate this system-level rule.

## Recovery and reproducibility (opt-in)

- [Disaster recovery checklist](disaster-recovery.md)
- [Private inventory and comparison](../inventory/README.md)
- [Conda environment recovery](../conda/README.md)
- [Manual software build records](../builds/README.md)
- [Encrypted Restic backup](backup-and-recovery.md)

These tools do not run from bootstrap or sysup. Raw captures, backup data and unreviewed environment exports must remain private. Real host restore and verification are separate steps.

## Betterbird mail client (user Flatpak)

The default manifest installs Betterbird from Flathub instead of the
Thunderbird APT/Snap transition package. The full desktop bootstrap sets
the mailto and message/rfc822 defaults and creates a per-user autostart
entry if none exists. The desktop configuration is skipped by
`--skip-plasma`; customized autostart files are preserved. No packages are
removed, and existing Thunderbird data is not migrated automatically.

For an existing installation, run:

```bash
flatpak install --user flathub eu.betterbird.Betterbird
bash scripts/setup-defaults.sh
xdg-mime query default x-scheme-handler/mailto
```

The existing user Flatpak update, version audit and sysup paths cover
Betterbird. Configure the following in its own UI after creating a profile
and signing in; no live profile is read, generated or copied into Git.

In Settings > General > Config Editor, set these existing Boolean
preferences to true: `mail.biff.show_tray_icon`,
`mail.biff.show_tray_icon_always`, `mail.minimizeToTray`,
`mail.closeToTray`, `mail.startupMinimized`, and
`mail.biff.show_alert`. Under Settings > Appearance enable Hide system
window titlebar so the application window controls work with Wayland.
Select View > Layout > Vertical View. See the
[official tray documentation](https://www.betterbird.eu/expert-tips/).

Keep account addresses, authentication tokens, passwords, message stores,
address books, and actual profiles private. Do not open a newer Thunderbird
profile directly with an older ESR-based Betterbird. Configure accounts
separately using OAuth2 where supported. Review and back up local-only
data before any manual removal of Thunderbird; remove an old Thunderbird
autostart only after reviewing it. Never automate package removal.

On the real KDE session verify that login starts Betterbird in the tray,
the close button returns it there, the tray icon restores the window,
and a test message produces a desktop notification. Check both MIME
defaults. Static CI checks the installation and desktop configuration
logic, not actual GUI or mail delivery.
