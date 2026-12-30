#!/usr/bin/env python3
"""Scan Studio and client sources. Build and device history is reported separately."""

from __future__ import annotations

import argparse
import csv
import json
import os
import re
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
WIDGETS = (
    "FollowingView", "PortraitRoom64", "PureLiveAppShell64", "LiquidGlassSurface64",
    "NumberFlow64", "RecordingCenter", "PlatformStrip", "LiveDiscussionPanel", "HomeMenu",
)
WIDGET_REF = re.compile(r"\b(?:Astra)?(" + "|".join(WIDGETS) + r")\b")
UI_IMPORT = re.compile(r"""^\s*import\s+['"]package:purelive_astra_ui/""", re.M)
STUDIO_STATUS = "Studio 6.4 设计与交互已落地"
MERGE_PENDING = "client 业务层待与 master 合流"
UNVERIFIED = re.compile("待验|待测|待实测|待真机|待实机|待复验|待核对|待遥控|仍缺证据|未在|缺少")

SITE_BUCKETS = {
    "domestic": set("acfun baidulive bilibili cc douyin douyu huya inke jdlive kilakila "
                    "kuaishou kugoulive looklive missevan sixroom weibo xiaohongshu yy".split()),
    "overseas": set("17live bigo chzzk fc2live kick liveme niconico pandalive picarto "
                    "showroom soop steambroadcast tiktok twitcasting twitch youtube".split()),
    "iptv": {"iptv"},
}

# Historical topics overlap. Their counts are not additive.
DOMAINS = {
    "TV_Remote_Focus_Decode": (41, 17),
    "MultiClient_Desktop_Apple": (42, 12),
    "MultiView_PiP_Mini": (23, 6),
    "Danmaku_Chat_SC": (33, 15),
    "Translation_Captions": (4, 1),
    "Proxy_VPN_Net": (4, 1),
    "Record_Replay_Schedule": (23, 13),
    "Playback_Audio_Codec": (46, 22),
    "Browse_UI_Customize_Stats": (67, 13),
    "Sync_Backup_Update_Sign": (28, 17),
    "IPTV_EPG_RTP": (7, 2),
    "Sites_Auth_Links": (82, 24),
    "Other": (25, 27),
}


def github_census(root: Path) -> dict:
    totals, unverified = Counter(), Counter()
    with (root / "governance/feedback.csv").open(encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            topic = row["核对主题"].strip()
            totals[topic] += 1
            if UNVERIFIED.search(row["Astra 状态"]):
                unverified[topic] += 1

    census = {
        "range": "#1..#365",
        "master_release": "v6.1.1+6102", "master_commit": "413f5467c",
        "issues_total": 258, "issues_open": 0, "issues_closed": 258,
        "prs_total": 105, "prs_open": 0, "prs_merged": 103, "prs_closed_unmerged": 2,
        "domains": {name: {"issues": issues, "prs": prs}
                    for name, (issues, prs) in DOMAINS.items()},
    }
    override = os.getenv("PURELIVE_GH_CENSUS_JSON")
    if override and Path(override).is_file():
        data = json.loads(read(Path(override)))
        data = data.get("github_census", data)
        census["domains"].update(data.get("domains", {}))
        census.update({k: data[k] for k in census if k != "domains" and k in data})
    census.update(
        feedback_csv_rows=sum(totals.values()),
        feedback_csv_unverified=sum(unverified.values()),
        topic_totals=dict(totals.most_common()),
        unverified_total=sum(unverified.values()),
        unverified_topics=dict(unverified.most_common()),
    )
    return census


def historical_clusters(domains: dict) -> list:
    clusters = [
        ("tv_focus", "TV Focus & Return", "TV_Remote_Focus_Decode", "#17..#362",
         "#357 双击返回、#358 电视字号、#362 对齐与方向键及字幕焦点、PR #339 SurfaceView 底层",
         ["tv.issue362_align", "tv.issue362_dpad_guard", "tv.issue362_caption_focus",
          "tv.surfaceview_lifecycle", "proxy.tv"]),
        ("desktop_apple_linux", "Desktop/Apple/Linux Chrome", "MultiClient_Desktop_Apple", "#4..#365",
         "#102/#214 多屏同步、#238 输入法快捷键、#345/#356 壁纸与弹幕帧预算、#283 Wayland CSD、"
         "#296/#328 macOS 窗口、#359 托盘图标、#347 光标自动隐藏、#365 桌面宽屏一级菜单切换直播间",
         ["client.macos_window", "client.desktop_tray", "client.fold_ios_safe", "craft64.liquid_glass",
          "client.desktop_host_lifecycle", "system.perf_frame_budget", "system.hardware_schedule",
          "client.room_quick_switch", "translation.companion_host"]),
        ("multiview_pip", "Multi-View & PiP", "MultiView_PiP_Mini", "#21..#363",
         "#352 自动轮播、#363 多画面实时字幕、小窗翻译与跨房间租约隔离",
         ["translation.multiview_cc", "translation.multiview_lease", "client.room_quick_switch",
          "mini.translated_window", "translation.lease_isolation"]),
        ("mainline_v611", "Mainline 6.1.1", "Translation_Captions", "#361..#365",
         "实时字幕顶固预览、Companion 主机、小窗翻译与租约隔离、主线实测矩阵",
         ["translation.pinned_settings", "translation.companion_host", "mini.translated_window",
          "translation.lease_isolation", "system.v611_qa_matrix"]),
        ("live_room_controls", "Live Room Controls & Audio", "Playback_Audio_Codec", "#68..#365",
         "#207/#365 快速切换、#215 直播回看、#316/#295/#317 双指缩放与镜像吸附、#108/#349 房间音量与 150% 增益",
         ["client.room_quick_switch", "craft64.dnd_zones", "proxy.room_sheet", "translation.hud_dual",
          "room.vpn_live_slot", "system.resilience_matrix"]),
        ("replay_record", "Replay & Recording", "Record_Replay_Schedule", "#19..#360",
         "#360 录播快进锚点保护、#239 低盘熔断与异常分段重封装",
         ["system.issue361_362_update", "record.crash_remux_recovery",
          "replay.anchor_locked_seek", "system.hardware_schedule"]),
        ("danmaku_sc", "Danmaku & SuperChat", "Danmaku_Chat_SC", "#16..#356",
         "#345/#356 帧预算、#355 卡顿后弹幕重叠、历史阅读锚点与撤回审计",
         ["translation.zones4", "translation.hud_dual", "craft64.motion_physics",
          "room.zone4_tabs", "room.sc_ticker_rail", "room.discussion_filters",
          "room.read_anchor_moderation", "system.perf_frame_budget",
          "platforms.badges_ranks", "platforms.gifts_combos", "platforms.rich_formats"]),
    ]
    return [
        {"id": key, "title": title, "domain": domain, "range": span,
         "issues": domains[domain]["issues"], "prs": domains[domain]["prs"],
         "summary": summary, "boards": boards}
        for key, title, domain, span, summary, boards in clusters
    ]


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8-sig")


def match(pattern: str, source: str) -> str | None:
    found = re.search(pattern, source, re.M)
    return found[1] if found else None


LOCKED_64_ANDROID_TOOLCHAIN = {
    "compileSdk": "37.2",
    "targetSdk": 37,
    "minSdk": 26,
    "jvmTarget": 21,
    "jdk": "27 (JVM 21 target)",
    "hive_ce": "2.28.1",
    "url_launcher_android": "6.3.36",
    "ndkVersion": "30.0.16248370",
    "cmake": "4.4.5",
    "media3": "1.11.2",
    "webrtcSdk": "150.7871.10",
    "source": "blueprint64_lock",
}


def android_toolchain(client: Path, *, clean_root: bool = False) -> dict:
    gradle_path = client / "android/app/build.gradle.kts"
    if not gradle_path.is_file():
        return dict(LOCKED_64_ANDROID_TOOLCHAIN) if clean_root else {}
    gradle = read(gradle_path)
    result = {}
    for key in ("compileSdk", "targetSdk", "jvmTarget"):
        value = match(rf"^\s*{key}\s*=\s*(?:[\w.]*JVM_)?[\"']?(\d+)", gradle)
        result[key] = int(value) if value else None
    result["ndkVersion"] = match(r'^\s*ndkVersion\s*=\s*"([^"]+)"', gradle)
    result["media3"] = match(r'^\s*val\s+media3\s*=\s*"([^"]+)"', gradle)
    result["webrtcSdk"] = match(r'io\.github\.webrtc-sdk:android:([^"]+)"', gradle)
    return result


def platform_status(root: Path, version: str, tools: dict, profiles: Counter, entries: dict, *, clean_root: bool) -> list:
    tv_boards = [key for key in entries if key.startswith("tv.issue362_")]
    if clean_root:
        note = "空根重构底座阶段 · 6.4 蓝图与 Studio 交互已就绪，客户端待从零构建 [未实测]"
        return [
            {"name": "Android Phone", "status": note,
             "evidence": {"android": profiles["android"], "androidDark": profiles["androidDark"], "clean_root": True}},
            {"name": "Android Tablet/Fold", "status": note,
             "evidence": {"fold": profiles["fold"], "pad": profiles["pad"], "layout": "native/astra_ui/lib/src/layout64"}},
            {"name": "Android TV / Fire TV", "status": note,
             "evidence": {"tv": profiles["tv"], "fire": profiles["fire"], "boards": tv_boards,
                          "test": "native/astra_ui/test/television_test.dart"}},
            {"name": "iOS", "status": note, "evidence": {"ios": profiles["ios"], "clean_root": True}},
            {"name": "iPadOS", "status": note, "evidence": {"ipad": profiles["ipad"], "clean_root": True}},
            {"name": "Windows", "status": note, "evidence": {"windows": profiles["windows"], "clean_root": True}},
            {"name": "macOS", "status": note,
             "evidence": {"mac": profiles["mac"], "window": "client.macos_window" in entries, "clean_root": True}},
            {"name": "Linux", "status": note,
             "evidence": {"linux": profiles["linux"],
                          "wayland": "wayland" in entries.get("client.desktop_tray", {}).get("modes", {}),
                          "clean_root": True}},
        ]

    client = root / "apps/client"
    workflow = ".github/workflows/apple.yml"
    apple = read(root / workflow) if (root / workflow).is_file() else ""
    gradle_root = client / "android/build.gradle.kts"
    cmake = match(r'cmake\.version\s*=\s*"([^"]+)"', read(gradle_root)) if gradle_root.is_file() else None
    apk = client / "build/app/outputs/flutter-apk/PureLive-6.4.0-craft-v3-arm64.apk"
    exe = client / "build/windows/x64/runner/Release/astra.exe"
    lock_path = root / "pubspec.lock"
    lock = read(lock_path) if lock_path.is_file() else ""
    cnative = match(r'^  cnativeapi:\n(?:    .*\n)*?    version: "([^"]+)"', lock)

    def desktop_policy(os: str) -> str | None:
        cm = client / os / "CMakeLists.txt"
        return match(r"cmake_policy\(VERSION ([^)]+)\)", read(cm)) if cm.is_file() else None

    def apple_ci(os: str) -> str:
        if re.search(rf"(?:apple_build\.py|flutter build)\s+{os}\b", apple):
            return "仅确认 CI 编译流程"
        return "未找到 CI 编译入口"

    signed = apk.is_file() and apk.with_suffix(".apk.idsig").is_file()
    return [
        {"name": "Android Phone",
         "status": f"arm64 APK v3 {'已构建并签名（历史记录）' if signed else '缺少产物或签名旁证'}，手机运行 [未实测]",
         "evidence": {"apk": apk.relative_to(root).as_posix(), "apk_present": apk.is_file(),
                      "idsig_present": apk.with_suffix(".apk.idsig").is_file(),
                      "cmake": cmake, **tools}},
        {"name": "Android Tablet/Fold",
         "status": "历史记录显示 Studio 6.4 平板与折叠屏共享响应式布局已验证，折叠屏真机 [未实测]",
         "evidence": {"fold": profiles["fold"], "pad": profiles["pad"],
                      "layout": "native/astra_ui/lib/src/layout64"}},
        {"name": "Android TV / Fire TV",
         "status": "历史记录含 756+ 项 TV 测试，#362 涵盖对齐、方向键与字幕焦点，电视真机 [未实测]",
         "evidence": {"tv": profiles["tv"], "fire": profiles["fire"], "boards": tv_boards,
                      "test": "native/astra_ui/test/television_test.dart"}},
        {"name": "iOS", "status": f"{apple_ci('ios')}，设备 [未实测]",
         "evidence": {"workflow": workflow, "ios": profiles["ios"]}},
        {"name": "iPadOS", "status": f"{apple_ci('ios')}，设备 [未实测]",
         "evidence": {"workflow": workflow, "ipad": profiles["ipad"]}},
        {"name": "Windows",
         "status": ("x64 Release astra.exe 6.4.0+16401 已构建，历史启动验证正常退出 0"
                    if exe.is_file() and version == "6.4.0+16401" else "当前版本构建与启动待核验"),
         "evidence": {"exe": exe.relative_to(root).as_posix(), "exe_present": exe.is_file(),
                      "cmake_policy": desktop_policy("windows"), "cnativeapi": cnative}},
        {"name": "macOS", "status": f"{apple_ci('macos')}，#364 窗口控制，Mac 主机 [未实测]",
         "evidence": {"workflow": workflow, "mac": profiles["mac"],
                      "window": "client.macos_window" in entries}},
        {"name": "Linux", "status": "CMake 4.x 适配与 #283 Wayland CSD，Linux 主机 [未实测]",
         "evidence": {"source": "apps/client/linux/CMakeLists.txt",
                      "cmake_policy": desktop_policy("linux"),
                      "wayland": "wayland" in entries.get("client.desktop_tray", {}).get("modes", {})}},
    ]


def scan_parity(repo_root: Path | None = None) -> dict:
    root = repo_root or HERE.parents[1]
    studio = root / "design/studio64_v2"
    client = root / "apps/client"
    ui = root / "native/astra_ui"
    clean_root = not (client / "pubspec.yaml").is_file()
    if clean_root:
        studio_ver = match(r"^version:\s*([^\s#]+)", read(studio / "pubspec.yaml")) or "6.4.0"
        version = f"{studio_ver}-clean-root"
    else:
        version = match(r"^version:\s*([^\s#]+)", read(client / "pubspec.yaml"))
    tools = android_toolchain(client, clean_root=clean_root)
    base = json.loads(read(studio / "assets/catalog.json"))
    ext = json.loads(read(studio / "assets/catalog_extensions.json"))
    entries = ext["entries"]
    base_keys = {b[0] for b in base["boards"]}
    ext_keys = {b[0] for b in ext["boards"]}
    if base_keys & ext_keys or base["entries"].keys() & entries.keys():
        raise ValueError("Extension catalog collides with the base catalog")
    if len(ext_keys) != len(ext["boards"]):
        raise ValueError("Duplicate extension board key")
    profiles = Counter(key.split("--")[1] for key in base_keys | ext_keys)
    frames = {p.stem for p in (studio / "frames").glob("*.png") if p.is_file()}
    rendered_base = len(frames & base_keys)

    pres_dir = root / "packages/presentation/lib"
    app_dir = client / "lib"
    presentation = list(pres_dir.rglob("*.dart")) if pres_dir.is_dir() else []
    app = list(app_dir.rglob("*.dart")) if app_dir.is_dir() else []
    refs = Counter(dict.fromkeys(WIDGETS, 0))
    imports = 0
    for path in presentation + app:
        source = re.sub(r"/\*.*?\*/|//[^\n]*", "", read(path), flags=re.S)
        imports += len(UI_IMPORT.findall(source))
        refs.update(WIDGET_REF.findall(source))

    dart = [p.relative_to(ui / "lib") for p in (ui / "lib").rglob("*.dart")]
    studio_files = [p for p in dart if "studio64" in p.parts or p.name == "studio64.dart"]
    modules = {name: sum(name in p.parts for p in dart)
               for name in ("room64", "design64", "layout64")}
    shaders = sum(1 for _ in (ui / "shaders").rglob("*.frag"))

    by_pack = {pack["id"]: [] for pack in ext["packs"]}
    for identity, entry in entries.items():
        by_pack[entry["pack"]].append(identity)
    board_counts = Counter(key.split("--", 1)[0] for key in ext_keys)
    pack_boards = {pack: sum(board_counts[i] for i in ids) for pack, ids in by_pack.items()}
    pack_stages = {pack: sum(len(entries[i]["modes"]) for i in ids) for pack, ids in by_pack.items()}
    pack_summary = [
        {"id": p["id"], "label": p["label"], "group": p["group"],
         "identities": len(by_pack[p["id"]]), "boards": pack_boards[p["id"]]}
        for p in ext["packs"]
    ]

    prov_dir = root / "packages/providers/lib"
    provider_files = sum(p.is_file() for p in prov_dir.rglob("*.dart")) if prov_dir.is_dir() else 0
    icon_dir = root / "design/assets/platforms"
    if not icon_dir.is_dir() or not any(icon_dir.glob("*.webp")):
        icon_dir = client / "assets/platforms"
    icons = {p.stem for p in icon_dir.glob("*.webp") if p.is_file()} if icon_dir.is_dir() else set()
    sites = {key.removeprefix("site.") for key in base["entries"] if key.startswith("site.")}
    expected = set.union(*SITE_BUCKETS.values())
    matched = icons & sites & expected
    ecosystem = {
        "total_platforms": len(matched), "icon_assets": len(icons),
        "catalog_site_entries": len(sites), "provider_source_files": provider_files,
        "missing_icons": sorted(expected - icons), "missing_site_entries": sorted(expected - sites),
        "unexpected_icons": sorted(icons - expected), "unexpected_site_entries": sorted(sites - expected),
        "buckets": {name: len(ids & matched) for name, ids in SITE_BUCKETS.items()},
        "boards": by_pack["platform_ecosystem"], "board_count": pack_boards["platform_ecosystem"],
        "stage_count": pack_stages["platform_ecosystem"],
        "dimensions": [entries[i]["title"] for i in by_pack["platform_ecosystem"]],
    }
    blindspots = {
        "pack": "blindspots_64", "identities": by_pack["blindspots_64"],
        "board_count": pack_boards["blindspots_64"], "stage_count": pack_stages["blindspots_64"],
        "areas": [
            {"id": i.removeprefix("system."), "identity": i, "stages": list(entries[i]["modes"]),
             "boards": board_counts[i], "summary": entries[i]["summary"]}
            for i in by_pack["blindspots_64"]
        ],
    }
    plan_path = ui / "lib/src/room64/plan.dart"
    plan = read(plan_path) if plan_path.is_file() else ""
    discussion = {
        "pack": "portrait_discussion", "identities": by_pack["portrait_discussion"],
        "board_count": pack_boards["portrait_discussion"], "stage_count": pack_stages["portrait_discussion"],
        "vpn_tool_slot": bool(re.search(r"^\s*'vpn'\s*:\s*'[1-6]+'", plan, re.M)),
        "flags": re.findall(r"^\s*'(scTicker|filterBar|giftMerge)'\s*:\s*[01]\b", plan, re.M),
    }
    bp_packs = [p for p in ("blueprint_compliance", "blueprint_runtime", "mainline_v611") if p in by_pack]
    blueprint_cov = {
        "packs": bp_packs,
        "identities": [i for p in bp_packs for i in by_pack[p]],
        "board_count": sum(pack_boards[p] for p in bp_packs),
        "stage_count": sum(pack_stages[p] for p in bp_packs),
        "compliance_identities": by_pack.get("blueprint_compliance", []),
        "runtime_identities": by_pack.get("blueprint_runtime", []),
        "mainline_identities": by_pack.get("mainline_v611", []),
    }
    counts = {
        "presentation_files": len(presentation), "client_files": len(app),
        "providers_files": provider_files, "platform_icons": len(icons), "catalog_sites": len(sites),
        "extension_packs": len(ext["packs"]), "pack_boards": pack_boards,
        "pack_identities": {pack: len(ids) for pack, ids in by_pack.items()},
        "astra_ui_prod_files": len(dart) - len(studio_files),
        "astra_ui_studio64_files": len(studio_files),
        **{f"astra_ui_{name}_files": count for name, count in modules.items()},
        "astra_ui_extension_files": sum(p.name.startswith("ext_") for p in studio_files),
        "shaders": shaders, "widget_refs": dict(refs), "astra_ui_imports": imports,
        "base_boards": len(base_keys), "extension_boards": len(ext_keys),
        "total_boards": len(base_keys) + len(ext_keys),
        "base_identities": len(base["entries"]), "extension_identities": len(entries),
        "total_identities": len(base["entries"]) + len(entries),
        "rendered_frames": len(frames),
    }
    metrics = {
        "U": {"label": "Studio UI", "boards": counts["total_boards"],
              "identities": counts["total_identities"]},
        "V": {"label": "渲染覆盖", "rendered_frames": len(frames), "base_boards": len(base_keys),
              "rendered_base": rendered_base, "rendered_extensions": len(frames & ext_keys),
              "coverage": rendered_base / len(base_keys) if base_keys else 0},
        "D": {"label": "Design OS 6.4", "design64": modules["design64"],
              "layout64": modules["layout64"], "shaders": shaders},
        "M": {"label": "共享生产模块", "production_files": counts["astra_ui_prod_files"],
              "room64": modules["room64"]},
        "E": {"label": "扩展功能包", "packs": len(ext["packs"]),
              "identities": len(entries), "boards": len(ext_keys), "pack_summary": pack_summary},
        "R": {"label": "客户端接入", "clean_root": clean_root, "presentation_files": len(presentation),
              "client_files": len(app), "astra_ui_imports": imports, "widget_refs": dict(refs)},
        "P": {"label": "35 平台生态", "platforms": ecosystem["total_platforms"], **ecosystem["buckets"],
              "provider_files": provider_files, "identities": len(ecosystem["boards"]),
              "boards": ecosystem["board_count"]},
        "B": {"label": "边界与韧性", "areas": len(blindspots["areas"]),
              "identities": len(blindspots["identities"]), "boards": blindspots["board_count"],
              "stages": blindspots["stage_count"], "discussion_identities": len(discussion["identities"]),
              "discussion_boards": discussion["board_count"]},
    }
    issues = [
        {"id": issue, "title": title, "platforms": platforms,
         "state": "closed", "closed_at": "2026-12-30",
         "boards": [key for key, entry in entries.items() if issue in entry["issues"]],
         "studio_status": STUDIO_STATUS, "client_status": f"origin/master v6.1.1+6102 已关闭 · {status}"}
        for issue, title, platforms, status in (
            ("#361", "APK 更新签名预检", ["Android Phone", "Android TV / Fire TV"], "签名与安装待实机验收"),
            ("#362", "电视对齐、方向键、字幕焦点与更新镜像", ["Android TV / Fire TV"], "遥控器与更新待实机验收"),
            ("#363", "多画面实时翻译字幕", ["Android Tablet/Fold", "iPadOS", "Windows", "Android TV / Fire TV"], MERGE_PENDING),
            ("#364", "macOS 窗口控制与标题栏避让", ["macOS"], "CI/宿主待实机验收"),
            ("#365", "桌面宽屏一级菜单切换直播间", ["Windows", "macOS", "Linux"], "客户端接入待验收"),
        )
    ]
    features = [
        {"id": name, "title": title, "source": "origin/master", "summary": summary,
         "boards": [key for key, entry in entries.items() if entry["pack"] == pack],
         "studio_status": STUDIO_STATUS, "client_status": MERGE_PENDING}
        for name, pack, title, summary in (
            ("live_proxy", "proxy_vpn", "内置 sing-box VPN 代理",
             "内置 sing-box 环回代理 127.0.0.1，不占用 Android VpnService，三阶段探测节点。"),
            ("live_translate_v2", "translation_v2", "四区翻译与端侧引擎",
             "四区独立显示与双语翻转，支持 Hy-MT3、ML Kit、purelive_tinyasr、OpenCode Go。"),
            ("mainline_v611", "mainline_v611", "主线 v6.1.1 顶固预览 · Companion · 小窗翻译",
             "主线 6.1.1 实时字幕、Companion 主机、小窗翻译与实测矩阵。"),
        )
    ]
    census = github_census(root)
    return {
        "version": 1, "generated_by": "parity_scan.py", "clean_root": clean_root,
        "client_version": version,
        "github_census": census, "historical_clusters": historical_clusters(census["domains"]),
        "android_toolchain": tools, "counts": counts, "metrics": metrics,
        "platforms": platform_status(root, version, tools, profiles, entries, clean_root=clean_root),
        "issues": issues, "mainline_features": features,
        "ecosystem_35": ecosystem, "blindspot_coverage": blindspots,
        "portrait_discussion_coverage": discussion,
        "blueprint_coverage": blueprint_cov,
        "status_source": (
            "PureLive 6.4 空根重构底座（蓝图 + Studio 6.4 + native/astra_ui 已就绪，新客户端待从零构建）。"
            if clean_root else
            "平台历史验收、Issue 与功能状态沿用历史记录。覆盖数据来自本地源码、目录与产物扫描。"
        ),
    }


def write_parity_manifest(out_path: Path | None = None) -> dict:
    manifest = scan_parity()
    path = out_path or HERE / "assets/parity_manifest.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return manifest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=HERE / "assets/parity_manifest.json")
    args = parser.parse_args()
    result = write_parity_manifest(args.out)
    print(f"{args.out} · {result['counts']['total_boards']} boards · {result['counts']['rendered_frames']} frames")
