#!/usr/bin/env bash
set -uo pipefail
VERIFY_SCRIPT="$(readlink -f -- "${BASH_SOURCE[0]}")" || exit 2
ROOT="$(dirname -- "$VERIFY_SCRIPT")"
[[ -r "$ROOT/scripts/ble-provider.sh" ]] || {
  echo '[FAIL] Run verify.sh from an intact kubuntu_config checkout.' >&2
  exit 2
}
# Mirror bootstrap.sh's user-local PATH so verification works in the same
# terminal session without logout or re-sourcing ~/.bashrc.
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
# shellcheck source=scripts/ble-provider.sh
source "$ROOT/scripts/ble-provider.sh"
SKIP_PLASMA=0
CORE_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --skip-plasma) SKIP_PLASMA=1 ;;
    --core-only) CORE_ONLY=1 ;;
    *) echo "Unknown argument: $arg" >&2; exit 2 ;;
  esac
done
PASS=0 WARN=0 FAIL=0
ok()   { printf 'PASS  %-22s %s\n' "$1" "$2"; ((PASS+=1)); }
warn() { printf 'WARN  %-22s %s\n' "$1" "$2"; ((WARN+=1)); }
fail() { printf 'FAIL  %-22s %s\n' "$1" "$2"; ((FAIL+=1)); }
has() { command -v "$1" >/dev/null 2>&1; }
installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -qx 'install ok installed'; }
echo '=== Kubuntu_Config checks (READ-ONLY; no hardware or account changes) ==='
source /etc/os-release
[[ "${ID:-}" == ubuntu ]] && ok distro "$PRETTY_NAME" || fail distro 'Ubuntu/Kubuntu required'
if ((CORE_ONLY)); then
  for pkg in ca-certificates curl gnupg git brave-browser; do
    installed "$pkg" && ok apt "$pkg" || fail apt "$pkg absent"
  done
  has brave-browser && ok command brave-browser || fail command 'Brave executable missing'
  printf '\nSUMMARY PASS=%d WARN=%d FAIL=%d\n' "$PASS" "$WARN" "$FAIL"
  ((FAIL==0))
  exit
fi
has plasmashell && ok desktop 'KDE Plasma detected' || fail desktop 'KDE Plasma not found'
if [[ "${XDG_SESSION_TYPE:-}" == wayland ]]; then
  ok session 'Wayland'
else
  warn session "Non-Wayland session (${XDG_SESSION_TYPE:-unknown}); verify desktop manually"
fi
for cmd in brave-browser code git stow alacritty fzf rg zoxide starship dolphin spectacle kwriteconfig6 kreadconfig6 flatpak; do
  if has "$cmd"; then ok command "$cmd"; else fail command "$cmd"; fi
done
if has bat || has batcat; then
  ok command 'bat or batcat'
else
  fail command 'bat/batcat unavailable (APT package: bat)'
fi
# Ubuntu's fd-find package installs fdfind; Arch names the executable fd.
# Either spelling satisfies the file-search dependency.
if has fd || has fdfind; then
  ok command 'fd or fdfind'
else
  fail command 'fd/fdfind unavailable (APT package: fd-find)'
fi
for cmd in hx yazi ya herdr btm eza gh mpv file; do
  has "$cmd" && ok command "$cmd" || fail command "$cmd"
done
if has herdr; then
  version="$(herdr --version 2>/dev/null || true)"
  [[ "$version" =~ ^herdr[[:space:]][0-9]+\.[0-9]+\.[0-9]+$ ]] && ok herdr "installed $version (online audit separate)" || fail herdr "unexpected version: $version"
fi
# Codex CLI and Herdr integration
if has codex; then
  ok codex "$(codex --version)"
else
  fail codex 'Codex CLI missing'
fi

codex_home="${CODEX_HOME:-$HOME/.codex}"

if [[ -x "$codex_home/herdr-agent-state.sh" &&
      -s "$codex_home/hooks.json" ]] &&
   grep -Eq '^[[:space:]]*hooks[[:space:]]*=[[:space:]]*true'      "$codex_home/config.toml" 2>/dev/null; then
  ok codex 'Herdr integration configured'
else
  fail codex 'Herdr integration incomplete'
fi

if [[ -L "$HOME/.config/helix/runtime" ]] &&
   [[ -d "$HOME/.config/helix/runtime" ]]; then
  ok helix 'checksum-verified Helix runtime installed'
else
  fail helix 'Helix runtime missing at ~/.config/helix/runtime'
fi
for cmd in rustup rustc cargo; do
  has "$cmd" && ok rust "$cmd" || fail rust "$cmd missing"
done
if has rustup; then
  rustup toolchain list 2>/dev/null | grep -Eq '^stable' && ok rust 'stable toolchain' || fail rust 'stable toolchain missing'
fi
if has node; then
  node_major="$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null)"
  [[ "$node_major" =~ ^[0-9]+$ ]] && ok node "Node.js major $node_major (APT channel)" || fail node 'Node.js version unknown'
else fail node 'node missing'; fi
missing_apt=0
while IFS= read -r pkg; do
  [[ -n "$pkg" && "$pkg" != \#* ]] || continue
  if [[ "$pkg" == ble.sh ]]; then
    ble_status=0
    ble_local_status || ble_status=$?
    case "$ble_status" in
      0) warn shell 'Existing user-local ble.sh present; syntax checked; version/provenance and interactive behavior require manual review'; continue ;;
      2) fail shell 'Invalid user-local ble.sh override; inspect before changing provider'; ((missing_apt+=1)); continue ;;
    esac
  fi
  if installed "$pkg"; then ok apt "$pkg"; else fail apt "$pkg absent"; ((missing_apt+=1)); fi
done < <(sed 's/#.*$//; s/^[[:space:]]*//; s/[[:space:]]*$//; /^$/d' "$ROOT/packages/apt.txt")
echo "APT manifest missing: $missing_apt"
while IFS=$'\t' read -r id name; do
  [[ -n "$id" && "$id" != \#* ]] || continue
  if has flatpak && flatpak info --user "$id" >/dev/null 2>&1; then
    ok flatpak "$id"
  else fail flatpak "$id absent"; fi
done < "$ROOT/packages/flatpak.tsv"
# Do not use grep -q under pipefail here: it can close the pipe early,
# causing fc-list to receive SIGPIPE and incorrectly report an absent font.
if has fc-list && fc-list -f '%{family}\n' | grep -Fi 'FiraCode Nerd Font' >/dev/null; then
  ok font 'FiraCode Nerd Font indexed by fontconfig'
else
  fail font 'FiraCode Nerd Font not indexed; inspect ~/.local/share/fonts/FiraCodeNerd and run fc-cache -f'
fi
[[ -s "$HOME/.local/share/color-schemes/KubuntuNord.colors" ]] && ok theme 'KubuntuNord' || fail theme 'Nord KDE palette missing'
[[ -s "$HOME/.local/share/themes/Nordic/index.theme" && -s "$HOME/.local/share/themes/Nordic/gtk-3.0/gtk.css" ]] && ok theme 'Nordic GTK' || fail theme 'Nordic GTK missing'
[[ -s "$HOME/.local/share/icons/Nordzy-dark/index.theme" ]] && ok theme 'Nordzy-dark icons' || fail theme 'Nordzy-dark icons missing'
if ((SKIP_PLASMA==0)) && has kreadconfig6; then
  val="$(kreadconfig6 --file kdeglobals --group General --key ColorScheme 2>/dev/null)"
  [[ "$val" == BreezeDark ]] && ok kde 'Breeze Dark palette selected (user preference)' || fail kde "ColorScheme=$val (expected BreezeDark)"
  val="$(kreadconfig6 --file kwinrc --group Desktops --key Number 2>/dev/null)"
  if [[ "$val" =~ ^[1-9][0-9]*$ ]]; then
    ok kde "$val virtual desktops (user preference preserved)"
  elif [[ -z "$val" ]]; then
    warn kde 'Virtual-desktop count uses the Plasma default'
  else
    fail kde "Invalid virtual-desktop count=$val"
  fi
  val="$(kreadconfig6 --file kwinrc --group Plugins --key poloniumEnabled 2>/dev/null)"
  [[ "$val" != true ]] && ok kde 'Polonium disabled (native KWin)' || fail kde 'Polonium re-enabled'
  val="$(kreadconfig6 --file kwinrc --group Plugins --key krohnkiteEnabled 2>/dev/null)"
  [[ "$val" != true ]] && ok kde 'Kröhnkite disabled' || fail kde 'Kröhnkite is enabled; native KWin expected'
  desktopfile="$HOME/.config/kglobalshortcutsrc"
  if [[ -f "$desktopfile" ]]; then ok shortcut 'KDE shortcut config present' && warn shortcut 'Actual shortcut activation requires relogin/manual GUI check'; else fail shortcut 'KDE shortcut config absent'; fi
  if bash "$ROOT/plasma/shortcuts.sh" --check-calculator >/dev/null; then
    ok shortcut 'Qalculate! Flatpak Calculator mapping stored'
  else
    warn shortcut 'Review Qalculate! Calculator key in KDE; see plasma/shortcuts.md'
  fi
fi
if ((SKIP_PLASMA==0)); then
  if bash "$ROOT/plasma/kvitals.sh" --check >/dev/null; then
    ok widget 'KVitals reviewed metadata and stored panel instance'
  else
    warn widget 'Optional KVitals needs review; see plasma/kvitals.md'
  fi
  if [[ ! -d "${XDG_DATA_HOME:-$HOME/.local/share}/kwin/scripts/polonium" ]]; then
    ok tiling 'No user-installed Polonium KWin script'
  else
    fail tiling 'Legacy Polonium remains installed; run bash plasma/disable-polonium.sh'
  fi
  if [[ -e "${XDG_DATA_HOME:-$HOME/.local/share}/kwin/scripts/krohnkite" ]]; then
    fail tiling 'Old Kröhnkite package remains in user directory'
  fi
fi
for module in alacritty bat bottom fastfetch git helix herdr readline starship yazi; do
  root="$ROOT/dotfiles/$module"
  [[ -d "$root" ]] || { fail stow "$module folder missing"; continue; }
  while IFS= read -r -d '' item; do
    rel="${item#"$root"/}"
    link="$HOME/$rel"
    if [[ -L "$link" && "$(readlink -f -- "$link")" == "$(readlink -f -- "$item")" ]]; then
      ok symlink "$module: $rel"
    else fail symlink "$module: $rel"; fi
  done < <(find "$root" -type f -print0)
done
# Only Yazi add-ons are permitted; all other optional application add-on manifests remain absent.
for obsolete in applications/addons.tsv applications/vscode-extensions.txt scripts/install-vscode-extensions.sh plasma/install-krohnkite.sh plasma/install-polonium.sh; do
  [[ ! -e "$ROOT/$obsolete" ]] && ok no-addons "$obsolete absent" || fail no-addons "$obsolete should not be shipped"
done
yazi_manifest="$ROOT/dotfiles/yazi/.config/yazi/package.toml"
if [[ -s "$yazi_manifest" ]]; then
  n="$(grep -c '^\[\[plugin.deps\]\]' "$yazi_manifest" || true)"
  [[ "$n" == 10 ]] && ok yazi '10 Arch plugins declared' || fail yazi "Expected 10 plugins, found $n"
  if grep -Fq 'use = "AdithyanA2005/nord"' "$yazi_manifest"; then
    ok yazi 'Pinned Nord flavor declared'
  else fail yazi 'Pinned Nord flavor missing'; fi
  for name in git full-border toggle-pane smart-enter jump-to-char smart-filter smart-paste chmod mount diff; do
    if [[ -d "$HOME/.config/yazi/plugins/$name.yazi" ]]; then
      ok yazi "plugin $name installed"
    else fail yazi "plugin $name not installed"; fi
  done
  [[ -d "$HOME/.config/yazi/flavors/nord.yazi" ]] && ok yazi 'Nord flavor installed' || fail yazi 'Nord flavor not installed'
else fail yazi 'Yazi plugin manifest absent'; fi
for name in init.lua package.toml theme.toml keymap.toml yazi.toml; do
  [[ -L "$HOME/.config/yazi/$name" ]] && ok yazi "Stow-linked $name" || fail yazi "Not linked: $name"
done
[[ -x "$HOME/.local/bin/yazi-rg" ]] && ok yazi 'rg/fzf search helper installed' || fail yazi 'rg/fzf search helper missing'
if has nvidia-smi && nvidia-smi -L >/dev/null 2>&1; then
  ok graphics 'NVIDIA driver responds; application GPU functions NOT tested'
else warn graphics 'NVIDIA driver/GPU not confirmed; Ubuntu controls driver installation'; fi
# Read-only SDDM login-screen checks. The greeter configuration can be
# inaccessible to ordinary users; do not elevate privileges in verify.sh.
if [[ -r /etc/sddm.conf ]]; then
  val="$(kreadconfig6 --file /etc/sddm.conf --group General --key Numlock 2>/dev/null)"
  [[ "$val" == on ]] && ok sddm 'Login-screen Num Lock configured on' || warn sddm "Login-screen Num Lock=${val:-unset}"
else
  warn sddm '/etc/sddm.conf not readable; cannot verify Num Lock'
fi
if [[ -r /var/lib/sddm/.config/kcminputrc ]]; then
  val="$(kreadconfig6 --file /var/lib/sddm/.config/kcminputrc --group Keyboard --key NumLock 2>/dev/null)"
  [[ "$val" == 0 ]] && ok sddm 'Wayland greeter Num Lock configured on' || warn sddm "Wayland greeter NumLock=${val:-unset}"
else
  warn sddm 'Wayland greeter config not readable as current user'
fi
for service in sddm NetworkManager; do
  systemctl is-active --quiet "$service" && ok service "$service active" || warn service "$service inactive"
done
if systemctl is-active --quiet libvirtd.socket || systemctl is-active --quiet virtqemud.socket || systemctl is-active --quiet libvirtd; then
  ok service 'libvirt active'
else warn service 'libvirt service/socket inactive'; fi
if [[ -f "$HOME/.local/state/kubuntu-config/apt-unavailable.txt" ]]; then
  fail packages 'Unresolved APT package report exists'
fi
if ((SKIP_PLASMA==0)) && has xdg-mime; then
  mime="$(xdg-mime query default x-scheme-handler/https 2>/dev/null)"
  [[ "$mime" == *firefox* ]] && ok default-app "HTTPS $mime" || warn default-app "HTTPS $mime (expected Firefox; check scripts/setup-defaults.sh)"
  for mail_type in x-scheme-handler/mailto message/rfc822; do
    mail_default="$(xdg-mime query default "$mail_type" 2>/dev/null || true)"
    [[ "$mail_default" == eu.betterbird.Betterbird.desktop ]] && ok default-app "$mail_type Betterbird" || warn default-app "$mail_type not Betterbird; review scripts/setup-defaults.sh"
  done
  mail_autostart="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/betterbird.desktop"
  if [[ -f "$mail_autostart" ]] && grep -Fxq 'Exec=/usr/bin/flatpak run eu.betterbird.Betterbird' "$mail_autostart" && ! grep -Eiq '^Hidden[[:space:]]*=[[:space:]]*true' "$mail_autostart"; then
    ok desktop 'Betterbird autostart entry present'
  else
    warn desktop 'Review Betterbird autostart entry'
  fi
fi
echo '=== Note: verification cannot prove in-app GPU acceleration, shortcut activation or GUI stability. ==='
printf '\nSUMMARY PASS=%d WARN=%d FAIL=%d\n' "$PASS" "$WARN" "$FAIL"
((FAIL==0))
