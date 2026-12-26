# `packages/live_translate`

Pure-Dart real-time subtitle, live speech, and chat translation engine (0 ONNX / 0 bundled offline models in `PureLive Standard`).

## Responsibility

- Own core contracts (`AudioSource`, `SpeechProvider`, `TextTranslator`, `TranslationEpoch`) and live translation pipeline (`SubtitleNormalizer`, `BoundedAudioQueue`, `ZeroBloatLocalVad`, `MessageBatcher`, `TimelineMapper`, `ResourceArbiter`).
- Provide OpenAI-compatible streaming providers including **OpenCode Go (`DeepSeek 1214` / `deepseek-v4.1-flash-fast`)** with `thinking: disabled` (`reasoning_tokens = 0`), ~544 ms warm TTFT, and 1 ms LRU cache; DeepL; `PureLive Translate Companion` LAN protocol; and guarded `PureLive AI` offline catalog metadata.
- Keep all credentials isolated in `SecretStore` and strictly prevent rewriting original `LiveMessage` instances.

## Dependency Rules

- **Allowed `live_*` deps**: `live_core`, `live_net` (`tools/gate/check_deps.py`).
- **Forbidden**: Any Flutter SDK dependency or bundling ONNX / offline model weights into `PureLive Standard`.

## Core Entrypoints

- `lib/live_translate.dart` — public barrel export.
- `lib/src/contracts.dart`, `lib/src/subtitle_normalizer.dart`, `lib/src/timeline_mapper.dart`, `lib/src/resource_arbiter.dart`.
- `lib/src/providers/openai_translator.dart` & `provider_presets.dart` — OpenCode Go / DeepSeek / OpenAI / Qwen / Gemini / local LLM presets.

## Architecture & Recipe

- Full blueprint: [`docs/architecture/TRANSLATION_ARCHITECTURE.md`](../../docs/architecture/TRANSLATION_ARCHITECTURE.md)
- Provider recipe: [`docs/guides/AI_MAINTENANCE_GUIDE.md`](../../docs/guides/AI_MAINTENANCE_GUIDE.md)
