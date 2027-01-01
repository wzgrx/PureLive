import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_hymt_scheduler.dart';
import 'package:pure_live/platform/offline_hymt_translator.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/platform/offline_translate_helpers.dart';

void _worker(Map<String, Object?> init) {
  final reply = init['replyPort']! as SendPort;
  final rx = ReceivePort();
  reply
    ..send({'type': 'control', 'port': rx.sendPort})
    ..send({'type': 'ready'});
  var seq = 0;
  rx.listen((msg) async {
    if (msg is! Map) return;
    if (msg['cmd'] == 'dispose') {
      reply.send({'type': 'disposed', 'freeOk': true});
      rx.close();
      return;
    }
    final prompt = msg['prompt']! as String;
    if (prompt.contains('crash')) Isolate.exit();
    if (prompt.contains('slow')) await Future<void>.delayed(const Duration(milliseconds: 50));
    final batch = msg['stopOnDoubleNewline'] == false;
    final rc = prompt.contains('broken')
        ? -7
        : prompt.contains('cancelled')
        ? -2
        : 1;
    seq++;
    final tag = [
      if (prompt.startsWith('<|startoftext|>')) 'wrap7b',
      if (prompt.contains('no_think')) 'wrap30b',
      if (prompt.contains('かな')) 'ctx:かな',
    ].join(' ');
    final text = prompt.contains('blank')
        ? ' '
        : batch && !prompt.contains('misalign')
        ? (prompt.contains('first') && prompt.contains('third') ? ' 一\n\n|||二|||三 ' : ' 一\n\n|||二 ')
        : '$seq ${tag.isEmpty ? '' : '$tag '}$prompt';
    final reason = switch (prompt) {
      _ when rc < 0 => 4,
      _ when prompt.contains('maxlen') => 1,
      _ when prompt.contains('clipped') => 2,
      _ => 0,
    };
    reply.send({'type': 'done', 'reqId': msg['reqId'], 'rc': rc, 'text': text, 'finishReason': reason});
  });
}

const _recent = CommittedSentence(utteranceId: 'a', sourceText: 'かな', translatedText: '假名');
TranslationRequest _request(List<String> texts, {bool chat = true, bool paid = false, bool preview = false}) =>
    TranslationRequest(
      requestId: 'r',
      epoch: const TranslationEpoch(),
      items: [for (final (i, text) in texts.indexed) TranslationItem(id: '$i', text: text)],
      targetLanguage: 'zh',
      isChat: chat,
      isSuperChat: paid,
      isPreview: preview,
      context: const TranslationContext(builtInSlangEnabled: false, recentSentences: [_recent]),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    OnDeviceOfflineTextTranslator.clearCache();
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('each FIFO evicts only its oldest and dispatches in priority order', () {
    final q = OfflineHyMtLaneQueue<int>();
    for (var i = 0; i < 10; i++) {
      q
        ..enqueue(OfflineHyMtLane.superChat, i)
        ..enqueue(OfflineHyMtLane.chat, 100 + i)
        ..enqueue(OfflineHyMtLane.speechFinal, 20 + i);
    }
    expect([for (var i = 0; i < 16; i++) q.takeNext()], [28, 29, 2, 3, 4, 5, 6, 7, 8, 9, 104, 105, 106, 107, 108, 109]);
    expect(q.takeNext(), isNull);
  });

  test('automatic Chinese detection excludes short kanji and recent kana', () {
    bool skip(String text, {String source = 'auto', List<CommittedSentence> recent = const []}) =>
        shouldShortCircuitTargetLanguage(
          text: text,
          sourceLanguage: source,
          targetLanguage: 'zh-CN',
          recentSentences: recent,
        );
    for (final text in ['大丈夫', '真面目', '手紙', '勉強']) {
      expect(skip(text), isFalse);
    }
    const long = '今天晚上很好';
    expect(skip(long), isTrue);
    expect(skip(long, source: 'ja-JP'), isFalse);
    expect(skip(long, source: 'ko'), isFalse);
    expect(skip(long, source: '', recent: [_recent]), isFalse);
    expect(skip('你好', source: 'zh'), isTrue);
  });

  test('four tasks stream independently and abort stops new work', () async {
    final calls = List.generate(7, (_) => Completer<bool>());
    final started = <int>[];
    final stream = streamBoundedConcurrent([0, 1, 2, 3, 4, 5, 6], (i) async {
      started.add(i);
      return (
        event: TranslationResult(requestId: 'r', itemId: '$i', translatedText: '译'),
        abortBatch: await calls[i].future,
      );
    });
    final it = StreamIterator(stream);
    final first = it.moveNext();
    calls[2].complete(false);
    expect(await first, isTrue);
    expect((it.current as TranslationResult).itemId, '2');
    expect(started, [0, 1, 2, 3, 4]);
    calls[4].complete(true);
    expect(await it.moveNext(), isTrue);
    expect(await it.moveNext(), isFalse);
    for (final call in calls.where((c) => !c.isCompleted)) {
      call.complete(false);
    }
    expect(started, hasLength(5));
  });

  test('ML Kit prioritizes final speech above previews and paid chat', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('pure_live/offline_translate');
    final priorities = <int>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        priorities.add((call.arguments as Map)['priority'] as int);
        return {'text': '译文'};
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final tx = OnDeviceOfflineTextTranslator();
    await tx.translate(_request(['ordinary'])).drain<void>();
    await tx.translate(_request(['paid'], paid: true)).drain<void>();
    await tx.translate(_request(['preview'], chat: false, preview: true)).drain<void>();
    await tx.translate(_request(['final'], chat: false)).drain<void>();
    expect(priorities, [0, 1, 1, 2]);
  });

  test('only explicit ML Kit same-language replies pass through', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('pure_live/offline_translate');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        final text = (call.arguments as Map)['text'];
        return {'text': text == 'empty' ? '' : text, 'sameLanguage': text == 'same'};
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final events = await OnDeviceOfflineTextTranslator().translate(_request(['echo', 'empty', 'same'])).toList();
    expect(events.whereType<TranslationFailure>().map((e) => e.error.kind), [
      TranslationErrorKind.protocol,
      TranslationErrorKind.protocol,
    ]);
    expect(events.whereType<TranslationResult>().single.isSameLanguage, isTrue);
  });

  group('resident worker', () {
    late OfflineHyMtEngine engine;
    late OnDeviceOfflineTextTranslator tx;
    final path = Platform.resolvedExecutable;
    setUp(() async {
      engine = OfflineHyMtEngine.forTesting(_worker);
      addTearDown(engine.dispose);
      expect(await engine.ensureLoaded(path, threads: 1, nCtx: 100, modelId: 'hy-mt3-7b'), isTrue);
      tx = OnDeviceOfflineTextTranslator(hyMtEngine: engine);
    });
    Future<List<String>> outputs(TranslationRequest request) =>
        tx.translate(request).cast<TranslationResult>().map((e) => e.translatedText).toList();

    for (final count in [1, 2]) {
      test('desktop reports worker exit for $count items', () async {
        final request = _request(['crash', if (count == 2) 'second']);
        final failure = await tx.translate(request).single as TranslationFailure;
        expect(failure.error.message, 'Hy-MT3 推理进程已退出');
      });
    }

    test('speech final preempts active chat and skips the remaining batch', () async {
      final chat = tx.translate(_request(['slow chat', 'second', 'third', 'fourth'])).toList();
      await Future<void>.value();
      expect(engine.isBusy, isTrue);
      final speech = engine.translatePrompt(requestId: 's', itemId: 'a', prompt: 'caption').single;
      expect(await chat, isEmpty);
      expect(engine.hasPendingUrgentWork, isTrue);
      expect((await speech as TranslationResult).translatedText, '2 caption');
      expect(engine.isBusy, isFalse);
    });

    test('Hy-MT chat uses budget permits on desktop and Android without extra packs', () {
      expect(tx.capabilities.usesLightweightNativeChatExecutor, isFalse);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final packs = {'en'};
      final android = OnDeviceOfflineTextTranslator(hyMtEngine: engine, installedMlKitLanguages: () => packs);
      expect(android.capabilities.usesLightweightNativeChatExecutor, isFalse);
      packs.add('zh');
      expect(android.capabilities.usesLightweightNativeChatExecutor, isTrue);
    });

    test('Android falls back to ML Kit on worker exit', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel('pure_live/offline_translate');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(channel, (_) async => {'text': '回退译文'});
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final result = await tx.translate(_request(['crash'], chat: false)).single as TranslationResult;
      expect(result.isFallbackTier, isTrue);
      expect(result.translatedText, '回退译文');
    });

    test('GGUF paths isolate the cache without model IDs', () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      for (final name in ['a', 'b']) {
        final file = await File('${dir.path}/$name.gguf').create();
        expect(await engine.ensureLoaded(file.path), isTrue);
        expect(await outputs(_request(['first', 'second'])), ['一', '二']);
        expect(tx.fastPathHits, 0);
      }
    });

    test('effective config controls reload and native finish reason', () async {
      Future<String> run() async =>
          (await engine.translatePrompt(requestId: 'r', itemId: 'a', prompt: 'probe').single as TranslationResult)
              .translatedText;
      expect(await run(), '1 probe');
      expect(engine.lastFinishReason, OfflineHyMtFinishReason.stop);
      await engine.ensureLoaded(path, threads: 0, nCtx: 512);
      expect(await run(), '2 probe');
      await engine.ensureLoaded(path, threads: 2, nCtx: 512);
      expect(await run(), '1 probe');
      await engine.ensureLoaded(path, threads: 2, nCtx: 4096);
      expect(await run(), '1 probe');
      expect([engine.loadedThreads, engine.loadedNCtx], [2, 2048]);
    });

    test('errors and blanks propagate while cancellation and eviction stay silent', () async {
      for (final text in ['broken', 'blank', 'maxlen', 'clipped']) {
        final error = await tx.translate(_request([text])).single as TranslationFailure;
        expect(error.error.kind, TranslationErrorKind.protocol);
        expect(engine.isReady, isTrue);
      }
      expect(await outputs(_request(['cancelled'])), isEmpty);
      final jobs = [
        for (var i = 0; i < 4; i++) engine.translatePrompt(requestId: 'r', itemId: '$i', prompt: 'pending').toList(),
      ];
      expect(await jobs[1], isEmpty);
      await Future.wait(jobs);
    });

    test('failed batches retry singles, skip caching failures and continue later slices', () async {
      for (final text in ['broken', 'maxlen', 'clipped']) {
        OnDeviceOfflineTextTranslator.clearCache();
        final events = await tx.translate(_request([text, 'second', 'third', 'fourth'])).toList();
        expect((events.first as TranslationFailure).error.kind, TranslationErrorKind.protocol);
        final results = events.skip(1).cast<TranslationResult>();
        expect(results.map((e) => e.itemId), ['1', '2', '3']);
        expect(results.map((e) => e.translatedText), [contains('wrap7b'), '一', '二']);
        expect(await tx.translate(_request([text])).single, isA<TranslationFailure>());
        expect(tx.fastPathHits, 0);
      }
    });

    test('model switches discard in-flight singles and batches for both cache keys', () async {
      for (final texts in [
        ['slow'],
        ['slow batch', 'another'],
      ]) {
        final request = _request(texts);
        final pending = tx.translate(request).toList();
        await Future<void>.delayed(Duration.zero);
        expect(engine.isBusy, isTrue);
        await engine.ensureLoaded(path, threads: 1, nCtx: 512, modelId: 'hy-mt3-30b');
        expect(await pending, isEmpty);
        expect(await outputs(request), hasLength(texts.length));
        await engine.ensureLoaded(path, threads: 1, nCtx: 512, modelId: 'hy-mt3-7b');
        expect(await outputs(request), hasLength(texts.length));
        expect(tx.fastPathHits, 0);
      }
    });

    test('raw batch alignment, per-item cache and model isolation', () async {
      expect(await outputs(_request(['first', 'second', 'third'])), ['一', '二', '三']);
      expect(await outputs(_request(['second'])), ['二']);
      expect(tx.fastPathHits, 1);
      await engine.ensureLoaded(path, threads: 1, nCtx: 512, modelId: 'hy-mt3-30b');
      expect((await outputs(_request(['second']))).single, contains('wrap30b'));
    });

    test('collisions and misalignment retry singles and only speech receives context', () async {
      for (final text in ['misalign', 'bad‖‖‖input']) {
        final out = await outputs(_request([text, 'other $text']));
        expect(out, everyElement(contains('wrap7b')));
        expect(out, everyElement(isNot(contains('かな'))));
      }
      const items = ['alpha', 'beta'];
      expect(await outputs(_request(items, paid: true)), everyElement(contains('wrap7b')));
      expect(await outputs(_request(items, chat: false)), everyElement(contains('ctx:かな')));
      expect(await outputs(_request(items, chat: false, preview: true)), isEmpty);
    });
  });
}
