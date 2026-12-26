import 'dart:async';

import 'package:live_media/live_media.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_room_binding.dart';

/// Derives a non-dismissible guardrail banner from [snapshot] when translation is ON.
GuardBannerModel? deriveTranslationGuardBanner(TranslationRuntimeSnapshot snapshot, {required bool enabled}) {
  if (!enabled) return null;
  return switch (snapshot.reason) {
    TranslationStateReason.recordPreempted => const GuardBannerModel(
      kind: GuardBannerKind.recordingPreempted,
      title: '录制优先，实时语音已让渡',
      message: '当前存在进行中的直播录制任务，录制结束后将自动恢复实时翻译。',
      actionLabel: '知道了',
    ),
    TranslationStateReason.budgetExhausted => const GuardBannerModel(
      kind: GuardBannerKind.budgetExhausted,
      title: '已触发翻译预算上限',
      message: '本场或今日云端估算费用已达上限，已自动熔断后续计费请求。',
      actionLabel: '调整预算',
    ),
    TranslationStateReason.thermalOrRtf => const GuardBannerModel(
      kind: GuardBannerKind.thermalOrRtf,
      title: '设备温控或性能护栏已启动',
      message: '已自动降级离线预览译文以保护播放帧率，绝不自动切换至付费云端。',
      actionLabel: '查看状态',
    ),
    TranslationStateReason.memoryLimit => const GuardBannerModel(
      kind: GuardBannerKind.memoryDegraded,
      title: 'AI 内存超出 500 MB 护栏',
      message: '已暂停本机离线译文以保障播放稳定，绝不自动切换至付费云端。',
      actionLabel: '知道了',
    ),
    TranslationStateReason.standaloneOrCastNoAudio => const GuardBannerModel(
      kind: GuardBannerKind.playbackUnsupported,
      title: '当前播放模式无法采集音频',
      message: '投屏或独立播放窗口模式下仅支持已有文字字幕轨翻译。',
      actionLabel: '知道了',
    ),
    _ => null,
  };
}

/// Builds the configured cloud BYOK [TextTranslator] from device-local secrets.
Future<TextTranslator?> buildCloudTextTranslator({
  required CloudProviderSelection cloud,
  required TranslationSecretStore secrets,
  required TranslationHttpClient http,
}) async {
  final apiKey = await secrets.readApiKey(cloud.textProviderKey) ?? '';
  final customEndpoint = await secrets.readCustomEndpoint(cloud.textProviderKey);
  final customUri = customEndpoint == null || customEndpoint.isEmpty ? null : Uri.tryParse(customEndpoint);
  if (cloud.useDeepL) {
    if (apiKey.isEmpty) return null;
    return DeepLTextTranslator(apiKey: apiKey, customBaseUri: customUri, httpClient: http);
  }
  if (cloud.textPreset.requiresApiKey && apiKey.isEmpty) return null;
  return OpenAiCompatibleTextTranslator.fromPreset(
    cloud.textPreset,
    apiKey: apiKey,
    customBaseUri: customUri,
    model: cloud.textModel,
    sessionId: 'purelive-${cloud.textProviderKey}',
    httpClient: http,
  );
}

/// Builds the configured cloud BYOK [SpeechProvider] when credentials exist.
Future<SpeechProvider?> buildCloudSpeechProvider({
  required CloudProviderSelection cloud,
  required TranslationSecretStore secrets,
  required TranslationHttpClient http,
}) async {
  if (cloud.useDeepL || cloud.speechModel.isEmpty) return null;
  final apiKey = await secrets.readApiKey(cloud.textProviderKey) ?? '';
  if (cloud.textPreset.requiresApiKey && apiKey.isEmpty) return null;
  final customEndpoint = await secrets.readCustomEndpoint(cloud.textProviderKey);
  final baseUri = customEndpoint == null || customEndpoint.isEmpty
      ? Uri.parse(cloud.textPreset.defaultBaseUrl)
      : Uri.tryParse(customEndpoint);
  return OpenAiCompatibleSpeechProvider(
    apiKey: apiKey,
    baseUri: baseUri,
    model: cloud.speechModel,
    realtimeWsUri: cloud.realtimeWsUrl.isEmpty ? null : Uri.tryParse(cloud.realtimeWsUrl),
    requiresApiKey: cloud.textPreset.requiresApiKey,
    chunkFlushDuration: const Duration(milliseconds: 2200),
    vadAssistedFlush: true,
    httpClient: http,
  );
}

/// Builds a [CompanionTranslationClient] from device-local pairing credentials.
Future<CompanionTranslationClient?> buildCompanionClient({
  required TranslationSecretStore secrets,
  required TranslationHttpClient http,
}) async {
  final comp = await secrets.readCompanionCredentials();
  final uri = comp == null ? null : Uri.tryParse(comp.host);
  if (uri == null || !uri.hasAuthority) return null;
  return CompanionTranslationClient(
    baseUri: uri,
    pairingToken: comp!.token,
    tlsFingerprint: comp.tlsFingerprint,
    httpClient: http,
  );
}

/// Manages zero-copy passive FLV/HLS observer attachment on the active player relay.
final class RelayAudioTapBinding {
  RelayStreamObserverControl? _relay;
  FlvAudioTagTap? _flvTap;
  HlsSegmentFeed? _hlsFeed;
  HlsAudioSubscriber? _hlsSub;

  /// Attaches passive read-only FLV or HLS observer to [room]'s active relay input.
  AudioSource? attach(TranslationRoomBinding? room) {
    detach();
    final input = room?.translationMediaInput;
    if (input is! ObservableMediaInput) return null;
    final Object relayObj = input.relay;
    if (relayObj is! RelayStreamObserverControl) return null;
    _relay = relayObj;

    if (input.uri.path.toLowerCase().endsWith('.flv')) {
      final tap = FlvAudioTagTap(wrapAacWithAdts: true);
      _flvTap = tap;
      relayObj.setAudioTagObserver((tsMs, payload) {
        tap.offerAudioTag(FlvAudioTag(timestampMs: tsMs, payload: payload));
      });
      return tap;
    }

    final feed = HlsSegmentFeed();
    final sub = HlsAudioSubscriber(feed);
    _hlsFeed = feed;
    _hlsSub = sub;
    relayObj.setHlsSegmentObserver((seg) {
      final durUs = seg.durationUs > 0 ? seg.durationUs : 2000000;
      feed.publish(
        HlsSegmentRecord(
          sequence: seg.sequence,
          bytes: seg.bytes,
          mediaStartUs: MediaTimeUs(seg.sequence * durUs),
          durationUs: durUs,
          discontinuity: seg.discontinuity,
        ),
      );
    });
    return sub;
  }

  /// Detaches any active passive observer and closes tap pipelines cleanly.
  void detach() {
    _relay?.setAudioTagObserver(null);
    _relay?.setHlsSegmentObserver(null);
    _relay = null;
    final tap = _flvTap;
    final sub = _hlsSub;
    final feed = _hlsFeed;
    _flvTap = null;
    _hlsSub = null;
    _hlsFeed = null;
    if (tap != null) unawaited(tap.close());
    if (sub != null) unawaited(sub.close());
    if (feed != null) unawaited(feed.close());
  }
}
