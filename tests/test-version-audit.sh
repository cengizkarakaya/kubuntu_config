#!/usr/bin/env bash
set -Eeuo pipefail
REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/bin" "$work/root/scripts" "$work/root/packages" \
  "$work/home/.local/bin" "$work/home/.local/share/fonts/FiraCodeNerd"
cp "$REPO/scripts/version-audit.sh" "$REPO/scripts/ble-provider.sh" "$work/root/scripts/"
printf 'goodpkg\n' > "$work/root/packages/apt.txt"
printf 'org.example.App\tExample\nio.github.Qalculate.qalculate-qt\tQalculate! Qt\n' > "$work/root/packages/flatpak.tsv"
printf 'v3.5.1\n' > "$work/home/.local/share/fonts/FiraCodeNerd/.kubuntu-config-version"
export HOME="$work/home"
export MOCK_CANDIDATE=2.0
cat > "$work/home/.local/bin/herdr" <<'EOF'
#!/usr/bin/env bash
echo 'herdr 0.9.5'
EOF
mkdir -p "$work/home/.config/helix"
mkdir -p "$work/home/.local/share/kubuntu-config/helix/test/runtime"
ln -s "$work/home/.local/share/kubuntu-config/helix/test/runtime" "$work/home/.config/helix/runtime"
cat > "$work/home/.local/bin/hx" <<'EOF'
#!/usr/bin/env bash
echo 'helix 25.07.1'
EOF
cat > "$work/home/.local/bin/btm" <<'EOF'
#!/usr/bin/env bash
echo 'bottom 0.14.9'
EOF
cat > "$work/bin/dpkg-query" <<'EOF'
#!/usr/bin/env bash
printf '2.0'
EOF
cat > "$work/bin/apt-cache" <<'EOF'
#!/usr/bin/env bash
printf 'Package:\n  Installed: 2.0\n  Candidate: %s\n' "${MOCK_CANDIDATE:-2.0}"
EOF
cat > "$work/bin/flatpak" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == remote-info && "${*: -1}" == "io.github.Qalculate.qalculate-qt" ]]; then
  printf '%s\n' "${MOCK_QALCULATE_REMOTE:-abc123}"
else
  printf 'abc123\n'
fi
EOF
cat > "$work/root/scripts/latest-release.sh" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  herdrdev/herdr) printf 'v0.9.5\t%s\t%s\n' https://github.com/herdrdev/herdr/release dummysha ;;
  ryanoasis/nerd-fonts) printf 'v3.5.1\t%s\t%s\n' https://github.com/ryanoasis/nerd-fonts/release dummysha ;;
  helix-editor/helix) printf '25.07.1\t%s\t%s\n' https://github.com/helix-editor/helix/release dummysha ;;
  ClementTsang/bottom) printf '0.14.9\t%s\t%s\n' https://github.com/ClementTsang/bottom/release dummysha ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$work/bin/"* "$work/home/.local/bin/herdr" "$work/home/.local/bin/hx" "$work/home/.local/bin/btm" "$work/root/scripts/latest-release.sh"
export PATH="$work/bin:$PATH"
bash "$work/root/scripts/version-audit.sh"
mkdir -p "$HOME/.local/share/blesh"
printf 'BLE_VERSION=0.4.0-devel-test\nexit 99\n' > "$HOME/.local/share/blesh/ble.sh"
printf 'goodpkg\nble.sh\n' > "$work/root/packages/apt.txt"
bash "$work/root/scripts/version-audit.sh" > "$work/local-audit"
grep -Fq '[WARN] User-local ble.sh: not managed by APT' "$work/local-audit"
grep -Fq 'user-local ble.sh remains unverified' "$work/local-audit"
printf 'BLE_VERSION=(\n' > "$HOME/.local/share/blesh/ble.sh"
if bash "$work/root/scripts/version-audit.sh"; then exit 1; fi
rm "$HOME/.local/share/blesh/ble.sh"
printf 'goodpkg\n' > "$work/root/packages/apt.txt"
export MOCK_QALCULATE_REMOTE=def456
if bash "$work/root/scripts/version-audit.sh" > "$work/stale-flatpak" 2>&1; then
  echo '[FAIL] Audit incorrectly accepted an outdated Qalculate! Flatpak' >&2
  exit 1
fi
grep -Fq 'Flathub io.github.Qalculate.qalculate-qt: installed commit differs' "$work/stale-flatpak"
unset MOCK_QALCULATE_REMOTE
export MOCK_CANDIDATE=3.0
if bash "$work/root/scripts/version-audit.sh"; then
  echo '[FAIL] Audit incorrectly accepted an outdated APT package' >&2
  exit 1
fi
echo '[PASS] Version audit passes newest candidates and fails on stale installed packages'
