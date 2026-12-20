"""Update an explicitly enrolled, manually managed ComfyUI checkout."""

import argparse
import fcntl
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

CONFIG = Path.home() / ".config/kubuntu-config/sysup-comfyui.json"
OFFICIAL = re.compile(
    r"(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)"
    r"(?:comfy-org|comfyanonymous)/comfyui(?:\.git)?/?", re.IGNORECASE
)
GPU_CONSTRAINTS = r'''
from importlib.metadata import distributions
for d in distributions():
    name = d.metadata["Name"]
    if name and (name.lower() in {"torch", "torchvision", "torchaudio", "triton", "xformers"}
                 or name.lower().startswith(("nvidia-", "pytorch-triton"))):
        print(f"{name}=={d.version}")
'''


def run(args, *, capture=False, env=None):
    return subprocess.run(
        args, check=True, text=True, stdin=subprocess.DEVNULL, env=env,
        stdout=subprocess.PIPE if capture else None,
    ).stdout


def git(repo, *args, capture=True):
    return run(["git", "-C", repo, *args], capture=capture)


def validate(settings):
    repo = Path(settings["repo"]).resolve(strict=True)
    env = Path(settings["env"]).resolve(strict=True)
    python = env / "bin/python"
    if not repo.is_dir() or repo.stat().st_uid != os.getuid():
        raise ValueError("ComfyUI checkout must be owned by your desktop user.")
    if Path(git(repo, "rev-parse", "--show-toplevel").strip()).resolve() != repo:
        raise ValueError("Expected the root directory of a ComfyUI Git checkout.")
    if not OFFICIAL.fullmatch(git(repo, "remote", "get-url", "origin").strip()):
        raise ValueError("Only the official ComfyUI GitHub origin is supported.")
    if not all((repo / name).is_file() for name in ("main.py", "requirements.txt")):
        raise ValueError("ComfyUI main.py or requirements.txt is missing.")
    if not ((env / "pyvenv.cfg").is_file() or (env / "conda-meta").is_dir()):
        raise ValueError("Specify ComfyUI's own venv or Conda environment directory.")
    if env.stat().st_uid != os.getuid() or not python.is_file():
        raise ValueError("The Python environment must belong to your desktop user.")
    # Do not allow pip to use an interpreter outside the enrolled environment.
    prefix = run([python, "-I", "-c", "import sys; print(sys.prefix)"], capture=True)
    if Path(prefix.strip()).resolve() != env:
        raise ValueError("The selected Python interpreter does not belong to that environment.")
    return repo, env, python


def checkout_state(repo):
    branch = git(repo, "symbolic-ref", "--short", "HEAD").strip()
    remote = git(repo, "config", "--get", f"branch.{branch}.remote").strip()
    ref = git(repo, "config", "--get", f"branch.{branch}.merge").strip()
    if remote != "origin" or not ref.startswith("refs/heads/"):
        raise ValueError("The current branch must track a branch on the official origin.")
    git(repo, "check-ref-format", ref)
    for marker in ("MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge", "rebase-apply"):
        path = git(repo, "rev-parse", "--path-format=absolute", "--git-path", marker).strip()
        if Path(path).exists():
            raise ValueError("A Git operation is in progress; finish it first.")
    if git(repo, "status", "--porcelain", "--untracked-files=no"):
        raise ValueError("Tracked ComfyUI files have local changes; left untouched.")
    return git(repo, "rev-parse", "HEAD").strip(), ref


def is_running(repo):
    entry = repo / "main.py"
    for process in Path("/proc").glob("[0-9]*"):
        try:
            if process.stat().st_uid != os.getuid():
                continue
            args = (process / "cmdline").read_bytes().split(b"\0")
            for arg in args[1:]:
                if arg == b"main.py" or arg.endswith(b"/main.py"):
                    path = Path(os.fsdecode(arg))
                    if not path.is_absolute():
                        path = (process / "cwd").readlink() / path
                    if path.resolve() == entry:
                        return True
        except OSError:
            continue
    return False


class ComfyBusy(Exception):
    """A running launcher or update prevents maintenance."""


def update(repo, python):
    # Shared by the full sysup worker and the stand-alone command.
    with CONFIG.with_suffix(".lock").open("a", encoding="utf-8") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise ComfyBusy("ComfyUI launcher or updater holds the maintenance lock.") from exc
        if is_running(repo):
            raise ComfyBusy("Close ComfyUI before updating; no process was stopped.")
        before, ref = checkout_state(repo)
        git(repo, "fetch", "--no-tags", "origin", ref, capture=False)
        target = git(repo, "rev-parse", "--verify", "FETCH_HEAD^{commit}").strip()
        if before == target:
            print(f"ComfyUI is up to date ({before[:12]}).")
            return
        try:
            git(repo, "merge-base", "--is-ancestor", before, target)
        except subprocess.CalledProcessError as exc:
            raise ValueError("The upstream is not a fast-forward; no change applied.") from exc
        requirements = git(repo, "show", f"{target}:requirements.txt")
        with tempfile.TemporaryDirectory(prefix="sysup-comfyui-") as scratch:
            req = Path(scratch) / "requirements.txt"
            req.write_text(requirements, encoding="utf-8")
            constraints = Path(scratch) / "gpu-constraints.txt"
            protected = run([python, "-I", "-c", GPU_CONSTRAINTS], capture=True)
            if not any(line.lower().startswith("torch==") for line in protected.splitlines()):
                raise ValueError("PyTorch is not installed in the selected environment.")
            constraints.write_text(protected, encoding="utf-8")
            # Preflight checkout conflicts (including local untracked files).
            git(repo, "read-tree", "--dry-run", "-m", "-u", before, target)
            pip_env = dict(os.environ, PIP_CONFIG_FILE=os.devnull)
            run([python, "-I", "-m", "pip", "--isolated", "install", "--no-input",
                 "--disable-pip-version-check", "--no-cache-dir", "--only-binary=:all:",
                 "-c", constraints, "-r", req], env=pip_env)
            run([python, "-I", "-m", "pip", "--isolated", "check"], env=pip_env)
        if checkout_state(repo) != (before, ref) or is_running(repo):
            raise ValueError("Checkout or running state changed during the update; Git was not advanced.")
        git(repo, "merge", "--ff-only", "--no-overwrite-ignore", target, capture=False)
        print(f"ComfyUI: {before[:12]} -> {target[:12]}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("configure", "status", "apply"))
    parser.add_argument("paths", nargs="*")
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error("Run as the desktop user, not root.")
    if len(args.paths) != (2 if args.action == "configure" else 0):
        parser.error("configure requires CHECKOUT PYTHON_ENV; status/apply take no paths.")
    try:
        if args.action == "configure":
            settings = dict(zip(("repo", "env"), args.paths))
            repo, env, _ = validate(settings)
            checkout_state(repo)
            CONFIG.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(mode="w", dir=CONFIG.parent, delete=False) as out:
                json.dump({"repo": str(repo), "env": str(env)}, out)
            Path(out.name).replace(CONFIG)
            print("ComfyUI enrolled; no software was changed.")
            return 0
        if not CONFIG.is_file():
            print("ComfyUI not enrolled. Use: sysup comfyui configure CHECKOUT PYTHON_ENV")
            return 0 if args.action == "status" else 1
        repo, _, python = validate(json.loads(CONFIG.read_text(encoding="utf-8")))
        if args.action == "status":
            head, ref = checkout_state(repo)
            print(f"ComfyUI: {repo}\nPython: {python}\nLocal: {head[:12]} ({ref})")
        else:
            update(repo, python)
        return 0
    except ComfyBusy as exc:
        print(f"[SKIP] ComfyUI: {exc}")
        return 75
    except (ValueError, KeyError, TypeError, OSError, subprocess.CalledProcessError) as exc:
        if isinstance(exc, subprocess.CalledProcessError):
            print(f"[FAIL] ComfyUI command failed (exit {exc.returncode}); see details above.", file=sys.stderr)
        else:
            print(f"[FAIL] ComfyUI: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
