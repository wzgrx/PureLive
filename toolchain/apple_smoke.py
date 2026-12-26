"""Launch a fresh iOS simulator or the existing macOS release on a hosted runner."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import time
import uuid

CLIENT = Path(__file__).resolve().parents[1] / 'apps/client'
SIM_APP = CLIENT / 'build/ios/iphonesimulator/Runner.app'
MAC_APP = CLIENT / 'build/macos/Build/Products/Release/PureLive Astra.app'


def command(*args, timeout=60):
    return subprocess.check_output(args, text=True, timeout=timeout).strip()


def sim(*args, **options):
    return command('xcrun', 'simctl', *args, **options)


def candidates(devices, family):
    choices = set()
    for runtime, entries in devices.items():
        version = re.search(r'\.iOS-(\d+(?:-\d+)*)$', runtime)
        if not version:
            continue
        for entry in entries:
            model = entry.get('deviceTypeIdentifier', '')
            if entry.get('isAvailable') and model.startswith('com.apple.CoreSimulator.SimDeviceType.' + family + '-'):
                choices.add((tuple(map(int, version[1].split('-'))), runtime, model))
    return [(model, runtime) for _, runtime, model in sorted(choices, reverse=True)]


def new_simulator(family):
    # Reuse only a known-good model/runtime pair, never a configured device or its data.
    devices = json.loads(sim('list', 'devices', 'available', '-j'))['devices']
    for model, runtime in candidates(devices, family):
        try:
            device = sim('create', 'Astra-' + family, model, runtime)
        except subprocess.CalledProcessError:
            continue
        print(f'{family}: {model} on {runtime}', flush=True)
        return str(uuid.UUID(device)).upper()
    raise RuntimeError(f'No usable {family} simulator')


def check_pid(pid, executable):
    # CoreSimulator processes have host PIDs. Check both PID and executable after capture.
    details = command('ps', '-p', str(pid), '-o', 'state=', '-o', 'comm=').split(None, 1)
    if len(details) != 2 or details[0][0] in 'ZX' or Path(details[1]).name != executable:
        raise RuntimeError(f'{executable} is no longer running')


def mobile(family, shot):
    info = plistlib.loads((SIM_APP / 'Info.plist').read_bytes())
    bundle = info['CFBundleIdentifier']
    if bundle != 'com.mystyle.purelive.astra':
        raise ValueError('Expected standalone Debug simulator build')
    device = new_simulator(family)
    try:
        sim('bootstatus', device, '-b', timeout=180)
        sim('install', device, SIM_APP, timeout=90)
        launched = sim('launch', device, bundle)
        pid = int(launched.rsplit(':', 1)[1].strip())
        time.sleep(12)
        check_pid(pid, info['CFBundleExecutable'])
        sim('io', device, 'screenshot', '--display=1', shot)
        time.sleep(2)
        check_pid(pid, info['CFBundleExecutable'])
    finally:
        try:
            sim('shutdown', device)
        finally:
            sim('delete', device)


# Select the largest visible normal window belonging to this launch only.
WINDOW = """
import Foundation
import CoreGraphics
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                         kCGNullWindowID) as? [[String: Any]] ?? []
var best = 0.0
var selected = 0
for w in windows {
    guard w["kCGWindowOwnerPID"] as? Int == PID_VALUE, w["kCGWindowLayer"] as? Int == 0,
          let bounds = w["kCGWindowBounds"] as? [String: Any],
          let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double,
          let id = w["kCGWindowNumber"] as? Int, width >= 300, height >= 200 else { continue }
    if width * height > best {
        best = width * height
        selected = id
    }
}
print(selected)
"""


def desktop(shot):
    info = plistlib.loads((MAC_APP / 'Contents/Info.plist').read_bytes())
    binary = MAC_APP / 'Contents/MacOS' / info['CFBundleExecutable']
    with subprocess.Popen([binary], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as proc:
        try:
            time.sleep(10)
            if proc.poll() is not None:
                raise RuntimeError('macOS app exited during launch')
            window = int(command('xcrun', 'swift', '-e', WINDOW.replace('PID_VALUE', str(proc.pid))))
            if window <= 0 or proc.poll() is not None:
                raise RuntimeError('No visible application window')
            command('screencapture', '-x', '-o', '-l', str(window), shot)
            time.sleep(2)
            if proc.poll() is not None:
                raise RuntimeError('macOS app exited after capture')
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    proc.kill()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('target', choices=['macOS', 'iPhone', 'iPad'])
    target = parser.parse_args().target
    if os.environ.get('GITHUB_ACTIONS') != 'true' or os.environ.get('ASTRA_HOST') != 'github-hosted':
        parser.error('Requires an ephemeral GitHub-hosted runner')
    root = Path(os.environ['RUNNER_TEMP'])
    with tempfile.TemporaryDirectory(dir=root) as temp:
        shot = Path(temp) / (target + '.png')
        if target == 'macOS':
            desktop(shot)
        else:
            mobile(target, shot)
        command('sips', '-g', 'pixelWidth', '-g', 'pixelHeight', shot)
        if not shot.is_file() or shot.stat().st_size < 1024:
            raise ValueError('Missing or empty screenshot')
        output = root / 'astra-shots'
        output.mkdir(exist_ok=True)
        shot.rename(output / shot.name)


if __name__ == '__main__':
    main()
