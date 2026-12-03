#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
export HOME="$work/home"
export TEST_CALLS="$work/calls"
export PATH="$work/bin:$PATH"
mkdir -p "$work/bin" "$HOME/.local/bin" "$HOME/.local/share/fonts/FiraCodeNerd"
: > "$TEST_CALLS"

for forbidden in sudo curl wget gh apt-cache apt-get; do
  cat > "$work/bin/$forbidden" <<'MOCK'
#!/usr/bin/env bash
printf 'forbidden:%s\n' "${0##*/}" >> "$TEST_CALLS"
exit 17
MOCK
done

cat > "$work/bin/dpkg-query" <<'MOCK'
#!/usr/bin/env bash
[[ "$1" == -W && "$2" == '-f=${Status}\t${Version}\n' && "$3" == -- ]] || exit 11
printf 'apt:%s\n' "$4" >> "$TEST_CALLS"
case "$4" in
  code) printf 'deinstall ok config-files\t1.0\n' ;;
  alacritty) printf 'install ok installed\t1:2.3-1ubuntu1\n' ;;
  brave-browser|yazi|qgis) printf 'install ok installed\t1.2.3\n';;
  *) exit 1 ;;
esac
MOCK

cat > "$work/bin/flatpak" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" != info || "$2" != --user ]]; then
  echo 'forbidden:flatpak non-local query' >> "$TEST_CALLS"
  exit 16
fi
printf 'flatpak:%s:%s\n' "$3" "${4:-}" >> "$TEST_CALLS"
case "${4:-$3}" in
  org.freecad.FreeCAD|net.ankiweb.Anki) ;;
  *) exit 1 ;;
esac
case "$3" in
  org.freecad.FreeCAD|net.ankiweb.Anki) printf '    ID: %s\n Version: 1.2.3\n' "$3" ;;
  --show-origin)
    if [[ "$4" == org.freecad.FreeCAD ]]; then
      echo flathub
    else
      echo private-origin-must-not-be-in-report
    fi
    ;;
  --show-commit) printf '%064d\n' 1 ;;
  *) exit 1 ;;
esac
MOCK

cat > "$work/bin/rustup" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" != run || "$2" != stable || "$4" != --version ]]; then
  echo 'forbidden:rustup non-local action' >> "$TEST_CALLS"
  exit 16
fi
printf 'rustup:%s\n' "$3" >> "$TEST_CALLS"
printf '%s 1.93.0 (abc 2026-01-01)\n' "$3"
MOCK

cat > "$HOME/.local/bin/hx" <<'MOCK'
#!/usr/bin/env bash
[[ "$1" == --version ]] || exit 14
echo 'helix 25.07.1 (abc)'
MOCK
chmod +x "$work/bin/"* "$HOME/.local/bin/hx"
printf '%s\n' v3.4.5 > "$HOME/.local/share/fonts/FiraCodeNerd/.kubuntu-config-version"
mkdir -p "$HOME/.local/share/blesh"
printf 'BLE_VERSION=0.4.0-test\nexit 18\n' > "$HOME/.local/share/blesh/ble.sh"

entry="$ROOT/scripts/installed-versions.sh"
report="$HOME/.local/state/kubuntu-config/installed-versions.tsv"
bash "$entry" --core-only
grep -Fxq $'apt\tbrave-browser\tbrave-signed-apt\t-\t1.2.3\t-\trecorded' "$report"
[[ "$(wc -l < "$report")" -eq 6 ]]
[[ "$(stat -c '%a' "$report")" == 600 ]]
if grep -Eq '^(flatpak|rustup):|apt:code|^forbidden:' "$TEST_CALLS"; then exit 1; fi

bash "$entry"
grep -Fxq $'apt\tcode\tvscode-signed-apt\t-\t-\t-\tunavailable' "$report"
grep -Fxq $'apt\talacritty\tkubuntu-apt\t-\t1:2.3-1ubuntu1\t-\trecorded' "$report"
grep -Fxq $'apt\tyazi\tyazi-signed-apt\t-\t1.2.3\t-\trecorded' "$report"
grep -Fxq $'apt\tble.sh\tkubuntu-apt\tuser-local\t-\t-\tunverified' "$report"
grep -Fxq $'cli\tHelix\tgithub-release\t-\t25.07.1\t-\trecorded' "$report"
grep -Fxq $'cli\trustc\trustup-stable\t-\t1.93.0\t-\trecorded' "$report"
grep -Fxq $'font\tFiraCodeNerd\tgithub-release\t-\tv3.4.5\t-\trecorded' "$report"
revision="$(printf '%064d' 1)"
grep -Fxq $'flatpak\torg.freecad.FreeCAD\tflathub\tflathub\t1.2.3\t'"${revision}"$'\trecorded' "$report"
grep -Fxq $'flatpak\tnet.ankiweb.Anki\tflathub\tother-configured-remote\t1.2.3\t'"${revision}"$'\trecorded' "$report"
if grep -Eq 'qgis|private-origin-must-not-be-in-report' "$report"; then exit 1; fi

bash "$entry" --with-science
grep -Fxq $'apt\tqgis\tkubuntu-apt\t-\t1.2.3\t-\trecorded' "$report"
awk -F '\t' 'NF != 7 { exit 1 }' "$report"
if grep -Eq '^forbidden:' "$TEST_CALLS"; then exit 1; fi

# If collection fails after rows have been written to staging, the last good
# report must be preserved and the partial temporary file cleaned up.
mkdir -p "$work/incomplete/scripts" "$work/incomplete/packages"
cp "$entry" "$ROOT/scripts/ble-provider.sh" "$work/incomplete/scripts/"
cp "$ROOT/packages/apt.txt" "$work/incomplete/packages/"
cp "$report" "$work/last-good.tsv"
if bash "$work/incomplete/scripts/installed-versions.sh" > "$work/failure" 2>&1; then
  echo 'Incomplete manifests unexpectedly succeeded' >&2
  exit 1
fi
cmp -s "$work/last-good.tsv" "$report"
[[ -z "$(find "$(dirname "$report")" -name '.installed-versions.*' -print -quit)" ]]

echo '[PASS] Installed versions scope, provenance labels, offline behavior and atomic private output'
