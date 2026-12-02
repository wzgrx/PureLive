"""Runs only an explicitly opted-in disposable native public-page probe.

The subprocess's arbitrary logs are discarded. Only the probe's bounded,
structured, non-credential summary is retained. A completed harness is not
an assertion that a website supplied usable public data.
"""
import datetime
import json
import os
from pathlib import Path
import queue
import subprocess
import sys
import threading
import time


def main():
    root = Path(__file__).resolve().parents[2]
    binary = root / 'apps/pure_live/build/macos/Build/Products/Debug/PureLive.app/Contents/MacOS/PureLive'
    if sys.platform != 'darwin' or not binary.is_file():
        raise RuntimeError('Expected the task-built disposable macOS probe')
    if os.environ.get('PURELIVE_PUBLIC_GUEST_PROBE') != '1':
        raise RuntimeError('Explicit native public-probe flag required')
    out = root / 'shots/public-guest'
    out.mkdir(parents=True, exist_ok=True)
    events = queue.Queue(maxsize=256)
    records = []
    ignored = 0
    process = subprocess.Popen([str(binary)], cwd=binary.parent, env=os.environ.copy(),
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                               text=True, errors='replace')

    def consume():
        for line in process.stdout:
            # Never retain WebView, SDK, VM service or plugin diagnostics.
            if line.startswith('PUBLIC_GUEST_PROBE ') and len(line) <= 131072:
                events.put(line[len('PUBLIC_GUEST_PROBE '):])
            else:
                events.put(None)
        events.put(False)

    thread = threading.Thread(target=consume, daemon=True)
    thread.start()
    deadline = time.monotonic() + 600
    completed = False
    try:
        while time.monotonic() < deadline:
            try:
                value = events.get(timeout=1)
            except queue.Empty:
                if process.poll() is not None:
                    break
                continue
            if value is False:
                break
            if value is None:
                ignored += 1
                continue
            record = json.loads(value)
            allowed = {'site','stage','operatingSystem','accountVaultAccess','categories','items',
                       'exactSelectedDetail','qualities','kind','reason','result','physicalDevice',
                       'visible','controlsVisible','hasMore','positionMs','width','height','advanced','durationMs',
                       'operation','nativeCode','ready','decodedChats','textCharacters','stableSenders','decodedFrames'}
            stages = {'started','native-window','control','control-browser-state','ordinary-video',
                      'directory','room','failed','visible-page-control','done','product-directory','product-categories',
                      'browser-boundary','product-detail','product-native','product-seek','product-native-chat','passive-codec'}
            if (not isinstance(record, dict) or len(records) >= 32 or
                    set(record) - allowed or record.get('stage') not in stages):
                raise RuntimeError('Unexpected probe summary bounds or fields')
            records.append(record)
            print(json.dumps(record, ensure_ascii=False), flush=True)
            if record.get('stage') == 'done':
                completed = True
        code = process.poll()
        if code is None:
            code = process.wait(timeout=10)
    finally:
        if process.poll() is None:
            # This Popen owns only the exact binary launched above.
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=10)
        result = {'sourceCommit': os.environ.get('GITHUB_SHA'), 'completedHarness': completed,
                  'records': records, 'ignoredPrivateLogLines': ignored,
                  'timeUtc': datetime.datetime.now(datetime.timezone.utc).isoformat()}
        (out / 'result.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    if not completed or code != 0:
        raise RuntimeError('Native research harness did not finish cleanly')


if __name__ == '__main__':
    main()
