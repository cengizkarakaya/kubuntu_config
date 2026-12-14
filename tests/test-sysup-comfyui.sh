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
if sysup apply; then kill "$pid"; exit 1; fi
kill "$pid"
wait "$pid" || true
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
