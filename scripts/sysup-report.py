#!/usr/bin/env python3
"""Read-only local version snapshots for sysup; no network or package changes."""

import json
import os
import re
import shutil
import subprocess
import sys

STAGES = {'apt_upgrade', 'flatpak', 'snap', 'rustup', 'helix', 'bottom', 'herdr', 'codex'}
BINARIES = {'helix': 'hx', 'bottom': 'btm', 'herdr': 'herdr', 'codex': 'codex'}


def run(*args):
    env = dict(os.environ, LC_ALL='C')
    result = subprocess.run(args, capture_output=True,
                            text=True, errors='replace', timeout=30, check=False, env=env)
    if result.returncode:
        raise RuntimeError(f'{args[0]} exited {result.returncode}: {result.stderr.strip()[:160]}')
    return result.stdout


def record(version='', revision=''):
    return {'version': version.strip(), 'revision': revision.strip()}


def flatpak_inventory():
    items = {}
    # flatpak list prints ID/ARCH/BRANCH without the app/runtime kind.
    # Query the kinds separately and include hidden runtime extensions.
    for kind, flags in (('app', ('--app',)), ('runtime', ('--runtime', '--all'))):
        output = run('flatpak', 'list', '--user', *flags,
                     '--columns=ref:full,version:full,active:full')
        for line in output.splitlines():
            if not line.strip():
                continue
            columns = line.split('\t')
            if len(columns) != 3:
                raise RuntimeError('unexpected Flatpak inventory columns')
            ref, version, revision = columns
            # Preserve an empty version field; extensions often omit it.
            # Flatpak can abbreviate the deployed commit even with :full.
            if (not re.fullmatch(r'[^/\s]+/[^/\s]+/[^/\s]+', ref)
                    or not re.fullmatch(r'[0-9a-f]{12,64}', revision)):
                raise RuntimeError('invalid Flatpak inventory reference or revision')
            key = f'{kind}/{ref}'
            if key in items:
                raise RuntimeError('duplicate Flatpak inventory reference')
            items[key] = record(version, revision)
    return items


def inventory(stage):
    items = {}
    if stage == 'apt_upgrade':
        for line in run('dpkg-query', '-W', '-f=${db:Status-Abbrev}\\t${binary:Package}\\t${Version}\\n').splitlines():
            fields = line.split('\t', 2)
            if len(fields) == 3 and len(fields[0]) > 1 and fields[0][1] == 'i':
                items[fields[1]] = record(fields[2])
    elif stage == 'flatpak':
        return flatpak_inventory()
    elif stage == 'snap':
        for line in run('snap', 'list').splitlines()[1:]:
            fields = line.split()
            if len(fields) >= 3:
                items[fields[0]] = record(fields[1], fields[2])
    elif stage == 'rustup':
        for line in run('rustup', 'toolchain', 'list').splitlines():
            name = line.split()[0]
            if name == 'no':
                continue
            version = run('rustup', 'run', name, 'rustc', '--version').strip()
            items[name] = record(version)
    else:
        binary = BINARIES[stage]
        path = shutil.which(binary)
        if path:
            version = run(path, '--version').splitlines()[0].strip()
            items[binary] = record(version)
    return items


def capture(stage):
    if stage not in STAGES:
        raise ValueError('unsupported sysup stage')
    try:
        return {'status': 'ok', 'items': inventory(stage)}
    except (OSError, RuntimeError, subprocess.TimeoutExpired, IndexError) as exc:
        return {'status': 'unavailable', 'items': {}, 'error': str(exc)[:240]}


def display(entry, other):
    version = entry.get('version') or 'sürüm belirtilmemiş'
    revision = entry.get('revision') or ''
    if revision and (entry.get('version') == other.get('version')):
        return f'{version} [rev {revision[:12]}]'
    return version


def compare_snapshots(before, after):
    if before.get('status') != 'ok' or after.get('status') != 'ok':
        errors = [snapshot.get('error', '') for snapshot in (before, after)
                  if snapshot.get('status') != 'ok']
        return {'status': 'unavailable', 'changes': [], 'error': '; '.join(errors)[:240]}
    old, new = before['items'], after['items']
    changes = []
    for name in sorted(old.keys() | new.keys()):
        a, b = old.get(name), new.get(name)
        if a == b:
            continue
        kind = 'installed' if a is None else ('removed' if b is None else 'updated')
        changes.append({'name': name, 'kind': kind,
                        'before': display(a, b or {}) if a else '—',
                        'after': display(b, a or {}) if b else '—'})
    return {'status': 'ok', 'changes': changes, 'checked': len(new)}


def compare(before_path=None, after_path=None):
    try:
        if before_path is None:
            before, after = (json.loads(sys.stdin.readline()) for _ in range(2))
        else:
            with open(before_path, encoding='utf-8') as handle:
                before = json.load(handle)
            with open(after_path, encoding='utf-8') as handle:
                after = json.load(handle)
        return compare_snapshots(before, after)
    except (OSError, ValueError, AttributeError, KeyError, TypeError) as exc:
        return {'status': 'unavailable', 'changes': [], 'error': str(exc)[:240]}


def main(argv):
    if len(argv) == 3 and argv[1] == 'capture':
        output = capture(argv[2])
    elif len(argv) == 5 and argv[1] == 'compare' and argv[2] in STAGES:
        output = compare(argv[3], argv[4])
    elif len(argv) == 3 and argv[1] == 'compare-stdin' and argv[2] in STAGES:
        output = compare()
    else:
        raise SystemExit('usage: sysup-report.py capture STAGE | compare STAGE BEFORE AFTER | compare-stdin STAGE')
    json.dump(output, sys.stdout, ensure_ascii=False, separators=(',', ':'))
    print()


if __name__ == '__main__':
    main(sys.argv)
