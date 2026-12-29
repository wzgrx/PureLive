"""Render selected Studio surfaces and optionally replay interactions in the same Flutter run."""
import argparse
from collections import Counter
from contextlib import contextmanager
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import NamedTemporaryFile
import time

from prepare import here, prepare


def _safe_name(value):
    if (not isinstance(value, str) or not value or value.endswith(('.', ' '))
            or '..' in value or any(c in value for c in '/\\:\0')):
        raise ValueError(f'Unsafe filename component: {value!r}')
    return value


@contextmanager
def asset_lock():
    # Flutter rewrites build/unit_test_assets even with --no-pub. Separate
    # invocations must queue. A process exiting unexpectedly releases this lock.
    lock = here / 'build' / 'studio-batch.lock'
    lock.parent.mkdir(parents=True, exist_ok=True)
    with lock.open('a+b') as handle:
        if os.name == 'nt':
            import msvcrt
            handle.seek(0)
            while True:
                try:
                    msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
                    break
                except OSError as e:
                    if e.errno not in (11, 13, 36):
                        raise
                    time.sleep(1)
        else:
            import fcntl
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        yield


def run_suites(jobs, render, paths, env):
    override = os.environ.get('FLUTTER_BIN')
    flutter = ((override and shutil.which(override))
               or shutil.which('flutter.bat') or shutil.which('flutter'))
    if not flutter:
        raise FileNotFoundError('Flutter not found. Set FLUTTER_BIN or add Flutter to PATH.')
    files = {}
    try:
        for i in range(jobs):
            entry = here / 'test' / f'batch_{os.getpid()}_{i}_test.dart'
            imports, calls = [], []
            for enabled, name, unit in [(render, 'catalog', 'catalog'), (paths, 'paths', 'area_paths')]:
                if enabled:
                    imports.append(f"import '{unit}_test.dart' as {name};")
                    calls.append(f'{name}.batch({i},{jobs});')
            code = '\n'.join([*imports, 'void main() { ' + ' '.join(calls) + ' }', ''])
            with entry.open('x', encoding='utf8') as stream:
                stream.write(code)
            files[entry] = code
        result = subprocess.run(
            [flutter, '--no-version-check', 'test', '--no-pub', '-r', 'expanded',
             '--concurrency', str(jobs), *[str(p.relative_to(here)) for p in files]],
            cwd=here, env=env,
        )
        return result.returncode
    finally:
        for path, code in files.items():
            if path.exists() and path.read_text('utf8') == code:
                path.unlink()


def collect_paths(dest, jobs, keys, errors):
    walk = dest / 'walk'
    traces = {}
    for i in range(jobs):
        part = walk / ('visits.json' if jobs == 1 else f'visits-{i}.json')
        if not part.is_file():
            continue
        rows = json.loads(part.read_text('utf8'))
        if traces.keys() & rows.keys() or rows.keys() - set(keys):
            raise ValueError('Unexpected interaction keys')
        traces.update(rows)
    for key in keys:
        _safe_name(key)
        steps = traces.get(key, {}).get('steps', [])
        if not steps or any(isinstance(s, str) and s.startswith('ERROR') for s in steps):
            errors.setdefault(key, []).append('missing or failed interaction path')
            continue
        images = [_safe_name(s) for s in steps if s not in ('tap-card', 'route.Areas')]
        if any(not (walk / key / (s + '.png')).is_file() for s in images):
            errors.setdefault(key, []).append('missing action image')
    if walk.exists():
        (walk / 'visits.json').write_text(json.dumps(traces, ensure_ascii=False), encoding='utf8')
    return len(traces), sum(len(t['steps']) for t in traces.values())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('destination', type=Path)
    parser.add_argument('-j', type=int, default=2)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--review', action='store_true',
                      help='Render originals and thumbnails, check editors and replay selected paths')
    mode.add_argument('--paths-only', action='store_true',
                      help='Replay changed interaction paths without rebuilding default frames')
    mode.add_argument('--inventory-only', action='store_true',
                      help='Lay out scenes and collect editable elements without writing PNGs')
    parser.add_argument('--scale', type=float, default=.35)
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument('--keys', type=Path)
    selection.add_argument('--extensions-only', action='store_true',
                           help='Select all extension boards and skip the base inventory')
    args = parser.parse_args()
    paths = args.review or args.paths_only
    if not 1 <= args.j <= 12 or not 0 < args.scale <= 2:
        parser.error('Expected 1–12 workers and a scale in (0, 2]')
    if paths and not (args.keys or args.extensions_only):
        parser.error('Interaction checks require --keys or --extensions-only')
    scale = 1 if args.review else 0 if args.inventory_only else args.scale
    dest = args.destination.resolve()
    dest.mkdir(parents=True, exist_ok=True)
    if paths and any(dest.iterdir()):
        parser.error('Use a fresh review directory to prevent stale evidence')
    env = {**os.environ, 'PL64_SCALE': str(scale), 'PL64_OUT': str(dest)}
    with asset_lock():
        if paths and any(dest.iterdir()):
            parser.error('Another job already wrote to this review directory')
        started = time.monotonic()
        inputs = prepare()
        boards = inputs.get('extension_boards', []) if args.extensions_only else inputs['boards']
        keys = [_safe_name(x[0]) for x in boards]
        key_file = args.keys
        if args.keys:
            selected = args.keys.read_text('utf-8-sig').splitlines()
            if not selected or len(set(selected)) != len(selected) or set(selected) - set(keys):
                parser.error('Expected unique, nonempty keys from this Studio inventory')
            keys = selected
        elif args.extensions_only:
            if not keys:
                parser.error('No extension boards available')
            with NamedTemporaryFile(dir=dest, prefix='.extensions-', suffix='.keys',
                                    mode='w', encoding='utf8', delete=False) as stream:
                key_file = Path(stream.name)
                stream.write('\n'.join(keys) + '\n')
        jobs = min(args.j, len(keys))
        try:
            if key_file:
                env['PL64_KEYS'] = str(key_file.resolve())
            if paths:
                env.update(PL64_WALK='1', PL64_PREVIEWS='1',
                           PL64_VISIT_KEYS=env['PL64_KEYS'], PL64_AREA_WALK=str(dest / 'walk'))
            status = run_suites(jobs, not args.paths_only, paths, env)
        finally:
            if args.extensions_only:
                key_file.unlink(missing_ok=True)

        events = []
        errors = {}
        if not args.paths_only:
            for i in range(jobs):
                log = dest / f'run-{i}.jsonl'
                if log.exists():
                    events.extend(json.loads(row) for row in log.read_text('utf8').splitlines())
            counts = Counter(e['key'] for e in events)
            if counts.keys() - set(keys):
                raise ValueError('Unexpected render keys')
            errors = {e['key']:e['issues'] for e in events if e['issues']}
            for key in keys:
                if counts[key] != 1:
                    errors.setdefault(key, []).append('missing or duplicate render record')
                elif not args.inventory_only and not (dest / 'frames' / (key + '.png')).is_file():
                    errors.setdefault(key, []).append('missing render')
                if args.review and not (dest / 'thumb/frames' / (key + '.png')).is_file():
                    errors.setdefault(key, []).append('missing preview')
        if args.paths_only:
            shutil.copyfile(here / 'inventory.sha256', dest / 'catalog.sha256')
        if paths:
            count, steps = collect_paths(dest, jobs, keys, errors)
            print('paths', count, 'steps', steps)
            if args.review and not errors and status == 0:
                for f in [dest / 'catalog.sha256', *dest.glob('run-*.jsonl')]:
                    shutil.copyfile(f, dest / 'thumb' / f.name)
            # A suite-level exception without a board failure needs a full replay.
            retry = list(errors) if errors or status == 0 else keys
            (dest / 'retry.keys').write_text(''.join(k + '\n' for k in retry), encoding='utf8')
        if status != 0 and not errors:
            errors['__suite__'] = [f'flutter test exited with code {status}']
        (dest / 'issues.json').write_text(json.dumps(errors, ensure_ascii=False, indent=2), encoding='utf8')
    print('rendered', len(events), 'issues', len(errors), 'seconds', round(time.monotonic()-started, 1))
    return status or int(bool(errors))


if __name__ == '__main__':
    sys.exit(main())
