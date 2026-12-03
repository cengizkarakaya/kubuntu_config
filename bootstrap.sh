#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
CORE_ONLY=0
SKIP_PLASMA=0
WITH_SCIENCE=0
RESTORE_LAUNCHERS=0
PLAN=0
for arg in "$@"; do
  case "$arg" in
    --core-only) CORE_ONLY=1 ;;
    --skip-plasma) SKIP_PLASMA=1 ;;
    --with-science) WITH_SCIENCE=1 ;;
    --restore-launchers) RESTORE_LAUNCHERS=1 ;;
    --plan) PLAN=1 ;;
    -h|--help) printf 'Usage: bash bootstrap.sh [--plan] [--core-only | --with-science] [--skip-plasma | --restore-launchers]\n'; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$arg" >&2; exit 2 ;;
  esac
done
if ((SKIP_PLASMA && RESTORE_LAUNCHERS)); then
  echo '[FAIL] --skip-plasma and --restore-launchers are incompatible.' >&2
  exit 2
fi
if ((CORE_ONLY && (WITH_SCIENCE || RESTORE_LAUNCHERS))); then
  echo '[FAIL] --core-only cannot install science or restore launchers.' >&2
  exit 2
fi

preflight() {
  (( EUID != 0 )) || { echo 'Run as a regular user, NEVER with sudo/root.' >&2; exit 2; }
  [[ -n "${HOME:-}" && -d "$HOME" ]] || { echo 'HOME is not valid' >&2; exit 2; }
  export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
  command -v flock >/dev/null || { echo 'util-linux/flock is required' >&2; exit 2; }
  STATE="$HOME/.local/state/kubuntu-config"
  mkdir -p "$STATE"
  exec 9>"$STATE/bootstrap.lock"
  flock -n 9 || { echo 'Another bootstrap instance is running' >&2; exit 1; }
  LOG="$STATE/bootstrap-$(date +%Y%m%d-%H%M%S)-$$.log"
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
}

stage() {
  CURRENT_STAGE="$1"
  shift
  if ((PLAN)); then
    printf ' - %s:' "$CURRENT_STAGE"
    printf ' %q' "$@"
    printf '\n'
    return
  fi
  echo
  echo "==> $CURRENT_STAGE"
  "$@"
  echo "[OK] $CURRENT_STAGE"
}

show_manifest() {
  local line
  printf '   Manifest: %s\n' "$1"
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*($|#) ]] || printf '     %s\n' "$line"
  done < "$ROOT/$1"
}

install_verify_command() {
  local target="$HOME/.local/bin/kubuntu-verify" old_hash
  if [[ -L "$target" ]]; then
    if [[ "$(readlink -f -- "$target")" == "$ROOT/verify.sh" ]]; then
      return
    fi
    echo "[WARN] Unmanaged verifier left untouched: $target (use bash \"$ROOT/verify.sh\")"
    return
  fi
  if [[ -e "$target" ]]; then
    # Recognize the exact verifier copied from the prior main revision, not an
    # arbitrary existing file that happens to have the same command name.
    if [[ -f "$target" && -r "$target" ]] && old_hash="$(sha256sum < "$target")"; then
      if [[ "${old_hash%% *}" == 060ce1c3c58fbb6627ea5b7ea735a4985c0bf6e2e6736afbea4c9b2c06990aba ]]; then
        ln -sfn -- "$ROOT/verify.sh" "$target"
        return
      fi
    fi
    echo "[WARN] Unmanaged verifier left untouched: $target (use bash \"$ROOT/verify.sh\")"
    return
  fi
  mkdir -p -- "$(dirname -- "$target")"
  ln -s -- "$ROOT/verify.sh" "$target"
}

finish_installation() {
  local local_ok=1 report_ok=1
  local -a verify_args=() report_args=()
  if ((CORE_ONLY)); then verify_args+=(--core-only); report_args+=(--core-only); fi
  if ((SKIP_PLASMA)); then verify_args+=(--skip-plasma); fi
  if ((WITH_SCIENCE)); then report_args+=(--with-science); fi

  if ((PLAN)); then
    stage 'Local installation verification' bash "$ROOT/verify.sh" "${verify_args[@]}"
    stage 'Private local installed-version report' bash "$ROOT/scripts/installed-versions.sh" "${report_args[@]}"
    if (( ! CORE_ONLY )); then
      stage 'Separate strict online freshness audit' bash "$ROOT/scripts/version-audit.sh"
    fi
    return
  fi

  echo '==> Local installation verification'
  if bash "$ROOT/verify.sh" "${verify_args[@]}"; then
    echo '[OK] Local installation verified.'
  else
    local_ok=0
    echo '[FAIL] Local installation verification failed.' >&2
  fi
  echo '==> Private local installed-version report'
  if ! bash "$ROOT/scripts/installed-versions.sh" "${report_args[@]}"; then
    report_ok=0
    echo '[FAIL] Installed-version report could not be completed.' >&2
  fi
  if (( ! local_ok || ! report_ok )); then
    echo '[SKIP] Online freshness audit: finish the local checks first.' >&2
    exit 1
  fi
  if (( ! CORE_ONLY )); then
    echo '==> Separate strict online freshness audit'
    if bash "$ROOT/scripts/version-audit.sh"; then
      echo '[OK] Online freshness audit passed.'
    else
      echo '[FAIL] Online freshness audit did not pass; local installation was verified.' >&2
      echo 'Retry only: bash scripts/version-audit.sh' >&2
      exit 3
    fi
  fi
}

if ((PLAN)); then
  echo '=== Planned stages (read-only; no sudo, network, or writes) ==='
  echo 'Listed packages are inputs, not a resolved APT transaction.'
  echo 'Preflight checks Ubuntu version, KDE, free space and privileges only when applying.'
  echo 'APT sources include configured Ubuntu channels and the signed Brave repository.'
  if (( ! CORE_ONLY )); then
    echo 'The full plan also configures signed VS Code and Yazi stable APT sources and user-scope Flathub.'
  fi
else
  preflight
fi
stage 'APT prerequisites and cache' bash -c 'sudo apt-get update && sudo apt-get install -y --no-remove ca-certificates curl gnupg git'
stage 'Brave browser' bash "$ROOT/scripts/install-brave.sh"
((PLAN)) || command -v brave-browser >/dev/null || { echo '[FAIL] Brave was not installed' >&2; exit 1; }
if ((CORE_ONLY)); then
  finish_installation
  if (( ! PLAN )); then echo '[OK] Core-only finished. Run bash bootstrap.sh to continue.'; fi
  exit 0
fi
stage 'VS Code' bash "$ROOT/scripts/install-vscode.sh"
stage 'Official Yazi stable repository' bash "$ROOT/scripts/setup-yazi-apt.sh"
stage 'APT package manifest' bash "$ROOT/scripts/install-apt.sh" "$ROOT/packages/apt.txt"
if ((PLAN)); then show_manifest packages/apt.txt; fi
if ((WITH_SCIENCE)); then
  stage 'Opt-in science and electronics APT profile' bash "$ROOT/scripts/install-science.sh" --install
  if ((PLAN)); then show_manifest packages/science-apt.txt; fi
fi
stage 'Helix latest stable editor and runtime' bash "$ROOT/scripts/install-helix.sh"
stage 'Bottom latest stable monitor' bash "$ROOT/scripts/install-bottom.sh"
stage 'Rust toolchain' bash "$ROOT/scripts/install-rust.sh"
stage 'Herdr pinned stable binary' bash "$ROOT/scripts/install-herdr.sh"
stage 'Codex CLI and Herdr integration' bash "$ROOT/scripts/install-codex.sh"
stage 'libvirt setup' bash "$ROOT/scripts/setup-libvirt.sh"
stage 'User-scope Flathub applications' bash "$ROOT/scripts/install-flatpaks.sh"
if ((PLAN)); then show_manifest packages/flatpak.tsv; fi
stage 'Portable dotfiles' bash "$ROOT/scripts/stow-dotfiles.sh"
stage 'Yazi search helper' install -Dm755 "$ROOT/scripts/yazi-rg" "$HOME/.local/bin/yazi-rg"
stage 'Pinned Arch Yazi plugins and Nord flavor' bash "$ROOT/scripts/install-yazi-plugins.sh"
stage 'Shell integration' bash "$ROOT/scripts/setup-shell.sh"
if ((SKIP_PLASMA)); then
  stage 'Install theme assets without changing desktop preferences' bash "$ROOT/themes/setup.sh" --assets-only
else
  stage 'Default applications' bash "$ROOT/scripts/setup-defaults.sh"
  stage 'Nord appearance and KDE/GTK preferences' bash "$ROOT/themes/setup.sh"
  stage 'Plasma settings' bash "$ROOT/plasma/setup.sh"
  stage 'SDDM Num Lock on login screen' bash "$ROOT/scripts/configure-sddm-numlock.sh"
  stage 'Native KWin (remove legacy tiling script)' bash "$ROOT/plasma/disable-polonium.sh"
  stage 'Global shortcut configuration' bash "$ROOT/plasma/shortcuts.sh"
fi
if ((RESTORE_LAUNCHERS)); then
  stage 'Restore reviewed personal KDE Application Launcher backup' bash "$ROOT/scripts/menu-backup.sh" --restore
fi
stage 'User maintenance commands' install -Dm755 "$ROOT/scripts/sysup" "$HOME/.local/bin/sysup"
stage 'Repo-linked local verifier command' install_verify_command
finish_installation
if (( ! PLAN )); then
  echo '[OK] Sign out and in; test actual KWin shortcuts and apps.'
  echo 'No NVIDIA drivers, firmware, disk partitions, EFI or GRUB were modified.'
fi
