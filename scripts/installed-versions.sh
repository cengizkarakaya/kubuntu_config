#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/ble-provider.sh
source "$ROOT/scripts/ble-provider.sh"

core=0
science=0
for arg in "$@"; do
  case "$arg" in
    --core-only) core=1 ;;
    --with-science) science=1 ;;
    *) printf 'Unknown report option: %s\n' "$arg" >&2; exit 2 ;;
  esac
done
(( !core || !science )) || { echo 'Conflicting report options' >&2; exit 2; }
(( EUID != 0 )) || { echo 'Run the installed version report as the desktop user' >&2; exit 2; }
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
export LC_ALL=C
umask 077
state="$HOME/.local/state/kubuntu-config"
mkdir -p -- "$state"
draft="$(mktemp -- "$state/.installed-versions.XXXXXXXX")"
trap 'rm -f -- "$draft"' EXIT

row() {
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@" >> "$draft"
}

# Accept only plain version tokens; do not persist paths, errors, or raw
# command output that might contain host-specific information.
version_token() {
  [[ "$1" =~ ^[[:alnum:]][[:alnum:].+~_:-]*$ ]]
}

apt_row() {
  local pkg="$1" channel="$2" result version status ble_status=0
  if [[ "$pkg" == ble.sh ]]; then
    ble_local_status || ble_status=$?
    if ((ble_status != 1)); then
      status=unverified
      if ((ble_status == 2)); then status=unavailable; fi
      row apt "$pkg" "$channel" user-local - - "$status"
      return
    fi
  fi
  if result="$(dpkg-query -W -f='${Status}\t${Version}\n' -- "$pkg" 2>/dev/null)" &&
    [[ "$result" == "install ok installed"$'\t'* ]]; then
    version="${result#*$'\t'}"
    if version_token "$version"; then
      row apt "$pkg" "$channel" - "$version" - recorded
      return
    fi
  fi
  row apt "$pkg" "$channel" - - - unavailable
}

apt_manifest() {
  local path="$1" pkgs pkg channel
  pkgs="$(sed 's/#.*$//;s/^[[:space:]]*//;s/[[:space:]]*$//;/^$/d' "$path")"
  [[ -n "$pkgs" ]] || { printf 'Empty APT manifest: %s\n' "$path" >&2; return 1; }
  while IFS= read -r pkg; do
    [[ "$pkg" =~ ^[a-z0-9][a-z0-9+.-]*$ ]] || return 1
    channel=kubuntu-apt
    if [[ "$pkg" == yazi ]]; then channel=yazi-signed-apt; fi
    apt_row "$pkg" "$channel"
  done <<< "$pkgs"
}

flatpak_row() {
  local app="$1" revision origin version
  revision="$(flatpak info --user --show-commit "$app" 2>/dev/null)" || revision=''
  if [[ ! "$revision" =~ ^[a-f0-9]{64}$ ]]; then
    row flatpak "$app" flathub - - - unavailable
    return
  fi
  origin="$(flatpak info --user --show-origin "$app" 2>/dev/null)" || origin=''
  # flatpak info has no --show-version flag; read only the C-locale
  # Version field from its local installed-app details.
  version="$(flatpak info --user "$app" 2>/dev/null |
    sed -n 's/^[[:space:]]*Version:[[:space:]]*//p')" || version=''
  version_token "$version" || version=-
  case "$origin" in
    flathub) ;;
    '') origin=- ;;
    *) origin=other-configured-remote ;;
  esac
  row flatpak "$app" flathub "$origin" "$version" "$revision" recorded
}

cli_row() {
  local tool="$1" channel="$2" line version=''
  shift 2
  if line="$("$@" 2>/dev/null)" &&
    [[ "$line" =~ ^[[:alnum:]_-]+[[:blank:]]+(v?[0-9]+(\.[0-9]+)+[[:alnum:].+~_:-]*)($|[[:space:]]) ]]; then
    version="${BASH_REMATCH[1]}"
  fi
  if [[ -n "$version" ]]; then
    row cli "$tool" "$channel" - "$version" - recorded
  else
    row cli "$tool" "$channel" - - - unavailable
  fi
}

row kind component expected_channel observed_provider version revision status
apt_row brave-browser brave-signed-apt
if ((core)); then
  for pkg in ca-certificates curl gnupg git; do apt_row "$pkg" kubuntu-apt; done
else
  # curl and git are already in the base manifest.
  for pkg in ca-certificates gnupg; do apt_row "$pkg" kubuntu-apt; done
  apt_row code vscode-signed-apt
  apt_manifest "$ROOT/packages/apt.txt"
  if ((science)); then apt_manifest "$ROOT/packages/science-apt.txt"; fi

  while IFS=$'\t' read -r app _name; do
    [[ -n "$app" && "$app" != \#* ]] || continue
    [[ "$app" =~ ^[[:alnum:]_]+([.][[:alnum:]_-]+)+$ ]] || exit 1
    flatpak_row "$app"
  done < "$ROOT/packages/flatpak.tsv"

  cli_row Helix github-release "$HOME/.local/bin/hx" --version
  cli_row Bottom github-release "$HOME/.local/bin/btm" --version
  cli_row Herdr github-release "$HOME/.local/bin/herdr" --version
  cli_row Codex codex-official-or-existing codex --version
  cli_row rustc rustup-stable rustup run stable rustc --version
  cli_row cargo rustup-stable rustup run stable cargo --version
  font="$(cat "$HOME/.local/share/fonts/FiraCodeNerd/.kubuntu-config-version" 2>/dev/null)" || font=''
  if version_token "$font"; then
    row font FiraCodeNerd github-release - "$font" - recorded
  else
    row font FiraCodeNerd github-release - - - unavailable
  fi
fi

report="$state/installed-versions.tsv"
mv -fT -- "$draft" "$report"
trap - EXIT
printf '[OK] Local installed version report: %s\n' "$report"
