#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/mock-bin" "$work/home" "$work/flatpak-state"
export HOME="$work/home"
export MOCK_LOG="$work/log"
export MOCK_APT_STATE="$work/apt-state"
mkdir -p "$MOCK_APT_STATE"
export MOCK_FLAT_STATE="$work/flatpak-state"
: > "$MOCK_LOG"
cat > "$work/mock-bin/apt-cache" <<'EOF'
#!/usr/bin/env bash
[[ "$2" == goodpkg || "$2" == otherpkg ]] || exit 1
case "$1" in
  show) exit 0 ;;
  policy) printf '%s:\n  Installed: 2.0\n  Candidate: 2.0\n' "$2" ;;
  *) exit 2 ;;
esac
EOF
cat > "$work/mock-bin/dpkg-query" <<'EOF'
#!/usr/bin/env bash
pkg="${*: -1}"
if [[ "${MOCK_APT_FALLBACK:-}" == 1 ]]; then
  [[ -f "$MOCK_APT_STATE/$pkg" ]] || exit 1
else
  [[ "$pkg" == goodpkg ]] || exit 1
fi
case "$*" in
  *Status*) printf 'install ok installed\n' ;;
  *Version*) printf '2.0' ;;
  *) exit 2 ;;
esac
EOF
cat > "$work/mock-bin/dpkg" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == --compare-versions && "$2" == 2.0 && "$3" == lt && "$4" == 2.0 ]] || exit 2
exit 1
EOF
cat > "$work/mock-bin/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo: %s\n' "$*" >> "$MOCK_LOG"
[[ "$1" == apt-get ]] || exit 1
if [[ "${MOCK_APT_FALLBACK:-}" == 1 ]]; then
  [[ "${*: -2}" != 'goodpkg otherpkg' ]] || exit 42
  touch "$MOCK_APT_STATE/${*: -1}"
fi
exit 0
EOF
cat > "$work/mock-bin/flatpak" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  remote-add) exit 0 ;;
  info)
    app="${*: -1}"
    [[ -f "$MOCK_FLAT_STATE/$app" ]] || exit 1
    if [[ " $* " == *" --show-commit "* ]]; then cat "$MOCK_FLAT_STATE/$app"; fi
    ;;
  remote-info) echo new-commit ;;
  install)
    app="${*: -1}"
    [[ "${MOCK_FLAT_FAIL:-}" != "$app" ]] || exit 42
    echo new-commit > "$MOCK_FLAT_STATE/$app"
    ;;
  update)
    app="${*: -1}"
    [[ "${MOCK_FLAT_FAIL:-}" != "$app" ]] || exit 42
    echo new-commit > "$MOCK_FLAT_STATE/$app"
    ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$work/mock-bin/"*
export PATH="$work/mock-bin:$PATH"
printf 'goodpkg\n' > "$work/apt.txt"
bash "$ROOT/scripts/install-apt.sh" "$work/apt.txt"
[[ ! -e "$HOME/.local/state/kubuntu-config/apt-unavailable.txt" ]]
grep -q 'sudo: apt-get install' "$MOCK_LOG"
# Force a failed bulk transaction, then exercise both individual installs.
: > "$MOCK_LOG"
printf 'goodpkg\notherpkg\n' > "$work/apt.txt"
MOCK_APT_FALLBACK=1 bash "$ROOT/scripts/install-apt.sh" "$work/apt.txt"
[[ "$(wc -l < "$MOCK_LOG")" -eq 3 ]]
grep -Fxq 'sudo: apt-get install -y --no-install-recommends --no-remove goodpkg otherpkg' "$MOCK_LOG"
for pkg in goodpkg otherpkg; do
  grep -Fxq "sudo: apt-get install -y --no-install-recommends --no-remove $pkg" "$MOCK_LOG" || {
    echo "[FAIL] APT fallback did not preserve the no-removals policy for $pkg" >&2
    exit 1
  }
done
echo '[PASS] Bulk and individual APT installs both disallow removals'
printf 'goodpkg\nmissingpkg\n' > "$work/apt.txt"
if bash "$ROOT/scripts/install-apt.sh" "$work/apt.txt"; then
  echo '[FAIL] APT installer accepted a missing package' >&2; exit 1
fi
grep -q missingpkg "$HOME/.local/state/kubuntu-config/apt-unavailable.txt"
echo '[PASS] APT installer fails and reports missing packages'
# A user-local ble.sh must not be executed, overwritten or duplicated by APT.
mkdir -p "$HOME/.local/share/blesh"
printf 'BLE_VERSION=0.4.0-devel-test\nexit 99\n' > "$HOME/.local/share/blesh/ble.sh"
printf 'goodpkg\nble.sh\n' > "$work/apt.txt"
: > "$MOCK_LOG"
bash "$ROOT/scripts/install-apt.sh" "$work/apt.txt" > "$work/local-ble"
grep -Fq 'Preserving existing user-local ble.sh' "$work/local-ble"
grep -Fq 'sudo: apt-get install' "$MOCK_LOG"
if grep -Fq 'ble.sh' "$MOCK_LOG"; then exit 1; fi
test ! -e "$HOME/.local/state/kubuntu-config/apt-unavailable.txt"
printf 'BLE_VERSION=(\n' > "$HOME/.local/share/blesh/ble.sh"
: > "$MOCK_LOG"
if bash "$ROOT/scripts/install-apt.sh" "$work/apt.txt"; then exit 1; fi
test ! -s "$MOCK_LOG"
rm "$HOME/.local/share/blesh/ble.sh"
if bash "$ROOT/scripts/install-apt.sh" "$work/apt.txt"; then exit 1; fi
grep -Fq 'ble.sh' "$HOME/.local/state/kubuntu-config/apt-unavailable.txt"
echo '[PASS] Local ble.sh is preserved; broken or missing provider is not silently accepted'
bash "$ROOT/scripts/install-flatpaks.sh"
[[ -e "$MOCK_FLAT_STATE/org.localsend.localsend_app" ]] || { echo "[FAIL] Expected official LocalSend Flathub ID" >&2; exit 1; }
[[ ! -e "$MOCK_FLAT_STATE/org.localsend.localsend" ]] || { echo "[FAIL] Obsolete LocalSend ID was used" >&2; exit 1; }
[[ -e "$MOCK_FLAT_STATE/md.obsidian.Obsidian" ]]
echo old-commit > "$MOCK_FLAT_STATE/md.obsidian.Obsidian"
bash "$ROOT/scripts/install-flatpaks.sh"
[[ "$(cat "$MOCK_FLAT_STATE/md.obsidian.Obsidian")" == new-commit ]]
rm -f "$MOCK_FLAT_STATE/md.obsidian.Obsidian"
export MOCK_FLAT_FAIL='md.obsidian.Obsidian'
if bash "$ROOT/scripts/install-flatpaks.sh"; then
  echo '[FAIL] Flatpak installer accepted an unavailable app' >&2; exit 1
fi
echo '[PASS] Flatpak installer fails on missing apps'
# Re-enable the single authorized application-extension path: pinned Arch Yazi.
mkdir -p "$HOME/.config/yazi" "$HOME/.local/bin"
ln -s "$ROOT/dotfiles/yazi/.config/yazi/package.toml" "$HOME/.config/yazi/package.toml"
touch "$HOME/.local/bin/yazi-rg"
chmod +x "$HOME/.local/bin/yazi-rg"
for cmd in yazi ya git rg fzf batcat zoxide; do
  cat > "$work/mock-bin/$cmd" <<'EOF'
#!/usr/bin/env bash
if [[ "${0##*/}" == ya && "${1:-}" == pkg && "${2:-}" == install ]]; then
  printf '%s\\n' 'yazi pkg install' >> "$MOCK_LOG"
  for p in git full-border toggle-pane smart-enter jump-to-char smart-filter smart-paste chmod mount diff; do
    mkdir -p "$HOME/.config/yazi/plugins/$p.yazi"
  done
  mkdir -p "$HOME/.config/yazi/flavors/nord.yazi"
fi
EOF
  chmod +x "$work/mock-bin/$cmd"
done
bash "$ROOT/scripts/install-yazi-plugins.sh"
grep -q 'yazi pkg install' "$MOCK_LOG"
grep -Fq 'YAZI_BAT_PREVIEW_CMD=batcat' "$ROOT/scripts/yazi-rg"
grep -Fq '"$YAZI_BAT_PREVIEW_CMD" --color=always' "$ROOT/scripts/yazi-rg"
echo '[PASS] The authorized Yazi plugin installer uses the pinned Arch manifest and verifies 10 plugins + Nord flavor'

# The mail desktop setup is idempotent and never edits private profiles.
[[ -f "$MOCK_FLAT_STATE/eu.betterbird.Betterbird" ]]
export XDG_CONFIG_HOME="$HOME/custom-config"
cat > "$work/mock-bin/xdg-mime" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MOCK_LOG"
EOF
printf '#!/usr/bin/env bash\nexit 0\n' > "$work/mock-bin/kwriteconfig6"
chmod +x "$work/mock-bin/xdg-mime" "$work/mock-bin/kwriteconfig6"
: > "$MOCK_LOG"
bash "$ROOT/scripts/setup-defaults.sh"
grep -Fxq 'default eu.betterbird.Betterbird.desktop x-scheme-handler/mailto' "$MOCK_LOG"
grep -Fxq 'default eu.betterbird.Betterbird.desktop message/rfc822' "$MOCK_LOG"
autostart="$XDG_CONFIG_HOME/autostart/betterbird.desktop"
grep -Fxq 'Exec=/usr/bin/flatpak run eu.betterbird.Betterbird' "$autostart"
cp "$autostart" "$work/original-autostart"
bash "$ROOT/scripts/setup-defaults.sh"
cmp "$autostart" "$work/original-autostart"
printf 'Hidden=true\n' > "$autostart"
printf 'legacy\n' > "$XDG_CONFIG_HOME/autostart/thunderbird.desktop"
bash "$ROOT/scripts/setup-defaults.sh"
grep -Fxq 'Hidden=true' "$autostart"
grep -Fxq legacy "$XDG_CONFIG_HOME/autostart/thunderbird.desktop"
rm "$MOCK_FLAT_STATE/eu.betterbird.Betterbird"
: > "$MOCK_LOG"
bash "$ROOT/scripts/setup-defaults.sh"
if grep -Fq eu.betterbird.Betterbird "$MOCK_LOG"; then exit 1; fi
echo '[PASS] Betterbird defaults, autostart and preservation of customized entries'
