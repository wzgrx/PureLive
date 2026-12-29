"""PureLive workspace layering, cycle and Dart source size guard (#190)."""
import argparse
import json
from pathlib import Path
import re
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[3]
LEGACY_SIZE_ALLOWLIST = {
    "design/studio64_v2/lib/atlas.dart",
    "design/studio64_v2/lib/lab_map_view.dart",
    "design/studio64_v2/lib/live_stage.dart",
    "design/studio64_v2/lib/main.dart",
    "design/studio64_v2/lib/parity_matrix_view.dart",
    "design/studio64_v2/lib/studio_theme.dart",
    "native/astra_ui/lib/layout64/foundation/zone_engine_64.dart",
    "native/astra_ui/lib/src/archives.dart",
    "native/astra_ui/lib/src/browse.dart",
    "native/astra_ui/lib/src/danmaku.dart",
    "native/astra_ui/lib/src/following.dart",
    "native/astra_ui/lib/src/history.dart",
    "native/astra_ui/lib/src/live_caption_overlay.dart",
    "native/astra_ui/lib/src/live_room.dart",
    "native/astra_ui/lib/src/multiview.dart",
    "native/astra_ui/lib/src/peer.dart",
    "native/astra_ui/lib/src/platforms.dart",
    "native/astra_ui/lib/src/preferences.dart",
    "native/astra_ui/lib/src/room64/surface.dart",
    "native/astra_ui/lib/src/shelves.dart",
    "native/astra_ui/lib/src/stations.dart",
    "native/astra_ui/lib/src/studio64/browse_tasks.dart",
    "native/astra_ui/lib/src/studio64/channels.dart",
    "native/astra_ui/lib/src/studio64/customize.dart",
    "native/astra_ui/lib/src/studio64/device_workspace.dart",
    "native/astra_ui/lib/src/studio64/element_drag.dart",
    "native/astra_ui/lib/src/studio64/element_panel.dart",
    "native/astra_ui/lib/src/studio64/ext_blindspots_64.dart",
    "native/astra_ui/lib/src/studio64/ext_craft_motion.dart",
    "native/astra_ui/lib/src/studio64/ext_multiclient_chrome.dart",
    "native/astra_ui/lib/src/studio64/ext_platform_ecosystem.dart",
    "native/astra_ui/lib/src/studio64/ext_portrait_discussion.dart",
    "native/astra_ui/lib/src/studio64/ext_proxy_vpn.dart",
    "native/astra_ui/lib/src/studio64/ext_translation_v2.dart",
    "native/astra_ui/lib/src/studio64/ext_tv_issues.dart",
    "native/astra_ui/lib/src/studio64/framework.dart",
    "native/astra_ui/lib/src/studio64/multiview.dart",
    "native/astra_ui/lib/src/studio64/panels.dart",
    "native/astra_ui/lib/src/studio64/playback.dart",
    "native/astra_ui/lib/src/studio64/recordings.dart",
    "native/astra_ui/lib/src/studio64/replay_tools.dart",
    "native/astra_ui/lib/src/studio64/search.dart",
    "native/astra_ui/lib/src/studio64/settings_categories.dart",
    "native/astra_ui/lib/src/studio64/settings_directory.dart",
    "native/astra_ui/lib/src/studio64/task_surface.dart",
    "native/astra_ui/lib/src/studio64/television.dart",
    "native/astra_ui/lib/src/studio64/television_media.dart",
    "native/astra_ui/lib/src/studio64/television_overlays.dart",
    "native/astra_ui/lib/src/studio64/utility_media.dart",
    "native/astra_ui/lib/src/studio64/utility_preview.dart",
    "native/astra_ui/lib/src/studio64/watch_chat.dart",
    "native/astra_ui/lib/src/studio64/workspaces.dart",
    "native/astra_ui/lib/src/television.dart",
    "native/astra_ui/lib/src/theater.dart",
    "native/astra_ui/lib/src/tools.dart",
    "native/astra_ui/lib/src/translation_drawers.dart",
    "native/astra_ui/lib/src/translation_settings.dart",
    "native/astra_ui/lib/src/translation_tokens.dart",
    "native/astra_ui/lib/src/translation_tv_recording.dart",
    "native/astra_ui/lib/src/utilities.dart",
}

ALLOWED = {
    "pl_contracts": set(),
    "pl_net": {"pl_contracts"},
    "pl_storage": {"pl_contracts"},
    "pl_proxy": {"pl_contracts", "pl_net"},
    "pl_providers": {"pl_contracts", "pl_net"},
    "pl_media": {"pl_contracts", "pl_net"},
    "pl_translate": {"pl_contracts", "pl_net"},
    "pl_app_core": {
        "pl_contracts", "pl_net", "pl_storage", "pl_proxy",
        "pl_providers", "pl_media", "pl_translate",
    },
    "purelive_astra_ui": set(),
    "ort_shared": set(),
    "ort_apple": {"ort_shared"},
    "speech_standard": {"pl_contracts"},
    "speech_ai": {"pl_contracts", "ort_shared"},
    "purelive_studio64_v2": {"purelive_astra_ui"},
    "purelive_client": {
        "pl_contracts", "pl_net", "pl_storage", "pl_proxy", "pl_providers",
        "pl_media", "pl_translate", "pl_app_core", "purelive_astra_ui",
        "ort_apple", "speech_standard", "speech_ai", "singbox_loopback",
    },
}
PATHS = {
    "pl_contracts": "packages/pl_contracts",
    "pl_net": "packages/pl_net",
    "pl_storage": "packages/pl_storage",
    "pl_proxy": "packages/pl_proxy",
    "pl_providers": "packages/pl_providers",
    "pl_media": "packages/pl_media",
    "pl_translate": "packages/pl_translate",
    "pl_app_core": "packages/pl_app_core",
    "purelive_astra_ui": "native/astra_ui",
    "ort_shared": "native/ort_shared",
    "ort_apple": "native/ort_apple",
    "speech_standard": "native/speech_standard",
    "speech_ai": "native/speech_ai",
    "purelive_studio64_v2": "design/studio64_v2",
    "purelive_client": "apps/client",
}
NON_PUB_NODES = {"singbox_loopback": "native/singbox_loopback"}
_PURE_DART_UI_BAN = {"flutter", "material_ui", "dart:ui"}
FORBIDDEN_EXACT = {
    "pl_contracts": _PURE_DART_UI_BAN | {"dart:io", "dart:ffi", "dart:html", "dart:js_interop"},
    "pl_net": _PURE_DART_UI_BAN | {"rhttp"},
    "pl_storage": _PURE_DART_UI_BAN,
    "pl_proxy": _PURE_DART_UI_BAN,
    "pl_providers": _PURE_DART_UI_BAN,
    "pl_media": _PURE_DART_UI_BAN,
    "pl_translate": _PURE_DART_UI_BAN,
    "pl_app_core": _PURE_DART_UI_BAN,
    "purelive_astra_ui": {"riverpod", "sqlite3", "http", "rhttp", "dart:io"},
    "ort_shared": {"flutter"},
    "speech_standard": {"flutter", "sherpa_onnx"},
}
FORBIDDEN_PREFIXES = {
    "pl_translate": ("google_mlkit_",),
    "speech_standard": ("onnxruntime_",),
}
INTERNAL_PREFIXES = ("pl_", "ort_", "speech_", "purelive_")


def dependencies(source):
    active = False
    indent = None
    for number, raw in enumerate(source.splitlines(), 1):
        line = raw.partition("#")[0].rstrip()
        if not line:
            continue
        if not line[0].isspace():
            active = bool(re.match(r"^dependencies\s*:", line))
            indent = None
            if active:
                for name in re.findall(r"""[{,]\s*['"]?(\w+)['"]?\s*:""", line):
                    yield number, name
        elif active:
            depth = len(line) - len(line.lstrip())
            if indent is None:
                indent = depth
            match = re.match(r"""\s*['"]?(\w+)['"]?\s*:""", line)
            if match and depth == indent:
                yield number, match[1]


# Consume strings and comments as whole tokens, including multiline Dart literals.
TOKEN = re.compile(
    r"""//[^\n]*|/\*.*?\*/|''' .*? '''|\"\"\" .*? \"\"\" """
    r"""| '(?:\\.|[^'\\])*' | "(?:\\.|[^"\\])*" | \b(?:import|export|part)\b | ;""",
    re.S | re.X)


def directives(source):
    active = False
    for match in TOKEN.finditer(source):
        token = match[0]
        if token.startswith("/"):
            continue
        if token[0] in "'\"":
            if active:
                yield source.count("\n", 0, match.start()) + 1, unquote(token[1:-1])
        else:
            active = token != ";"


def cycles(graph):
    visited, stack = set(), []

    def visit(name):
        if name in stack:
            yield stack[stack.index(name):] + [name]
        elif name not in visited:
            visited.add(name)
            stack.append(name)
            for child in sorted(graph[name]):
                yield from visit(child)
            stack.pop()

    for name in graph:
        yield from visit(name)


def check_repository(repo_root: Path) -> dict:
    root = Path(repo_root).resolve()
    folders = {name: root / path for name, path in PATHS.items()}
    all_nodes = {**folders, **{k: root / v for k, v in NON_PUB_NODES.items()}}
    graph = {name: set() for name in PATHS}
    modules, violations = [], []
    scanned = 0

    def inspect_dependency(target, number):
        if target == "astra":
            target = "purelive_client"
        if not target or target == name:
            return
        if target in graph:
            graph[name].add(target)
        internal = (target in all_nodes
                    or target.startswith(INTERNAL_PREFIXES))
        banned = (target in FORBIDDEN_EXACT.get(name, ())
                  or target.startswith(FORBIDDEN_PREFIXES.get(name, ())))
        if (internal and target not in ALLOWED[name]) or banned:
            violations.append(dict(code="FORBIDDEN_DEPENDENCY", module=name, dependency=target,
                                   file=relative, line=number))

    for name, folder in folders.items():
        if not folder.is_dir():
            continue
        modules.append(name)
        manifest = folder / "pubspec.yaml"
        if manifest.is_file():
            scanned += 1
            relative = manifest.relative_to(root).as_posix()
            for number, target in dependencies(manifest.read_text(encoding="utf-8-sig")):
                inspect_dependency(target, number)
        for path in sorted((folder / "lib").rglob("*.dart")):
            scanned += 1
            relative = path.relative_to(root).as_posix()
            source = path.read_text(encoding="utf-8-sig")
            size = len(source.splitlines())
            if size > 800 and relative not in LEGACY_SIZE_ALLOWLIST:
                violations.append(dict(code="FILE_TOO_LARGE", file=relative, line=801, lines=size))
            for number, uri in directives(source):
                if uri.startswith("package:"):
                    target = uri[8:].partition("/")[0]
                elif uri.startswith("dart:"):
                    target = uri
                else:
                    resolved = (path.parent / uri).resolve()
                    target = next((k for k, base in all_nodes.items()
                                   if resolved.is_relative_to(base)), "")
                inspect_dependency(target, number)
    for cycle in cycles(graph):
        violations.append(dict(code="DEPENDENCY_CYCLE", cycle=cycle))
    return dict(ok=not violations, modules_scanned=modules, files_scanned=scanned, violations=violations)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    report = check_repository(args.root)
    print(json.dumps(report, indent=None if args.json else 2))
    return int(not report["ok"])


if __name__ == "__main__":
    raise SystemExit(main())
