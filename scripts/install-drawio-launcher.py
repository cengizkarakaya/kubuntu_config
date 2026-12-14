"""Add the installed draw.io Flatpak to the existing KDE Engineering menu."""

import argparse
import os
import stat
import tempfile
from datetime import datetime
from pathlib import Path
from xml.parsers import expat

DRAWIO_DESKTOP_IDS = ('com.jgraph.drawio.desktop.desktop',)


def engineering_sections(raw):
    """Find direct Include and Layout closing-tag offsets without reserializing XML."""
    parser = expat.ParserCreate()
    stack = []
    groups = []
    current = None
    section = None
    value = []

    def start(name, _attributes):
        nonlocal current, section, value
        stack.append(name)
        if stack == ['Menu', 'Menu']:
            current = {'names': [], 'sections': []}
        elif current is not None and len(stack) == 3:
            if name in ('Exclude', 'Include', 'Layout'):
                section = {'name': name, 'entries': set(), 'offset': None}
            elif name == 'Name':
                value = []
        elif section is not None and len(stack) == 4 and name == 'Filename':
            value = []

    def characters(text):
        if current is not None and (
                (len(stack) == 3 and stack[-1] == 'Name')
                or (section is not None and len(stack) == 4 and stack[-1] == 'Filename')):
            value.append(text)

    def end(name):
        nonlocal current, section
        if current is not None:
            if len(stack) == 4 and section is not None and name == 'Filename':
                section['entries'].add(''.join(value).strip())
            elif len(stack) == 3 and name == 'Name':
                current['names'].append(''.join(value).strip())
            elif len(stack) == 3 and section is not None and name == section['name']:
                section['offset'] = parser.CurrentByteIndex
                current['sections'].append(section)
                section = None
            elif stack == ['Menu', 'Menu']:
                groups.append(current)
                current = None
        stack.pop()

    def reject_entity(*_args):
        raise RuntimeError('Unsupported XML entity in menu. No menu changes.')

    parser.StartElementHandler = start
    parser.EndElementHandler = end
    parser.CharacterDataHandler = characters
    parser.EntityDeclHandler = reject_entity
    parser.ExternalEntityRefHandler = lambda *_args: 0
    try:
        parser.Parse(raw, True)
    except expat.ExpatError as error:
        raise RuntimeError('Invalid KMenuEdit XML. No menu changes.') from error
    matching = [group for group in groups if 'Engineering' in group['names']]
    if len(matching) != 1 or matching[0]['names'] != ['Engineering']:
        raise RuntimeError('Expected one top-level Engineering menu. No menu changes.')
    sections = matching[0]['sections']
    names = [item['name'] for item in sections]
    if not names or len(names) != len(set(names)) or 'Include' not in names:
        raise RuntimeError('Expected one direct Include and at most one Layout in Engineering.')
    if any(item['name'] == 'Exclude' and set(DRAWIO_DESKTOP_IDS) & item['entries']
           for item in sections):
        raise RuntimeError('draw.io is explicitly excluded from Engineering. No menu changes.')
    return [item for item in sections if item['name'] != 'Exclude']


def patch_engineering_menu(raw):
    insertions = []
    newline = b'\r\n' if b'\r\n' in raw else b'\n'
    for section in engineering_sections(raw):
        missing = [item for item in DRAWIO_DESKTOP_IDS if item not in section['entries']]
        if not missing:
            continue
        offset = section['offset']
        closing = f'</{section["name"]}'.encode()
        if not raw.startswith(closing, offset):
            raise RuntimeError('Unsupported empty menu section. No menu changes.')
        line = raw.rfind(b'\n', 0, offset) + 1
        indent = raw[line:offset]
        tags = [f'<Filename>{item}</Filename>'.encode() for item in missing]
        if indent.strip():
            insertions.append((offset, b''.join(tags)))
        else:
            insertions.append((line, b''.join(indent + b' ' + tag + newline for tag in tags)))
    updated = raw
    for offset, addition in sorted(insertions, reverse=True):
        updated = updated[:offset] + addition + updated[offset:]
    if insertions:
        sections = engineering_sections(updated)
        if any(not set(DRAWIO_DESKTOP_IDS).issubset(section['entries']) for section in sections):
            raise RuntimeError('Could not verify launcher placement. No menu changes.')
    return updated


def integrate_engineering_menu(data_home, plan):
    home = Path.home()
    config = Path(os.environ.get('XDG_CONFIG_HOME') or home / '.config')
    state = Path(os.environ.get('XDG_STATE_HOME') or home / '.local/state')
    if not config.is_absolute() or not state.is_absolute():
        raise RuntimeError('XDG config and state paths must be absolute')
    menu = config / 'menus' / 'applications-kmenuedit.menu'
    if menu.is_symlink() or not menu.is_file():
        raise RuntimeError(f'Existing KMenuEdit menu not found: {menu}')
    for entry in DRAWIO_DESKTOP_IDS:
        path = data_home / 'flatpak/exports/share/applications' / entry
        if not path.is_file():
            raise RuntimeError(f'Flatpak launcher missing: {entry}; install draw.io first.')
    raw = menu.read_bytes()
    updated = patch_engineering_menu(raw)
    if raw == updated:
        print('[OK] draw.io is already in Engineering.')
        return
    if plan:
        print('[PLAN] Add only draw.io to the existing Engineering menu.')
        return
    stamp = datetime.now().strftime('%Y%m%d-%H%M%S-%f')
    backup = state / 'kubuntu-config' / f'engineering-menu-before-{stamp}' / menu.name
    backup.parent.mkdir(parents=True, exist_ok=False)
    with backup.open('xb') as out:
        out.write(raw)
    backup.chmod(0o600)
    with tempfile.TemporaryDirectory(prefix='.engineering-', dir=menu.parent) as staging:
        target = Path(staging) / menu.name
        target.write_bytes(updated)
        target.chmod(stat.S_IMODE(menu.stat().st_mode))
        if menu.is_symlink() or menu.read_bytes() != raw:
            raise RuntimeError('KMenuEdit changed while preparing the edit; no menu changes.')
        target.replace(menu)
    print(f'[BACKUP] {backup}')
    print('[OK] draw.io added to the existing Engineering menu.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_mutually_exclusive_group(required=True)
    actions.add_argument('--check', action='store_true', help='preview without writing')
    actions.add_argument('--install', action='store_true', help='back up and update the existing menu')
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.exit(2, '[FAIL] Run as your normal desktop user, not with sudo.\n')
    data_home = Path(os.environ.get('XDG_DATA_HOME') or Path.home() / '.local/share')
    if not data_home.is_absolute():
        parser.exit(2, '[FAIL] XDG_DATA_HOME must be absolute.\n')
    try:
        integrate_engineering_menu(data_home, args.check)
    except (OSError, RuntimeError, ValueError) as error:
        parser.exit(1, f'[FAIL] {error}\n')


if __name__ == '__main__':
    main()
