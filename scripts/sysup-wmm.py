"""WMM stable release maintenance; run only in the desktop user's KDE session."""
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.request import urlopen

UPSTREAM = 'https://github.com/makimanson/wmm.git'
API = 'https://api.github.com/repos/makimanson/wmm/releases/latest'
VERSION = re.compile(r'v?([0-9]+)\.([0-9]+)\.([0-9]+)')


def version(value):
    match = VERSION.fullmatch(value)
    if not match:
        raise ValueError('Unrecognized WMM version')
    return tuple(map(int, match.groups()))


def installed():
    home = Path.home()
    data = Path(os.environ.get('XDG_DATA_HOME') or home / '.local/share')
    config = Path(os.environ.get('XDG_CONFIG_HOME') or home / '.config')
    for root, meta in (
        (data / 'wmm@maki', config / 'wmm@maki/data/about.json'),
        (data / 'plasma/org.maki.wmm', data / 'plasma/org.maki.wmm/data/about.json'),
    ):
        if (root / 'python/main.py').is_file():
            if meta.is_file():
                return version(json.loads(meta.read_text(encoding='utf-8'))['version'])
            metadata = data / 'plasma/plasmoids/org.maki.wmm/metadata.json'
            return version(json.loads(metadata.read_text(encoding='utf-8'))['KPlugin']['Version'])
    return None


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def main():
    if os.geteuid() == 0:
        raise ValueError('Run as desktop user')
    install = sys.argv[1:] == ['--install']
    if sys.argv[1:] not in ([], ['--install']):
        raise ValueError('Unknown arguments')
    current = installed()
    if current is None and not install:
        print('[SKIP] WMM not installed')
        return
    if 'kde' not in os.environ.get('XDG_CURRENT_DESKTOP', '').lower() or not os.environ.get('XDG_RUNTIME_DIR'):
        raise ValueError('Active KDE desktop session required')
    # Fixed HTTPS API endpoint; use the stable release tag, never repository HEAD.
    with urlopen(API, timeout=20) as response:
        release = json.load(response)
    tag = release['tag_name']
    latest = version(tag)
    if release['draft'] or release['prerelease'] or tag != 'v' + '.'.join(map(str, latest)):
        raise ValueError('Not a stable WMM release')
    if current is not None and current >= latest:
        print('[OK] WMM already current:', '.'.join(map(str, current)))
        return
    with tempfile.TemporaryDirectory(prefix='sysup-wmm-') as temp:
        checkout = Path(temp) / 'source'
        run('git', 'clone', '--quiet', '--depth', '1', '--branch', tag, '--', UPSTREAM, str(checkout))
        changelog = (checkout / 'CHANGELOG.md').read_text(encoding='utf-8')
        match = re.search(r'^# (v[0-9]+\.[0-9]+\.[0-9]+)(?:\s|$)', changelog, re.MULTILINE)
        if not match or match.group(1) != tag:
            raise ValueError('Release tag and changelog disagree')
        if installed() != current:
            raise ValueError('WMM installation changed during download')
        env = dict(os.environ, WMM_INSTALL_MANAGER='1')
        script = str(checkout / 'wmm-install.sh')
        if current is None:
            run('bash', script, cwd=checkout, env=env)
        else:
            run('bash', script, '--upgrade', cwd=checkout, env=env, stdin=subprocess.DEVNULL)
        if installed() != latest:
            raise ValueError('Installed WMM version did not match release')
        print('[OK] WMM', tag)


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as exc:
        print(f'[FAIL] WMM: {exc}', file=sys.stderr)
        sys.exit(1)
