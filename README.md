# Kubuntu_Config — reproducible KDE Plasma 6 workstation

A KDE Plasma port of [Arch_Config](https://github.com/cengizkarakaya/Arch_Config)
(reference commit `56c882afbd385a905b419193aa72520a688d56ea`).
Designed for Kubuntu 26.04+ with Plasma Wayland; 26.10 is the preferred target.
See the [compatibility matrix](docs/compatibility.md) for actual verification
limits, not a blanket support guarantee.

**Safety:** Run as the ordinary desktop user. No automatic partitioning,
EFI/GRUB, kernel, NVIDIA driver or firmware changes. This repository is public;
never commit personal backups, secrets or unreviewed exports.

## Install on a fresh Kubuntu desktop

Before installing, read [AGENTS.md](AGENTS.md), the [version policy](docs/version-policy.md)
and [recovery checklist](docs/disaster-recovery.md). Back up personal data,
select Plasma (Wayland), ensure at least 8 GiB free space and reliable networking.

```bash
sudo apt-get update && sudo apt-get install -y git
git clone https://github.com/cengizkarakaya/kubuntu_config.git
cd kubuntu_config
bash bootstrap.sh --core-only     # prerequisites + Brave only
bash bootstrap.sh                 # core desktop, packages and native KDE
bash bootstrap.sh --with-science  # optional signed science profile
bash verify.sh
bash scripts/version-audit.sh
```

Bootstrap is fail-fast, uses an exclusive lock and records logs under
`~/.local/state/kubuntu-config/`. Resolve failures before retrying; never
run it with sudo. Use `--skip-plasma` on bootstrap and verify to preserve
desktop preferences and default applications. Theme assets and terminal tools
are still installed; this option cannot be combined with `--restore-launchers`.
After full bootstrap, `kubuntu-verify` links to this checkout and can run from
another directory; keep the checkout in place and pass `--skip-plasma` when
appropriate. Do not rerun full bootstrap for a single application.

Bootstrap runs local verification and saves a private installed-version report
before the separate online freshness audit. Exit status 3 means local
verification passed but freshness did not; retry the audit alone rather than
reinstalling. Core-only bootstrap verifies and records just its own packages
and skips the full-workstation audit.

## What is installed

The authoritative manifests are [APT](packages/apt.txt),
[Flatpak](packages/flatpak.tsv) and optional [science APT](packages/science-apt.txt).
For offline PhET and the upstream Tracker installers, see the optional
[physics education profile](docs/physics-education.md).
Native KWin, BreezeDark KDE colors, pinned Arch-compatible Yazi plugins and remaining Nord appearance assets are preserved.
Official stable releases are verified where available; no unauthorized optional
plugins or automatic tiling scripts. Details: [workstation reference](docs/workstation-reference.md#what-is-installed).

### FreeCAD

User-scope Flathub; see [migration and verification](docs/workstation-reference.md#freecad).
No automatic removal of the old APT copy.

### Anki (spaced-repetition learning)

User-scope Flathub; see [installation and verification](docs/workstation-reference.md#anki-spaced-repetition-learning).
Personal flashcards and media are separate from the package manifest.

### Qalculate! Qt

User-scope Flathub GUI; native `qalc` and Cantor backend remain APT-managed.
See the [migration and verification](docs/workstation-reference.md#qalculate-qt).

## Maintenance

```bash
sysup check
sysup apply
sysup summary
bash verify.sh
bash scripts/version-audit.sh
```

`sysup apply` is interactive; `sysup auto` uses a detached systemd service.
Firmware is report-only. See the [maintenance reference](docs/workstation-reference.md#reliable-sysup-maintenance-interactive-and-detached)
and [command guide](docs/commands.md) for recovery, cancellation and logs.

### Optional: manual ComfyUI updates

For a manually managed Git checkout tracking a branch on the official ComfyUI
origin, enroll the **existing** checkout and its dedicated Python environment
once. Replace the example paths with the ones used by your ComfyUI launcher:

```bash
sysup comfyui configure "$HOME/ComfyUI" "$HOME/ComfyUI/.venv"
sysup comfyui status
# Close ComfyUI before running:
sysup comfyui apply
```

The standalone command manages only ComfyUI. Normal `sysup apply` and `sysup auto`
also pick up the enrolled installation, running it as the desktop user. The
registration stays in the user's local configuration, not in the repository.
Remove `~/.config/kubuntu-config/sysup-comfyui.json` to opt out.

The updater keeps the current tracked branch, requires a fast-forward, and does
not stash local changes or update models, workflows, custom nodes, or the
driver. It installs the incoming core requirements into the selected environment
using wheels, with existing PyTorch/CUDA packages pinned. If requirements or
`pip check` fail, the Git checkout is not advanced; pip may already have changed
some packages in that environment. An already-running ComfyUI instance is not
stopped: the full update reports it as skipped; the standalone command returns
exit 75 (retry after closing ComfyUI). Managed installations (including Stability Matrix, containers, and
detached release checkouts) are not supported by this updater.


### Optional: ComfyUI desktop launcher

`bash scripts/comf` starts the default manual checkout (`~/ComfyUI/.venv`)
with a dedicated Brave profile. Closing its window waits for the running and
pending queue to empty before stopping the backend; an unreadable queue keeps
it running. Ctrl+C explicitly interrupts the session and can cancel work.
The launcher and updater share a lock; unrelated servers are not stopped.
For normal window-close cleanup, leave the launcher terminal running. Other
clients must not submit new jobs after the window is closed.

To use `comf` as a command, first back up any existing `~/.local/bin/comf`, then
copy the script with `install -m 755 scripts/comf ~/.local/bin/comf`.
This is opt-in; bootstrap does not replace an existing launcher. `comf check`
checks the upstream branches without installing updates.

## Documentation

| Area | Guide |
| --- | --- |
| Complete workstation reference | [Detailed installation and maintenance](docs/workstation-reference.md) |
| Reinstallation | [Post-format guide](docs/reinstall-2026.md) |
| KDE menus | [Launcher layout and portable snapshots](docs/application-launcher-layout.md) |
| Native KWin and shortcuts | [Shortcuts](plasma/shortcuts.md) |
| Optional panel monitoring | [KVitals](plasma/kvitals.md) |
| Arch parity | [Arch configuration parity](docs/arch-parity.md) |
| Host hardware and monitors | [Optional host configuration](hosts/README.md), [hardware diagnostics](docs/hardware-diagnostics.md) |
| Dual boot and USB preparation | [Ventoy](docs/ventoy.md), [dual boot constraints](docs/workstation-reference.md#host-constraints-and-dual-boot) |
| Science and engineering | [Science tools](docs/scientific-software.md), [build records](builds/README.md), [Conda](conda/README.md) |
| Astronomy | [Celestia, Gaia Sky and OpenSpace](docs/astronomy-simulators.md) |
| Robotics | [ROS 2](robotics/ros2/README.md), [GUI](docs/ros2-gui-launchers.md), [TIO](robotics/tio_description/README.md) |
| Network | [Network monitoring](docs/network-monitoring.md) |
| Recovery | [Inventory](inventory/README.md), [Restic](docs/backup-and-recovery.md), [disaster recovery](docs/disaster-recovery.md) |
| Security and testing | [Agent rules](AGENTS.md), [CI policy](docs/ci-policy.md), [secret scanning](docs/secret-scanning.md), [privacy policy](docs/privacy-policy.md) |
| Versions and history | [Changelog](CHANGELOG.md), [compatibility](docs/compatibility.md), [release policy](docs/release-policy.md) |

## Optional profiles

Science packages, ROS 2 Docker, RViz2, TIO, astronomy source builds,
NetAlertX, dual boot configuration, Conda and Restic require explicit
opt-in. Follow the corresponding guide; a Git pull alone does not activate
a profile or install software.

## CI, limitations and recovery

CI runs independent policy and private-data tests, Python compilation and Ruff, ShellCheck, Gitleaks, mocked safety tests
and selected upstream installation checks. CI success is not a physical
workstation test. Run the on-host checks in the relevant guides before
declaring an application or a recovery workflow verified.

For historical detail and all former README sections, use the
[workstation reference](docs/workstation-reference.md). Commands in that
reference are still run from the repository root unless stated otherwise.

## License

Original project code and documentation are available under the [MIT License](LICENSE), subject to contributor rights. Imported Arch parity configurations and third-party materials have separate or unresolved licensing; see [third-party notices and scope](THIRD_PARTY_NOTICES.md). External applications retain their upstream terms.

Optional wallpaper manager: [WMM](docs/wmm.md).
