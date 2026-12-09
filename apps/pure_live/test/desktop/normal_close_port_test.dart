import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/app/desktop/normal_close_port.dart';

const _channel = MethodChannel('pure_live/window_close_test');
const _codec = StandardMethodCodec();
Future<Object?> _native(Object? args) {
  final result = Completer<Object?>();
  ui.channelBuffers.push(_channel.name, _codec.encodeMethodCall(MethodCall('closeRequested', args)), (data) {
    try {
      result.complete(data == null ? null : _codec.decodeEnvelope(data));
    } on Object catch (error, stack) {
      result.completeError(error, stack);
    }
  });
  return result.future;
}

Map<String, int> _ticket([int number = 1, int generation = 41]) => {'generation': generation, 'ticket': number};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late NormalClosePort port;
  late List<MethodCall> calls;
  late FutureOr<Object?> Function(MethodCall) answer;
  setUp(() {
    calls = [];
    answer = (call) => switch (call.method) {
      'getOwner' => {'generation': 41},
      'ready' => true,
      'reserveApprovedExit' => _ticket(),
      'approve' => true,
      'release' => true,
      _ => throw MissingPluginException(),
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return await answer(call);
    });
    port = NormalClosePort(channel: _channel);
  });
  tearDown(() {
    port.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });
  int count(String method) => calls.where((call) => call.method == method).length;

  test('ready must be acknowledged and a request received during readiness waits', () async {
    final entered = Completer<void>();
    final ready = Completer<bool>();
    var decisions = 0;
    final normal = answer;
    answer = (call) {
      if (call.method == 'ready') {
        entered.complete();
        return ready.future;
      }
      return normal(call);
    };
    final starting = port.initialize(() async {
      decisions++;
    });
    await entered.future;
    final pending = _native(_ticket());
    await pumpEventQueue();
    expect(port.isReady, isFalse);
    expect(decisions, 0);
    ready.complete(true);
    await starting;
    await pending;
    expect(port.isReady, isTrue);
    expect(decisions, 1);
    expect(count('release'), 1);
  });
  test('failed native readiness is an error and can be retried', () async {
    final normal = answer;
    answer = (call) => call.method == 'ready' ? false : normal(call);
    await expectLater(port.initialize(() async {}), throwsStateError);
    expect(port.isReady, isFalse);
    answer = normal;
    await port.initialize(() async {});
    expect(port.isReady, isTrue);
  });
  test('cancel or hide decision releases only its exact token without approval', () async {
    var decisions = 0;
    await port.initialize(() async {
      decisions++;
    });
    expect(await _native(_ticket(7)), isTrue);
    expect(decisions, 1);
    expect(count('approve'), 0);
    expect(count('reserveApprovedExit'), 0);
    expect(calls.last.method, 'release');
    expect(calls.last.arguments, _ticket(7));
  });
  test('duplicate same-token notifications share one decision and one release', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    var decisions = 0;
    await port.initialize(() async {
      decisions++;
      if (!entered.isCompleted) entered.complete();
      await release.future;
    });
    final one = _native(_ticket(8));
    await entered.future;
    final two = _native(_ticket(8));
    try {
      await pumpEventQueue();
      expect(decisions, 1);
    } finally {
      release.complete();
    }
    await Future.wait([one, two]);
    expect(count('release'), 1);
  });
  test('notification exit waits for addressed host close, not an approve Success reply', () async {
    final entered = Completer<void>();
    final nativeApproval = Completer<bool>();
    final normal = answer;
    answer = (call) {
      if (call.method == 'approve') {
        entered.complete();
        return nativeApproval.future;
      }
      return normal(call);
    };
    var completed = false;
    await port.initialize(() async {
      expect(await port.approveExit(), isTrue);
      completed = true;
    });
    final pending = _native(_ticket(9));
    await entered.future;
    await pumpEventQueue();
    expect(completed, isFalse);
    expect(count('reserveApprovedExit'), 0);
    port.hostClosed();
    expect(await pending, isFalse, reason: 'The native owner ended; this is no new decision reply');
    expect(completed, isTrue);
    expect(count('approve'), 1);
    expect(count('release'), 0);
    nativeApproval.complete(false); // Test cleanup only, never counted as native success.
  });
  test('explicit tray and uninstall approvals join and finish only when host ends', () async {
    final entered = Completer<void>();
    final nativeApproval = Completer<bool>();
    final normal = answer;
    answer = (call) {
      if (call.method == 'approve') {
        entered.complete();
        return nativeApproval.future;
      }
      return normal(call);
    };
    await port.initialize(() async {});
    final first = port.approveExit();
    final second = port.approveExit();
    await entered.future;
    expect(identical(first, second), isTrue);
    expect(count('reserveApprovedExit'), 1);
    expect(count('approve'), 1);
    port.hostClosed();
    expect(await Future.wait([first, second]), [true, true]);
    expect(count('release'), 0);
    nativeApproval.complete(false);
  });
  test('queued true acknowledgement alone is not a successful host close', () async {
    await port.initialize(() async {});
    var completed = false;
    final pending = port.approveExit().then((value) {
      completed = true;
      return value;
    });
    await pumpEventQueue();
    expect(completed, isFalse);
    port.hostClosed();
    expect(await pending, isTrue);
  });
  test('refused explicit approval releases its reservation and next exit can retry', () async {
    var ticket = 0;
    var approvals = 0;
    final normal = answer;
    answer = (call) {
      if (call.method == 'reserveApprovedExit') return _ticket(++ticket);
      if (call.method == 'approve') return ++approvals > 1;
      return normal(call);
    };
    await port.initialize(() async {});
    expect(await port.approveExit(), isFalse);
    expect(count('release'), 1);
    final retry = port.approveExit();
    await pumpEventQueue();
    expect(count('reserveApprovedExit'), 2);
    expect(count('approve'), 2);
    port.hostClosed();
    expect(await retry, isTrue);
    expect(calls.where((call) => call.method == 'release').single.arguments, _ticket());
  });
  test('failure remains the original platform error even if reservation release fails', () async {
    final normal = answer;
    answer = (call) {
      if (call.method == 'approve') throw PlatformException(code: 'generated-approve');
      if (call.method == 'release') throw PlatformException(code: 'generated-release');
      return normal(call);
    };
    await port.initialize(() async {});
    await expectLater(
      port.approveExit(),
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'generated-approve')),
    );
    expect(count('release'), 1);
  });
  test('decision error is not replaced by release error', () async {
    final normal = answer;
    answer = (call) {
      if (call.method == 'release') throw PlatformException(code: 'generated-release');
      return normal(call);
    };
    await port.initialize(() async {
      throw PlatformException(code: 'generated-decision');
    });
    await expectLater(
      _native(_ticket()),
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'generated-decision')),
    );
  });
  for (final args in [
    <String, Object>{'generation': 40, 'ticket': 1},
    <String, Object>{'generation': 41, 'ticket': 0},
    <String, Object>{'generation': 41, 'ticket': 1.0},
  ]) {
    test('invalid or stale request cannot trigger a close: $args', () async {
      var decisions = 0;
      await port.initialize(() async {
        decisions++;
      });
      await expectLater(_native(args), throwsA(isA<PlatformException>()));
      expect(decisions, 0);
      expect(count('approve'), 0);
      expect(count('release'), 0);
    });
  }
  test('a reservation for another generation is rejected before approval', () async {
    final normal = answer;
    answer = (call) => call.method == 'reserveApprovedExit' ? _ticket(1, 42) : normal(call);
    await port.initialize(() async {});
    await expectLater(port.approveExit(), throwsStateError);
    expect(count('approve'), 0);
  });
  test('retirement while decision waits sends no late native action', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    await port.initialize(() async {
      entered.complete();
      await release.future;
    });
    final pending = _native(_ticket());
    await entered.future;
    port.dispose();
    release.complete();
    expect(await pending, isFalse);
    expect(count('approve'), 0);
    expect(count('release'), 0);
    await expectLater(port.approveExit(), throwsStateError);
  });
}
