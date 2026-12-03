#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
repo="$WORK/workstation repo"
export HOME="$WORK/home" MOCK_LOG="$WORK/mutations.log"
mkdir -p "$repo"/{scripts,themes,plasma} "$HOME" "$WORK/bin"
export PATH="$WORK/bin:$PATH"

# Exercise the real public plan without any host/app prerequisites.
bash "$ROOT/bootstrap.sh" --plan --skip-plasma --with-science > "$WORK/plan"
grep -Fq 'packages/science-apt.txt' "$WORK/plan"
grep -Fq 'org.freecad.FreeCAD' "$WORK/plan"
grep -Fq 'themes/setup.sh --assets-only' "$WORK/plan"
grep -Fq 'verify.sh --skip-plasma' "$WORK/plan"
if grep -Eq '/(setup-defaults|configure-sddm-numlock|shortcuts)\.sh' "$WORK/plan"; then
  echo '[FAIL] Plasma-skipping plan contains desktop settings writes' >&2; exit 1
fi
[[ -z "$(find "$HOME" -mindepth 1 -print -quit)" ]]
if bash "$ROOT/bootstrap.sh" --plan --skip-plasma --restore-launchers > /dev/null 2>&1; then
  echo '[FAIL] Conflicting flags accepted' >&2; exit 1
fi
bash "$ROOT/bootstrap.sh" --plan --core-only > "$WORK/core-plan"
grep -Fq 'verify.sh --core-only' "$WORK/core-plan"
if grep -Fq 'version-audit.sh' "$WORK/core-plan"; then
  echo '[FAIL] Core plan calls the full audit' >&2; exit 1
fi

# The real bootstrap flow, against a disposable checkout and built-in stubs
# only. Replace /etc/os-release in the copies, never on the actual host.
printf 'ID=ubuntu\nVERSION_ID=26.10\nPRETTY_NAME="Fixture Kubuntu"\n' > "$repo/os-release"
for target in bootstrap.sh verify.sh; do
  sed 's|^  source /etc/os-release$|  source "$ROOT/os-release"|;s|^source /etc/os-release$|source "$ROOT/os-release"|' \
    "$ROOT/$target" > "$repo/$target"
done
chmod +x "$repo/verify.sh"
cp "$ROOT/scripts/ble-provider.sh" "$repo/scripts/"
for cmd in brave-browser plasmashell sudo; do
  printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/bin/$cmd"
done
printf '#!/usr/bin/env bash\nprintf "install ok installed\\n"\n' > "$WORK/bin/dpkg-query"
printf '#!/usr/bin/env bash\nprintf "Filesystem 1024-blocks Used Available Capacity Mounted on\\nmock 30000000 1000 29999000 1 /\\n"\n' > "$WORK/bin/df"
chmod +x "$WORK/bin/"*
cp "$ROOT/scripts/sysup" "$ROOT/scripts/yazi-rg" "$repo/scripts/"
for filename in install-brave install-vscode setup-yazi-apt install-apt install-science install-helix \
    install-bottom install-rust install-herdr install-codex setup-libvirt install-flatpaks \
    stow-dotfiles install-yazi-plugins setup-shell; do
  printf 'exit 0\n' > "$repo/scripts/$filename.sh"
done
for filename in "$repo/scripts/setup-defaults.sh" "$repo/plasma/setup.sh" "$repo/scripts/configure-sddm-numlock.sh" \
    "$repo/plasma/disable-polonium.sh" "$repo/plasma/shortcuts.sh"; do
  printf 'echo "unexpected desktop write" >> "$MOCK_LOG"; exit 97\n' > "$filename"
done
cat > "$repo/themes/setup.sh" <<'STUB'
test "$*" = --assets-only
STUB
cat > "$repo/scripts/installed-versions.sh" <<'STUB'
printf 'report:%s\n' "$*" >> "$MOCK_LOG"
STUB
cat > "$repo/scripts/version-audit.sh" <<'STUB'
printf 'audit\n' >> "$MOCK_LOG"
exit 49
STUB
cat > "$repo/verify.sh" <<'STUB'
#!/usr/bin/env bash
printf 'verify:%s\n' "$*" >> "$MOCK_LOG"
STUB

cd "$WORK"
if bash "$repo/bootstrap.sh" --skip-plasma --with-science > "$WORK/apply" 2>&1; then
  echo '[FAIL] Online audit failure was ignored' >&2; exit 1
else
  [[ "$?" == 3 ]] || { cat "$WORK/apply"; exit 1; }
fi
diff -u <(printf 'verify:--skip-plasma\nreport:--with-science\naudit\n') "$MOCK_LOG"
grep -Fq 'local installation was verified' "$WORK/apply"
[[ "$(readlink "$HOME/.local/bin/kubuntu-verify")" == "$repo/verify.sh" ]]

# Invoke the installed command from a different working directory using the
# real local verifier, in core mode to limit the synthetic package fixture.
sed 's|^source /etc/os-release$|source "$ROOT/os-release"|' "$ROOT/verify.sh" > "$repo/verify.sh"
"$HOME/.local/bin/kubuntu-verify" --core-only > "$WORK/verify"
grep -Eq 'SUMMARY PASS=[1-9][0-9]* WARN=0 FAIL=0' "$WORK/verify"

# An unrelated executable is not replaced on a later bootstrap attempt.
rm -- "$HOME/.local/bin/kubuntu-verify"
printf 'unmanaged\n' > "$HOME/.local/bin/kubuntu-verify"
printf '#!/usr/bin/env bash\nexit 0\n' > "$repo/verify.sh"
if bash "$repo/bootstrap.sh" --skip-plasma > "$WORK/apply-collision" 2>&1; then
  echo '[FAIL] Online audit failure was ignored' >&2; exit 1
else
  [[ "$?" == 3 ]] || { cat "$WORK/apply-collision"; exit 1; }
fi
grep -Fxq unmanaged "$HOME/.local/bin/kubuntu-verify"
grep -Fq 'Unmanaged verifier left untouched' "$WORK/apply-collision"
echo '[PASS] Bootstrap plan, local verification/report/audit separation and repo-relative verifier'

# Exercise both real theme scripts with existing synthetic assets and make any
# desktop preference write a visible failure, including inside the icon helper.
cp "$ROOT/themes/setup.sh" "$ROOT/themes/install-nordzy-icons.sh" "$ROOT/themes/KubuntuNord.colors" "$repo/themes/"
mkdir -p "$HOME/.local/share/fonts/FiraCodeNerd" "$HOME/.local/share/themes/Nordic/gtk-3.0" \
  "$HOME/.local/share/icons/Nordzy-dark/"{actions,apps}
printf 'vfixture\n' > "$HOME/.local/share/fonts/FiraCodeNerd/.kubuntu-config-version"
touch "$HOME/.local/share/fonts/FiraCodeNerd/Fixture.ttf"
for asset in themes/Nordic/index.theme themes/Nordic/gtk-3.0/gtk.css icons/Nordzy-dark/index.theme; do
  echo fixture > "$HOME/.local/share/$asset"
done
cat > "$repo/scripts/latest-release.sh" <<'STUB'
printf 'vfixture\thttps://example.invalid/fonts\tfixture\n'
STUB
for cmd in kwriteconfig6 plasma-apply-colorscheme gsettings xdg-mime; do
  cat > "$WORK/bin/$cmd" <<'STUB'
#!/usr/bin/env bash
echo "unexpected preference change: $*" >> "$MOCK_LOG"
exit 71
STUB
  chmod +x "$WORK/bin/$cmd"
done
: > "$MOCK_LOG"
bash "$repo/themes/setup.sh" --assets-only > "$WORK/assets"
[[ ! -s "$MOCK_LOG" ]]
grep -Fq 'desktop preferences unchanged' "$WORK/assets"
echo '[PASS] Assets-only theme setup leaves Plasma, GTK and default apps unchanged'
