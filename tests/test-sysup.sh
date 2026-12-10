#!/usr/bin/env bash
# Offline sysup integration tests; only mocked executables are ever called.
set -Eeuo pipefail

if ((EUID == 0)); then
    echo '[SKIP] sysup tests require an unprivileged user'
    exit 0
fi

SYSUP="${TEST_SYSUP:-$(cd -- "$(dirname -- "$0")/.." && pwd)/scripts/sysup}"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/home/.local/state/kubuntu-config" "$WORK/repo/scripts"
touch "$WORK/repo/bootstrap.sh" "$WORK/home/.local/state/kubuntu-config/bootstrap.lock"
for name in helix bottom herdr codex; do
  printf '#!/usr/bin/env bash\nprintf "install-%%s\\n" "%s" >> "$MOCK_TRACE"\n' "$name" > "$WORK/repo/scripts/install-$name.sh"
done
cat > "$WORK/bin/getent" <<'STUB'
#!/usr/bin/env bash
if [[ "$1" == ahosts ]]; then exit 0; fi
exec /usr/bin/getent "$@"
STUB
cat > "$WORK/bin/sudo" <<'STUB'
#!/usr/bin/env bash
exec "$@"
STUB
cat > "$WORK/bin/dpkg" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == --audit ]]
STUB
cat > "$WORK/bin/apt-get" <<'STUB'
#!/usr/bin/env bash
printf 'apt-get %s\n' "$*" >> "$MOCK_TRACE"
if [[ "${MOCK_APT_SLEEP:-0}" == 1 && "$*" == *update* ]]; then sleep 2; fi
if [[ "$*" == *--download-only* && "${MOCK_APT_DOWNLOAD_FAIL:-0}" == 1 ]]; then
    echo 'E: Failed to fetch https://user:private@example.invalid/pool/libc6-dbg_2.44-1ubuntu2.2_amd64.deb Connection reset by peer'
    echo 'E: Unable to fetch some archives'
    exit 100
fi
STUB
cat > "$WORK/bin/flatpak" <<'STUB'
#!/usr/bin/env bash
echo flatpak >> "$MOCK_TRACE"
if [[ "${MOCK_FLATPAK_FAIL:-0}" == 1 ]]; then exit 42; fi
STUB
cat > "$WORK/bin/snap" <<'STUB'
#!/usr/bin/env bash
echo snap >> "$MOCK_TRACE"
STUB
cat > "$WORK/bin/rustup" <<'STUB'
#!/usr/bin/env bash
echo rustup >> "$MOCK_TRACE"
STUB
cat > "$WORK/bin/fwupdmgr" <<'STUB'
#!/usr/bin/env bash
echo firmware >> "$MOCK_TRACE"
exit 2
STUB
chmod +x "$WORK/bin/"*
export HOME="$WORK/home" PATH="$WORK/bin:$PATH" MOCK_TRACE="$WORK/trace"

# A failed independent stage must not stop Snap, Rustup, or installer scripts.
export MOCK_FLATPAK_FAIL=1
if bash "$SYSUP" __execute interactive "$WORK/repo" "$(id -u)" 0 '' 'test-failed'; then
    echo 'expected independent Flatpak failure' >&2; exit 1
fi
grep -q 'snap' "$MOCK_TRACE"
grep -q 'rustup' "$MOCK_TRACE"
grep -q 'install-codex' "$MOCK_TRACE"
[[ "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["status"])' "$HOME/.local/state/kubuntu-config/status.json")" == failed ]]

# The failed run must leave a readable persisted summary.
python3 - "$HOME/.local/state/kubuntu-config/summary.json" <<'PY'
import json, sys
data=json.load(open(sys.argv[1], encoding='utf-8'))
assert data['status'] == 'failed', data
assert data['counts']['failed'] >= 1, data
assert any(x['key'] == 'flatpak' and x['outcome'] == 'failed' for x in data['stages'])
assert any(x['key'] == 'codex' and x['outcome'] == 'success' for x in data['stages'])
PY
bash "$SYSUP" summary > "$WORK/summary.out"
grep -q 'SİSTEM GÜNCELLEME ÖZETİ' "$WORK/summary.out"
grep -q 'Flatpak updates' "$WORK/summary.out"
grep -q 'HATALARLA TAMAMLANDI' "$WORK/summary.out"
if grep -q $'\033' "$WORK/summary.out"; then
    echo 'Unexpected ANSI in a non-TTY summary' >&2; exit 1
fi

# Resume must skip completed APT and Snap stages, but repeat failed Flatpak.
: > "$MOCK_TRACE"
export MOCK_FLATPAK_FAIL=0
bash "$SYSUP" __execute interactive "$WORK/repo" "$(id -u)" 1 '' 'test-resumed'
if grep -q 'apt-get' "$MOCK_TRACE"; then
    echo '[FAIL] Unexpected stage executed' >&2; exit 1
fi
if grep -q '^snap$' "$MOCK_TRACE"; then
    echo '[FAIL] Unexpected stage executed' >&2; exit 1
fi
grep -q '^flatpak$' "$MOCK_TRACE"
[[ "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["status"])' "$HOME/.local/state/kubuntu-config/status.json")" == completed ]]

# Resume shows completed checkpoints as skipped and re-runs only the failure.
python3 - "$HOME/.local/state/kubuntu-config/summary.json" <<'PY'
import json, sys
data=json.load(open(sys.argv[1], encoding='utf-8'))
assert data['status'] == 'completed', data
assert data['counts']['failed'] == 0, data
assert data['counts']['skipped'] >= 2, data
assert any(x['key'] == 'flatpak' and x['outcome'] == 'success' for x in data['stages'])
PY

# Fetch failure blocks dpkg, but independent ecosystems continue. Only archive
# names (not URLs or raw server responses) are persisted in the summary.
: > "$MOCK_TRACE"
export MOCK_APT_DOWNLOAD_FAIL=1
if bash "$SYSUP" __execute interactive "$WORK/repo" "$(id -u)" 0 '' 'test-fetch-failed'; then
    echo 'expected APT download failure' >&2; exit 1
fi
grep -q 'apt-get .*Acquire::Retries=5.*Acquire::http::Timeout=30.*Acquire::https::Timeout=30.*--download-only' "$MOCK_TRACE"
if grep -q -- '--no-download' "$MOCK_TRACE"; then
    echo 'installation ran after fetch failure' >&2; exit 1
fi
grep -q '^snap$' "$MOCK_TRACE"
python3 - "$HOME/.local/state/kubuntu-config/summary.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding='utf-8'))
assert data['status'] == 'failed', data
row = next(row for row in data['stages'] if row['key'] == 'apt_download')
assert row['outcome'] == 'failed' and row['code'] == 100, row
assert row['fetch_errors'] == ['İndirilemedi: libc6-dbg_2.44-1ubuntu2.2_amd64.deb'], row
assert all(row['key'] != 'apt_upgrade' for row in data['stages'])
assert 'example.invalid' not in json.dumps(data)
assert 'user:private' not in json.dumps(data)
PY
bash "$SYSUP" summary > "$WORK/fetch-summary.out"
grep -q 'libc6-dbg_2.44-1ubuntu2.2_amd64.deb' "$WORK/fetch-summary.out"

# A resume rechecks the download cache before a single installation attempt.
# Simulate a stale successful fetch checkpoint to exercise the safety rule.
printf '%s\n' apt_download >> "$HOME/.local/state/kubuntu-config/completed.txt"
export MOCK_APT_DOWNLOAD_FAIL=0
: > "$MOCK_TRACE"
bash "$SYSUP" __execute interactive "$WORK/repo" "$(id -u)" 1 '' 'test-fetch-resumed'
[[ "$(grep -c -- '--download-only' "$MOCK_TRACE")" == 1 ]]
[[ "$(grep -c -- '--no-download' "$MOCK_TRACE")" == 1 ]]
python3 - "$MOCK_TRACE" <<'PY'
import sys
trace = open(sys.argv[1], encoding='utf-8').read()
assert trace.index('--download-only') < trace.index('--no-download')
PY

# Cancellation signal is deferred until the running APT metadata command ends.
: > "$MOCK_TRACE"
: > "$HOME/.local/state/kubuntu-config/completed.txt"
export MOCK_APT_SLEEP=1
bash "$SYSUP" __execute interactive "$WORK/repo" "$(id -u)" 0 '' 'test-cancel' > "$WORK/cancel.out" 2>&1 &
runpid=$!
for _ in {1..100}; do
    if grep -q 'apt-get .*update' "$MOCK_TRACE"; then break; fi
    sleep 0.02
done
kill -USR1 "$runpid"
rc=0
wait "$runpid" || rc=$?
[[ "$rc" == 130 ]] || { echo "cancel exit=$rc"; cat "$WORK/cancel.out"; exit 1; }
grep -q 'apt-get .*update' "$MOCK_TRACE"
if grep -q 'full-upgrade' "$MOCK_TRACE"; then
    echo '[FAIL] Unexpected stage executed' >&2; exit 1
fi
if grep -q '^snap$' "$MOCK_TRACE"; then
    echo '[FAIL] Unexpected stage executed' >&2; exit 1
fi
[[ "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["status"])' "$HOME/.local/state/kubuntu-config/status.json")" == cancelled ]]

python3 - "$HOME/.local/state/kubuntu-config/summary.json" <<'PY'
import json, sys
data=json.load(open(sys.argv[1], encoding='utf-8'))
assert data['status'] == 'cancelled', data
assert any(x['key'] == 'apt_metadata' and x['outcome'] == 'success' for x in data['stages'])
assert all(x['key'] != 'apt_upgrade' for x in data['stages'])
PY
bash "$SYSUP" status > "$WORK/status.out"
grep -q 'İPTAL EDİLDİ' "$WORK/status.out"
grep -q 'APT repository metadata' "$WORK/status.out"

# Render deterministic package totals without invoking any update command.
# A real pseudo-terminal is needed to exercise auto color detection.
python3 - "$SYSUP" "$HOME/.local/state/kubuntu-config/summary.json" <<'PY'
import json
import os
import subprocess
import sys

sysup, path = sys.argv[1:]
env = dict(os.environ, SYSUP=sysup, TERM='xterm-256color')
env.pop('NO_COLOR', None)
rows = (
    ('updated', 'Güncellenen', '1;32'),
    ('installed', 'Yeni yüklenen', '1;36'),
    ('removed', 'Kaldırılan', '1;31'),
)

def render(tty, extra=None):
    command = ['script', '-qec', 'bash "$SYSUP" summary', '/dev/null'] if tty else [
        'bash', sysup, 'summary'
    ]
    return subprocess.check_output(command, env=dict(env, **(extra or {})), text=True)

for counts in ((0, 0, 0), (6, 0, 0), (6, 2, 1)):
    changes = [
        {'kind': kind, 'name': f'fixture-{kind}-{i}', 'before': '1', 'after': '2'}
        for (kind, _, _), count in zip(rows, counts)
        for i in range(count)
    ]
    data = {
        'status': 'completed',
        'stages': [{'key': 'apt_upgrade', 'outcome': 'success'}],
        'updates': {'apt_upgrade': {'status': 'ok', 'changes': changes}},
    }
    with open(path, 'w', encoding='utf-8') as handle:
        json.dump(data, handle)
    plain = render(False)
    colored = render(True)
    no_color = render(True, {'NO_COLOR': '1'})
    dumb = render(True, {'TERM': 'dumb'})
    for output in (plain, no_color, dumb):
        assert '\x1b' not in output, repr(output)
        assert 'PAKET DEĞİŞİKLİKLERİ TOPLAMI' in output, output
    assert '\x1b[1;36m  PAKET DEĞİŞİKLİKLERİ TOPLAMI\x1b[0m' in colored, repr(colored)
    for (_, label, tone), count in zip(rows, counts):
        prefix = f'  {label:<15}: '
        value = f'{count:>5}'
        for output in (plain, no_color, dumb):
            assert prefix + value in output, output
        expected = f'\x1b[{tone}m{prefix}{value}\x1b[0m'
        assert expected in colored, repr(colored)
PY

echo '[PASS] sysup error isolation, resume, cancellation and readable final summaries (mocked)'
