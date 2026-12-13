"""Bind Studio boards to source without changing their design verification."""
from pathlib import Path
import json


def attach(root: Path, trace: dict, plans: dict):
    here = Path(__file__).resolve().parent
    groups = json.loads((here / 'client-links.json').read_text('utf-8'))
    by_screen = {}
    for group in groups:
        locations = []
        for label, path, anchor in group['links']:
            file = (root / path).resolve()
            if not (file.suffix == '.dart' and file.is_relative_to(root)
                    and path.startswith(('apps/client/lib/', 'packages/', 'native/astra_ui/lib/'))):
                raise ValueError('Invalid client source path ' + path)
            if not file.is_file():
                continue  # Standalone Studio without the development checkout.
            if path not in trace['renderer']:
                trace['renderer'][path] = file.read_text('utf-8')
            lines = trace['renderer'][path].splitlines()
            matches = [i for i, text in enumerate(lines, 1) if anchor in text]
            if len(matches) == 1:
                locations.append([label, path, matches[0]])
        if not locations:
            continue
        for screen in group['screens']:
            by_screen.setdefault(screen, []).append(dict(note=group['note'], locations=locations))

    # A code link explains where to look. It never updates review or device counts.
    trace['clientSources'] = {
        key: by_screen[plan['id']] for key, plan in plans.items()
        if plan['id'] in by_screen
    }
