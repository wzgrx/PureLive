# PureLive Real-Time Translation Architecture

This document summarizes the verified architecture for PureLive's real-time subtitle, chat, and voice translation system (synthesized from open-source ecosystem benchmarks and source-level verification against PureLive's vendored `media_kit`, `LoopbackRelay`, `FlvSplicer`, `live_vod`, and `FFmpegKit 9.1`).

---

## 1. Dual-Track Zero-Bloat Distribution Model

Bundling `sherpa_onnx` Flutter bindings pulls multi-ABI native ONNX runtimes into the main package regardless of whether models are downloaded on demand. PureLive therefore separates distribution into two official tracks:

| Track | Native AI Runtime | Capabilities & Target Devices | Size / RAM Budget |
|---|---|---|---|
| **PureLive Standard** | **0 ONNX / 0 bundled models** | Existing captions (`media_kit` / `VodSubtitleCue`), cloud MT/LLM/ASR providers, iOS 18+ Apple Translation, lightweight energy/native VAD, and optional LAN/desktop **`PureLive Translate Companion`** (`GET /v1/capabilities\|models\|health`, `WS /v1/speech`, `POST /v1/translate`) | Cumulative APK delta **<= 3 MiB**; disabled overhead = **0 connections / 0 FFmpeg** |
| **PureLive AI** (Parallel Mobile Full-Offline Track) | `Silero VAD` (10-20 MB) + `Streaming Zipformer INT8` (50-150 MB, RTF 0.10-0.25) + `MarianMT / Bergamot INT8` (80-200 MB) | Fully offline on-device live speech translation on **Android ARM64 6GB+ (8GB+ recommended)**; priority pairs: JA->ZH, EN->ZH, KO->ZH | Total app+AI RSS **470-950 MB** (520-1070 MB while recording); **2 threads max**; AI delta cap **<= 400 MB** (degrade > 500 MB); stop preview revisions if RTF > 0.7 for 30s |

**Explicitly avoided as mobile defaults**:
- `SenseVoice INT8` (230 MB weights expand to 570-730 MB runtime RAM + chunked latency; high-end opt-in only)
- `NLLB-200 600M` (800-1200 MB RAM + CC-BY-NC non-commercial weight license)
- `1.5B-3B` on-device LLMs (2 GB+ RAM, thermal throttling & background kills)
- `Google ML Kit` (no GMS in Mainland China + AGPL-3.0 closed-source incompatibility)

---

## 2. System Blueprint & Three-Interface Pure-Dart Core (`packages/live_translate`)

```mermaid
flowchart TD
    subgraph Sources["Read-Only Input Sources (Zero Playback Intrusion)"]
        S1["VodSubtitleCue / External SRT·VTT·ASS"]
        S2["libmpv stream.subtitle / sub-text"]
        S3["AudioSourceResolver<br/>(FlvAudioTagTap / Non-Destructive HLS / PlayerPcm)"]
        S4["LiveMessage Stream<br/>(Read-only tap, never mutates message)"]
    end

    subgraph Core["packages/live_translate (Pure Dart)"]
        T1["SubtitleNormalizer (Roll-up dedup & sentence segmentation)"]
        T2["BoundedAudioQueue (<=3s) + VAD + 4-Layer Hallucination Gate"]
        T3["SpeechProvider (StreamingASR / ChunkedASR / DirectTranslation)"]
        T4["TextTranslator + 3-5 Sentence Window + Room Glossary"]
        T5["MessageBatcher (SuperChat priority / visible chat micro-batch / LRU)"]
        T6["TimelineMapper & CaptionScheduler (4 Time Domains)"]
        T7["ResourceArbiter & BudgetGuard (Playback > Record > Translate)"]
    end

    subgraph UI["Presentation & Export"]
        U1["LiveCaptionOverlay (Unified original + translated caption owner)"]
        U2["RoomMenuPanel Entry & Caption History Sub-Tray"]
        U3["ChatList / SuperChat Inline Translation Note"]
        U4["PureLive Translate Companion (LAN / Desktop Local Server)"]
        U5["live_record Atomic Bilingual SRT (.partial -> .srt)"]
    end

    S1 --> T1 --> T4 --> T6
    S2 --> T1
    S3 --> T2 --> T3
    T3 -->|"ASR text"| T4
    T3 -->|"Direct translation"| T6
    S4 --> T5 --> T4 --> U3
    T6 --> U1
    T6 --> U2
    T7 -.->|"Preemption & lifecycle"| T2
    T7 -.->|"Yield on record start"| U5
    T3 <-.->|"WS /v1/speech"| U4
    T4 <-.->|"POST /v1/translate"| U4
```

### Minimal Three-Interface Contract

1. **`AudioSource`**: Emits `TimedAudioFrame` (carrying `TranslationEpoch`, integer microsecond `mediaStart`, `AudioFormat`, and `discontinuity`). Producers call non-blocking `tryOffer()` only; queue cap is **<= 3s** (~94 KiB at 16 kHz mono). On overflow, drop oldest frames and emit `AudioGap` — **never backpressure playback**.
2. **`SpeechProvider`**: Covers `streamingAsr`, `chunkedAsr`, and `directTranslation`. Declares `SpeechCapabilities` (supported sample rates/codecs and whether the provider produces native `final` segments so local `LocalAgreement-n` is never double-applied).
3. **`TextTranslator`**: Covers standard MT, LLM translators (with 3-5 sentence sliding context window + room glossary), and Companion/local HTTP endpoints.

---

## 3. Four Independent Time Domains & Anti-Flicker / Hallucination Controls

### Four Time Domains

| Domain | Clock Source | Responsibility |
|---|---|---|
| `SourceTime` | Original media PTS | Anchors audio taps (`FlvSplicer` / `HlsRelay` / `libmpv`) before player buffering |
| `MediaTime` | Normalized player timeline | Aligns captions under live rewind (`liveRewindEnabled`), pause, seek, and playback speed `r` via dynamic lead `L / r` and integer-microsecond `TimelineAnchor` |
| `MonotonicTime` | System monotonic clock | Drives network timeouts, retry backoff, and budget circuit breakers |
| `RecordTime` | Recording `SegmentClock` | Decouples recorded bilingual `.srt` timestamps from interactive user seeks or pauses |

- **Epoch Isolation**: Reuses `PlaybackSession.inputGeneration` + `SourceEventFence`, adding `seekEpoch`, `audioTrackEpoch`, and `providerEpoch`. Any async translation returning with a stale epoch is discarded immediately (**0 cross-room pollution**).
- **Caption State Machine**: `draft -> stabilized -> committed` with **<= 2 preview revisions** per utterance to prevent subtitle flicker.
- **4-Layer Silence Hallucination Gate**:
  1. Energy gate
  2. Silero / WebRTC VAD
  3. Model confidence & no-speech probability threshold
  4. Known hallucination blacklist & repetition detector (target: **0 false commits over 30 min silence**).

---

## 4. Phase 2A Audio Tap Spikes & Concurrency Arbitration

Never open a second upstream HTTP/FLV connection through `LoopbackRelay` (single-connection platforms kick duplicate sessions, break signatures, and cause A/V drift), and never introduce a second FFmpeg shared library alongside our self-built `FFmpegKit / FFmpeg 9.1`.

| Spike | Target | Design Constraint |
|---|---|---|
| **Spike A** | FLV `AudioTagTap` | Attach a non-blocking bounded tap *after* `FlvSplicer` output — **0 extra upstream connections** |
| **Spike B** | FFmpegKit PCM bridge | Package decoded audio as `TimedAudioFrame` (sample counter + `TimelineAnchor`); never lose PTS/discontinuity over raw TCP |
| **Spike C** | Global `ResourceArbiter` | Enforce strict priority **Playback > Recording > Translation**; starting a recording immediately preempts/yields translation FFmpeg sessions |
| **Spike D** | `libmpv` native PCM tap | Prototype post-decode PCM tap inside vendored `media_kit` as the long-term unified path for DASH, IPTV, live rewind, and VOD |

HLS capture uses a **non-destructive subscriber with an independent cursor** on `HlsWindow` so fast translation consumers never evict or perturb playback segments.

---

## 5. WebDAV 7-Category Bidirectional Isolation & Atomic Recording SRT

### WebDAV 7-Category Bidirectional Isolation

Portable user data (follows, tags, block lists, non-secret preferences) syncs over WebDAV while keeping 100% compatibility with prior PureLive backups. The following **7 categories are strictly excluded in both upload and restore directions**:

1. **Translation & AI API keys / tokens** (stored exclusively in local encrypted `SecretStore`)
2. **Offline AI model weights & runtimes** (large device-specific binaries)
3. **Subtitle & translation LRU caches** (ephemeral room/session caches)
4. **Platform authentication cookies & session secrets** (local `SecretStore` only)
5. **Diagnostic & runtime logs** (may contain session context, never synced)
6. **In-progress `.partial` recordings & temporary media segments**
7. **Device-local runtime state** (Companion LAN endpoint overrides, hardware capability probes, local thread/memory degradation flags)

### Atomic Bilingual `.srt` Export for Recording

- Decoupled completely from live playback `position` (which breaks on pause, rewind, or segment renewal).
- **Stage 1**: Post-process finalized recording MP4 into bilingual `.srt`.
- **Stage 2**: Real-time caption log anchored on recording `SegmentClock`.
- **Atomicity**: Every `.srt` write targets `<recording>.srt.partial` first, flushes, validates timestamps, and atomically renames to `<recording>.srt`. Translation errors must yield **0 recording failures**.

---

## 6. Phased Delivery Gates & MultiView / UI Boundaries

- **MultiView**: At most **1 active voice translation session** globally, bound to the focused/unmuted pane; switching focus releases the prior session automatically.
- **UI Restraint**: Zero new top-level settings entries (nest under existing `4 groups x 12 entries`); live room controls enter via `RoomMenuPanel` and custom quick slots; `LiveCaptionOverlay` takes unified ownership of original + translated subtitles so `media_kit_video`'s `SubtitleView` never double-draws.

| Phase | Deliverables | Hard Exit Gates |
|---|---|---|
| **Phase 1** | `packages/live_translate` core, `live_player` subtitle wrapper, `VodSubtitleCue` reuse, `SubtitleNormalizer`, first `TextTranslator`, SC/visible chat batching, `LiveCaptionOverlay`, WebDAV 7-category isolation | Off overhead = `0`; local subtitle P95 `< 30ms`; CPU delta `<= 3%`; RSS `<= 20 MiB`; APK delta `<= 1 MiB`; cross-room pollution `0` |
| **Phase 2A** | Spikes A, B, C, D | Spikes A/B/C unlock Phase 2B; Spike D governs Phase 3 unified tap |
| **Phase 2B** | `AudioSourceResolver`, FLV/HLS taps, `TimedAudioFrame`, VAD + 4-layer hallucination gate, `SpeechProvider`s, MultiView single-session binding, budget circuit breaker | First draft P50 `<= 800ms`; final P50 `<= 1.8s`; 30m silence false commits `0`; 8h soak / 100 room switches leak-free; dropped frame delta `<= 0.5%` |
| **Phase 3** | `libmpv` native PCM tap, `PureLive Translate Companion`, `PureLive AI` offline track, finalized MP4 + `SegmentClock` atomic `.partial` bilingual `.srt`, TV low-power mode | Standard APK delta `<= 3 MiB` (`0` ONNX); native tap CPU `<= 5%`, RSS `<= 10 MiB`; offline RTF `<= 0.7`; SRT alignment P95 `<= 300ms`; record failure from translation `0` |
