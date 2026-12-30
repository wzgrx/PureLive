import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/shared/translate/translated_danmaku_relay.dart';

const _both = TranslationPreferences(enabled: true, danmakuDisplayMode: TranslationDisplayMode.bilingual);
const _chat = LiveMessage(type: LiveMessageType.chat, userName: 'a', message: 'hi', color: LiveMessageColor.white);

void main() {
  test('danmaku preserves metadata, orders both lanes and compacts only on request', () {
    final msg = LiveMessage(
      type: LiveMessageType.chat,
      userName: 'a',
      userId: 'u',
      message: ' hi\n\tthere ',
      color: LiveMessageColor.white,
      data: Object(),
      userLevel: 'one',
      fansLevel: 'two',
      userLevelValue: 1,
      fansLevelValue: 2,
      suspectedAutomated: true,
      fansName: 'fans',
      fansColors: const LiveFanBadgeColors(start: LiveMessageColor.white),
      isLocal: true,
      messageId: 'id',
      sentAt: DateTime.utc(2026),
      style: const LiveMessageStyle(fontSize: 15, baseSpeed: 1, fontWeight: 400, showStroke: true, strokeWidth: 1),
      replayed: true,
      lateLiveDelivery: true,
      emotes: const [LiveEmote(code: 'hi', url: 'e')],
      sourceRoomId: 'r',
      nameColor: LiveMessageColor.white,
      badges: const [LiveBadge(url: 'b')],
    );
    List<Object?> metadata(LiveMessage m) => [
      m.type,
      m.userName,
      m.userId,
      m.color,
      m.data,
      m.userLevel,
      m.fansLevel,
      m.userLevelValue,
      m.fansLevelValue,
      m.suspectedAutomated,
      m.fansName,
      m.fansColors,
      m.isLocal,
      m.messageId,
      m.sentAt,
      m.style,
      m.replayed,
      m.lateLiveDelivery,
      m.emotes,
      m.sourceRoomId,
      m.nameColor,
      m.badges,
    ];
    const target = ' bon\tjour\n';
    final first = _both.copyWith(danmakuTargetOnTop: true);
    final only = _both.copyWith(danmakuDisplayMode: TranslationDisplayMode.targetOnly);
    LiveMessage format(TranslationPreferences prefs, {bool compact = false}) =>
        formatTranslatedDanmakuMessage(msg, target, prefs, compactSingleLine: compact);
    expect(format(const TranslationPreferences(enabled: true), compact: true), same(msg));
    expect(metadata(format(first)), metadata(msg));
    expect(format(only).message, target);
    expect(format(only, compact: true).message, 'bon jour');
    expect(format(first).message, '$target\n${msg.message}');
    expect(format(_both).message, '${msg.message}\n$target');
    expect(format(first, compact: true).message, 'bon jour · hi there');
    expect(format(_both, compact: true).message, 'hi there · bon jour');
    expect(formatTranslatedDanmakuMessage(msg, 'hi there', _both, compactSingleLine: true).message, 'hi there');
  });

  test('mini captions clean, deduplicate and select lines at the 240 pixel boundary', () {
    const entry = LiveCaptionEntry(
      identity: CaptionIdentity(epoch: TranslationEpoch(), utteranceId: 'u', mediaStartUs: MediaTimeUs(0)),
      phase: CaptionPhase.committed,
      translationStatus: CaptionTranslationStatus.ready,
      sourceText: ' a\n b ',
      translatedText: ' c\t d ',
    );
    final source = _both.copyWith(displayMode: TranslationDisplayMode.sourceOnly);
    final target = _both.copyWith(displayMode: TranslationDisplayMode.targetOnly);
    final reversed = _both.copyWith(targetOnTop: false);
    const a = (primary: 'a b', secondary: null);
    const b = (primary: 'c d', secondary: null);
    expect(formatMiniCaptionLines(null, _both, windowWidth: 240), isNull);
    for (final width in [239.9, 240.0]) {
      ({String primary, String? secondary})? lines(TranslationPreferences prefs, [CaptionSegment caption = entry]) =>
          formatMiniCaptionLines(caption, prefs, windowWidth: width);
      expect(lines(const TranslationPreferences()), isNull);
      expect(lines(_both, entry.copyWith(sourceText: ' ', translatedText: '\n')), isNull);
      expect(lines(source), a);
      expect(lines(target), b);
      expect(lines(target, entry.copyWith(clearTranslatedText: true)), a);
      expect(lines(_both, entry.copyWith(translatedText: ' ')), a);
      expect(lines(_both, entry.copyWith(sourceText: '')), b);
      expect(lines(_both, entry.copyWith(translatedText: 'a b')), a);
      expect(lines(source, entry.copyWith(sourceText: '')), isNull);
      expect(lines(_both), width < 240 ? b : (primary: 'c d', secondary: 'a b'));
      expect(lines(reversed), width < 240 ? b : (primary: 'a b', secondary: 'c d'));
    }
  });

  group('relay', () {
    late StreamController<LiveMessage> source;
    late TranslatedDanmakuRelay relay;
    late TranslationPreferences prefs;
    late bool enabled;
    late String room;
    late String epoch;
    late DateTime now;
    final requests = <Completer<String?>>[];
    final received = <LiveMessage>[];

    setUp(() {
      requests.clear();
      received.clear();
      source = StreamController<LiveMessage>(sync: true);
      prefs = _both;
      enabled = true;
      room = 'one';
      epoch = 'v1';
      now = DateTime.utc(2026);
      relay = TranslatedDanmakuRelay(
        source: source.stream,
        roomKeyOf: () => room,
        epochSignatureOf: () => epoch,
        preferencesOf: () => prefs,
        isEnabled: () => enabled,
        now: () => now,
        maxArrivalAge: const Duration(seconds: 3),
        compactSingleLine: true,
        resolveTranslation: (msg, {roomKey}) {
          expect(roomKey, room);
          requests.add(Completer<String?>());
          return requests.last.future;
        },
      );
      final subscription = relay.stream.listen(received.add);
      addTearDown(source.close);
      addTearDown(relay.dispose);
      addTearDown(subscription.cancel);
    });

    test('all bypasses deliver synchronously without a request', () {
      enabled = false;
      source.add(_chat);
      enabled = true;
      prefs = _both.copyWith(enabled: false);
      source.add(_chat);
      prefs = const TranslationPreferences(enabled: true);
      source.add(_chat);
      prefs = _both;
      LiveMessage other({LiveMessageType type = .chat, bool local = false, String text = 'x', Object? data}) =>
          LiveMessage(type: type, userName: 'a', message: text, color: _chat.color, isLocal: local, data: data);
      final others = [
        other(type: LiveMessageType.notice),
        other(local: true),
        other(text: ' \t'),
        other(data: const LiveGift(name: 'rose')),
      ]..forEach(source.add);
      expect(received, [_chat, _chat, _chat, ...others]);
      expect(requests, isEmpty);
    });

    test('independent completions use latest preferences and reject stale successes and failures', () async {
      Completer<String?> send() {
        source.add(_chat);
        return requests.last;
      }

      final paused = send();
      relay.invalidatePending();
      final switched = send();
      room = 'two';
      final oldProvider = send();
      epoch = 'v2';
      final slow = send();
      final failed = send();
      now = now.add(const Duration(microseconds: 1));
      final current = send();
      now = now.add(const Duration(seconds: 3));
      prefs = _both.copyWith(danmakuTargetOnTop: true);
      current.complete('a\nb');
      paused.complete('paused');
      switched.complete('switched');
      oldProvider.completeError(StateError('provider'));
      slow.complete('late');
      failed.completeError(StateError('expired'));
      await pumpEventQueue();
      expect(received.single.message, 'a b · hi');
    });

    test('valid failures and missing translations fall back, disposal discards pending results', () async {
      for (final result in [null, '', ' ']) {
        source.add(_chat);
        requests.last.complete(result);
      }
      source.add(_chat);
      requests.last.completeError(StateError('offline'));
      await pumpEventQueue();
      expect(received, List.filled(4, _chat));
      source.add(_chat);
      await relay.dispose();
      requests.last.complete('disposed');
      await pumpEventQueue();
      expect(source.hasListener, isFalse);
      expect(received, hasLength(4));
    });
  });
}
