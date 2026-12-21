"""Register this extracted copy in the current user's application menu."""
import argparse
import os
from pathlib import Path

NAME = 'com.mystyle.purelive.astra.desktop'
ROOT = Path(__file__).resolve().parent


def entry():
    template = (ROOT / 'share/applications' / NAME).read_text(encoding='utf-8')
    if any(ord(ch) < 32 for ch in str(ROOT)):
        raise ValueError('Choose a directory without control characters')
    # Exec has two levels of escaping: command argument, then key-file.
    # File arguments are a separate %F field. Do not pass them through a shell.
    # GLib checks the first executable before expanding %% field codes.
    # env changes directory without a shell and fails if the copy moved.
    exe = str(ROOT / 'astra')
    quoted = ''.join(('\\' if ch in '"$\x60\\' else '') + ch for ch in str(ROOT))
    quoted = quoted.replace('\\', '\\\\').replace('%', '%%')
    icon = str(ROOT / 'data/purelive.png').replace('\\', '\\\\')
    values = {'Exec': f'/usr/bin/env -C "{quoted}" ./astra %F', 'TryExec': exe.replace('\\', '\\\\'), 'Icon': icon}
    lines = [line for line in template.splitlines() if line.partition('=')[0] not in values]
    return '\n'.join(lines + [f'{key}={value}' for key, value in values.items()]) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['install', 'remove'])
    args = parser.parse_args()
    data = Path(os.getenv('XDG_DATA_HOME') or Path.home() / '.local/share')
    if not data.is_absolute():
        parser.error('XDG_DATA_HOME must be an absolute path')
    target = data / 'applications' / NAME
    content = entry()
    if target.is_symlink() or target.exists() and (
            not target.is_file() or target.read_text(encoding='utf-8') != content):
        parser.error(f'Keeping an existing or modified entry at {target}')
    if args.action == 'remove':
        target.unlink(missing_ok=True)
    elif not target.exists():
        if not os.access(ROOT / 'astra', os.X_OK) or not (ROOT / 'data/purelive.png').is_file():
            parser.error('Extract the complete application before installing the menu entry')
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open('x', encoding='utf-8') as output:
            output.write(content)
    print(target)


if __name__ == '__main__':
    main()
