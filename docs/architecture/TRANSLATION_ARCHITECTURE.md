# PureLive Real-Time Translation Architecture

PureLive 6.1.1+ translates existing captions, live speech and chat. Existing subtitles and chat bypass speech recognition. The pure-Dart `packages/live_translate` package coordinates timelines and providers. The app supplies platform decoders, native inference and credentials.

## 1. Cat 1–4 translation stack

- **Speech detection and recognition** use bundled `Silero VAD v6.3` (MIT) and streaming `X-ASR 480ms` for Mandarin and English. `Paraformer` provides Mandarin fallback. `Peel Listen 1` (44/68 MB) supports English hotwords.
- **Language routing** uses `TinyLID v10` (3.7 MB) to identify 78 languages and select a recognizer. `TinyASR v10` (Apache-2.0) offers 11 language packs of 30–38 MB each through the `purelive_tinyasr` Rust FFI bridge.
- **Other recognizers** include `SenseVoice Small`, `Parakeet TDT 110M / 0.6B v3`, `Nemotron 0.6B EN` and `Dolphin Small CTC`. Optional `CT-Transformer` restores punctuation.
- **On-device translation** runs `Tencent Hy-MT3 1.8B Q4_K_M` (Apache-2.0, 102 languages) through built-in `purelive_llama` on Android ARM64, Windows x64 and Linux x64. ModelScope offers direct downloads in China. Android supports fast previews with `ML Kit`. iOS, iPadOS and macOS support native Apple Translation.
- **Desktop and cloud options** include `Hy-MT3 7B / 30B-A3B` via the built-in Desktop Companion host, local `llama-server` or Ollama. Cloud BYOK providers include OpenCode Go (`DeepSeek 1214`), OpenAI/Whisper and DeepL.

The speech path runs voice activity detection (VAD) before automatic speech recognition (ASR). Language identification (LID) selects a recognizer when automatic routing is enabled. The 78-language detector, 11 TinyASR packs and 102-language machine translation (MT) model have different coverage. Only the selected ASR pack and translation weights need to be downloaded.

## 2. Input paths and provider contracts

```mermaid
flowchart TD
    subgraph Sources["Read-Only Input Sources (Zero Playback Intrusion)"]
        S1["VodSubtitleCue / External SRT·VTT·ASS"]
        S2["libmpv stream.subtitle / sub-text"]
        S3["AudioSourceResolver<br/>(FLV audio tags / HLS subscriber / timed PCM)"]
        S4["LiveMessage Stream<br/>(Read-only tap, never mutates message)"]
    end

    subgraph Core["packages/live_translate (Pure Dart)"]
        T1["SubtitleNormalizer (Roll-up dedup & sentence segmentation)"]
        T2["BoundedAudioQueue + Silero VAD v6.3"]
        T3["SpeechProvider (LID + ASR / direct translation)"]
        T4["TextTranslator (Hy-MT3 / ML Kit / Apple / BYOK)"]
        T5["MessageBatcher (SuperChat priority / visible chat micro-batch / LRU)"]
        T6["TimelineMapper & LiveCaptionSyncScheduler (4 Time Domains)"]
        T7["MediaResourceArbiter & TranslationBudgetGuard (Playback > Record > Translate)"]
    end

    subgraph UI["Presentation & Export"]
        U1["LiveCaptionOverlay (Unified original + translated caption owner)"]
        U2["RoomMenuPanel Entry & Caption History Sub-Tray"]
        U3["ChatList / SuperChat Inline Translation Note"]
        U5["live_record Atomic Bilingual SRT (.partial -> .srt)"]
    end

    U4["Desktop Companion host"]
    S1 --> T1 --> T4 --> T6
    S2 --> T1
    S3 --> T2 --> T3
    T3 -->|"ASR text"| T4
    T3 -->|"Direct translation"| T6
    S4 --> T5 --> T4 --> U3
    T6 --> U1
    T6 --> U2
    T7 -.->|"Preemption & lifecycle"| T2
    T6 -->|"Committed cues mapped to RecordTimeUs"| U5
    T7 -.->|"Yield on record start"| U5
    T3 <-.->|"WS /v1/speech"| U4
    T4 <-.->|"POST /v1/translate"| U4
```

### Provider contracts

1. `AudioSource.open(AudioRequest)` returns a demand-driven `Stream<AudioEvent>`. A `TimedAudioFrame` carries its epoch, media start, format and discontinuity flag. `AudioGap` signals dropped audio. `close()` releases the source.
2. `SpeechProvider.open(SpeechRequest)` opens a `SpeechSession`. `SpeechCapabilities` declares codecs, sample rates and support for `streamingAsr`, `chunkedAsr` or `directTranslation`. Providers that emit native final results bypass duplicate stabilization.
3. `TextTranslator.translate(TranslationRequest)` streams `TranslationEvent` results, usage and failures. `TextCapabilities` controls batching, streaming, context and glossary support. Chat translations attach to the room and source text without mutating `LiveMessage`.

Speech and text providers expose `testConnection()` and a placement mode (`localOffline`, `companion` or `cloudByok`). The LAN Companion uses HTTPS with a pinned certificate fingerprint and a pairing key.

## 3. Four Independent Time Domains & Anti-Flicker / Hallucination Controls

### Four Time Domains

| Domain | Clock Source | Responsibility |
|---|---|---|
| `SourceTimeUs` | Original media PTS | Identifies input before player buffering or discontinuities |
| `MediaTimeUs` | Normalized playback timeline | Schedules captions across pause, rewind, seek and playback speed changes |
| `MonotonicTimeUs` | Process-wide stopwatch | Measures timeouts, retry delays and inference time |
| `RecordTimeUs` | Recording timeline | Aligns saved subtitles to the recording independently of playback seeks and pauses |

`TranslationEpoch` tracks `sessionGeneration`, `sourceGeneration`, `seekEpoch`, `audioTrackEpoch` and `providerEpoch`. A room, source, seek, audio track or provider change invalidates outstanding results from the previous epoch.

- **Caption State Machine**: `draft -> stabilized -> committed` with **<= 2 preview revisions** per utterance to prevent subtitle flicker.
- **4-Layer Silence Hallucination Gate**:
  1. Energy gate
  2. Voice activity detection
  3. Confidence and no-speech thresholds
  4. Repetition and known hallucination filters

## 4. Audio capture and resource priorities

`AudioSourceResolver` selects an available tap. FLV capture reads audio tags after `FlvSplicer`. HLS capture uses an independent `HlsWindow` cursor. Neither opens a second upstream stream. Desktop FFmpeg decodes AAC on Windows and Linux. The PCM bridge preserves timing and discontinuities.

`BoundedAudioQueue.tryOffer()` lets playback continue when a recognizer falls behind. The queue drops the oldest frames on overflow and reports the gap. `MediaResourceArbiter` prioritizes playback, then recording, then translation. A subtitle job can yield without interrupting capture.

MultiView grants one speech session to the focused audible pane and releases the old lease on focus changes. The four display zones independently control portrait speech, portrait chat/SuperChat, landscape danmaku and landscape speech. `LiveCaptionOverlay` renders original and translated captions together to avoid duplicate player subtitles.

## 5. WebDAV 7-Category Bidirectional Isolation & Atomic Recording SRT

### WebDAV 7-Category Bidirectional Isolation

WebDAV syncs follows, tags, block lists and portable preferences. Upload and restore both exclude these seven categories.

1. **Translation & AI API keys / tokens** (stored exclusively in local encrypted `SecretStore`)
2. **Offline AI model weights & runtimes** (large device-specific binaries)
3. **Subtitle & translation LRU caches** (ephemeral room/session caches)
4. **Platform authentication cookies & session secrets** (local `SecretStore` only)
5. **Diagnostic & runtime logs** (may contain session context, never synced)
6. **In-progress `.partial` recordings & temporary media segments**
7. **Device-local runtime state** (Companion LAN endpoint overrides, hardware capability probes, local thread/memory degradation flags)

### Atomic Bilingual `.srt` Export for Recording

`BilingualSrtExporter` maps segment cues to the finalized recording timeline. It checks the saved timeline and cue log before reusing them. The recording center also supports subtitle generation from a saved video. `RecordingSrtWriter` normalizes broadcast timestamps to the recording’s `00:00:00` origin.

Exports are serialized per destination. Each file is written to a temporary `.partial` file, flushed and atomically renamed after the commit guard passes. The outputs are `<name>.bilingual.srt`, `<name>.<language-tag>.srt` and `<name>.original.srt`. A failed export leaves the source recording untouched.

## 6. Platform builds and verification

| Client | 6.1.1+ build and features | Verification |
|---|---|---|
| **Android phones** | Both `arm64-v8a` and `armeabi-v7a` retain the 5.8 / 5.9 / 6.0 release signature (#361) and bundle `libpurelive_tinyasr.so` with 16 KB ELF alignment. ARM64 also includes `libpurelive_singbox.so` and `libpurelive_llama.so`. | Redmi ARM64 passed the 35-source check, 30-minute mixed soak, MultiView (#363) and Hy-MT3 ARM64 testbench. Live Bilibili speech captions measured 18 ms. TinyLID downloaded directly in China without a proxy and passed SHA-256 verification. |
| **Android tablets and foldables** | Shared Android APK | Wide-screen widget tests passed. Extended device testing is pending. |
| **Android TV** | Unified APK with D-Pad focus, layout and update mirror fixes (#362) | Automated regression tests passed. Physical TV testing is pending [未实测]. |
| **Windows x64** | Built-in `purelive_singbox.dll`, `purelive_llama.dll`, `purelive_tinyasr.dll` and FFmpeg AAC decoding. `WS_CLIPCHILDREN` and a generation-tagged startup frame fix the cold-start white window. Level-1 desktop room switcher (#365). | Windows host run verified with exit code `0`. |
| **Linux x64** | Built-in `libpurelive_singbox.so`, `libpurelive_llama.so`, `libpurelive_tinyasr.so` and FFmpeg AAC decoding | WSLg run verified with exit code `0`. |
| **macOS / iOS / iPadOS** | GitHub Actions `macos-26` (#364) builds iOS/iPadOS IPAs and a universal macOS app. The macOS packaging targets include ad-hoc signed `libpurelive_tinyasr.dylib` and `libpurelive_singbox.dylib`. | CI artifact verification and local Apple hardware tests are pending [未实测]. |
