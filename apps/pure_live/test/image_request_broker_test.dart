import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/app/image_request_broker.dart';

void main() {
  test('pause preserves the logical future and waits for cancel acknowledgement before reusing a slot', () async {
    final h = _Harness();
    addTearDown(h.close);
    final a = h.acquire('a');
    final b = h.acquire('b');
    final aResult = h.request('a', a);
    final bResult = h.request('b', b);
    await _flush();
    expect(h.transport.attempts, hasLength(2));

    a.dispose();
    final c = h.acquire('c');
    final cResult = h.request('c', c);
    await _flush();
    expect(h.transport.attempts.first.cancelCalls, 1);
    expect(h.broker.activeCount, 2);
    expect(h.transport.active, 2);
    expect(
      h.transport.attempts,
      hasLength(2),
      reason: 'a cancelled attempt still occupies its slot until acknowledged',
    );
    expect(aResult.done, isFalse);

    h.transport.attempts.first.acknowledgeCancellation();
    await _flush();
    expect(h.transport.attempts, hasLength(3));
    expect(h.transport.attempts.last.request.url, _url('c'));
    expect(h.transport.peakActive, 2);
    expect(aResult.done, isFalse, reason: 'ordinary preemption must not poison the shared image future');
    h.transport.attempts[1].succeed('b image');
    h.transport.attempts[2].succeed('c image');
    await _flush();
    expect(bResult.value, 'b image');
    expect(cResult.value, 'c image');

    final resumed = h.acquire('a');
    expect(resumed.cacheKey, a.cacheKey);
    final resumedResult = h.request('a', resumed);
    await _flush();
    expect(h.transport.attempts, hasLength(4));
    h.transport.attempts.last.succeed('a image after resume');
    await _flush();
    expect(aResult.value, 'a image after resume');
    expect(resumedResult.value, 'a image after resume');
    expect(aResult.error, isNull);
    expect(h.transport.peakActive, lessThanOrEqualTo(2));
    expect(h.broker.pendingCount, 0);
  });

  test('two owners of the same effective key share work and releasing one cannot cancel the other', () async {
    final h = _Harness(maxConcurrent: 1);
    addTearDown(h.close);
    final first = h.acquire('shared');
    final second = h.acquire('shared');
    final firstResult = h.request('shared', first);
    final secondResult = h.request('shared', second);
    await _flush();
    expect(first.cacheKey, second.cacheKey);
    expect(h.transport.attempts, hasLength(1));
    first
      ..dispose()
      ..dispose();
    await _flush();
    expect(h.transport.attempts.single.cancelCalls, 0);
    expect(h.broker.activeCount, 1);
    h.transport.attempts.single.succeed('one shared image');
    await _flush();
    expect(firstResult.value, 'one shared image');
    expect(secondResult.value, 'one shared image');
    second.dispose();
    expect(h.transport.attempts.single.cancelCalls, 0);
  });

  test('a late successful result from a paused attempt cannot complete the reacquired generation', () async {
    final h = _Harness(maxConcurrent: 1);
    addTearDown(h.close);
    final old = h.acquire('same');
    final originalResult = h.request('same', old);
    await _flush();
    final oldAttempt = h.transport.attempts.single;
    old.dispose();
    final current = h.acquire('same');
    final currentResult = h.request('same', current);
    await _flush();
    expect(current.cacheKey, old.cacheKey);
    expect(oldAttempt.cancelCalls, 1);
    expect(h.transport.attempts, hasLength(1));

    oldAttempt.succeed('obsolete bytes already in flight');
    await _flush();
    expect(originalResult.done, isFalse);
    expect(currentResult.done, isFalse);
    expect(h.transport.attempts, hasLength(2));
    h.transport.attempts.last.succeed('current bytes');
    await _flush();
    expect(originalResult.value, 'current bytes');
    expect(currentResult.value, 'current bytes');
    expect(h.transport.peakActive, 1);
  });

  test('capacity retires an ownerless queued job without starting its transport', () async {
    final h = _Harness(maxConcurrent: 1, maxPending: 2);
    addTearDown(h.close);
    final a = h.acquire('active');
    final aResult = h.request('active', a);
    final old = h.acquire('queued-old');
    final oldResult = h.request('queued-old', old);
    await _flush();
    expect(h.transport.attempts, hasLength(1));
    old.dispose();
    final newest = h.acquire('newest');
    final newestResult = h.request('newest', newest);
    await _flush();
    expect(oldResult.error, isA<ImageDownloadRetiredException>().having((e) => e.reason, 'reason', 'capacity'));
    expect(h.broker.pendingCount, 2);
    expect(h.transport.attempts, hasLength(1));
    expect(h.transport.attempts.single.cancelCalls, 0);
    h.transport.attempts.single.succeed('active complete');
    await _flush();
    expect(h.transport.attempts.last.request.url, _url('newest'));
    expect(h.transport.attempts.any((a) => a.request.url == _url('queued-old')), isFalse);
    h.transport.attempts.last.succeed('newest complete');
    await _flush();
    expect(aResult.value, 'active complete');
    expect(newestResult.value, 'newest complete');
    expect(h.broker.pendingCount, 0);
  });

  test('active capacity rejection is terminal and only its matching retired lease permits one retry', () async {
    final h = _Harness(maxConcurrent: 1, maxPending: 1);
    addTearDown(h.close);
    final a = h.acquire('active');
    final aResult = h.request('active', a);
    await _flush();
    final rejected = h.acquire('rejected');
    final rejectedResult = h.request('rejected', rejected);
    await _flush();
    expect(rejectedResult.done, isTrue, reason: 'capacity must settle rather than leave a hidden unbounded job');
    final error = rejectedResult.error!;
    expect(error, isA<ImageDownloadRetiredException>().having((e) => e.reason, 'reason', 'capacity'));
    expect(h.broker.pendingCount, 1);
    expect(h.transport.attempts.single.cancelCalls, 0);
    expect(rejected.canRetry(StateError('ordinary network failure')), isFalse);
    expect(rejected.canRetry(ImageDownloadRetiredException(reason: 'capacity', cacheKey: a.cacheKey)), isFalse);
    expect(rejected.canRetry(error), isTrue);
    expect(rejected.canRetry(error), isFalse);

    final fresh = h.acquire('rejected');
    expect(
      fresh.cacheKey,
      isNot(rejected.cacheKey),
      reason: 'terminal retirement must not reuse the failed memory key',
    );
    h.transport.attempts.single.succeed('first complete');
    await _flush();
    final freshResult = h.request('rejected', fresh);
    await _flush();
    h.transport.attempts.last.succeed('fresh retry');
    await _flush();
    expect(aResult.value, 'first complete');
    expect(freshResult.value, 'fresh retry');
    expect(h.broker.pendingCount, 0);
  });

  testWidgets('logical lifetime includes pause and resume rather than restarting the deadline', (tester) async {
    final h = _Harness(maxConcurrent: 1, lifetime: const Duration(seconds: 2));
    try {
      final first = h.acquire('deadline');
      final result = h.request('deadline', first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      first.dispose();
      h.transport.attempts.single.acknowledgeCancellation();
      await tester.pump();
      final resumed = h.acquire('deadline');
      final resumedResult = h.request('deadline', resumed);
      await tester.pump();
      expect(h.transport.attempts, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
      expect(result.done, isTrue, reason: 'resuming must not extend the original two-second lifetime');
      final error = result.error!;
      expect(error, isA<ImageDownloadRetiredException>().having((e) => e.reason, 'reason', 'deadline'));
      expect(resumedResult.error, same(error));
      expect(h.broker.pendingCount, 0);
      expect(
        h.broker.activeCount,
        1,
        reason: 'the deadline retires the job but still waits for transport cancellation',
      );
      expect(h.transport.attempts.last.cancelCalls, 1);
      expect(first.canRetry(error), isFalse, reason: 'a disposed owner cannot retry');
      expect(resumed.canRetry(error), isTrue);
      expect(resumed.canRetry(error), isFalse);
      h.transport.attempts.last.acknowledgeCancellation();
      await tester.pump();
      expect(h.broker.activeCount, 0);
      final fresh = h.acquire('deadline');
      expect(fresh.cacheKey, isNot(resumed.cacheKey));
      final freshResult = h.request('deadline', fresh);
      await tester.pump();
      h.transport.attempts.last.succeed('new deadline generation');
      await tester.pump();
      expect(freshResult.value, 'new deadline generation');
    } finally {
      final closing = h.close();
      await tester.pump();
      await closing;
    }
  });

  test('ordinary transport errors remain errors and never trigger automatic retry', () async {
    final h = _Harness(maxConcurrent: 1);
    addTearDown(h.close);
    final owner = h.acquire('failed');
    final result = h.request('failed', owner);
    await _flush();
    final failure = StateError('controlled transport failure');
    h.transport.attempts.single.fail(failure);
    await _flush();
    expect(result.error, same(failure));
    expect(owner.canRetry(failure), isFalse);
    expect(h.transport.attempts, hasLength(1));
    expect(h.broker.activeCount, 0);
    expect(h.broker.pendingCount, 0);
  });

  test('dispose settles queued jobs but completes only after active cancellation is acknowledged', () async {
    final h = _Harness(maxConcurrent: 1);
    addTearDown(h.close);
    final a = h.acquire('running');
    final b = h.acquire('queued');
    final aResult = h.request('running', a);
    final bResult = h.request('queued', b);
    await _flush();
    var closed = false;
    final closing = h.broker.dispose().then<void>((_) {
      closed = true;
    });
    await _flush();
    for (final result in [aResult, bResult]) {
      expect(result.error, isA<ImageDownloadRetiredException>().having((e) => e.reason, 'reason', 'disposed'));
    }
    expect(a.canRetry(aResult.error!), isFalse);
    expect(b.canRetry(bResult.error!), isFalse);
    expect(h.broker.pendingCount, 0);
    expect(closed, isFalse);
    expect(h.broker.activeCount, 1);
    expect(h.transport.attempts.single.cancelCalls, 1);
    final afterClose = h.request('queued', b);
    await _flush();
    expect(afterClose.error, isA<ImageDownloadRetiredException>().having((e) => e.reason, 'reason', 'disposed'));
    expect(() => h.acquire('new'), throwsA(isA<ImageDownloadRetiredException>()));
    h.transport.attempts.single.acknowledgeCancellation();
    await closing;
    expect(closed, isTrue);
    expect(h.broker.activeCount, 0);
    expect(h.transport.attempts, hasLength(1));
  });
}

String _url(String name) => 'https://images.example.test/$name.jpg';

// Drain only microtasks: no real delay, network, widget tree or short Timer.
Future<void> _flush() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.value();
  }
}

final class _Observed {
  new(Future<String> future) {
    unawaited(
      future.then<void>(
        (result) {
          value = result;
          done = true;
        },
        onError: (Object failure, StackTrace _) {
          error = failure;
          done = true;
        },
      ),
    );
  }

  bool done = false;
  String? value;
  Object? error;
}

final class _Harness {
  new({int maxConcurrent = 2, int maxPending = 16, Duration lifetime = const Duration(minutes: 2)}) {
    broker = ImageRequestBroker<String>(
      startAttempt: transport.start,
      maxConcurrentDownloads: maxConcurrent,
      maxPendingRequests: maxPending,
      requestLifetime: lifetime,
    );
  }

  final transport = _ControlledTransport();
  late final ImageRequestBroker<String> broker;
  final _leases = <ImageDownloadLease>[];

  ImageDownloadLease acquire(String name) {
    final lease = broker.acquire(url: _url(name), key: 'disk-$name');
    _leases.add(lease);
    return lease;
  }

  _Observed request(String name, ImageDownloadLease lease) => _Observed(
    broker.request(
      ImageDownloadRequest(
        url: _url(name),
        canonicalKey: ImageRequestBroker.canonicalManagedKey(lease.cacheKey)!,
        managedKey: lease.cacheKey,
        headers: const {},
        directive: 'DIRECT',
        maxBytes: 1024,
      ),
    ),
  );

  Future<void> close() async {
    for (final lease in _leases) {
      lease.dispose();
    }
    final closing = broker.dispose();
    for (final attempt in transport.attempts.where((a) => !a.settled).toList()) {
      attempt.acknowledgeCancellation();
    }
    await closing;
  }
}

final class _ControlledTransport {
  final attempts = <_ControlledAttempt>[];
  int active = 0;
  int peakActive = 0;

  ImageDownloadAttempt<String> start(ImageDownloadRequest request) {
    active++;
    if (active > peakActive) peakActive = active;
    final attempt = _ControlledAttempt(request, () {
      active--;
    });
    attempts.add(attempt);
    return ImageDownloadAttempt(result: attempt.result.future, cancel: attempt.cancel);
  }
}

final class _ControlledAttempt {
  new(this.request, this._settled);
  final ImageDownloadRequest request;
  final void Function() _settled;
  final result = Completer<String>();
  int cancelCalls = 0;
  bool settled = false;

  // Intentionally no immediate completion: cancellation and its acknowledgement
  // are separate externally controlled events.
  void cancel() => cancelCalls++;

  void acknowledgeCancellation() {
    expect(cancelCalls, greaterThan(0));
    fail(const _CancelledAttempt());
  }

  void succeed(String value) {
    if (settled) throw StateError('Controlled attempt completed twice');
    settled = true;
    _settled();
    result.complete(value);
  }

  void fail(Object error) {
    if (settled) throw StateError('Controlled attempt completed twice');
    settled = true;
    _settled();
    result.completeError(error);
  }
}

final class _CancelledAttempt implements Exception {
  const new();
}
