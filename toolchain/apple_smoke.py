"""Launch a preinstalled iOS simulator or the existing macOS release on a hosted runner."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import time
import uuid

CLIENT = Path(__file__).resolve().parents[1] / 'apps/client'
SIM_APP = CLIENT / 'build/ios/iphonesimulator/Runner.app'
MAC_APP = CLIENT / 'build/macos/Build/Products/Release/PureLive Astra.app'


def command(*args, timeout=60):
    # A simulator service can retain the output handle after simctl exits.
    # Wait on the command itself, without requiring an inherited pipe to close.
    with tempfile.TemporaryFile(mode='w+', encoding='utf-8') as output:
        subprocess.run(args, stdin=subprocess.DEVNULL, stdout=output, timeout=timeout, check=True)
        output.seek(0)
        return output.read().strip()


def sim(*args, **options):
    return command('xcrun', 'simctl', *args, **options)


def candidates(devices, family):
    # Prefer standard phones/tablets over Air phones, minis and Pro Max models.
    # Match the device type, never a user-visible name or the global "booted" alias.
    choices = []
    for runtime, entries in devices.items():
        version = re.search(r'\.iOS-(\d+(?:-\d+)*)$', runtime)
        if not version:
            continue
        for entry in entries:
            model = entry.get('deviceTypeIdentifier', '').split('.')[-1]
            if (not entry.get('isAvailable') or entry.get('state') != 'Shutdown' or
                    not model.startswith(family + '-')):
                continue
            device = str(uuid.UUID(entry['udid'])).upper()
            preferred = bool(re.fullmatch(r'iPhone-\d+|iPad-\d+.*|iPad-A\d+|iPad-Air-11-.*', model))
            choices.append((tuple(map(int, version[1].split('-'))), preferred, model, device, runtime))
    return [(model, runtime, device) for _, _, model, device, runtime in sorted(choices, reverse=True)]


def hosted():
    return (os.environ.get('GITHUB_ACTIONS') == 'true' and
            os.environ.get('ASTRA_HOST') == 'github-hosted' and
            os.environ.get('RUNNER_OS') == 'macOS')


def check_pid(pid, executable):
    # CoreSimulator processes have host PIDs. Check both PID and executable after capture.
    details = command('ps', '-p', str(pid), '-o', 'state=', '-o', 'comm=', timeout=5).split(None, 1)
    if len(details) != 2 or details[0][0] in 'ZX' or Path(details[1]).name != executable:
        raise RuntimeError(f'{executable} is no longer running')


def mobile(family, shot):
    if not hosted():
        raise RuntimeError('Simulator access requires a GitHub-hosted macOS runner')
    info = plistlib.loads((SIM_APP / 'Info.plist').read_bytes())
    bundle = info['CFBundleIdentifier']
    if bundle != 'com.mystyle.purelive.astra':
        raise ValueError('Expected standalone Debug simulator build')
    # Each job owns a disposable hosted VM. Use only a powered-off inventory
    # device of this family. Never erase or delete a simulator.
    start = time.monotonic()

    def step(action, *args, limit):
        elapsed = time.monotonic() - start
        # Leave room in the seven-minute step for liveness, shutdown and PNG checks.
        remaining = 355 - elapsed
        if remaining <= 0:
            raise TimeoutError(f'{family}: simulator budget exhausted before {action}')
        free = shutil.disk_usage(shot.parent).free / (1024 ** 3)
        print(f'{family} +{elapsed:.1f}s {action}, {free:.1f} GiB available', flush=True)
        try:
            return sim(action, *args, timeout=min(limit, remaining))
        except subprocess.TimeoutExpired as error:
            print(f'{family} {action} timed out after {error.timeout:.1f}s', flush=True)
            raise

    devices = json.loads(step('list', 'devices', 'available', '-j', limit=20))['devices']
    options = candidates(devices, family)
    if not options:
        raise RuntimeError(f'No available shut-down {family} on the hosted runner')
    # Both device families stalled installing on this image's 27.2 runtime.
    # Keep the current SDK, but exercise the base iOS 27 runtime if available.
    model, runtime, device = next((item for item in options if item[1].endswith('.iOS-27-0')), options[0])
    print(f'{family}: {model} on {runtime} ({device})', flush=True)
    try:
        step('bootstatus', device, '-b', limit=165)
        try:
            step('install', device, SIM_APP, limit=155)
        except subprocess.TimeoutExpired:
            # A timed-out client is not proof of installation. Continue only
            # for the exact build and identifier found in this simulator.
            container = Path(step('get_app_container', device, bundle, 'app', limit=12))
            installed = plistlib.loads((container / 'Info.plist').read_bytes())
            for field in ('CFBundleIdentifier', 'CFBundleVersion', 'CFBundleShortVersionString'):
                if installed.get(field) != info[field]:
                    raise
            print(f'{family}: installed build independently confirmed', flush=True)
        launched = step('launch', device, bundle, limit=30)
        pid = int(launched.rsplit(':', 1)[1].strip())
        time.sleep(12)
        check_pid(pid, info['CFBundleExecutable'])
        step('io', device, 'screenshot', shot, limit=25)
        time.sleep(2)
        check_pid(pid, info['CFBundleExecutable'])
        print(f'{family}: PID {pid} alive after screenshot', flush=True)
    finally:
        # A hung simulator must not replace the actual failure or consume the
        # next device's budget. The hosted VM is discarded after this job.
        try:
            sim('shutdown', device, timeout=20)
        except (OSError, subprocess.SubprocessError) as error:
            print(f'::warning::{family} shutdown failed ({type(error).__name__})', flush=True)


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
    if not hosted():
        parser.error('Requires an ephemeral GitHub-hosted runner')
    root = Path(os.environ['RUNNER_TEMP'])
    with tempfile.TemporaryDirectory(dir=root) as temp:
        shot = Path(temp) / (target + '.png')
        if target == 'macOS':
            desktop(shot)
        else:
            mobile(target, shot)
        command('sips', '-g', 'pixelWidth', '-g', 'pixelHeight', shot, timeout=10)
        if not shot.is_file() or shot.stat().st_size < 1024:
            raise ValueError('Missing or empty screenshot')
        output = root / 'astra-shots'
        output.mkdir(exist_ok=True)
        shot.rename(output / shot.name)


if __name__ == '__main__':
    main()
