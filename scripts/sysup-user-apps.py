"""Track user apps locally and select only installed sysup-managed tools."""

import argparse
import csv
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HOME = Path.home()
STATE = HOME / '.local/state/kubuntu-config'
COMFY = HOME / '.config/kubuntu-config/sysup-comfyui.json'
TOOLS = {'helix': ('Helix', 'hx'), 'bottom': ('Bottom', 'btm'),
         'herdr': ('Herdr', 'herdr'), 'codex': ('Codex', 'codex')}
KINDS = ('APT', 'Flatpak', 'Snap', 'CLI')
ID = re.compile(r'[A-Za-z0-9][A-Za-z0-9_.+:-]{0,149}')


def active_file(path):
    return path.is_file() and os.access(path, os.X_OK)


def cli_available(name):
    _, binary = TOOLS[name]
    path = HOME / '.local/bin' / binary
    search = f'{path.parent}:{HOME / ".cargo/bin"}:{os.environ.get("PATH", os.defpath)}'
    return active_file(path) or shutil.which(binary, path=search) is not None


def cli_eligible(name):
    _, binary = TOOLS[name]
    target = HOME / '.local/bin' / binary
    if name == 'codex':
        located = shutil.which(binary, path=f'{target.parent}:{os.environ.get("PATH", os.defpath)}')
        if located is None:
            return False
        codex_home = Path(os.environ.get('CODEX_HOME') or HOME / '.codex')
        return Path(located).resolve().is_relative_to(
            (codex_home / 'packages/standalone').resolve())
    if not active_file(target):
        return False
    if name == 'herdr':
        return not target.is_symlink()
    base = (HOME / '.local/share/kubuntu-config' / name).resolve()
    return target.is_symlink() and target.resolve().is_relative_to(base)


def comfy_state():
    if not COMFY.is_file():
        return 'unregistered'
    cfg = json.loads(COMFY.read_text(encoding='utf-8'))
    repo, env = Path(cfg['repo']), Path(cfg['env'])
    if not repo.is_absolute() or not env.is_absolute():
        raise ValueError('Invalid ComfyUI enrollment.')
    if not (repo / 'main.py').is_file():
        return 'missing'
    return 'ready' if active_file(env / 'bin/python') else 'incomplete'


def output(*args):
    result = subprocess.run(args, check=True, capture_output=True, text=True, timeout=20,
                            env=dict(os.environ, LC_ALL='C'))
    return result.stdout


def ids(lines):
    values = set(lines)
    if not all(ID.fullmatch(value) for value in values):
        raise ValueError('Invalid application identifier.')
    return values


def apt_apps():
    installed = set()
    for row in output('dpkg-query', '-W', '-f=${db:Status-Abbrev}\t${binary:Package}\n').splitlines():
        status, pkg = row.split('\t')
        if len(status) > 1 and status[1] == 'i':
            installed.add(pkg)
            installed.add(pkg.split(':', 1)[0])
    if not installed:
        raise ValueError('Empty dpkg inventory is not a valid Kubuntu state.')
    manual = ids(output('apt-mark', 'showmanual').splitlines())
    return ids(installed), installed & manual


def flatpak_apps():
    if shutil.which('flatpak') is None:
        raise ValueError('Flatpak command unavailable.')
    current = ids(line for line in output(
        'flatpak', 'list', '--user', '--app', '--columns=application:full'
    ).splitlines() if line)
    return current, current


def snap_apps():
    if shutil.which('snap') is None:
        raise ValueError('Snap command unavailable.')
    lines = output('snap', 'list').splitlines()
    if not lines or lines[0].split()[:2] != ['Name', 'Version']:
        # With no snaps installed, snap prints this instead of table headers.
        if not lines or lines == ['No snaps are installed yet.']:
            return set(), set()
        raise ValueError('Unexpected snap list output.')
    names = []
    for line in lines[1:]:
        fields = line.split()
        if len(fields) != 6:
            raise ValueError('Unexpected snap list row.')
        name, *_, notes = fields
        if (not re.fullmatch(r'(?:core[0-9]*|bare|snapd)', name)
                and not {'base', 'core', 'gadget', 'kernel', 'snapd'}.intersection(notes.split(','))):
            names.append(name)
    current = ids(names)
    return current, current


def cli_apps():
    current = {label for key, (label, _) in TOOLS.items() if cli_available(key)}
    return current, current


def load_history():
    known = {kind: set() for kind in KINDS}
    path = STATE / 'sysup-known-user-apps.json'
    if path.is_file():
        saved = json.loads(path.read_text(encoding='utf-8'))
        for kind in KINDS:
            if not isinstance(saved[kind], list):
                raise ValueError('Invalid app history.')
            known[kind] = ids(saved[kind])
    # A prior bootstrap snapshot supplies positive evidence, not guesses
    # about items that were never installed on this workstation.
    seed = STATE / 'installed-versions.tsv'
    if seed.is_file():
        with seed.open(encoding='utf-8') as handle:
            for row in csv.DictReader(handle, delimiter='\t'):
                kind = {'apt': 'APT', 'flatpak': 'Flatpak', 'cli': 'CLI'}.get(row.get('kind'))
                name = row.get('component') or ''
                if (kind and row.get('status') == 'recorded' and ID.fullmatch(name)
                        and (kind != 'CLI' or name in {value[0] for value in TOOLS.values()})):
                    known[kind].add(name)
    return path, known


def write_history(path, known):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.known-apps-', dir=path.parent) as scratch:
        staging = Path(scratch) / path.name
        staging.write_text(json.dumps({key: sorted(value) for key, value in known.items()}) + '\n',
                           encoding='utf-8')
        staging.chmod(0o600)
        staging.replace(path)


def report():
    path, known = load_history()
    result = {'removed': [], 'unrecorded': [], 'unavailable': [], 'incomplete': []}
    manifest = Path(__file__).resolve().parents[1] / 'packages/flatpak.tsv'
    expected = {'CLI': {label for label, _ in TOOLS.values()},
                'Flatpak': ids(line.split('\t', 1)[0] for line in
                               manifest.read_text(encoding='utf-8').splitlines()
                               if line and not line.startswith('#'))}
    sources = {'APT': apt_apps, 'Flatpak': flatpak_apps, 'Snap': snap_apps, 'CLI': cli_apps}
    for kind, capture in sources.items():
        try:
            installed, discovered = capture()
        except (OSError, ValueError, subprocess.SubprocessError):
            result['unavailable'].append(kind)
            continue
        past = known[kind]
        result['removed'].extend(f'{kind}: {name}' for name in sorted(past - installed))
        result['unrecorded'].extend(f'{kind}: {name}' for name in
                                    sorted(expected.get(kind, set()) - installed - past))
        past.update(discovered)
    try:
        state = comfy_state()
    except (OSError, ValueError, TypeError, KeyError):
        result['unavailable'].append('ComfyUI')
    else:
        if state == 'missing':
            result['removed'].append('ComfyUI (kayıtlı kurulum bulunamadı)')
        elif state == 'incomplete':
            result['incomplete'].append('ComfyUI (Python ortamı bulunamadı)')
    write_history(path, known)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=('report', 'eligible'))
    parser.add_argument('tool', nargs='?', choices=(*TOOLS, 'comfyui'))
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error('Run as the desktop user, not root.')
    if (args.mode == 'eligible') != bool(args.tool):
        parser.error('eligible requires one tool; report takes no tool.')
    try:
        if args.mode == 'report':
            print(json.dumps(report(), ensure_ascii=False))
            return 0
        ready = comfy_state() == 'ready' if args.tool == 'comfyui' else cli_eligible(args.tool)
        return 0 if ready else 1
    except (OSError, RuntimeError, ValueError, TypeError, KeyError, subprocess.SubprocessError) as exc:
        print(f'[FAIL] User application check: {type(exc).__name__}', file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main())
