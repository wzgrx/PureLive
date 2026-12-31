# PureLive Documentation Index

> Single entry point for human contributors and AI assistants. Maintained by `wzgrx`, **Google Neon**, and **GPT 6.3 Astra** (welcoming DeepSeek, Qwen, Gemini, Codex, etc.).

## Architecture

| Document | Purpose |
|---|---|
| [ARCHITECTURE.md](architecture/ARCHITECTURE.md) | Layered workspace architecture, dependency DAG, end-to-end data flows, and core entrypoints |
| [DESIGN_PILLARS.md](architecture/DESIGN_PILLARS.md) | Core UI/UX design pillars, 120Hz budget, Forced-Dark rules, 2x typography, and video redlines |
| [TRANSLATION_ARCHITECTURE.md](architecture/TRANSLATION_ARCHITECTURE.md) | Real-time translation architecture (Standard 0-ONNX, PureLive AI offline track, Companion, 4 time domains, WebDAV isolation, atomic SRT) |
| [PROXY_SUBSCRIPTION_ARCHITECTURE.md](architecture/PROXY_SUBSCRIPTION_ARCHITECTURE.md) | Proxy subscription import (v2ray/Clash/sing-box/SIP008), zero-VpnService loopback core, and live-stream-aware auto-best-node routing |
| [MODULE_MAP.md](architecture/MODULE_MAP.md) | Directory-to-file repository map for one-hop code lookup |

## Guides

| Document | Purpose |
|---|---|
| [AI_MAINTENANCE_GUIDE.md](guides/AI_MAINTENANCE_GUIDE.md) | Foolproof maintenance manual & 4 exact recipes (`ADD_NEW_PLATFORM`, `ADD_NEW_SETTING`, `ADD_NEW_UI_TRAY`, `ADD_NEW_TRANSLATION_PROVIDER`) |
| [ISSUE_PR_TRIAGE_PLAYBOOK.md](guides/ISSUE_PR_TRIAGE_PLAYBOOK.md) | Full Issue 5-verdict triage state machine, 4-step bug forensics & anti-blind-fix evidence gate, 5-gate feature rubric, 6-gate PR review SOP, and reply templates |
| [DEVELOPMENT.md](guides/DEVELOPMENT.md) | Local setup, toolchain versions (`toolchain.env`), single-package tests, and gate workflow |
| [RELEASE_PROCESS.md](guides/RELEASE_PROCESS.md) | Multi-platform build, device verification, checksum generation, and GitHub Release process |
| [EXHAUSTIVE_REAL_QA_PROTOCOL.md](testing/EXHAUSTIVE_REAL_QA_PROTOCOL.md) | Weak-model-proof exhaustive combinatorial QA protocol (12-factor IPOG-C covering array, hard numeric gates & tamper-evident receipt verifier) |

## Package AI Navigation Cards

Read the target package's `README.md` before editing any code inside it:

- App shell: [`apps/pure_live/README.md`](../apps/pure_live/README.md)
- Core & network: [`packages/live_core/README.md`](../packages/live_core/README.md), [`packages/live_net/README.md`](../packages/live_net/README.md)
- Real-time chat & playback: [`packages/live_danmaku/README.md`](../packages/live_danmaku/README.md), [`packages/live_media/README.md`](../packages/live_media/README.md), [`packages/live_player/README.md`](../packages/live_player/README.md)
- Recording, IPTV, VOD & casting: [`packages/live_record/README.md`](../packages/live_record/README.md), [`packages/live_iptv/README.md`](../packages/live_iptv/README.md), [`packages/live_vod/README.md`](../packages/live_vod/README.md), [`packages/live_cast/README.md`](../packages/live_cast/README.md)
- Persistence & design system: [`packages/live_store/README.md`](../packages/live_store/README.md), [`packages/live_ui/README.md`](../packages/live_ui/README.md)
- Real-time translation & smart proxy: [`packages/live_translate/README.md`](../packages/live_translate/README.md), [`packages/live_proxy/README.md`](../packages/live_proxy/README.md)

## Governance, Media & Releases

- Repository rules & policies: [AGENTS.md](../AGENTS.md), [CONTRIBUTING.md](../CONTRIBUTING.md), [MAINTENANCE.md](../MAINTENANCE.md), [SECURITY.md](../SECURITY.md)
- Demos, screenshots & banners: `docs/media/demos/` (animated GIF & MP4 demos), `docs/media/screenshots/` (11 verified multi-client screenshots), and `docs/media/`
- Release notes & history: [docs/releases/CHANGELOG.md](releases/CHANGELOG.md), [docs/releases/6.1.0.md](releases/6.1.0.md), [docs/releases/6.0.0.md](releases/6.0.0.md)
