#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CORE_ONLY=0
SKIP_PLASMA=0
WITH_SCIENCE=0
RESTORE_LAUNCHERS=0
for arg in "$@"; do
  case "$arg" in
    --core-only) CORE_ONLY=1 ;;
    --skip-plasma) SKIP_PLASMA=1 ;;
    --with-science) WITH_SCIENCE=1 ;;
    --restore-launchers) RESTORE_LAUNCHERS=1 ;;
    -h|--help) printf 'Usage: bash bootstrap.sh [--core-only] [--skip-plasma] [--with-science] [--restore-launchers]\n'; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$arg" >&2; exit 2 ;;
  esac
done
(( EUID != 0 )) || { echo 'Run as a regular user, NEVER with sudo/root.' >&2; exit 2; }
[[ -n "${HOME:-}" && -d "$HOME" ]] || { echo 'HOME is not valid' >&2; exit 2; }
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
command -v flock >/dev/null || { echo 'util-linux/flock is required' >&2; exit 2; }
STATE="$HOME/.local/state/kubuntu-config"
mkdir -p "$STATE"
exec 9>"$STATE/bootstrap.lock"
flock -n 9 || { echo 'Another bootstrap instance is running' >&2; exit 1; }
LOG="$STATE/bootstrap-$(date +%Y%m%d-%H%M%S)-$.log"
install -m600 /dev/null "$LOG"
exec > >(tee -a "$LOG") 2>&1
CURRENT_STAGE='preflight'
report_bootstrap_error() {
  local rc="$1" line="$2"
  echo "[FAIL] Stage: $CURRENT_STAGE, exit: $rc, line: $line" >&2
  echo "See $LOG" >&2
}
trap 'report_bootstrap_error "$?" "$LINENO"' ERR
source /etc/os-release
[[ "${ID:-}" == ubuntu ]] || { echo 'Only Ubuntu-based Kubuntu is supported' >&2; exit 2; }
dpkg --compare-versions "${VERSION_ID:-0}" ge 26.04 || { echo 'Requires Kubuntu 26.04 or newer' >&2; exit 2; }
command -v plasmashell >/dev/null || { echo 'KDE Plasma desktop is required' >&2; exit 2; }
available_kb="$(df -Pk "$HOME" | awk 'NR==2 {print $4}')"
if [[ "$CORE_ONLY" == 0 && "$available_kb" =~ ^[0-9]+$ ]] && ((available_kb < 8 * 1024 * 1024)); then
  echo '[FAIL] At least 8 GiB of free disk space is required for the full setup.' >&2; exit 1
fi
echo "Kubuntu ${VERSION_ID}; session ${XDG_SESSION_TYPE:-unknown}; logfile: $LOG"
sudo -v
stage() {
  CURRENT_STAGE="$1"
  shift
  echo
  echo "==> $CURRENT_STAGE"
  "$@"
  echo "[OK] $CURRENT_STAGE"
}
stage 'APT metadata for hardware' sudo apt-get update --error-on=any
CURRENT_STAGE='Hardware provisioning (interactive; reboot if changed)'
# Keep device inventory and transaction details out of the general log.
[[ -t 0 ]] && [[ -w /dev/tty ]] || { echo '[FAIL] Private interactive terminal required.' >&2; exit 1; }
for tool in /usr/bin/ubuntu-drivers /usr/bin/mokutil /usr/sbin/modprobe; do
  [[ -x "$tool" ]] || { echo '[FAIL] Hardware detector prerequisites missing; see docs/hardware-provisioning.md.' >&2; exit 1; }
done
/usr/bin/python3 -c 'import apt, apt_pkg'
/usr/bin/python3 "$ROOT/scripts/hardware-provision.py" --apply </dev/tty >/dev/tty 2>&1
echo '[OK] Hardware gate completed; details remain in the local terminal.'
stage 'APT prerequisites and cache' sudo apt-get install -y ca-certificates curl gnupg git
stage 'Brave browser' bash "$ROOT/scripts/install-brave.sh"
command -v brave-browser >/dev/null || { echo '[FAIL] Brave was not installed' >&2; exit 1; }
if ((CORE_ONLY)); then echo '[OK] Core-only finished. Run bash bootstrap.sh to continue.'; exit 0; fi
stage 'VS Code' bash "$ROOT/scripts/install-vscode.sh"
stage 'Official Yazi stable repository' bash "$ROOT/scripts/setup-yazi-apt.sh"
stage 'APT package manifest' bash "$ROOT/scripts/install-apt.sh" "$ROOT/packages/apt.txt"
if ((WITH_SCIENCE)); then
  stage 'Opt-in science and electronics APT profile' bash "$ROOT/scripts/install-science.sh" --install
fi
stage 'Helix latest stable editor and runtime' bash "$ROOT/scripts/install-helix.sh"
stage 'Bottom latest stable monitor' bash "$ROOT/scripts/install-bottom.sh"
stage 'Rust toolchain' bash "$ROOT/scripts/install-rust.sh"
stage 'Herdr pinned stable binary' bash "$ROOT/scripts/install-herdr.sh"
stage 'Codex CLI and Herdr integration' bash "$ROOT/scripts/install-codex.sh"
stage 'libvirt setup' bash "$ROOT/scripts/setup-libvirt.sh"
stage 'Flatpak applications' bash "$ROOT/scripts/install-flatpaks.sh"
stage 'Portable dotfiles' bash "$ROOT/scripts/stow-dotfiles.sh"
stage 'Yazi search helper' install -Dm755 "$ROOT/scripts/yazi-rg" "$HOME/.local/bin/yazi-rg"
stage 'Pinned Arch Yazi plugins and Nord flavor' bash "$ROOT/scripts/install-yazi-plugins.sh"
stage 'Shell integration' bash "$ROOT/scripts/setup-shell.sh"
stage 'Default applications' bash "$ROOT/scripts/setup-defaults.sh"
stage 'Nord appearance' bash "$ROOT/themes/setup.sh"
if ((SKIP_PLASMA == 0)); then
  stage 'Plasma settings' bash "$ROOT/plasma/setup.sh"
  stage 'SDDM Num Lock on login screen' bash "$ROOT/scripts/configure-sddm-numlock.sh"
  stage 'Native KWin (remove legacy tiling script)' bash "$ROOT/plasma/disable-polonium.sh"
  stage 'Global shortcut configuration' bash "$ROOT/plasma/shortcuts.sh"
fi
if ((RESTORE_LAUNCHERS)); then
  stage 'Restore reviewed personal KDE Application Launcher backup' bash "$ROOT/scripts/menu-backup.sh" --restore
fi
stage 'User maintenance commands' install -Dm755 "$ROOT/scripts/sysup" "$HOME/.local/bin/sysup"
if ((SKIP_PLASMA)); then export KUBUNTU_SKIP_PLASMA=1; fi
stage 'Latest-version audit (repository candidates, Flathub and GitHub)' bash "$ROOT/scripts/version-audit.sh"
install -Dm755 "$ROOT/verify.sh" "$HOME/.local/bin/kubuntu-verify"
CURRENT_STAGE='verification'
if ((SKIP_PLASMA)); then
  bash "$ROOT/verify.sh" --skip-plasma
else
  bash "$ROOT/verify.sh"
fi
echo '[OK] Installation inventory verified. Sign out and in; test actual KWin shortcuts and apps.'
echo 'Hardware packages were reviewed first. No device firmware flashing or manual disk/EFI/GRUB changes were performed.'
