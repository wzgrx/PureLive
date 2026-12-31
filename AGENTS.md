# PureLive AI Agent & Maintainer Guide

PureLive is a cross-platform live stream aggregator (Android Phone/Tablet/TV, Windows, Linux, macOS, iOS/iPadOS) organized as a single Dart/Flutter `pub` workspace.

- **Maintainers**: `wzgrx` (Repository Owner), **Google Neon** (Architecture, Cross-Platform UI/UX & Real-Device QA), **GPT 6.3 Astra** (Core Engineering, Concurrent Audit & Final Gate).
- **All AI models (Google Neon, GPT 6.3 Astra, DeepSeek, Qwen, Gemini, Codex, etc.) and human developers are welcome here.** Quality is judged solely by tests, architecture compliance, and gate results — never by model tier.

## 1. Mandatory 3-Step Start

1. Locate the target area in [`docs/architecture/MODULE_MAP.md`](docs/architecture/MODULE_MAP.md).
2. Read the target package's one-page navigation card (`packages/<pkg>/README.md` or `apps/pure_live/README.md`) **before editing any file**.
3. Follow [`docs/guides/AI_MAINTENANCE_GUIDE.md`](docs/guides/AI_MAINTENANCE_GUIDE.md) (Red-Black rules & exact recipes: `ADD_NEW_PLATFORM`, `ADD_NEW_SETTING`, `ADD_NEW_UI_TRAY`, `ADD_NEW_TRANSLATION_PROVIDER`).

## 2. Core Documentation Index

- Documentation home: [`docs/README.md`](docs/README.md)
- Workspace layering & data flows: [`docs/architecture/ARCHITECTURE.md`](docs/architecture/ARCHITECTURE.md)
- UI/UX design pillars (8 mandatory rules): [`docs/architecture/DESIGN_PILLARS.md`](docs/architecture/DESIGN_PILLARS.md)
- Real-time translation architecture: [`docs/architecture/TRANSLATION_ARCHITECTURE.md`](docs/architecture/TRANSLATION_ARCHITECTURE.md)
- Proxy subscription & smart routing: [`docs/architecture/PROXY_SUBSCRIPTION_ARCHITECTURE.md`](docs/architecture/PROXY_SUBSCRIPTION_ARCHITECTURE.md)
- Local development & toolchain: [`docs/guides/DEVELOPMENT.md`](docs/guides/DEVELOPMENT.md)
- Release workflow: [`docs/guides/RELEASE_PROCESS.md`](docs/guides/RELEASE_PROCESS.md)
- Issue & PR triage / review playbook: [`docs/guides/ISSUE_PR_TRIAGE_PLAYBOOK.md`](docs/guides/ISSUE_PR_TRIAGE_PLAYBOOK.md)
- Open contribution & maintenance policy: [`MAINTENANCE.md`](MAINTENANCE.md) & [`CONTRIBUTING.md`](CONTRIBUTING.md)

## 3. Hard Architecture, Code & Triage Rules

- **Fact-based, evidence-gated & anti-sycophancy Issue/PR triage**: Never blindly appease impossible, unsafe, or UI-degrading requests, and **never make speculative/blind bugfix edits when an issue's description cannot uniquely pinpoint a single root cause** (`MAINTENANCE.md`). Always run codebase state-machine forensics on reported error text/counts first, then classify explicitly as `ACCEPTED`, `SCOPED_ACCEPT`, `NEEDS_INFO` (GitHub label `需要补充信息`: state honestly what code forensics narrowed down vs. which technical branches remain ambiguous, and request the 4-piece diagnostic bundle — redacted `Debug` log exported from `设置 -> 通用与网络 -> 高级诊断 -> 日志管理`, step-by-step reproduction + platform/room ID, screenshots/screen recording, and Wi-Fi/cellular/proxy environment details), `DEFERRED`, or `DECLINED` / `REQUEST_CHANGES`. Firmly decline proposals that breach the 4-pane hardware decoder ceiling, trigger platform API rate-limit/IP-ban risks, demand unsupported OS ports lacking Flutter 3.50.4 + 6-core native FFI parity, clutter existing toolbars/overlays, bypass destructive-action confirmation, or break TV D-Pad focus.
- **Single responsibility, Issue-First & anti-monolith limits**: Keep each PR focused on **one** issue/feature (`tools/ci/check_pr_governance.py`). Non-trivial features, UI layout changes, and storage/sync protocol changes require an `ACCEPTED` / `SCOPED_ACCEPT` Issue first. Keep newly written Dart files **<= 400 lines** (`> 500` fails CI), and before adding `> 50` net lines to any existing `> 800`-line file, extract a dedicated sub-widget or helper module first (`> 50` net growth fails CI).
- **Pure-Dart boundary**: `packages/{live_net,live_core,live_danmaku,live_media,live_record,live_store,live_iptv,live_vod,live_cast,live_translate,live_proxy}` MUST NEVER import Flutter (`tools/gate/check_deps.py`).
- **Design-system isolation**: `packages/live_ui` must not depend on other `live_*` packages. App features may only import another feature's `<f>/<f>_page.dart`, and `features/*/logic/` may not import `package:flutter/material.dart` (`tools/gate/check_ui_structure.py`).
- **UI token discipline**: Never write raw `Color(0x...)`, `Colors.*`, `Icons.*`, `fontSize: <num>`, or `FontWeight.bold` in app pages/shared UI/`live_ui`. Use `live_ui` tokens, `AppIcons`, and 5 text roles (`w400`/`w600`).
- **Video surface redlines**: Never apply 3D transforms, `BackdropFilter` blur, or `ClipRRect` clipping to live video surfaces; never recreate the player on quality/line switch.
- **No ONNX in Standard**: `PureLive Standard` stays 0-ONNX / 0 bundled models; API keys, cookies, models, and caches stay isolated from WebDAV backups.
- **Localization & style**: User-facing strings go in `apps/pure_live/assets/translations/zh.json` and `en.json` (sorted keys, 4-space indent); code, comments, and commits are written in clear English; line width `120`.
- **Toolchain & manifests**: `toolchain.env` is the single toolchain source of truth (Flutter `3.50.4` / Dart `3.14.4` / JDK `27` / Gradle `9.9.4` / Kotlin `2.5.0` / Android SDK `37.2`). Never commit secrets/keystores/cookies, and do not modify `assets/version.json`, `assets/releases.json`, or app version outside a release.
- **Offline tests**: Automated tests must never access live streaming platforms; use `live_net/testing.dart` and redacted files in `fixtures/`.

## 4. Verification Before Finishing

```bash
# Fast repo hygiene + static checks
bash scripts/gate.sh --quick

# Single-package test (fastest loop)
(cd packages/<pkg> && dart test)
# or for Flutter packages:
(cd apps/pure_live && flutter test test/<target>_test.dart)

# Full workspace gate (required before pushing / PR)
bash scripts/gate.sh --all
```
