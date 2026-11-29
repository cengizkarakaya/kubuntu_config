#!/usr/bin/env bash
set -Eeuo pipefail
command -v kwriteconfig6 >/dev/null || { echo '[FAIL] kwriteconfig6 missing' >&2; exit 1; }
# Reuse the exported Flatpak desktop ID, not the removed native executable.
calculator_id='io.github.Qalculate.qalculate-qt'
calculator_desktop="$calculator_id.desktop"
calculator_config="${XDG_CONFIG_HOME:-$HOME/.config}/kglobalshortcutsrc"
calculator_data="${XDG_DATA_HOME:-$HOME/.local/share}"

calculator_shortcut() {
  local mode="$1" current='' first='' override conflict=0
  if ! command -v flatpak >/dev/null || ! flatpak info --user "$calculator_id" >/dev/null 2>&1 ||
    [[ ! -r "$calculator_data/flatpak/exports/share/applications/$calculator_desktop" ]]; then
    echo '[WARN] Qalculate! user Flatpak desktop entry unavailable; calculator key unchanged.'
    return 1
  fi
  override="$calculator_data/applications/$calculator_desktop"
  if [[ -e "$override" || -L "$override" ]]; then
    if ! grep -Eq '^Exec=(/usr/bin/)?flatpak run .*io[.]github[.]Qalculate[.]qalculate-qt([[:space:]]|$)' "$override"; then
      echo '[WARN] Qalculate! local launcher may shadow Flatpak; review it in KDE before binding Calculator.'
      return 1
    fi
  fi
  if ! command -v kreadconfig6 >/dev/null; then
    echo '[WARN] kreadconfig6 missing; calculator key unchanged.'
    return 1
  fi
  if ! current="$(kreadconfig6 --file kglobalshortcutsrc --group services --group "$calculator_desktop" --key _launch)"; then
    echo '[WARN] Cannot read Qalculate! shortcut; calculator key unchanged.'
    return 1
  fi
  first="${current%%,*}"
  # Never steal Calculator from a different action or erase other Qalculate! keys.
  if [[ -f "$calculator_config" ]]; then
    conflict="$(awk -v target="[services][$calculator_desktop]" '
      /^\[/ { group=$0; next }
      /^[^#;][^=]*=/ && !(group==target && /^_launch=/) {
        value=$0; sub(/^[^=]*=/, "", value); sub(/,.*/, "", value)
        gsub(/\\t/, "\t", value)
        n=split(value, keys, "\t")
        for (i=1; i<=n; i++) if (keys[i]=="Calculator") found=1
      }
      END { print found ? 1 : 0 }
    ' "$calculator_config")" || {
      echo '[WARN] Cannot inspect existing shortcuts; calculator key unchanged.'
      return 1
    }
  fi
  if [[ "$conflict" != 0 ]]; then
    echo '[WARN] Calculator is assigned to another action; resolve the conflict in KDE System Settings.'
    return 1
  fi
  first="${first//\\t/$'\t'}"
  if [[ $'\t'"$first"$'\t' == *$'\tCalculator\t'* ]]; then
    echo '[OK] Qalculate! Flatpak Calculator mapping already stored; test the physical key.'
    return 0
  fi
  if [[ "$mode" == check || ( -n "$first" && "$first" != none ) ]]; then
    echo '[WARN] Calculator mapping not stored or a custom Qalculate! binding exists; review KDE Shortcuts.'
    return 1
  fi
  kwriteconfig6 --file kglobalshortcutsrc --group services --group "$calculator_desktop" --key _launch 'Calculator,none,Qalculate!' || return 1
  echo '[OK] Qalculate! Flatpak Calculator mapping stored; sign out/in and test the physical key.'
}

backup_shortcuts() {
  local src="${XDG_CONFIG_HOME:-$HOME/.config}/kglobalshortcutsrc" backup_dir
  if [[ -f "$src" ]]; then
    backup_dir="${XDG_STATE_HOME:-$HOME/.local/state}/kubuntu-config/backups"
    mkdir -p "$backup_dir"
    cp -p -- "$src" "$backup_dir/kglobalshortcutsrc-$(date +%Y%m%d-%H%M%S)-$$"
  fi
}
case "${1:-}" in
  --check-calculator) calculator_shortcut check; exit ;;
  --calculator-only) backup_shortcuts; calculator_shortcut apply; exit ;;
  '') ;;
  *) echo 'Usage: bash plasma/shortcuts.sh [--calculator-only|--check-calculator]' >&2; exit 2 ;;
esac
backup_shortcuts
setkey() {
  kwriteconfig6 --file kglobalshortcutsrc --group kwin --key "$1" "$2"
}
setkey 'Window Close' 'Meta+Q,Alt+F4,Close Window'
setkey 'Window Fullscreen' 'Meta+Shift+F,none,Make Window Fullscreen'
# Maximize respects the KDE panel; Fullscreen intentionally hides it.
setkey 'Window Maximize' 'Meta+F,Meta+PgUp,Maximize Window'
for i in {1..10}; do
  n="$i"; [[ "$i" == 10 ]] && n=0
  setkey "Switch to Desktop $i" "Meta+$n,none,Switch to Desktop $i"
  setkey "Window to Desktop $i" "Meta+Shift+$n,none,Window to Desktop $i"
done
mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/kubuntu-alacritty.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Kubuntu Alacritty
Exec=alacritty
Terminal=false
StartupNotify=false
X-KDE-GlobalAccel-CommandShortcut=true
Icon=Alacritty
Categories=System;TerminalEmulator;
EOF
cat > "$HOME/.local/share/applications/kubuntu-power.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Kubuntu Power Menu
Exec=$HOME/.local/bin/kubuntu-power-menu
Terminal=false
StartupNotify=false
X-KDE-GlobalAccel-CommandShortcut=true
Icon=system-shutdown
Categories=System;
EOF
install -Dm755 "$(dirname -- "${BASH_SOURCE[0]}")/../scripts/kubuntu-power-menu" "$HOME/.local/bin/kubuntu-power-menu"
if command -v kbuildsycoca6 >/dev/null; then kbuildsycoca6 >/dev/null 2>&1 || echo '[WARN] kbuildsycoca6 refresh failed'; fi
# Plasma 6 global shortcuts are session-owned; these edits are persistent hints.
# Never restart the live kglobalaccel/KWin daemon or claim hotkeys activated now.
appkey() {
  kwriteconfig6 --file kglobalshortcutsrc --group services --group "$1" --key _launch "$2,none,$3"
}
appkey kubuntu-alacritty.desktop 'Meta+Return' 'Kubuntu Alacritty'
appkey brave-browser.desktop 'Meta+B' 'Brave Browser'
appkey org.kde.dolphin.desktop 'Meta+E' 'Dolphin'
appkey kubuntu-power.desktop 'Meta+M' 'Kubuntu Power Menu'
if ! calculator_shortcut apply; then
  echo '[WARN] Bind Calculator to Qalculate! Flatpak manually after login if needed.'
fi
echo '[OK] Shortcut files written; log out/in and verify live registrations in KDE System Settings > Keyboard > Shortcuts.'
echo '[INFO] Native KWin only: inspect KDE shortcuts for focus and quick tiling.'
echo '[WARN] KDE may ignore file-only app shortcuts; bind in System Settings if they are not active.'
