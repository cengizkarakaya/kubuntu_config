#!/usr/bin/env bash
# Offline sysup integration tests; only mocked executables are ever called.
set -Eeuo pipefail

if ((EUID == 0)); then
    echo '[SKIP] sysup tests require an unprivileged user'
    exit 0
fi

SYSUP="${TEST_SYSUP:-$(cd -- "$(dirname -- "$0")/.." && pwd)/scripts/sysup}"
REPORT="$(dirname -- "$SYSUP")/sysup-report.py"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/home/.local/state/kubuntu-config" "$WORK/repo/scripts" \
  "$WORK/repo/packages" "$WORK/home/.local/bin" "$WORK/home/.codex/packages/standalone/test"
printf 'com.example.App\tFixture\n' > "$WORK/repo/packages/flatpak.tsv"
printf '#!/bin/sh\nprintf "codex 1.0\\n"\n' > "$WORK/home/.codex/packages/standalone/test/codex"
chmod +x "$WORK/home/.codex/packages/standalone/test/codex"
ln -s "$WORK/home/.codex/packages/standalone/test/codex" "$WORK/home/.local/bin/codex"
touch "$WORK/repo/bootstrap.sh" "$WORK/home/.local/state/kubuntu-config/bootstrap.lock"
cp -- "$REPORT" "$(dirname -- "$SYSUP")/sysup-user-apps.py" "$WORK/repo/scripts/"
cp -- "$(dirname -- "$SYSUP")/sysup-wmm.py" "$WORK/repo/scripts/"
for name in helix bottom herdr codex; do
  printf '#!/usr/bin/env bash\nprintf "install-%%s\\n" "%s" >> "$MOCK_TRACE"\n' "$name" > "$WORK/repo/scripts/install-$name.sh"
done
cat > "$WORK/bin/getent" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  ahosts) exit 0 ;;
  passwd) printf 'tester:x:%s:1000::%s:/bin/bash\n' "$2" "$HOME"; exit 0 ;;
esac
exec /usr/bin/getent "$@"
STUB
cat > "$WORK/bin/sudo" <<'STUB'
#!/usr/bin/env bash
if [[ "$*" == '-n -v' ]]; then
    printf 'sudo-renew\n' >> "$MOCK_TRACE"
    exit "${MOCK_SUDO_RENEW_FAIL:-0}"
fi
[[ "${1:-}" != -n ]] || shift
exec "$@"
STUB
cat > "$WORK/bin/find" <<'STUB'
#!/usr/bin/env bash
set -eu
if [[ "${1:-}" != -P || "${2:-}" != /etc ]]; then
    exec /usr/bin/find "$@"
fi
[[ "${MOCK_CONFFILES:-0}" == 1 ]] || exit 0
printf '%s\0%s\0' /etc/unchanged.dpkg-dist old
if [[ -f "$MOCK_TRACE.apt-installed" ]]; then
    printf '%s\0%s\0' /etc/replaced.dpkg-dist changed /etc/new.dpkg-dist new
else
    printf '%s\0%s\0' /etc/replaced.dpkg-dist old
fi
STUB
cat > "$WORK/bin/dpkg" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == --audit ]]
STUB
cat > "$WORK/bin/apt-get" <<'STUB'
#!/usr/bin/env bash
printf 'apt-get %s\n' "$*" >> "$MOCK_TRACE"
if [[ "$*" == *update* ]]; then
    if [[ "${MOCK_APT_SLEEP:-0}" == 1 ]]; then sleep 2; fi
    if [[ "${MOCK_APT_GATE:-0}" == 1 ]]; then
        trap 'printf "apt-interrupted\n" >> "$MOCK_TRACE"; exit 99' INT HUP TERM PIPE
        printf 'apt-ready\n' >> "$MOCK_TRACE"
        for _ in {1..250}; do
            if [[ -f "$MOCK_TRACE.release" ]]; then
                printf 'APT continued writing after cancellation request\n'
                printf 'apt-finished\n' >> "$MOCK_TRACE"
                exit 0
            fi
            sleep .02
        done
        exit 99
    fi
    if [[ "${MOCK_APT_METADATA_FAIL:-0}" == 1 ]]; then exit 101; fi
fi
if [[ "$*" == *--download-only* && "${MOCK_APT_DOWNLOAD_FAIL:-0}" == 1 ]]; then
    echo 'E: Failed to fetch https://user:private@example.invalid/pool/libc6-dbg_2.44-1ubuntu2.2_amd64.deb Connection reset by peer'
    echo 'E: Unable to fetch some archives'
    exit 100
fi
if [[ "$*" == *--no-download* ]]; then
    touch "$MOCK_TRACE.apt-installed"
fi
STUB
cat > "$WORK/bin/dpkg-query" <<'STUB'
#!/usr/bin/env bash
if [[ "$*" == *Version* ]]; then
  printf 'ii \tfixture-apt\t1\n'
else
  printf 'ii \tfixture-apt\n'
fi
STUB
cat > "$WORK/bin/apt-mark" <<'STUB'
#!/usr/bin/env bash
printf 'fixture-apt\n'
STUB
cat > "$WORK/bin/flatpak" <<'STUB'
#!/usr/bin/env bash
set -eu
if [[ "$1" == list ]]; then
    case "$*" in
        'list --user --app --columns=application:full') printf 'org.example.App\n'; exit 0 ;;
        'list --user --app --columns=ref:full,version:full,active:full') kind=app ;;
        'list --user --runtime --all --columns=ref:full,version:full,active:full') kind=runtime ;;
        # Realistic output for the old query; the old parser drops both refs.
        'list --user --columns=ref:full,version:full,active:full') kind=both ;;
        *) exit 43 ;;
    esac
    case "${MOCK_FLATPAK_INVENTORY:-normal}" in
        failed) exit 44 ;;
        malformed) printf 'not a Flatpak row\n'; exit 0 ;;
        empty) exit 0 ;;
    esac
    if [[ "$kind" == app || "$kind" == both ]]; then
        printf 'org.example.Same/x86_64/stable\t1.0\t111111111111\n'
        if [[ -f "$MOCK_TRACE.flatpak-updated" ]]; then
            printf 'org.example.App/x86_64/stable\t26.3.0\tbbbbbbbbbbbb\n'
            printf 'org.example.Added/x86_64/stable\t2\t222222222222\n'
        else
            printf 'org.example.App/x86_64/stable\t26.3.0\taaaaaaaaaaaa\n'
            printf 'org.example.Removed/x86_64/stable\t2\t222222222222\n'
        fi
    fi
    if [[ "$kind" == runtime || "$kind" == both ]]; then
        printf 'org.example.Same/x86_64/stable\t\t333333333333\n'
        if [[ -f "$MOCK_TRACE.flatpak-updated" ]]; then
            printf 'org.example.Platform.GL.nvidia/x86_64/1.4\t\tdddddddddddd\n'
        else
            printf 'org.example.Platform.GL.nvidia/x86_64/1.4\t\tcccccccccccc\n'
        fi
    fi
    exit 0
fi
[[ "$1" == update ]] || exit 43
echo flatpak >> "$MOCK_TRACE"
if [[ "${MOCK_FLATPAK_FAIL:-0}" == 1 ]]; then exit 42; fi
touch "$MOCK_TRACE.flatpak-updated"
STUB
cat > "$WORK/bin/snap" <<'STUB'
#!/usr/bin/env bash
if [[ "$1" == list ]]; then
  printf 'Name Version Rev Tracking Publisher Notes\n'
else
  echo snap >> "$MOCK_TRACE"
fi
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
export HOME="$WORK/home" PATH="$WORK/home/.local/bin:$WORK/bin:$PATH" MOCK_TRACE="$WORK/trace"
export CODEX_HOME="$HOME/.codex"

# Enrolled, busy ComfyUI must be skipped without checkpointing or failure.
mkdir -p "$HOME/.config/kubuntu-config" "$HOME/ComfyUI/.venv/bin"
touch "$HOME/ComfyUI/main.py"
ln -s "$(command -v python3)" "$HOME/ComfyUI/.venv/bin/python"
printf '{"repo":"%s/ComfyUI","env":"%s/ComfyUI/.venv"}\n' "$HOME" "$HOME" > "$HOME/.config/kubuntu-config/sysup-comfyui.json"
printf 'raise SystemExit(75)\n' > "$WORK/repo/scripts/sysup-comfyui.py"

# A failed independent stage must not stop Snap, Rustup, or installer scripts.
export MOCK_FLATPAK_FAIL=1 MOCK_CONFFILES=1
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
comfy = [x for x in data['stages'] if x['key'] == 'comfyui']
assert len(comfy) == 1 and comfy[0]['outcome'] == 'skipped', comfy
assert 'running or busy' in comfy[0]['reason'], comfy
assert data['apt_conffiles'] == {'status': 'ok', 'count': 2,
                                'paths': ['/etc/new.dpkg-dist', '/etc/replaced.dpkg-dist']}, data
PY
bash "$SYSUP" summary > "$WORK/summary.out"
grep -q 'SİSTEM GÜNCELLEME ÖZETİ' "$WORK/summary.out"
grep -q 'Flatpak updates' "$WORK/summary.out"
grep -q 'HATALARLA TAMAMLANDI' "$WORK/summary.out"
grep -Fq '/etc/new.dpkg-dist' "$WORK/summary.out"
! grep -Fq '/etc/unchanged.dpkg-dist' "$WORK/summary.out"
export MOCK_CONFFILES=0
if grep -q $'\033' "$WORK/summary.out"; then
    echo 'Unexpected ANSI in a non-TTY summary' >&2; exit 1
fi

# Resume must refresh APT metadata, skip completed upgrades and Snap, and retry Flatpak.
: > "$MOCK_TRACE"
export MOCK_FLATPAK_FAIL=0
bash "$SYSUP" __execute interactive "$WORK/repo" "$(id -u)" 1 '' 'test-resumed'
grep -q '^apt-get .* update$' "$MOCK_TRACE"
if grep -q 'full-upgrade' "$MOCK_TRACE"; then
    echo '[FAIL] Completed APT upgrade was repeated' >&2; exit 1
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
comfy = [x for x in data['stages'] if x['key'] == 'comfyui']
assert len(comfy) == 1 and comfy[0]['outcome'] == 'skipped', comfy
assert 'running or busy' in comfy[0]['reason'], comfy
assert any(x['key'] == 'flatpak' and x['outcome'] == 'success' for x in data['stages'])
row = data['updates']['flatpak']
assert row['status'] == 'ok' and row['checked'] == 5, row
actual = {change['name']: change['kind'] for change in row['changes']}
assert actual == {
    'app/org.example.App/x86_64/stable': 'updated',
    'app/org.example.Added/x86_64/stable': 'installed',
    'app/org.example.Removed/x86_64/stable': 'removed',
    'runtime/org.example.Platform.GL.nvidia/x86_64/1.4': 'updated',
}, row
for change in row['changes']:
    if change['kind'] == 'updated':
        assert '[rev ' in change['before'] and '[rev ' in change['after'], change
PY

rm -- "$HOME/.config/kubuntu-config/sysup-comfyui.json"

# Empty output is a verified empty inventory; malformed output and CLI
# failures must not look like zero changes.
for scenario in empty malformed failed; do
    MOCK_FLATPAK_INVENTORY="$scenario" python3 "$REPORT" capture flatpak \
        >"$WORK/flatpak-$scenario.json"
done
for scenario in malformed failed; do
    python3 "$REPORT" compare flatpak "$WORK/flatpak-empty.json" \
        "$WORK/flatpak-$scenario.json" >"$WORK/flatpak-$scenario-compare.json"
done
python3 - "$WORK" <<'PY'
import json
import pathlib
import sys

work = pathlib.Path(sys.argv[1])
assert json.loads((work / 'flatpak-empty.json').read_text()) == {'status': 'ok', 'items': {}}
for scenario in ('malformed', 'failed'):
    for suffix, field in (('', 'items'), ('-compare', 'changes')):
        row = json.loads((work / f'flatpak-{scenario}{suffix}.json').read_text())
        assert row['status'] == 'unavailable' and not row[field] and row['error'], row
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

# If a refresh fails, an old successful metadata entry must not permit downloads.
printf '{"status":"failed"}\n' > "$HOME/.local/state/kubuntu-config/status.json"
printf '%s\n' apt_metadata >> "$HOME/.local/state/kubuntu-config/completed.txt"
: > "$MOCK_TRACE"
export MOCK_APT_METADATA_FAIL=1
if bash "$SYSUP" __execute interactive "$WORK/repo" "$(id -u)" 1 '' 'test-metadata-failed' > "$WORK/metadata.out"; then
    echo '[FAIL] Expected metadata refresh failure' >&2; exit 1
fi
grep -q '^apt-get .* update$' "$MOCK_TRACE"
! grep -q 'full-upgrade' "$MOCK_TRACE"
export MOCK_APT_METADATA_FAIL=0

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

# Ctrl+C reaches a whole foreground process group. Verify that an ongoing mock
# transaction still writes to the log and that the shared lock survives to its end.
python3 - "$SYSUP" "$WORK/repo" "$WORK" <<'PY'
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

sysup, repo, work = sys.argv[1:]
trace = Path(os.environ['MOCK_TRACE'])
trace.write_text('')
home = Path(os.environ['HOME'])
state = home / '.local/state/kubuntu-config'
lock = state / 'bootstrap.lock'
env = dict(os.environ, MOCK_APT_GATE='1', MOCK_APT_SLEEP='0')
command = ['bash', '-c',
           'source "$1"; SELF="$1"; locked_execute interactive '
           '"$2" "$(id -u)" 0 "" test-group-cancel', 'test', sysup, repo]
with open(Path(work) / 'group.out', 'w+', encoding='utf-8') as log:
    proc = subprocess.Popen(command, env=env, start_new_session=True, stdout=log, stderr=log)
    try:
        for _ in range(250):
            if 'apt-ready' in trace.read_text():
                break
            if proc.poll() is not None:
                raise AssertionError(f'worker exited before stage: {proc.returncode}')
            time.sleep(.02)
        else:
            raise AssertionError('mock APT stage did not start')
        os.killpg(proc.pid, signal.SIGINT)
        for _ in range(100):
            current = json.loads((state / 'status.json').read_text())
            if current['status'] == 'cancel_requested':
                break
            time.sleep(.02)
        else:
            raise AssertionError('cancellation was not recorded')
        assert proc.poll() is None
        assert subprocess.run(['flock', '-n', str(lock), 'true'], check=False).returncode == 1
        trace.with_name(trace.name + '.release').touch()
        assert proc.wait(timeout=10) == 130
        assert subprocess.run(['flock', '-n', str(lock), 'true'], check=False).returncode == 0
        assert 'apt-finished' in trace.read_text() and 'apt-interrupted' not in trace.read_text()
        assert '--download-only' not in trace.read_text()
        result = json.loads((state / 'summary.json').read_text())
        assert result['status'] == 'cancelled', result
        assert any(row['key'] == 'apt_metadata' and row['outcome'] == 'success'
                   for row in result['stages']), result
    finally:
        trace.with_name(trace.name + '.release').touch()
        if proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=10)
PY
grep -F 'apt-finished' "$MOCK_TRACE"
grep -F 'APT continued writing after cancellation request' "$WORK/group.out"

# Keepalive and tty behavior: use a real pseudo-terminal with tostop enabled.
# Accelerate just the fixed test copy's interval; real sudo is never invoked.
python3 - "$SYSUP" "$WORK/repo" "$WORK" <<'PY'
import errno
import json
import os
import pty
import select
import signal
import sys
import termios
import time
from pathlib import Path

sysup, repo, work = sys.argv[1:]
trace = Path(os.environ['MOCK_TRACE'])
release = trace.with_name(trace.name + '.release')
state = Path(os.environ['HOME']) / '.local/state/kubuntu-config'
root = Path(work)
fast = root / 'sysup-fast-renewal'
source = Path(sysup).read_text()
assert source.count('worker.wait(timeout=120)') == 1
fast.write_text(source.replace('worker.wait(timeout=120)', 'worker.wait(timeout=0.12)'))

for fail in (0, 1):
    trace.write_text('')
    release.unlink(missing_ok=True)
    env = dict(os.environ, MOCK_APT_GATE='1', MOCK_APT_SLEEP='0',
               MOCK_SUDO_RENEW_FAIL=str(fail))
    argv = ['bash', '-c',
            'source "$1"; SELF="$1"; locked_execute interactive "$2" "$(id -u)" 0 "" test-pty',
            'test', str(fast), repo]
    pid, tty = pty.fork()
    if pid == 0:
        attrs = termios.tcgetattr(1)
        attrs[3] |= termios.TOSTOP
        termios.tcsetattr(1, termios.TCSANOW, attrs)
        os.execvpe('bash', argv, env)

    captured = bytearray()
    def read_until(condition, seconds=10):
        limit = time.monotonic() + seconds
        while time.monotonic() < limit:
            if condition():
                return
            if select.select([tty], [], [], 0.03)[0]:
                try:
                    data = os.read(tty, 16384)
                except OSError as exc:
                    if exc.errno == errno.EIO and condition():
                        return
                    raise
                captured.extend(data)
        raise AssertionError(bytes(captured).decode(errors='replace'))

    reaped = False
    try:
        read_until(lambda: 'apt-ready' in trace.read_text() and 'sudo-renew' in trace.read_text())
        if fail:
            read_until(lambda: b'Sudo authorization could not be renewed' in captured)
        os.killpg(pid, signal.SIGINT)
        read_until(lambda: (state / 'status.json').is_file() and
                   json.loads((state / 'status.json').read_text())['status'] == 'cancel_requested')
        os.killpg(pid, signal.SIGINT)
        read_until(lambda: b'Cancellation already requested' in captured)
        release.touch()
        read_until(lambda: b'APT continued writing after cancellation request' in captured)
        # Reading after the last application output lets the PTY drain
        # before waitpid so completion cannot block on a full pipe.
        read_until(lambda: 'SİSTEM GÜNCELLEME ÖZETİ'.encode() in captured)
        _, status = os.waitpid(pid, 0)
        reaped = True
        assert os.waitstatus_to_exitcode(status) == 130, captured
        assert 'apt-finished' in trace.read_text()
        assert 'apt-interrupted' not in trace.read_text()
        if fail:
            assert trace.read_text().count('sudo-renew') == 1
    finally:
        release.touch()
        if not reaped:
            try:
                os.kill(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            os.waitpid(pid, 0)
        os.close(tty)
print('[PASS] sudo keepalive, repeated Ctrl+C and stty tostop on a real PTY')
PY

# Detached cancel routes SIGUSR1 only to the active, caller-owned unit's main
# supervisor. Merely storing a PID or the name of a different unit is not enough.
cat > "$WORK/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >> "$MOCK_TRACE"
case "$1" in
  is-active) [[ "${MOCK_UNIT_ACTIVE:-1}" == 1 ]] ;;
  kill) exit "${MOCK_KILL_RC:-0}" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$WORK/bin/systemctl"
SYSTEM_FIX="$WORK/system/uid-$(id -u)"
mkdir -p "$SYSTEM_FIX"
unit="kubuntu-sysup-$(id -u)-20261214T223000Z-123-supervised.service"
printf '{"unit":"%s","mode":"automatic"}\n' "$unit" > "$SYSTEM_FIX/status.json"
cancel_detached() {
    bash -c 'source "$1"; SYSTEM_STATE_BASE="$2"; cancel_run' _ "$SYSUP" "$WORK/system"
}
: > "$MOCK_TRACE"
cancel_detached
grep -Fx "systemctl kill --kill-whom=main --signal=USR1 $unit" "$MOCK_TRACE"
if MOCK_KILL_RC=9 cancel_detached; then
    echo '[FAIL] A denied detached signal was reported as successful' >&2; exit 1
fi
if MOCK_UNIT_ACTIVE=0 cancel_detached; then
    echo '[FAIL] Inactive detached unit accepted' >&2; exit 1
fi
printf '{"unit":"%s"}\n' "${unit%-supervised.service}.service" > "$SYSTEM_FIX/status.json"
: > "$MOCK_TRACE"
! cancel_detached
! grep -q '^systemctl kill' "$MOCK_TRACE"
printf '{"unit":"kubuntu-sysup-0-20261214T223000Z-123-supervised.service"}\n' > "$SYSTEM_FIX/status.json"
: > "$MOCK_TRACE"
! cancel_detached
test ! -s "$MOCK_TRACE"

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

echo '[PASS] sysup Flatpak counts, error isolation, resume, cancellation and readable final summaries (mocked)'

bash "$(dirname -- "$0")/test-sysup-user-apps.sh"
bash "$(dirname -- "$0")/test-sysup-comfyui.sh"
