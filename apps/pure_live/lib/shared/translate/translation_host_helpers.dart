import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_media/live_media.dart';
import 'package:live_store/live_store.dart' show SealedTranslationSecretStore;
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_room_binding.dart';

/// Derives a non-dismissible guardrail banner from [snapshot] when translation is ON.
GuardBannerModel? deriveTranslationGuardBanner(TranslationRuntimeSnapshot snapshot, {required bool enabled}) {
  if (!enabled) return null;
  return switch (snapshot.reason) {
    // Leave decoder status to TranslationEngineStatusStrip.
    TranslationStateReason.hwDecodeProbing || TranslationStateReason.softwareVideoDecode => null,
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
      title: 'AI 内存超出设备安全护栏',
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
    return DeepLTextTranslator(
      apiKey: apiKey,
      customBaseUri: customUri,
      httpClient: http,
      modelType: cloud.deepLModelType,
      glossaryId: cloud.deepLGlossaryId,
    );
  }
  if (cloud.textPreset.requiresApiKey && apiKey.isEmpty) return null;
  return OpenAiCompatibleTextTranslator.fromPreset(
    cloud.textPreset,
    modeOverride: TranslationMode.cloudByok,
    apiKey: apiKey,
    customBaseUri: customUri,
    model: cloud.textModel,
    plainTextMtMode: cloud.plainTextMtMode,
    sessionId: 'purelive-${cloud.textProviderKey}',
    httpClient: http,
  );
}

/// The sealed store accepts dots but excludes colons from provider identifiers.
String speechSecretKey(CloudProviderSelection cloud, TranslationSecretStore secrets) =>
    secrets is SealedTranslationSecretStore ? cloud.speechProviderKey.replaceFirst(':', '.') : cloud.speechProviderKey;

/// Builds the configured cloud BYOK [SpeechProvider] when credentials exist.
Future<SpeechProvider?> buildCloudSpeechProvider({
  required CloudProviderSelection cloud,
  required TranslationSecretStore secrets,
  required TranslationHttpClient http,
}) async {
  final preset = cloud.speechPreset;
  final inherit = preset == CloudSpeechPreset.inheritTextProvider;
  if (inherit && (cloud.useDeepL || cloud.speechModel.isEmpty)) return null;
  final key = speechSecretKey(cloud, secrets);
  final apiKey = await secrets.readApiKey(key) ?? '';
  final requiresApiKey = inherit ? cloud.textPreset.requiresApiKey : preset.requiresApiKey;
  if (requiresApiKey && apiKey.isEmpty) return null;
  final customEndpoint = await secrets.readCustomEndpoint(key) ?? '';
  final defaultUrl = inherit ? cloud.textPreset.defaultBaseUrl : preset.defaultBaseUrl;
  final baseUri = Uri.tryParse(customEndpoint.isEmpty ? defaultUrl : customEndpoint);
  if (baseUri == null || !baseUri.hasScheme || !baseUri.hasAuthority || baseUri.host.isEmpty) return null;
  final wsUrl = cloud.realtimeWsUrl.trim();
  final ws = Uri.tryParse(wsUrl);
  if (wsUrl.isNotEmpty && (ws == null || ws.host.isEmpty || (ws.scheme != 'ws' && ws.scheme != 'wss'))) return null;
  return OpenAiCompatibleSpeechProvider(
    id: inherit ? 'openai_speech' : 'cloud-speech:${preset.id}',
    displayName: inherit ? 'OpenAI 兼容语音识别' : preset.displayName,
    apiKey: apiKey,
    baseUri: baseUri,
    model: inherit ? cloud.speechModel : cloud.effectiveSpeechModel,
    realtimeWsUri: wsUrl.isEmpty ? null : ws,
    realtimeProtocol: switch (preset) {
      CloudSpeechPreset.dashscopeQwenRealtime => RealtimeSpeechProtocol.dashscopeQwenRealtime,
      CloudSpeechPreset.deepgramNova3 => RealtimeSpeechProtocol.deepgramNova3,
      _ => RealtimeSpeechProtocol.openaiRealtime,
    },
    requiresApiKey: requiresApiKey,
    wireProtocol: preset.wireProtocol,
    centsPerMinute: preset.centsPerMinute,
    chunkFlushDuration: const Duration(milliseconds: 2200),
    vadAssistedFlush: true,
    httpClient: http,
  );
}

/// Checks candidate credentials without writing to the device vault.
Future<ProviderHealthResult> probeCompanionCredentials({
  required String host,
  required String token,
  String tlsFingerprint = '',
  TranslationHttpClient? Function(String)? resolveHttp,
}) async {
  try {
    return await _candidateClient(host, token, tlsFingerprint, resolveHttp).testConnection();
  } on TranslationError catch (e) {
    return ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: e.message, errorKind: e.kind);
  }
}

/// Exchanges a single-use code without reading or replacing the current token.
Future<({String token, String tlsFingerprint})> exchangeCompanionPairingCode({
  required String host,
  required String pairingCode,
  String tlsFingerprint = '',
  TranslationHttpClient? Function(String)? resolveHttp,
}) async {
  final client = _candidateClient(host, '', tlsFingerprint, resolveHttp);
  return await client.exchangePairingCode(pairingCode: pairingCode);
}

CompanionTranslationClient _candidateClient(
  String host,
  String token,
  String fingerprint,
  TranslationHttpClient? Function(String)? resolveHttp,
) {
  final uri = Uri.tryParse(host.trim());
  final fp = normalizeTlsFingerprint(fingerprint);
  if (uri == null || uri.host.isEmpty || (uri.scheme != 'http' && uri.scheme != 'https')) {
    throw const TranslationError(TranslationErrorKind.protocol, '请先填写有效的 Companion 地址');
  }
  if (fingerprint.trim().isNotEmpty && !RegExp(r'^[0-9a-f]{64}$').hasMatch(fp)) {
    throw const TranslationError(TranslationErrorKind.protocol, 'TLS 指纹格式无效');
  }
  final http = resolveHttp?.call(fp);
  if (resolveHttp != null && http == null) {
    throw const TranslationError(TranslationErrorKind.protocol, '翻译宿主已释放');
  }
  return CompanionTranslationClient(baseUri: uri, pairingToken: token.trim(), tlsFingerprint: fp, httpClient: http);
}

/// Builds a [CompanionTranslationClient] from device-local pairing credentials.
///
/// When [resolveHttp] is supplied, it supplies a peer-certificate-pinned HTTP
/// client whenever `tlsFingerprint` is configured (falling back to [http] only
/// when no pinned factory is passed and no TLS fingerprint is configured).
Future<CompanionTranslationClient?> buildCompanionClient({
  required TranslationSecretStore secrets,
  TranslationHttpClient? http,
  TranslationHttpClient? Function(String tlsFingerprint)? resolveHttp,
}) async {
  final comp = await secrets.readCompanionCredentials();
  final uri = comp == null ? null : Uri.tryParse(comp.host);
  if (uri == null || !uri.hasAuthority) return null;
  final fp = comp!.tlsFingerprint.trim();
  final TranslationHttpClient? effectiveHttp;
  if (resolveHttp != null) {
    effectiveHttp = resolveHttp(fp);
    if (effectiveHttp == null) return null;
  } else {
    effectiveHttp =
        fp.isNotEmpty &&
            http is IoTranslationHttpClient &&
            normalizeTlsFingerprint(http.expectedTlsFingerprint ?? '') != normalizeTlsFingerprint(fp)
        ? null
        : http;
  }
  return CompanionTranslationClient(
    baseUri: uri,
    pairingToken: comp.token,
    tlsFingerprint: comp.tlsFingerprint,
    httpClient: effectiveHttp,
  );
}

/// Manages zero-copy passive FLV/HLS observer attachment on the active player relay.
///
/// Maps both LL-HLS partial segments and full segments into a single strictly monotonic
/// feed sequence space (with deduplication and post-admission parent tracking) so
/// mixed part/segment numbering never causes false gaps, false resets, or lost parents.
final class RelayAudioTapBinding {
  RelayStreamObserverControl? _relay;
  Object? _boundInput;
  bool _boundRawFlvAac = false;
  FlvAudioTagTap? _flvTap;
  HlsSegmentFeed? _hlsFeed;
  HlsAudioSubscriber? _hlsSub;
  int _hlsCumulativeUs = 0;
  int _hlsFeedSeq = 0;
  void Function({
    required int bytes,
    required int elapsedMs,
    DateTime? downloadStartedAt,
    DateTime? downloadCompletedAt,
    int? downloadRouteEpoch,
    String? sampleKey,
  })?
  _onSegmentThroughput;

  /// Currently attached audio source, if any.
  AudioSource? get currentAudioSource => _flvTap ?? _hlsSub;

  /// Whether [input] is already bound to an active observer.
  bool isAttachedTo(Object? input) => input != null && identical(_boundInput, input) && currentAudioSource != null;

  /// Attaches passive read-only FLV or HLS observer to [room]'s active relay input.
  ///
  /// When [preferRawFlvAac] is true (e.g. Android native `MediaCodec` offline ASR),
  /// raw AAC frames + full AudioSpecificConfig (`csd-0`) are passed without ADTS 2-bit
  /// profile truncation so explicit HE-AAC / HE-AACv2 (AOT 5 / 29) decode accurately.
  AudioSource? attach(
    TranslationRoomBinding? room, {
    bool preferRawFlvAac = false,
    void Function({
      required int bytes,
      required int elapsedMs,
      DateTime? downloadStartedAt,
      DateTime? downloadCompletedAt,
      int? downloadRouteEpoch,
      String? sampleKey,
    })?
    onSegmentThroughput,
  }) {
    _onSegmentThroughput = onSegmentThroughput;
    final input = room?.translationMediaInput;
    if (input != null &&
        identical(_boundInput, input) &&
        _boundRawFlvAac == preferRawFlvAac &&
        currentAudioSource != null) {
      return currentAudioSource;
    }
    detach();
    _onSegmentThroughput = onSegmentThroughput;
    if (input is! ObservableMediaInput) return null;
    final Object relayObj = input.relay;
    if (relayObj is! RelayStreamObserverControl) return null;
    _relay = relayObj;
    _boundInput = input;
    _boundRawFlvAac = preferRawFlvAac;

    if (input.uri.path.toLowerCase().endsWith('.flv')) {
      final tap = FlvAudioTagTap(wrapAacWithAdts: !preferRawFlvAac);
      _flvTap = tap;
      relayObj.setAudioTagObserver((tsMs, payload) {
        tap.offerAudioTag(FlvAudioTag(timestampMs: tsMs, payload: payload));
      });
      return tap;
    }

    _hlsCumulativeUs = 0;
    _hlsFeedSeq = 0;
    final partDurationByParent = <String, int>{};
    final partStartUsByParent = <String, int>{};
    final contiguousPartUsByParent = <String, int>{};
    final nextExpectedPartSeqByParent = <String, int>{};
    final bufferedOutOfOrderPartsByParent = <String, Map<int, HlsObservedSegment>>{};
    final completedParents = <String>{};
    final seenSegmentKeysByRendition = <String, Set<String>>{};
    final seenThroughputKeys = <String>{};
    final knownAudioMapUris = <String>{};
    final knownNonAudioMapUris = <String>{};
    final nonAudioPlaylistKeys = <String>{};
    final audioPlaylistKeys = <String>{};
    final activeAudioMapByRendition = <String, String>{};
    final initEpochByUri = <String, int>{};
    var nextInitEpoch = 0;
    final preRewindBlockedByRendition = <String, ({int minSeq, int maxSeq})>{};
    final pendingPreRewindJumpByRendition = <String, List<({HlsObservedSegment seg, int seq, int partIdx})>>{};
    final pendingByInitUri = <String, List<({HlsObservedSegment seg, int observedAtSeq})>>{};
    final lastUpstreamSeqByRendition = <String, int>{};
    String? lastInitUri;
    Uint8List? lastInitBytes;
    var pendingTimelineDiscontinuity = false;

    void boundSet(Set<String> s, int maxLen) {
      while (s.length > maxLen) {
        s.remove(s.first);
      }
    }

    bool bytesEqual(Uint8List? a, Uint8List b) {
      if (a == null || a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }

    void reportThroughputOnce(HlsObservedSegment seg, String dedupKey) {
      if (seg.downloadDurationMs > 0 && seg.bytes.isNotEmpty && seenThroughputKeys.add(dedupKey)) {
        boundSet(seenThroughputKeys, 256);
        _onSegmentThroughput?.call(
          bytes: seg.bytes.length,
          elapsedMs: seg.downloadDurationMs,
          downloadStartedAt: seg.downloadStartedAt,
          downloadCompletedAt: seg.downloadCompletedAt,
          downloadRouteEpoch: seg.downloadRouteEpoch,
          sampleKey: dedupKey,
        );
      }
    }

    String renditionKeyFor(HlsObservedSegment seg) {
      final pKey = seg.playlistKey;
      if (pKey != null && pKey.isNotEmpty) return 'pl:$pKey';
      if (seg.initUri != null) return 'map:${seg.initUri}';
      final path = seg.uri.path;
      final slash = path.lastIndexOf('/');
      final dir = slash >= 0 ? path.substring(0, slash + 1) : '';
      final file = slash >= 0 ? path.substring(slash + 1) : path;
      // Strip extension and trailing numeric sequence/part tokens so `/live/video100.m4s`
      // and `/live/audio100.m4s` stay isolated while `/live/audio100.2.m4s` shares `/live/audio`.
      final noExt = file.replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,6}$'), '');
      final stem = noExt.replaceFirst(RegExp(r'(?:[._-]?(?:part|p)?\d+)+$', caseSensitive: false), '');
      return '${seg.uri.authority}$dir$stem';
    }

    String parentKeyFor(String renditionKey, int seq) => '$renditionKey#$seq';

    final feed = HlsSegmentFeed(
      maxRetainedSegments: 8,
      maxRetainedBytes: 16 * 1024 * 1024,
      maxRetainedDurationUs: 24 * 1000000,
    );
    final sub = HlsAudioSubscriber(feed, evictConsumedSegments: true);
    _hlsFeed = feed;
    _hlsSub = sub;

    int normalizePartIndex(HlsObservedSegment seg) {
      if (seg.parentSequence >= 0) {
        final scaledBase = seg.parentSequence * 100;
        if (seg.sequence >= scaledBase && seg.sequence < scaledBase + 100) {
          return seg.sequence - scaledBase;
        }
      }
      return seg.sequence;
    }

    void processMediaSegment(HlsObservedSegment seg, {bool allowRewind = true}) {
      final dedupKey = seg.isPart
          ? 'P:${seg.parentSequence}:${seg.sequence}:${seg.uri}'
          : 'S:${seg.sequence}:${seg.uri}';
      final renditionKey = renditionKeyFor(seg);
      final renditionSeen = seenSegmentKeysByRendition.putIfAbsent(renditionKey, () => <String>{});
      while (seenSegmentKeysByRendition.length > 32) {
        seenSegmentKeysByRendition.remove(seenSegmentKeysByRendition.keys.first);
      }

      // Classify CMAF media segments referencing an #EXT-X-MAP URI BEFORE any rewind or cursor
      // mutation so a pre-MAP buffered segment can never clear dedup history while waiting.
      if (seg.initUri != null && !Fmp4AudioDemuxer.hasMoovBox(seg.bytes)) {
        final initKey = '${seg.initUri}';
        if (knownNonAudioMapUris.contains(initKey)) {
          renditionSeen.add(dedupKey);
          boundSet(renditionSeen, 256);
          reportThroughputOnce(seg, dedupKey);
          return;
        }
        if (!knownAudioMapUris.contains(initKey)) {
          reportThroughputOnce(seg, dedupKey);
          final observedAtSeq = lastUpstreamSeqByRendition[renditionKey] ?? -1;
          final q = pendingByInitUri.putIfAbsent(initKey, () => [])..add((seg: seg, observedAtSeq: observedAtSeq));
          while (q.length > 4) {
            q.removeAt(0);
          }
          while (pendingByInitUri.length > 8) {
            pendingByInitUri.remove(pendingByInitUri.keys.first);
          }
          return;
        }
      } else if (seg.initUri == null &&
          seg.playlistKey != null &&
          seg.playlistKey!.isNotEmpty &&
          nonAudioPlaylistKeys.contains(seg.playlistKey)) {
        renditionSeen.add(dedupKey);
        boundSet(renditionSeen, 256);
        reportThroughputOnce(seg, dedupKey);
        return;
      }

      // Reject exact-URI duplicates unconditionally (including across rewinds so an old
      // pre-rewind duplicate like 47 arriving after fresh 0 can never readmit or corrupt cursor).
      if (renditionSeen.contains(dedupKey)) return;

      // Detect confirmed upstream timeline rewinds ONLY for unseen URIs when rewinding is allowed:
      // 1) Playlist counter reset to sequence 0 after >= 16 segments (both full segments and
      //    LL-HLS parts like 0.1 -> 0.0 -> 0.2), OR
      // 2) An unseen full segment > 4 behind carrying explicit #EXT-X-DISCONTINUITY
      //    whose parent was not already seen/completed on the current timeline.
      // `renditionSeen` is NEVER cleared on rewind, and high-sequence `completedParents` from the
      // prior lease remain intact (cleared one step ahead as the new cursor advances) so delayed
      // parts from old high parents (e.g. 47.0 after fresh 0) cannot hijack the new timeline.
      final upstreamSeq = seg.isPart && seg.parentSequence >= 0 ? seg.parentSequence : seg.sequence;
      final lastUpstreamSeq = lastUpstreamSeqByRendition[renditionKey];
      final parentKeyForSeq = upstreamSeq >= 0 ? parentKeyFor(renditionKey, upstreamSeq) : null;
      final parentActiveOrCompleted =
          parentKeyForSeq != null &&
          (completedParents.contains(parentKeyForSeq) || partDurationByParent.containsKey(parentKeyForSeq));
      var isUpstreamRewind = false;
      final isConfirmedRewind =
          allowRewind &&
          lastUpstreamSeq != null &&
          upstreamSeq >= 0 &&
          upstreamSeq < lastUpstreamSeq &&
          ((upstreamSeq == 0 && lastUpstreamSeq >= 16) ||
              (!seg.isPart && seg.discontinuity && lastUpstreamSeq - upstreamSeq > 4 && !parentActiveOrCompleted));
      if (isConfirmedRewind) {
        isUpstreamRewind = true;
        pendingTimelineDiscontinuity = true;
        // Block single delayed tail segments/parts from the previous lease's high-water neighborhood
        // whenever they would cause a sudden > 4 segment jump; a genuine post-rewind gap into this
        // range (e.g. 38 -> 43 -> 44) confirms on the consecutive segment and drains both cleanly.
        final blockMin = math.max<int>(upstreamSeq + 5, lastUpstreamSeq - 4);
        if (lastUpstreamSeq >= blockMin) {
          preRewindBlockedByRendition[renditionKey] = (minSeq: blockMin, maxSeq: lastUpstreamSeq + 4);
          while (preRewindBlockedByRendition.length > 32) {
            preRewindBlockedByRendition.remove(preRewindBlockedByRendition.keys.first);
          }
        }
        pendingPreRewindJumpByRendition.remove(renditionKey);
        if (seg.initUri != null) {
          final rewindInitKey = '${seg.initUri}';
          initEpochByUri.remove(rewindInitKey);
          initEpochByUri[rewindInitKey] = ++nextInitEpoch;
          while (initEpochByUri.length > 64) {
            initEpochByUri.remove(initEpochByUri.keys.first);
          }
        }
        // Commit the rewound sequence cursor immediately so out-of-order parts (e.g. 0.1 -> 0.0 -> 0.2)
        // arriving on the new timeline do not trigger a second history wipe before draining.
        lastUpstreamSeqByRendition[renditionKey] = upstreamSeq;
        final prefix = '$renditionKey#';
        partDurationByParent.removeWhere((k, _) => k.startsWith(prefix));
        partStartUsByParent.removeWhere((k, _) => k.startsWith(prefix));
        contiguousPartUsByParent.removeWhere((k, _) => k.startsWith(prefix));
        nextExpectedPartSeqByParent.removeWhere((k, _) => k.startsWith(prefix));
        bufferedOutOfOrderPartsByParent.removeWhere((k, _) => k.startsWith(prefix));
        completedParents.removeWhere((k) => k.startsWith(prefix));
        for (final list in pendingByInitUri.values) {
          list.removeWhere((item) => renditionKeyFor(item.seg) == renditionKey);
        }
        pendingByInitUri.removeWhere((_, list) => list.isEmpty);
      }

      // Reject delayed segments from a strictly older #EXT-X-MAP epoch that would jump > 4 ahead
      // (while allowing fresh MAP switches whose initEpoch >= activeEpoch and sequential cached MAPs).
      final activeMap = activeAudioMapByRendition[renditionKey];
      if (!isUpstreamRewind &&
          seg.initUri != null &&
          activeMap != null &&
          '${seg.initUri}' != activeMap &&
          !seg.discontinuity &&
          lastUpstreamSeq != null &&
          upstreamSeq > lastUpstreamSeq + 4) {
        final segEpoch = initEpochByUri['${seg.initUri}'] ?? 0;
        final activeEpoch = initEpochByUri[activeMap] ?? 0;
        if (segEpoch < activeEpoch) {
          return;
        }
      }

      // Guard against single delayed pre-rewind segments/parts from the prior lease's high-water
      // window (`blocked.minSeq..blocked.maxSeq`) jumping > 4 ahead: hold candidate(s) for a single
      // parent without moving the cursor. If the next normal segment arrives, held candidates are
      // discarded; if a consecutive segment (`heldSeq + 1`, even past `blocked.maxSeq` like 51 -> 52)
      // or a contiguous part within the held parent arrives (e.g. 43.0 -> 43.2 -> 43.1), confirm
      // the genuine post-rewind gap and drain all held items in part order before admitting `seg`.
      final blocked = preRewindBlockedByRendition[renditionKey];
      final pendingJump = pendingPreRewindJumpByRendition[renditionKey];
      if (!isUpstreamRewind && blocked != null && lastUpstreamSeq != null) {
        final candPartIdx = seg.isPart && seg.parentSequence >= 0 ? normalizePartIndex(seg) : -1;
        if (pendingJump != null && pendingJump.isNotEmpty) {
          final heldSeq = pendingJump.first.seq;
          final confirmsNextSeq = upstreamSeq == heldSeq + 1;
          final confirmsContiguousPart =
              upstreamSeq == heldSeq &&
              candPartIdx >= 0 &&
              pendingJump.any((p) => p.partIdx >= 0 && (candPartIdx == p.partIdx + 1 || candPartIdx + 1 == p.partIdx));
          if (confirmsNextSeq || confirmsContiguousPart) {
            preRewindBlockedByRendition.remove(renditionKey);
            final held = pendingPreRewindJumpByRendition.remove(renditionKey)!
              ..sort((a, b) => a.partIdx.compareTo(b.partIdx));
            for (final item in held) {
              processMediaSegment(item.seg, allowRewind: false);
            }
            processMediaSegment(seg, allowRewind: false);
            return;
          }
        }
        if (upstreamSeq >= blocked.minSeq && upstreamSeq <= blocked.maxSeq && upstreamSeq - lastUpstreamSeq > 4) {
          if (pendingJump != null && pendingJump.isNotEmpty && pendingJump.first.seq == upstreamSeq) {
            if (pendingJump.first.partIdx < 0) {
              // Full parent is already held; ignore any late part or duplicate for the same parent.
            } else if (candPartIdx < 0) {
              // Full parent supersedes partial parts for the same held parent.
              pendingPreRewindJumpByRendition[renditionKey] = [(seg: seg, seq: upstreamSeq, partIdx: -1)];
            } else if (!pendingJump.any((p) => p.partIdx == candPartIdx) && pendingJump.length < 4) {
              pendingJump.add((seg: seg, seq: upstreamSeq, partIdx: candPartIdx));
            }
          } else {
            pendingPreRewindJumpByRendition[renditionKey] = [(seg: seg, seq: upstreamSeq, partIdx: candPartIdx)];
            while (pendingPreRewindJumpByRendition.length > 32) {
              pendingPreRewindJumpByRendition.remove(pendingPreRewindJumpByRendition.keys.first);
            }
          }
          return;
        }
      }

      // Drop stale segments/parts strictly behind the active upstream cursor BEFORE any out-of-order
      // buffering so late parts from earlier parents (`31.1..46.1`) can never evict active-parent
      // buffered parts (`47.2`) or replay backwards out of chronological order.
      var discont = seg.discontinuity || pendingTimelineDiscontinuity || isUpstreamRewind;
      if (!isUpstreamRewind && lastUpstreamSeq != null && upstreamSeq >= 0) {
        if (upstreamSeq < lastUpstreamSeq) {
          return;
        } else if (upstreamSeq > lastUpstreamSeq + 2) {
          discont = true;
        }
      }

      final durUs = seg.durationUs > 0 ? seg.durationUs : (seg.isPart ? 500000 : 2000000);
      var startUs = _hlsCumulativeUs;

      // Reject late LL-HLS parts belonging to a parent segment already admitted in full
      // (scoped by rendition so separate audio/video playlists never collide).
      final partParentKey = seg.isPart && seg.parentSequence >= 0
          ? parentKeyFor(renditionKey, seg.parentSequence)
          : null;
      if (partParentKey != null && completedParents.contains(partParentKey)) return;

      // Hold out-of-order LL-HLS parts within the active parent (e.g. arrival 0, 2, 1) until the
      // missing earlier part arrives so parts are published strictly in contiguous order;
      // if the full parent or a newer parent arrives first, buffered parts are cleanly superseded.
      final partIdx = partParentKey != null ? normalizePartIndex(seg) : -1;
      if (partParentKey != null) {
        final expectedPartIdx = nextExpectedPartSeqByParent[partParentKey] ?? 0;
        if (partIdx < expectedPartIdx) {
          return;
        }
        if (partIdx > expectedPartIdx) {
          reportThroughputOnce(seg, dedupKey);
          final ooo = bufferedOutOfOrderPartsByParent.putIfAbsent(partParentKey, () => <int, HlsObservedSegment>{});
          if (ooo.length < 4) ooo[partIdx] = seg;
          while (bufferedOutOfOrderPartsByParent.length > 16) {
            bufferedOutOfOrderPartsByParent.remove(bufferedOutOfOrderPartsByParent.keys.first);
          }
          return;
        }
      }

      // Avoid double-feeding a full parent segment when contiguous leading LL-HLS parts already
      // covered its full duration (within 50 ms rounding tolerance). When only partial parts arrived,
      // skip ONLY the verified contiguous leading prefix (`0..contiguousCoveredUs`) so neither
      // unheard gaps nor already-delivered parts are ever skipped or replayed.
      var isPartialParentCompensation = false;
      var coveredPartUs = 0;
      var contiguousCoveredUs = 0;
      final fullParentKey = !seg.isPart ? parentKeyFor(renditionKey, seg.sequence) : null;
      if (fullParentKey != null) {
        if (completedParents.contains(fullParentKey)) return;
        coveredPartUs = partDurationByParent[fullParentKey] ?? 0;
        contiguousCoveredUs = contiguousPartUsByParent[fullParentKey] ?? 0;
        if (contiguousCoveredUs >= math.max<int>(1, durUs - 50000)) {
          renditionSeen.add(dedupKey);
          boundSet(renditionSeen, 256);
          completedParents.add(fullParentKey);
          partDurationByParent.remove(fullParentKey);
          partStartUsByParent.remove(fullParentKey);
          contiguousPartUsByParent.remove(fullParentKey);
          nextExpectedPartSeqByParent.remove(fullParentKey);
          bufferedOutOfOrderPartsByParent.remove(fullParentKey);
          boundSet(completedParents, 64);
          return;
        }
        if (coveredPartUs > 0) {
          isPartialParentCompensation = true;
          discont = true;
          startUs = partStartUsByParent[fullParentKey] ?? _hlsCumulativeUs;
        }
      }

      reportThroughputOnce(seg, dedupKey);

      final nextFeedSeq = _hlsFeedSeq + 1;
      final admitted = feed.publish(
        HlsSegmentRecord(
          sequence: nextFeedSeq,
          bytes: seg.bytes,
          mediaStartUs: MediaTimeUs(startUs),
          durationUs: durUs,
          uri: seg.uri,
          initUri: seg.initUri,
          discontinuity: discont,
          skipLeadingUs: isPartialParentCompensation ? contiguousCoveredUs : 0,
        ),
      );
      if (admitted) {
        final prevCumulativeUs = _hlsCumulativeUs;
        _hlsFeedSeq = nextFeedSeq;
        pendingTimelineDiscontinuity = false;
        if (isPartialParentCompensation) {
          final deltaUs = math.max<int>(0, durUs - coveredPartUs);
          if (deltaUs > 0) {
            final prefix = fullParentKey!.substring(0, fullParentKey.lastIndexOf('#') + 1);
            for (final laterKey in partStartUsByParent.keys.toList(growable: false)) {
              if (!laterKey.startsWith(prefix)) continue;
              final laterSeq = int.tryParse(laterKey.substring(prefix.length)) ?? -1;
              if (laterSeq > seg.sequence) {
                partStartUsByParent[laterKey] = partStartUsByParent[laterKey]! + deltaUs;
              }
            }
          }
          _hlsCumulativeUs = math.max<int>(prevCumulativeUs + deltaUs, startUs + durUs);
          if (prevCumulativeUs > startUs + coveredPartUs) {
            pendingTimelineDiscontinuity = true;
          }
        } else {
          _hlsCumulativeUs = math.max<int>(_hlsCumulativeUs, startUs + durUs);
        }
        renditionSeen.add(dedupKey);
        boundSet(renditionSeen, 256);
        if (seg.initUri != null) {
          activeAudioMapByRendition[renditionKey] = '${seg.initUri}';
          while (activeAudioMapByRendition.length > 32) {
            activeAudioMapByRendition.remove(activeAudioMapByRendition.keys.first);
          }
        }
        if (upstreamSeq >= 0) {
          if (isPartialParentCompensation && lastUpstreamSeq != null) {
            lastUpstreamSeqByRendition[renditionKey] = math.max<int>(lastUpstreamSeq, upstreamSeq);
          } else {
            lastUpstreamSeqByRendition[renditionKey] = upstreamSeq;
            pendingPreRewindJumpByRendition.remove(renditionKey);
            final activeBlock = preRewindBlockedByRendition[renditionKey];
            if (!isUpstreamRewind && activeBlock != null && upstreamSeq >= activeBlock.minSeq) {
              preRewindBlockedByRendition.remove(renditionKey);
            }
            // Once the stream advances to a newer parent, discard any stranded out-of-order parts
            // from earlier parents so they can never drain out of chronological order later.
            final prefix = '$renditionKey#';
            bufferedOutOfOrderPartsByParent.removeWhere((k, _) {
              if (!k.startsWith(prefix)) return false;
              final pSeq = int.tryParse(k.substring(prefix.length)) ?? -1;
              return pSeq >= 0 && pSeq < upstreamSeq;
            });
          }
          while (lastUpstreamSeqByRendition.length > 32) {
            lastUpstreamSeqByRendition.remove(lastUpstreamSeqByRendition.keys.first);
          }
        }
        if (partParentKey != null) {
          partStartUsByParent.putIfAbsent(partParentKey, () => startUs);
          partDurationByParent[partParentKey] = (partDurationByParent[partParentKey] ?? 0) + durUs;
          contiguousPartUsByParent[partParentKey] = (contiguousPartUsByParent[partParentKey] ?? 0) + durUs;
          final nextIdx = partIdx + 1;
          nextExpectedPartSeqByParent[partParentKey] = nextIdx;
          while (partDurationByParent.length > 64) {
            final oldest = partDurationByParent.keys.first;
            partDurationByParent.remove(oldest);
            partStartUsByParent.remove(oldest);
            contiguousPartUsByParent.remove(oldest);
            nextExpectedPartSeqByParent.remove(oldest);
            bufferedOutOfOrderPartsByParent.remove(oldest);
          }
          // Drain any buffered out-of-order part that is now contiguous.
          final ooo = bufferedOutOfOrderPartsByParent[partParentKey];
          final nextBuffered = ooo?.remove(nextIdx);
          if (ooo != null && ooo.isEmpty) bufferedOutOfOrderPartsByParent.remove(partParentKey);
          if (nextBuffered != null) {
            processMediaSegment(nextBuffered);
          }
        } else if (fullParentKey != null && seg.sequence >= 0) {
          completedParents.add(fullParentKey);
          partDurationByParent.remove(fullParentKey);
          partStartUsByParent.remove(fullParentKey);
          contiguousPartUsByParent.remove(fullParentKey);
          nextExpectedPartSeqByParent.remove(fullParentKey);
          bufferedOutOfOrderPartsByParent.remove(fullParentKey);
          boundSet(completedParents, 64);
        }
      }
    }

    relayObj.setHlsSegmentObserver((seg) {
      if (seg.isInitSegment) {
        final hasMoov = Fmp4AudioDemuxer.hasMoovBox(seg.bytes);
        final isAudioInit = !hasMoov || Fmp4AudioDemuxer.parseInitSegment(seg.bytes) != null;
        final uriStr = '${seg.uri}';
        if (!isAudioInit) {
          knownAudioMapUris.remove(uriStr);
          knownNonAudioMapUris.add(uriStr);
          boundSet(knownNonAudioMapUris, 64);
          pendingByInitUri.remove(uriStr);
          final pKey = seg.playlistKey;
          if (pKey != null && pKey.isNotEmpty && !audioPlaylistKeys.contains(pKey)) {
            nonAudioPlaylistKeys.add(pKey);
            boundSet(nonAudioPlaylistKeys, 64);
          }
          return;
        }
        knownNonAudioMapUris.remove(uriStr);
        knownAudioMapUris.add(uriStr);
        boundSet(knownAudioMapUris, 64);
        final pKey = seg.playlistKey;
        if (pKey != null && pKey.isNotEmpty) {
          audioPlaylistKeys.add(pKey);
          boundSet(audioPlaylistKeys, 64);
          nonAudioPlaylistKeys.remove(pKey);
        }
        final isSameInit = lastInitUri == uriStr && bytesEqual(lastInitBytes, seg.bytes);
        if (!isSameInit) {
          lastInitUri = uriStr;
          lastInitBytes = Uint8List.fromList(seg.bytes);
          initEpochByUri.remove(uriStr);
          initEpochByUri[uriStr] = ++nextInitEpoch;
          while (initEpochByUri.length > 64) {
            initEpochByUri.remove(initEpochByUri.keys.first);
          }
          final nextFeedSeq = _hlsFeedSeq + 1;
          final admitted = feed.publish(
            HlsSegmentRecord(
              sequence: nextFeedSeq,
              bytes: seg.bytes,
              mediaStartUs: MediaTimeUs(_hlsCumulativeUs),
              durationUs: 0,
              uri: seg.uri,
              isInitSegment: true,
            ),
          );
          if (admitted) _hlsFeedSeq = nextFeedSeq;
        }
        // Flush any media segments that raced ahead of this #EXT-X-MAP download. Permit a rewind
        // ONLY if no newer segment has published on that rendition since the item was buffered.
        final pending = pendingByInitUri.remove(uriStr);
        if (pending != null) {
          for (final item in pending) {
            final currentCursor = lastUpstreamSeqByRendition[renditionKeyFor(item.seg)] ?? -1;
            processMediaSegment(item.seg, allowRewind: currentCursor == item.observedAtSeq);
          }
        }
        return;
      }

      processMediaSegment(seg);
    });
    return sub;
  }

  /// Detaches any active passive observer and closes tap pipelines cleanly.
  void detach() {
    _relay?.setAudioTagObserver(null);
    _relay?.setHlsSegmentObserver(null);
    _relay = null;
    _boundInput = null;
    _boundRawFlvAac = false;
    _hlsCumulativeUs = 0;
    _hlsFeedSeq = 0;
    _onSegmentThroughput = null;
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
