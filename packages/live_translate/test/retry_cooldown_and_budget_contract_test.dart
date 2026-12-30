import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

final class _RejectingTranslator implements TextTranslator {
  new(this.error, this.output);

  final TranslationError error;
  final TranslationEvent? output;
  int calls = 0;

  @override
  String get id => 'test';
  @override
  String get displayName => id;
  @override
  TranslationMode get mode => TranslationMode.cloudByok;
  @override
  TextCapabilities get capabilities => const TextCapabilities();
  @override
  Future<ProviderHealthResult> testConnection() => throw UnimplementedError();

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    calls++;
    if (output != null) yield output!;
    yield TranslationFailure(requestId: request.requestId, error: error);
  }
}

void main() {
  test('T-07 cooldown isolates endpoints and expires at the 120 second cap', () {
    var now = DateTime.utc(2026);
    final registry = HttpEndpointCooldownRegistry(clock: () => now)
      ..recordCooldown('a', const Duration(minutes: 4))
      ..recordCooldown('b', const Duration(seconds: 3));
    expect(registry.remaining('a'), const Duration(seconds: 120));
    registry.clear('b');
    expect(registry.isCoolingDown('b'), isFalse);
    now = now.add(const Duration(seconds: 120));
    expect(registry.isCoolingDown('a'), isFalse);
  });

  const network = TranslationError(TranslationErrorKind.network, 'offline', retryable: true, retryAfter: Duration.zero);
  const late = TranslationError(
    TranslationErrorKind.rateLimited,
    'backoff',
    retryable: true,
    retryAfter: Duration.zero,
  );
  const partial = TranslationPartial(requestId: 'msg_1', itemId: 'm1', text: 'draft');
  const result = TranslationResult(requestId: 'msg_1', itemId: 'm1', translatedText: 'done');
  for (final (error, output, calls, cost) in [
    (const TranslationError(TranslationErrorKind.authentication, '401'), null, 1, 0),
    (const TranslationError(TranslationErrorKind.permission, '403'), null, 1, 0),
    (const TranslationError(TranslationErrorKind.rateLimited, '429'), null, 1, 0),
    (late, null, 1, 0),
    (network, null, 2, 7),
    (network, partial, 1, 7),
    (network, result, 1, 7),
    (const TranslationError(TranslationErrorKind.network, 'terminal'), null, 1, 7),
  ]) {
    test('T-07 SuperChat ${error.message} with ${output.runtimeType} settles once', () async {
      final translator = _RejectingTranslator(error, output);
      final registry = HttpEndpointCooldownRegistry();
      final key = 'test#${identityHashCode(translator)}';
      // Queue another batch's cooldown ahead of the zero-delay retry timer.
      if (error == late) Timer.run(() => registry.recordCooldown(key, const Duration(seconds: 5)));
      final batcher = MessageBatcher(store: MessageTranslationStore(), cooldownRegistry: registry);
      addTearDown(batcher.dispose);
      final budget = TranslationBudgetGuard();
      var settlements = 0;
      await batcher.enqueue(
        message: const TranslatableChatMessage(kind: TranslatableChatKind.superChat, plainText: 'Translate this'),
        presentationId: 'id',
        roomKey: 'room',
        epoch: const TranslationEpoch(),
        authorization: const TranslationAuthorization(
          effectiveCaption: false,
          effectiveSuperChat: true,
          effectiveVisibleChat: true,
          effectiveSpeech: false,
        ),
        translator: translator,
        targetLanguage: 'zh',
        reserveBudget: (_, _) {
          budget.reserveInFlight(7);
          return 7;
        },
        onSettleUsage: (usage, reserved) {
          settlements++;
          budget.settleUsage(costCents: usage.estimatedCostCents, reservedCents: reserved, isServerConfirmed: false);
        },
      );
      expect(translator.calls, calls);
      expect(settlements, 1);
      expect(budget.sessionCostCents, cost);
      expect(budget.inFlightEstimatedCents, 0);
      expect(registry.isCoolingDown(key), error.kind == TranslationErrorKind.rateLimited);
    });
  }

  for (final terminal in [TranslationErrorKind.authentication, TranslationErrorKind.quotaExceeded]) {
    test('T-07 speech retries with bounded delays and stops on ${terminal.name}', () async {
      final speech = FakeSpeechProvider();
      final controller = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
      addTearDown(controller.dispose);
      final delays = <int>[];
      await runZoned(
        () async {
          await controller.configureEndpoints(
            speechProvider: speech,
            audioSource: FakeAudioSource(),
            textTranslator: FakeTextTranslator(),
          );
          await controller.enterRoom(roomKey: 'r');
          for (final seconds in [1, 2, 4, 8, 16, 30, 30]) {
            final session = speech.lastSession!;
            session.controller.add(const SpeechFailure(network));
            await Future<void>.delayed(Duration.zero);
            expect(session.cancelled, isTrue);
            expect(controller.snapshot.state, TranslationRuntimeState.degraded);
            expect(delays.last, seconds);
            await Future<void>.delayed(Duration.zero);
            expect(speech.openCount, delays.length + 1);
          }
          speech.lastSession!.controller.add(SpeechFailure(TranslationError(terminal, 'stop', retryable: true)));
          await Future<void>.delayed(Duration.zero);
          expect(controller.snapshot.state, TranslationRuntimeState.failed);
          expect(delays, hasLength(7));
          expect(speech.openCount, 8);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, delay, callback) {
            if (delay > Duration.zero) delays.add(delay.inSeconds);
            return parent.createTimer(zone, Duration.zero, callback);
          },
        ),
      );
    });
  }
}
