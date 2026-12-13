#!/usr/bin/env python3
"""Opt-in, user-local physics education tools. Never execute vendor installers."""

import argparse
import hashlib
import html
import os
from pathlib import Path
import shlex
import subprocess
import tempfile


PHET = (
    ('pendulum-lab', '1.0.37', 'Sarkaç Laboratuvarı',
     '965d93f72c29342dceb571aea147924c89172ec7722073e10fd1593c08c273d6'),
    ('wave-interference', '2.1.2', 'Dalgalarda Girişim ve Kırınım',
     'a10bf83f81e846b487fd4191d3007ee9d3dd05a80db5042675374fceb8417726'),
    ('circuit-construction-kit-dc', '1.5.4', 'Devre Yapım Kiti: Doğru Akım',
     'f9ca093f4ce522cf5e45a44c895ac8cb732ab2c9b88edbafa3dbfef0dfa4fec4'),
)
TRACKER = (
    ('Tracker-6.2.0-linux-x64-installer.run',
     'https://physlets.org/tracker/installers/',
     'f2774f0829620b862b8a5d539e042b978664416f99282827aff56eb0bbe16778'),
    ('TrackerUpgrade-6.3.5-linux-x64-installer.run',
     'https://opensourcephysics.github.io/tracker-website/installers/upgrade/',
     '60d1ad332389f7358a02378947ffd67ef9a71b9aa9ffe044d723c71206459dbe'),
)


def sha256(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def install_file(path, digest, populate, mode):
    """Validate before publishing; never overwrite an existing path."""
    if path.is_symlink():
        raise RuntimeError(f'Refusing to use a symbolic link: {path}')
    if path.exists():
        if not path.is_file() or sha256(path) != digest:
            raise RuntimeError(f'Refusing to replace a different file: {path}')
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.physics-', dir=path.parent) as staging:
        temp = Path(staging) / path.name
        populate(temp)
        if sha256(temp) != digest:
            raise RuntimeError(f'SHA-256 mismatch: {path.name}')
        temp.chmod(mode)
        path.hardlink_to(temp)


def download(url, target, digest, mode=0o600):
    def populate(path):
        subprocess.run(
            ['curl', '-q', '--proto', '=https', '--tlsv1.2', '--fail',
             '--silent', '--show-error', '--retry', '2', '--connect-timeout', '15',
             '--max-time', '300', '--output', str(path), '--url', url],
            check=True,
        )

    install_file(target, digest, populate, mode)


def write_text(path, content):
    data = content.encode('utf-8')
    install_file(path, hashlib.sha256(data).hexdigest(), lambda temp: temp.write_bytes(data), 0o644)


def install_phet(data_home, base):
    folder = base / 'phet'
    links = []
    for slug, version, title, digest in PHET:
        name = f'{slug}_tr.html'
        url = f'https://phet.colorado.edu/sims/html/{slug}/{version}/{name}'
        download(url, folder / name, digest)
        links.append(f'<li><a href="{name}">{html.escape(title)}</a></li>')
    index = folder / 'index.html'
    write_text(index, '<!DOCTYPE html>\n<html lang="tr"><meta charset="utf-8">\n'
               '<title>PhET Fizik Laboratuvarı</title>\n'
               '<h1>PhET Fizik Laboratuvarı</h1>\n<ul>\n' + '\n'.join(links) + '\n</ul>\n')
    # The file URI encodes reserved characters; Desktop Entry uses %% for a literal %.
    uri = index.as_uri().replace('%', '%%')
    launcher = data_home / 'applications' / 'kubuntu-config-phet-physics.desktop'
    write_text(launcher, '[Desktop Entry]\nType=Application\nName=PhET Fizik Laboratuvarı\n'
               f'Exec=xdg-open "{uri}"\nIcon=applications-science\n'
               'Terminal=false\nCategories=Education;Physics;\n')
    print(f'[OK] PhET: {index}')


def prepare_tracker(base):
    folder = base / 'tracker-installers'
    for name, prefix, digest in TRACKER:
        download(prefix + name, folder / name, digest, mode=0o700)
    # These are interactive vendor binaries; leave execution to the desktop user.
    print('[OK] Tracker installers checked; Tracker is not installed yet.')
    print('Run the base installer first, then the upgrade, without sudo:')
    for name, _, _ in TRACKER:
        print(shlex.quote(str(folder / name)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument('--plan', action='store_true', help='show the plan without modifying files')
    modes.add_argument('--install', action='store_true', help='install PhET and prepare Tracker')
    modes.add_argument('--phet-only', action='store_true', help='install only the PhET simulations')
    args = parser.parse_args()
    data_home = Path(os.environ.get('XDG_DATA_HOME') or Path.home() / '.local/share')
    if not data_home.is_absolute():
        parser.exit(2, '[FAIL] XDG_DATA_HOME must be absolute\n')
    base = data_home / 'kubuntu-config' / 'physics-education'
    if not (args.install or args.phet_only):
        print(f'[PLAN] PhET: {base / "phet"}')
        for _, version, title, _ in PHET:
            print(f'  {title}: {version}')
        print(f'[PLAN] Tracker 6.2.0 and 6.3.5 upgrade: {base / "tracker-installers"}')
        print('[PLAN] No files modified; the vendor installers are never executed by this script.')
        return
    if os.geteuid() == 0:
        parser.exit(2, '[FAIL] Run as your normal desktop user, not with sudo\n')
    if args.install and os.uname().machine not in ('x86_64', 'amd64'):
        parser.exit(2, '[FAIL] Tracker installer requires Linux x86-64; use --phet-only for PhET\n')
    try:
        install_phet(data_home, base)
        if args.install:
            prepare_tracker(base)
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        parser.exit(1, f'[FAIL] {error}\n')


if __name__ == '__main__':
    main()
