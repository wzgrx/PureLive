"""Bind Studio boards to source without changing their design verification."""
from pathlib import Path
import csv
import json


def attach(root: Path, trace: dict, plans: dict):
    here = Path(__file__).resolve().parent
    groups = json.loads((here / 'client-links.json').read_text('utf-8'))
    by_screen = {}
    for group in groups:
        locations = []
        for label, path, anchor in group['links']:
            file = (root / path).resolve()
            # Only read reviewed code locations, never sibling assets, logs or
            # machine-specific configuration. Use the resolved path for checks.
            if not file.is_relative_to(root) or file.relative_to(root).as_posix() != path:
                raise ValueError('Invalid client source path ' + path)
            allowed = {
                '.dart': ('apps/client/lib/', 'packages/', 'native/astra_ui/lib/'),
                '.kt': ('apps/client/android/app/src/main/kotlin/com/mystyle/purelive/astra/',),
                '.swift': ('apps/client/ios/Runner/', 'apps/client/macos/Runner/'),
                '.m': ('apps/client/ios/Runner/',),
                '.cpp': ('apps/client/windows/runner/',),
                '.cc': ('apps/client/linux/runner/',),
                '.iss': ('apps/client/windows/packaging/',),
                '.isl': ('apps/client/windows/packaging/',),
            }
            # Only include the reviewed client projections as source text.
            # Never walk the asset folder or run visitor code inside Studio.
            projected = {
                'apps/client/android/app/src/main/AndroidManifest.xml',
                'apps/client/android/app/src/main/res/drawable/astra_window_resize.xml',
                'apps/client/android/app/build.gradle.kts',
                'apps/client/android/app/src/main/java/com/alexmercerind/mediakitandroidhelper/MediaKitAndroidHelper.java',
                'apps/client/assets/licenses/android-streams.txt',
                'apps/client/ios/Runner/Info.plist',
                'apps/client/ios/Share/Info.plist',
                'apps/client/ios/Share/SharedRoomInbox.swift',
                'apps/client/ios/Share/ShareViewController.swift',
                'apps/client/macos/Runner/Info.plist',
                'apps/client/linux/purelive-astra.desktop',
                'apps/client/windows/runner/flutter_window.h',
                'apps/client/windows/video/media_kit_video_plugin.cc',
                'apps/client/windows/video/video_output_manager.cc',
            'apps/client/windows/video/video_output_manager.h',
            'apps/client/linux/CMakeLists.txt',
                'apps/client/windows/video/astra_video.cmake',
                'apps/client/assets/remote.html', 'apps/client/assets/guest/xhs.js',
                'apps/client/assets/guest/room_text.js', 'apps/client/assets/guest/public_videos.js',
                'apps/client/assets/guest/tiktok_live.js', 'apps/client/assets/guest/baidu_live.js',
            }
            if path not in projected and not path.startswith(allowed.get(file.suffix, ())):
                raise ValueError('Unexpected client source type ' + path)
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

    # Keep the original provider inventory intact. A standalone export can
    # omit this local development ledger without fabricating current status.
    ledger = root / 'governance' / 'sources.csv'
    progress = {}
    if ledger.is_file() and ledger.resolve().is_relative_to(root):
        with ledger.open(encoding='utf-8-sig', newline='') as stream:
            for record in csv.DictReader(stream):
                source = record['source_id']
                mapped = by_screen.get('site.' + source, [])
                locations = [item for group in mapped for item in group['locations']]
                playback = next((item for item in locations if item[0] == '直播来源'), None)
                chat = next((item for item in locations if item[0] == '弹幕与消息'), None)
                progress[source] = dict(status=record['status'], note=record['acceptance'],
                                        playback=playback, chat=chat)
    trace['sourceProgress'] = progress

    # A code link explains where to look. It never updates review or device counts.
    trace['clientSources'] = {
        key: by_screen[plan['id']] for key, plan in plans.items()
        if plan['id'] in by_screen
    }
