import 'dart:async';
import 'dart:collection';

import 'package:live_core/live_core.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_qa_trace.dart';

/// Whether [message] is an eligible viewer chat or substantive platform notice
/// for live sidecar translation.
///
/// Excludes local echo messages, gift lines, and transient viewer-entry
/// presence notices ([LiveNoticeKind.presence]) so high-traffic join spam and
/// gift combos never starve the subtitle or chat translation queue.
bool isTranslatableChatMessage(LiveMessage message) {
  if (message.isLocal || message.gift != null) return false;
  return switch (message.type) {
    LiveMessageType.chat => true,
    LiveMessageType.notice => message.data != LiveNoticeKind.presence,
    _ => false,
  };
}

/// Collects known platform emote shortcodes for [message] from both its dynamic
/// [LiveMessage.emotes] payload (e.g. SOOP `/꿀잼/`, CHZZK, Twitch, YouTube)
/// and the bundled [EmoteLibrary] table for [platform].
Set<String> collectKnownEmoteCodes(LiveMessage? message, {EmoteLibrary? emoteLibrary, String platform = ''}) {
  if (emoteLibrary != null && platform.isNotEmpty) {
    unawaited(emoteLibrary.load(platform));
  }
  final tableCodes = (emoteLibrary != null && platform.isNotEmpty)
      ? emoteLibrary.tableOf(platform).codes.keys
      : const Iterable<String>.empty();
  final msgEmotes = message?.emotes ?? const <LiveEmote>[];
  if (msgEmotes.isEmpty && tableCodes.isEmpty) return const {};
  return {
    for (final emote in msgEmotes)
      if (emote.code.isNotEmpty) emote.code,
    for (final code in tableCodes)
      if (code.isNotEmpty) code,
  };
}

/// Cleans [raw] chat/notice/SuperChat text for translation while stripping all
/// recognized platform emote shortcodes and Unicode emoji clusters.
String cleanLiveChatForTranslation(
  String raw, {
  LiveMessage? message,
  EmoteLibrary? emoteLibrary,
  String platform = '',
}) => AsrTextPostProcessor.cleanChatForTranslation(
  raw,
  knownEmoteCodes: collectKnownEmoteCodes(message, emoteLibrary: emoteLibrary, platform: platform),
);

/// Canonical sidecar presentation identifier shared across `ChatList`,
/// `ChatPanel`, fullscreen `RoomSuperChatPanel`, and `TvSuperChatPanel` so
/// the same [superChat] never triggers duplicate translation requests.
String superChatPresentationId(LiveSuperChatMessage superChat) {
  final id = superChat.messageId.trim();
  if (id.isNotEmpty) return 'sc-$id';
  return 'sc-${superChat.userName}-${superChat.startTime.millisecondsSinceEpoch}';
}

/// Builds the read-only SuperChat sidecar translation lookup/submit callback
/// shared across portrait, wide, fullscreen, and TV SuperChat views.
String? Function(LiveSuperChatMessage)? buildSuperChatTranslationResolver({
  required TranslationHost host,
  required String roomKey,
}) {
  final prefs = host.preferences;
  if (!prefs.enabled || !prefs.translateSuperChat || prefs.chatDisplayMode == TranslationDisplayMode.sourceOnly) {
    return null;
  }
  return (sc) {
    final presId = superChatPresentationId(sc);
    final hit = host.lookupMessageTranslation(roomKey, presId, sourceText: sc.message);
    if (hit != null) return hit.translatedText;
    host.submitSuperChat(presId, sc, roomKey: roomKey);
    return null;
  };
}

/// Coordinates per-room chat and flying-danmaku sidecar translation caching,
/// in-flight deduplication, epoch invalidation, and bounded waiter resolution.
final class DanmakuTranslationCoordinator {
  /// Creates a coordinator reporting diagnostic events to [qaTrace].
  new({required this.qaTrace});

  /// Diagnostic trace recorder owned by [TranslationHost].
  final TranslationQaTraceRecorder qaTrace;

  final _pendingChatMeta =
      <
        String,
        ({
          String cacheKey,
          String targetLanguage,
          String configKey,
          int configEpoch,
          DateTime expiresAt,
          int submittedAtMs,
          String sourceText,
        })
      >{};
  final _inFlightPresIdByKey = <String, ({String presId, DateTime expiresAt})>{};
  final LinkedHashMap<String, ({String text, DateTime insertedAt})> _recentRoomTextTranslations = LinkedHashMap();
  final LinkedHashSet<String> _settledNoTranslationChat = LinkedHashSet<String>();
  final _danmakuWaitersByKey = <String, List<Completer<String?>>>{};
  int _configEpoch = 0;

  /// Config signature most recently synchronized with the active controller.
  String syncedConfigKey = '';

  static const int _maxRecentTextCache = 512;
  static const int _maxSettledNoTranslationChat = 2048;
  static const Duration _recentTextCacheTtl = Duration(minutes: 20);
  static const Set<String> _terminalNoTranslationReasons = {'untranslated', 'noise', 'sameLanguage', 'skipped'};

  /// Computes the active danmaku cache/config signature for [prefs].
  static String configKeyOf(
    TranslationPreferences prefs, {
    required CloudProviderSelection cloud,
    required int cloudWriteEpoch,
    required String companionHost,
  }) {
    final slangSig = prefs.builtInSlangEnabled ? prefs.enabledSlangPacks.join(',') : 'off';
    final modelSig = prefs.mode == TranslationMode.cloudByok
        ? '${cloud.textProviderKey}:${cloud.textModel}:$cloudWriteEpoch'
        : (prefs.mode == TranslationMode.companion ? companionHost : 'offline_mlkit');
    return '${prefs.targetLanguage}|${prefs.sourceLanguage}|${prefs.glossaryRevision}|$slangSig|${prefs.mode.name}|$modelSig';
  }

  String? _readRecent(String cacheKey) {
    final hit = _recentRoomTextTranslations.remove(cacheKey);
    if (hit == null) return null;
    if (DateTime.now().difference(hit.insertedAt) > _recentTextCacheTtl) return null;
    _recentRoomTextTranslations[cacheKey] = hit;
    return hit.text;
  }

  String? _activeInFlightPresId(String cacheKey, DateTime now) {
    final entry = _inFlightPresIdByKey[cacheKey];
    if (entry == null) return null;
    if (!entry.expiresAt.isAfter(now)) {
      _inFlightPresIdByKey.remove(cacheKey);
      return null;
    }
    return entry.presId;
  }

  /// Clears all pending locks, recent room translations, and flying waiters.
  void clear() {
    _configEpoch++;
    _pendingChatMeta.clear();
    _inFlightPresIdByKey.clear();
    _recentRoomTextTranslations.clear();
    _settledNoTranslationChat.clear();
    for (final waiters in _danmakuWaitersByKey.values) {
      for (final c in waiters) {
        if (!c.isCompleted) c.complete(null);
      }
    }
    _danmakuWaitersByKey.clear();
  }

  /// Updates [syncedConfigKey] and clears cached state whenever the key changes.
  void syncConfigKey(String nextKey) {
    if (syncedConfigKey != nextKey) {
      syncedConfigKey = nextKey;
      clear();
    }
  }

  /// Resets synchronized controller key and flushes all caches on teardown.
  void resetRuntime() {
    syncedConfigKey = '';
    clear();
  }

  /// Evicts pending locks and wakes waiters when items settle without output.
  void handleSettledWithoutTranslation(List<String> presentationIds, String reason, {required bool disposed}) {
    if (disposed || presentationIds.isEmpty) return;
    final now = DateTime.now();
    final affectedKeys = <String>{};
    final isTerminal = _terminalNoTranslationReasons.contains(reason);
    for (final presId in presentationIds) {
      final meta = _pendingChatMeta.remove(presId);
      if (meta == null) continue;
      if (_inFlightPresIdByKey[meta.cacheKey]?.presId == presId) {
        _inFlightPresIdByKey.remove(meta.cacheKey);
      }
      if (isTerminal && meta.configEpoch == _configEpoch) {
        _settledNoTranslationChat
          ..remove(presId)
          ..add(presId);
        while (_settledNoTranslationChat.length > _maxSettledNoTranslationChat) {
          _settledNoTranslationChat.remove(_settledNoTranslationChat.first);
        }
      }
      affectedKeys.add(meta.cacheKey);
      if (qaTrace.isActive) {
        qaTrace.record({
          'ev': 'chat_drop',
          'tsMs': now.millisecondsSinceEpoch,
          'presId': presId,
          'reason': reason,
          'source': meta.sourceText,
        });
      }
    }
    for (final cacheKey in affectedKeys) {
      if (!_danmakuWaitersByKey.containsKey(cacheKey)) continue;
      String? replacementPresId;
      DateTime? replacementExp;
      for (final entry in _pendingChatMeta.entries) {
        if (entry.value.cacheKey == cacheKey && entry.value.expiresAt.isAfter(now)) {
          replacementPresId = entry.key;
          replacementExp = entry.value.expiresAt;
          break;
        }
      }
      if (replacementPresId != null && replacementExp != null) {
        _inFlightPresIdByKey[cacheKey] = (presId: replacementPresId, expiresAt: replacementExp);
        continue;
      }
      final waiters = _danmakuWaitersByKey.remove(cacheKey);
      if (waiters != null) {
        final fallback = _readRecent(cacheKey);
        for (final c in waiters) {
          if (!c.isCompleted) c.complete(fallback);
        }
      }
    }
  }

  /// Records a completed sidecar translation and resolves any flying waiters.
  void recordCompleted(
    MessageTranslation item, {
    required TranslationPreferences prefs,
    required String currentConfigKey,
  }) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _settledNoTranslationChat.remove(item.presentationId);
    final meta = _pendingChatMeta.remove(item.presentationId);
    if (meta == null) return;
    if (_inFlightPresIdByKey[meta.cacheKey]?.presId == item.presentationId) {
      _inFlightPresIdByKey.remove(meta.cacheKey);
    }
    final matchesCurrentConfig =
        meta.configEpoch == _configEpoch &&
        meta.configKey == currentConfigKey &&
        syncedConfigKey == meta.configKey &&
        item.targetLanguage == prefs.targetLanguage &&
        meta.targetLanguage == prefs.targetLanguage;
    if (matchesCurrentConfig && item.translatedText.isNotEmpty) {
      _recentRoomTextTranslations.remove(meta.cacheKey);
      _recentRoomTextTranslations[meta.cacheKey] = (text: item.translatedText, insertedAt: DateTime.now());
      while (_recentRoomTextTranslations.length > _maxRecentTextCache) {
        _recentRoomTextTranslations.remove(_recentRoomTextTranslations.keys.first);
      }
      if (qaTrace.isActive) {
        final lat = (nowMs - meta.submittedAtMs).clamp(0, 60000);
        qaTrace.record({
          'ev': 'chat_done',
          'tsMs': nowMs,
          'presId': item.presentationId,
          'source': meta.sourceText,
          'target': item.translatedText,
          'latencyMs': lat,
          'fastPath': lat <= 2,
        });
      }
    }
    final waiters = _danmakuWaitersByKey.remove(meta.cacheKey);
    if (waiters != null) {
      final result = (matchesCurrentConfig && item.translatedText.isNotEmpty) ? item.translatedText : null;
      for (final c in waiters) {
        if (!c.isCompleted) c.complete(result);
      }
    }
  }

  /// Registers [presentationId] as pending if eligible; returns `true` when it should be submitted.
  bool tryRegisterSubmission({
    required String presentationId,
    required String cleanedText,
    required String userName,
    required TranslationPreferences prefs,
    required String desiredConfigKey,
    required int maxEntriesPerRoom,
    required Duration pendingTtl,
  }) {
    if (_settledNoTranslationChat.contains(presentationId)) return false;
    final now = DateTime.now();
    if (_pendingChatMeta[presentationId]?.expiresAt.isAfter(now) ?? false) return false;
    final configSynced = syncedConfigKey == desiredConfigKey;
    final cacheKey = '$desiredConfigKey|$cleanedText';
    final expiresAt = now.add(pendingTtl);
    final nowMs = now.millisecondsSinceEpoch;
    if (_pendingChatMeta.length >= maxEntriesPerRoom) {
      final oldestId = _pendingChatMeta.keys.first;
      final oldestMeta = _pendingChatMeta.remove(oldestId);
      if (oldestMeta != null && _inFlightPresIdByKey[oldestMeta.cacheKey]?.presId == oldestId) {
        _inFlightPresIdByKey.remove(oldestMeta.cacheKey);
      }
    }
    _pendingChatMeta[presentationId] = (
      cacheKey: cacheKey,
      targetLanguage: prefs.targetLanguage,
      configKey: desiredConfigKey,
      configEpoch: _configEpoch,
      expiresAt: expiresAt,
      submittedAtMs: nowMs,
      sourceText: cleanedText,
    );
    if (configSynced && _activeInFlightPresId(cacheKey, now) == null) {
      if (_inFlightPresIdByKey.length >= maxEntriesPerRoom) {
        _inFlightPresIdByKey.remove(_inFlightPresIdByKey.keys.first);
      }
      _inFlightPresIdByKey[cacheKey] = (presId: presentationId, expiresAt: expiresAt);
    }
    if (qaTrace.isActive) {
      qaTrace.record({
        'ev': 'chat_submit',
        'tsMs': nowMs,
        'presId': presentationId,
        'user': userName,
        'source': cleanedText,
      });
    }
    return true;
  }

  /// Resolves or schedules a synchronous danmaku line lookup.
  String? translateLine({
    required String cleanedText,
    required String desiredConfigKey,
    required void Function() submit,
    required String? Function() lookupExisting,
  }) {
    if (syncedConfigKey != desiredConfigKey) return null;
    final cacheKey = '$desiredConfigKey|$cleanedText';
    final cached = _readRecent(cacheKey);
    if (cached != null && cached.isNotEmpty) return cached;
    if (_activeInFlightPresId(cacheKey, DateTime.now()) == null) {
      submit();
    }
    return lookupExisting();
  }

  /// Resolves a flying danmaku translation without duplicating in-flight chat work.
  Future<String?> resolveFlying({
    required LiveMessage message,
    required String cleanedText,
    required TranslationPreferences prefs,
    required String desiredConfigKey,
    required Duration timeout,
    required String? Function()? tryInstantSync,
    required void Function(String presId) submit,
    required MessageTranslation? Function(String presId) lookup,
  }) async {
    if (syncedConfigKey != desiredConfigKey) return null;
    final sw = qaTrace.isActive ? (Stopwatch()..start()) : null;
    void traceResolve(String? result, {required bool timedOut}) {
      if (!qaTrace.isActive) return;
      sw?.stop();
      qaTrace.record({
        'ev': 'danmaku_resolve',
        'tsMs': DateTime.now().millisecondsSinceEpoch,
        'user': message.userName,
        'source': cleanedText,
        'target': result ?? '',
        'latencyMs': sw?.elapsedMilliseconds ?? 0,
        'timedOut': timedOut,
        'mode': prefs.danmakuDisplayMode.name,
      });
    }

    final cacheKey = '$desiredConfigKey|$cleanedText';
    final recent = _readRecent(cacheKey);
    if (recent != null && recent.isNotEmpty) {
      traceResolve(recent, timedOut: false);
      return recent;
    }
    if (tryInstantSync != null) {
      final instant = tryInstantSync();
      if (instant != null) {
        final out = instant.isNotEmpty ? instant : null;
        traceResolve(out, timedOut: false);
        return out;
      }
    }
    final waiter = Completer<String?>();
    (_danmakuWaitersByKey[cacheKey] ??= []).add(waiter);
    final now = DateTime.now();
    final existingPresId = _activeInFlightPresId(cacheKey, now);
    final presId = existingPresId ?? 'fly-${message.userName.hashCode}-${cacheKey.hashCode}';
    if (existingPresId == null) {
      submit(presId);
    }
    final immediate = lookup(presId);
    if (immediate != null && immediate.translatedText.isNotEmpty) {
      _danmakuWaitersByKey[cacheKey]?.remove(waiter);
      if (_danmakuWaitersByKey[cacheKey]?.isEmpty ?? false) _danmakuWaitersByKey.remove(cacheKey);
      traceResolve(immediate.translatedText, timedOut: false);
      return immediate.translatedText;
    }
    if (!_pendingChatMeta.containsKey(presId) && _activeInFlightPresId(cacheKey, now) == null) {
      _danmakuWaitersByKey[cacheKey]?.remove(waiter);
      if (_danmakuWaitersByKey[cacheKey]?.isEmpty ?? false) _danmakuWaitersByKey.remove(cacheKey);
      final cachedFallback = _readRecent(cacheKey);
      traceResolve(cachedFallback, timedOut: false);
      return cachedFallback;
    }
    var timedOut = false;
    try {
      final resolved = await waiter.future.timeout(
        timeout,
        onTimeout: () {
          timedOut = true;
          return _readRecent(cacheKey);
        },
      );
      traceResolve(resolved, timedOut: timedOut && (resolved == null || resolved.isEmpty));
      return resolved;
    } finally {
      final list = _danmakuWaitersByKey[cacheKey];
      if (list != null) {
        list.remove(waiter);
        if (list.isEmpty) _danmakuWaitersByKey.remove(cacheKey);
      }
    }
  }
}
