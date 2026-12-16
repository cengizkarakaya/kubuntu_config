#!/usr/bin/env bash
# Exercise the real sysup worker, with fake package/network operations only.
set -Eeuo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
export HOME="$scratch/home" FIXTURE="$scratch/fixture"
mkdir -p "$HOME/.local/bin" "$HOME/.local/state/kubuntu-config" "$HOME/.config/kubuntu-config" \
  "$HOME/.local/share/kubuntu-config/helix/v1" "$HOME/.codex/packages/standalone/v1" \
  "$scratch/bin" "$scratch/repo/scripts" "$scratch/repo/packages" "$FIXTURE"
export PATH="$scratch/bin:/usr/bin:/bin"
export CODEX_HOME="$HOME/.codex"
: > "$scratch/repo/bootstrap.sh"
for script in sysup sysup-user-apps.py sysup-report.py sysup-wmm.py; do
  ln -s "$root/scripts/$script" "$scratch/repo/scripts/$script"
done
# The report's own location points at the real repo fixture in this test.
test -r "$root/packages/flatpak.tsv"
cat > "$scratch/bin/package-fixture" <<'EOF'
#!/usr/bin/env bash
set -eu
case "${0##*/}" in
  dpkg|apt-get|find|fwupdmgr|rustup) : ;;
  sudo) [[ "${1:-}" != -n ]] || shift; exec "$@" ;;
  apt-mark) cat "$FIXTURE/manual" ;;
  dpkg-query) cat "$FIXTURE/apt" ;;
  getent)
    if [[ "$1" == passwd ]]; then printf 'tester:x:%s:1000::%s:/bin/bash\n' "$2" "$HOME"; fi
    ;;
  flatpak)
    case " $* " in
      ' list --user --app --columns=application:full ') cat "$FIXTURE/flatpak" ;;
      ' list --user --app --columns=ref:full,version:full,active:full ')
        while IFS= read -r app; do printf '%s/x86_64/stable\t1.0\t1234567890ab\n' "$app"; done < "$FIXTURE/flatpak"
        ;;
      ' list --user --runtime --all --columns=ref:full,version:full,active:full ') : ;;
      ' update --user --assumeyes --noninteractive ') : ;;
      *) exit 13 ;;
    esac
    ;;
  snap)
    if [[ "$1" == list ]]; then
      if [[ -e "$FIXTURE/snap-fail" ]]; then exit 13; fi
      cat "$FIXTURE/snap"
    else
      test "$1" = refresh
    fi
    ;;
esac
EOF
chmod +x "$scratch/bin/package-fixture"
for cmd in dpkg apt-get sudo apt-mark dpkg-query getent flatpak snap find fwupdmgr rustup; do
  ln -s package-fixture "$scratch/bin/$cmd"
done
for name in helix bottom herdr codex comfyui; do
  cat > "$scratch/repo/scripts/install-$name.sh" <<EOF
printf '%s\\n' '$name' >> "\$FIXTURE/installer-calls"
EOF
done
cat > "$scratch/repo/scripts/sysup-comfyui.py" <<'EOF'
raise SystemExit("missing ComfyUI unexpectedly invoked")
EOF
printf '{"repo":"%s/ComfyUI","env":"%s/ComfyUI/.venv"}\n' "$HOME" "$HOME" \
  > "$HOME/.config/kubuntu-config/sysup-comfyui.json"
printf '#!/bin/sh\nprintf "helix 1.0\\n"\n' > "$HOME/.local/share/kubuntu-config/helix/v1/hx"
chmod +x "$HOME/.local/share/kubuntu-config/helix/v1/hx"
ln -s "$HOME/.local/share/kubuntu-config/helix/v1/hx" "$HOME/.local/bin/hx"
printf '#!/bin/sh\nprintf "codex 1.0\\n"\n' > "$HOME/.codex/packages/standalone/v1/codex"
chmod +x "$HOME/.codex/packages/standalone/v1/codex"
ln -s "$HOME/.codex/packages/standalone/v1/codex" "$HOME/.local/bin/codex"
export PATH="$HOME/.local/bin:$PATH"
printf 'kind\tcomponent\texpected_channel\tobserved_provider\tversion\trevision\tstatus\n' > "$HOME/.local/state/kubuntu-config/installed-versions.tsv"
printf 'apt\tprevious-tool\tapt\t-\t1.0\t-\trecorded\n' >> "$HOME/.local/state/kubuntu-config/installed-versions.tsv"
printf 'code\n' > "$FIXTURE/manual"
printf 'ii \tcode\n' > "$FIXTURE/apt"
printf 'com.jgraph.drawio.desktop\n' > "$FIXTURE/flatpak"
printf 'Name Version Rev Tracking Publisher Notes\nfixture-app 1.0 1 latest/stable pub -\n' > "$FIXTURE/snap"

run_sysup() {
  bash "$scratch/repo/scripts/sysup" __execute interactive "$scratch/repo" "$(id -u)" 0 '' "$1"
}
run_sysup '20261214T220000Z-1' > "$scratch/first"
printf 'helix\ncodex\n' > "$scratch/expected-calls"
cmp "$FIXTURE/installer-calls" "$scratch/expected-calls"
grep -F '[KALDIRILMIŞ] ComfyUI' "$scratch/first"
grep -F '[KALDIRILMIŞ] APT: previous-tool' "$scratch/first"
grep -F '[KURULU DEĞİL, ÖNCEKİ KAYIT YOK] CLI: Herdr' "$scratch/first"
[[ $(stat -c %a "$HOME/.local/state/kubuntu-config/sysup-known-user-apps.json") = 600 ]]
[[ $(stat -c %a "$HOME/.local/state/kubuntu-config/summary.json") = 600 ]]

rm "$HOME/.local/bin/hx" "$HOME/.local/bin/codex"
: > "$FIXTURE/installer-calls"
printf 'ii \tbase-files\n' > "$FIXTURE/apt"
: > "$FIXTURE/manual"
: > "$FIXTURE/flatpak"
: > "$FIXTURE/snap-fail"
run_sysup '20261214T220100Z-1' > "$scratch/second"
test ! -s "$FIXTURE/installer-calls"
for key in 'APT: code' 'Flatpak: com.jgraph.drawio.desktop' 'CLI: Helix' 'CLI: Codex'; do
  grep -F "[KALDIRILMIŞ] $key" "$scratch/second"
done
grep -F '[KONTROL EDİLEMEDİ] Snap' "$scratch/second"
! grep -F '[KALDIRILMIŞ] Snap:' "$scratch/second"

rm "$FIXTURE/snap-fail"
: > "$FIXTURE/apt"
printf 'No snaps are installed yet.\n' > "$FIXTURE/snap"
printf 'com.jgraph.drawio.desktop\n' > "$FIXTURE/flatpak"
run_sysup '20261214T220200Z-1' > "$scratch/third"
grep -F '[KALDIRILMIŞ] Snap: fixture-app' "$scratch/third"
grep -F '[KONTROL EDİLEMEDİ] APT' "$scratch/third"
! grep -F '[KALDIRILMIŞ] APT:' "$scratch/third"
! grep -F '[KALDIRILMIŞ] Flatpak: com.jgraph.drawio.desktop' "$scratch/third"
bash "$scratch/repo/scripts/sysup" summary | grep -F '[KALDIRILMIŞ] CLI: Helix'
bash "$root/scripts/install-codex.sh" --update-only | grep -F '[SKIP] Codex is not installed'
echo 'PASS: removed apps are reported without installer calls; transient failures and reinstalls handled.'
