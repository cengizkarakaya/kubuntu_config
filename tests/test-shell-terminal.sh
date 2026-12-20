#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
python3 -B "$ROOT/tests/test-diskler.py"
temp="$(mktemp -d)"
trap 'rm -rf -- "$temp"' EXIT
export HOME="$temp/home"
mkdir -p "$HOME" "$temp/mock-bin"
cat > "$temp/mock-bin/zoxide" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == init && "${2:-}" == bash ]]; then
  cat <<'SH'
__zoxide_hook() { :; }
PROMPT_COMMAND="__zoxide_hook; ${PROMPT_COMMAND:-}"
z() { :; }
zi() { :; }
SH
fi
EOF
cat > "$temp/mock-bin/starship" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == init && "${2:-}" == bash ]]; then
  cat <<'SH'
starship_precmd() { :; }
PROMPT_COMMAND="starship_precmd"
SH
fi
EOF
for cmd in eza fzf; do
  printf '#!/usr/bin/env bash\nexit 0\n' > "$temp/mock-bin/$cmd"
done
chmod +x "$temp/mock-bin/"*
export PATH="$temp/mock-bin:$PATH"
bash "$ROOT/scripts/setup-shell.sh"
bash "$ROOT/scripts/setup-shell.sh"
hook='[ -r "$HOME/.config/kubuntu-config/interactive.bash" ] && source "$HOME/.config/kubuntu-config/interactive.bash"'
[[ "$(grep -Fxc -- "$hook" "$HOME/.bashrc")" == 1 ]]
cmp -s "$ROOT/shell/interactive.bash" "$HOME/.config/kubuntu-config/interactive.bash"
# The portable shell must offer history-based autosuggestions without changing .bashrc.
[[ "$(grep -Fxc 'ble.sh' "$ROOT/packages/apt.txt")" == 1 ]]
grep -Fq 'bleopt complete_auto_complete=1 complete_auto_delay=100' "$ROOT/shell/interactive.bash"
grep -Fq "ble-face auto_complete='fg=242'" "$ROOT/shell/interactive.bash"
bash --noprofile --rcfile "$HOME/.bashrc" -ic '
  for name in ls ll la lt tree; do alias "$name" >/dev/null || exit 11; done
  [[ "$(type -t z)" == function && "$(type -t zi)" == function ]] || exit 12
  [[ "$EDITOR" == hx && "$VISUAL" == hx && "$SUDO_EDITOR" == hx ]] || exit 13
  [[ "$FZF_DEFAULT_OPTS" == *"--info=inline"* && "$FZF_DEFAULT_OPTS" == *"--prompt="* && "$FZF_DEFAULT_OPTS" == *"--pointer="* ]] || exit 14
  shopt -q histappend && shopt -q cmdhist || exit 15
  [[ "$(declare -p PROMPT_COMMAND)" == *"__zoxide_hook"* ]] || exit 16
' </dev/null
python3 - "$ROOT/dotfiles/alacritty/.config/alacritty/alacritty.toml" <<'PY'
import sys,tomllib
with open(sys.argv[1],"rb") as f: c=tomllib.load(f)
assert c["font"]["normal"]["family"] == "FiraCode Nerd Font Mono"
assert c["colors"]["primary"]["background"] == "#20242C"
assert c["cursor"]["style"]["shape"] == "Beam"
PY
echo '[PASS] Bash entry idempotent, eza aliases, zoxide hook survives Starship init, Nord fzf and Alacritty TOML'


# Test Calculator-only mode without KDE, Flatpak or host changes.
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"
desktop_id=io.github.Qalculate.qalculate-qt.desktop
export CALC_WRITES="$temp/calculator-writes"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME/flatpak/exports/share/applications" "$XDG_DATA_HOME/applications"
printf '[Desktop Entry]\nExec=/usr/bin/flatpak run io.github.Qalculate.qalculate-qt\n' > "$XDG_DATA_HOME/flatpak/exports/share/applications/$desktop_id"
cat > "$temp/mock-bin/flatpak" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == 'info --user io.github.Qalculate.qalculate-qt' ]]
EOF
cat > "$temp/mock-bin/kreadconfig6" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${MOCK_CALC_CURRENT:-}"
EOF
cat > "$temp/mock-bin/kwriteconfig6" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALC_WRITES"
EOF
chmod +x "$temp/mock-bin/"{flatpak,kreadconfig6,kwriteconfig6}
printf '[kwin]\nWindow Close=Meta+Q,Alt+F4,Close Window\n' > "$XDG_CONFIG_HOME/kglobalshortcutsrc"
cp "$XDG_CONFIG_HOME/kglobalshortcutsrc" "$temp/shortcut-original"
bash "$ROOT/plasma/shortcuts.sh" --calculator-only
grep -Fxq -- '--file kglobalshortcutsrc --group services --group io.github.Qalculate.qalculate-qt.desktop --key _launch Calculator,none,Qalculate!' "$CALC_WRITES"
cmp -s "$XDG_CONFIG_HOME/kglobalshortcutsrc" "$temp/shortcut-original"
find "$XDG_STATE_HOME/kubuntu-config/backups" -type f | grep -F 'kglobalshortcutsrc-' >/dev/null
: > "$CALC_WRITES"
export MOCK_CALC_CURRENT='Calculator,none,Qalculate!'
bash "$ROOT/plasma/shortcuts.sh" --check-calculator
bash "$ROOT/plasma/shortcuts.sh" --calculator-only
[[ ! -s "$CALC_WRITES" ]]
# Separate invocations must retain distinct backups, even within one second.
[[ "$(find "$XDG_STATE_HOME/kubuntu-config/backups" -type f | wc -l)" -ge 2 ]]
export MOCK_CALC_CURRENT=$'Meta+C\tCalculator,none,Qalculate!'
bash "$ROOT/plasma/shortcuts.sh" --check-calculator
unset MOCK_CALC_CURRENT
printf '[services][org.kde.kcalc.desktop]\n_launch=Calculator,none,KCalc\n' >> "$XDG_CONFIG_HOME/kglobalshortcutsrc"
if bash "$ROOT/plasma/shortcuts.sh" --calculator-only; then exit 1; fi
[[ ! -s "$CALC_WRITES" ]]
cp "$temp/shortcut-original" "$XDG_CONFIG_HOME/kglobalshortcutsrc"
export MOCK_CALC_CURRENT='Meta+C,none,Qalculate!'
if bash "$ROOT/plasma/shortcuts.sh" --calculator-only; then exit 1; fi
[[ ! -s "$CALC_WRITES" ]]
unset MOCK_CALC_CURRENT
printf '[Desktop Entry]\nExec=qalculate-qt\n' > "$XDG_DATA_HOME/applications/$desktop_id"
if bash "$ROOT/plasma/shortcuts.sh" --calculator-only; then exit 1; fi
grep -Fxq 'Exec=qalculate-qt' "$XDG_DATA_HOME/applications/$desktop_id"
[[ ! -s "$CALC_WRITES" ]]
rm "$XDG_DATA_HOME/applications/$desktop_id" "$XDG_DATA_HOME/flatpak/exports/share/applications/$desktop_id"
if bash "$ROOT/plasma/shortcuts.sh" --calculator-only; then exit 1; fi
[[ ! -s "$CALC_WRITES" ]]
echo '[PASS] Qalculate! Calculator mapping, idempotency, conflict and stale-launcher guards (mocked)'

# Test KVitals metadata and stored panel inspection without a running Plasma.
mkdir -p "$XDG_DATA_HOME/plasma/plasmoids/org.kde.plasma.kvitals"
kv_meta="$XDG_DATA_HOME/plasma/plasmoids/org.kde.plasma.kvitals/metadata.json"
kv_config="$XDG_CONFIG_HOME/plasma-org.kde.plasma.desktop-appletsrc"
printf '%s\n' '{"KPlugin":{"Id":"org.kde.plasma.kvitals","Version":"3.4.0","License":"GPL-3.0"},"KPackageStructure":"Plasma/Applet"}' > "$kv_meta"
cat > "$kv_config" <<'EOF'
[Containments][2]
plugin=org.kde.panel
[Containments][2][Applets][5]
plugin=org.kde.plasma.kvitals
[Containments][2][Applets][5][Configuration][General]
plugin=ignored
EOF
cp "$kv_config" "$temp/kv-original"
bash "$ROOT/plasma/kvitals.sh" --check
cmp -s "$kv_config" "$temp/kv-original"
printf '[Containments][2][Applets][6]\nplugin=org.kde.plasma.kvitals\n' >> "$kv_config"
if bash "$ROOT/plasma/kvitals.sh" --check; then exit 1; fi
cp "$temp/kv-original" "$kv_config"
sed -i 's/plugin=org.kde.panel/plugin=org.kde.plasma.folder/' "$kv_config"
if bash "$ROOT/plasma/kvitals.sh" --check; then exit 1; fi
cp "$temp/kv-original" "$kv_config"
sed -i 's/3.4.0/0.0.0/' "$kv_meta"
if bash "$ROOT/plasma/kvitals.sh" --check; then exit 1; fi
echo '[PASS] KVitals metadata, duplicate and non-panel guards (synthetic layout)'
