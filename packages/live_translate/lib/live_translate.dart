/// Pure Dart real-time subtitle, speech/chat translation engine, providers,
/// zero-extra-connection audio pipeline, and sync isolation for Pure Live.
///
/// Ships with zero Flutter or ONNX dependencies.
library;

export 'src/audio/audio_source_resolver.dart';
export 'src/audio/bounded_audio_queue.dart';
export 'src/audio/flv_audio_tag_tap.dart';
export 'src/audio/fmp4_audio_demuxer.dart';
export 'src/audio/hls_audio_subscriber.dart';
export 'src/audio/mpeg_ts_audio_demuxer.dart';
export 'src/audio/timed_pcm_bridge.dart';
export 'src/audio/vad_policy.dart';
export 'src/audio/vod_subtitle_bridge.dart';
export 'src/audio/zero_bloat_local_vad.dart';
export 'src/contracts/audio_contracts.dart';
export 'src/contracts/provider_contracts.dart';
export 'src/contracts/recording_models.dart';
export 'src/contracts/runtime_models.dart';
export 'src/contracts/subtitle_contracts.dart';
export 'src/contracts/translation_enums_and_catalog.dart';
export 'src/contracts/translation_preferences.dart';
export 'src/contracts/translation_sync_isolation.dart';
export 'src/contracts/translation_time.dart';
export 'src/engine/asr_text_post_processor.dart';
export 'src/engine/bilingual_srt_exporter.dart';
export 'src/engine/glossary_resolver.dart';
export 'src/engine/hymt_prompt_builder.dart';
export 'src/engine/hypothesis_stabilizer.dart';
export 'src/engine/media_resource_arbiter.dart';
export 'src/engine/message_batcher.dart';
export 'src/engine/message_translation_store.dart';
export 'src/engine/multiview_lease_resolver.dart';
export 'src/engine/serial_audio_sender.dart';
export 'src/engine/silence_hallucination_gate.dart';
export 'src/engine/slang_glossary_catalog.dart';
export 'src/engine/srt_format_helpers.dart';
export 'src/engine/subtitle_normalizer.dart';
export 'src/engine/translation_budget_guard.dart';
export 'src/engine/translation_session_controller.dart';
export 'src/engine/translation_timeline.dart';
export 'src/engine/utterance_translation_cache.dart';
export 'src/offline/offline_model_manager.dart';
export 'src/providers/companion_client.dart';
export 'src/providers/deepl_translator.dart';
export 'src/providers/openai_compatible_speech.dart';
export 'src/providers/openai_compatible_translator.dart';
export 'src/providers/translation_http.dart';
export 'src/providers/translation_registry.dart';
