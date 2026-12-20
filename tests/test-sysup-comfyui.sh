#!/usr/bin/env bash
# Offline test through the sysup entry point, using a real Git checkout and venv.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
export HOME="$scratch/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
repo="$HOME/Test ComfyUI"
mkdir -p "$repo" "$scratch/bin" "$scratch/controller"
: > "$scratch/controller/bootstrap.sh"
ln -s "$root/scripts" "$scratch/controller/scripts"
export KUBUNTU_CONFIG_ROOT="$scratch/controller"
export REAL_GIT
REAL_GIT=$(command -v git)
git -C "$repo" init -q -b main
git -C "$repo" config user.name test
git -C "$repo" config user.email test@example.invalid
: > "$repo/requirements.txt"
printf 'from time import sleep\nsleep(120)\n' > "$repo/main.py"
printf '/models/\n' > "$repo/.gitignore"
git -C "$repo" add .
git -C "$repo" commit -qm original
original=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" switch -qc fixture
echo '# updated' >> "$repo/main.py"
echo '# core dependencies' >> "$repo/requirements.txt"
git -C "$repo" commit -qam update
updated=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" switch -q main
git -C "$repo" remote add origin https://github.com/Comfy-Org/ComfyUI.git
git -C "$repo" config branch.main.remote origin
git -C "$repo" config branch.main.merge refs/heads/main

cat > "$scratch/bin/git" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ ${3:-} == fetch ]]; then
    exec "$REAL_GIT" -C "$2" fetch --no-tags . refs/heads/fixture
fi
exec "$REAL_GIT" "$@"
EOF
chmod +x "$scratch/bin/git"
export PATH="$scratch/bin:$PATH"
python3 -m venv "$HOME/env"
py="$HOME/env/bin/python"
site=$("$py" -c 'import sysconfig; print(sysconfig.get_path("purelib"))')
mkdir "$site/torch-2.9.0+cu130.dist-info"
printf 'Metadata-Version: 2.1\nName: torch\nVersion: 2.9.0+cu130\n' > "$site/torch-2.9.0+cu130.dist-info/METADATA"
sysup() { bash "$root/scripts/sysup" comfyui "$@"; }
sysup | grep 'not enrolled'
! sysup configure "$repo" /usr
sysup configure "$repo" "$HOME/env"
sysup status | grep "Local: ${original:0:12}"

mkdir "$repo/models"
echo keep > "$repo/models/local.bin"
echo '# dirty' >> "$repo/main.py"
! sysup apply
git -C "$repo" restore main.py
git -C "$repo" remote set-url origin https://example.invalid/comfyui
! sysup apply
git -C "$repo" remote set-url origin https://github.com/Comfy-Org/ComfyUI.git
"$py" "$repo/main.py" &
pid=$!
rc=0
sysup apply || rc=$?
if [[ "$rc" != 75 ]]; then kill "$pid"; exit 1; fi
kill "$pid"
wait "$pid" || true
(
    flock -n 9
    rc=0
    sysup apply || rc=$?
    [[ "$rc" == 75 ]]
) 9>>"$HOME/.config/kubuntu-config/sysup-comfyui.lock"
[[ $(git -C "$repo" rev-parse HEAD) == "$original" ]]
sysup apply
[[ $(git -C "$repo" rev-parse HEAD) == "$updated" ]]
sysup apply | grep 'is up to date'
[[ $(cat "$repo/models/local.bin") == keep ]]
[[ $("$py" -c 'from importlib.metadata import version; print(version("torch"))') == '2.9.0+cu130' ]]

git -C "$repo" switch -q fixture
printf -- '--no-index\nno-such-sysup-comfyui-fixture-package==9999\n' > "$repo/requirements.txt"
git -C "$repo" commit -qam unavailable-dependency
git -C "$repo" switch -q main
! sysup apply
[[ $(git -C "$repo" rev-parse HEAD) == "$updated" ]]

echo '# local commit' >> "$repo/main.py"
git -C "$repo" commit -qam local
local_sha=$(git -C "$repo" rev-parse HEAD)
! sysup apply
[[ $(git -C "$repo" rev-parse HEAD) == "$local_sha" ]]
echo 'PASS: standalone sysup ComfyUI integration'

# Launcher fixture: no actual browser, HTTP server, GPU or network.
mkdir -p "$HOME/ComfyUI/.venv/bin"
ln -s "$(command -v python3)" "$HOME/ComfyUI/.venv/bin/python"
cat > "$HOME/ComfyUI/main.py" <<'PY'
import os
import time
from pathlib import Path
Path(".fixture-pid").write_text(str(os.getpid()))
while True:
    time.sleep(1)
PY
cat > "$scratch/bin/ss" <<'SH'
#!/usr/bin/env bash
exit 0
SH
cat > "$scratch/bin/brave-browser" <<'SH'
#!/usr/bin/env bash
set -eu
[[ " $* " == *" --user-data-dir=$HOME/.local/share/comfyui-brave "* ]]
touch "$HOME/ComfyUI/.fixture-window-closed"
SH
cat > "$scratch/bin/curl" <<'SH'
#!/usr/bin/env bash
set -eu
cd "$HOME/ComfyUI"
[[ -f .fixture-pid ]] && kill -0 "$(cat .fixture-pid)" || exit 1
case "${*: -1}" in
    */system_stats) echo '{}' ;;
    */queue)
        [[ -f .fixture-window-closed ]]
        n=$(cat .fixture-queue-count 2>/dev/null || echo 0)
        echo "$((n+1))" > .fixture-queue-count
        case "$n" in
            0) echo 'invalid JSON' ;;
            1) echo '{"queue_running":[[0]],"queue_pending":[]}' ;;
            2) echo '{"queue_running":[],"queue_pending":[[0]]}' ;;
            *) echo '{"queue_running":[],"queue_pending":[]}' ;;
        esac
        ;;
    *) exit 1 ;;
esac
SH
chmod +x "$scratch/bin/"{ss,brave-browser,curl}
(
    flock -n 9
    rc=0
    bash "$root/scripts/comf" || rc=$?
    [[ "$rc" == 75 ]]
) 9>>"$HOME/.config/kubuntu-config/sysup-comfyui.lock"
timeout 30s bash "$root/scripts/comf"
[[ $(cat "$HOME/ComfyUI/.fixture-queue-count") == 4 ]]
! kill -0 "$(cat "$HOME/ComfyUI/.fixture-pid")" 2>/dev/null
echo 'PASS: ComfyUI launcher waits for confirmed empty queue'
