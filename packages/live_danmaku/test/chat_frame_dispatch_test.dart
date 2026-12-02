import 'dart:async';
import 'dart:isolate';

import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

List<int> _decode(List<int> bytes) => bytes;

final class _Channel implements SocketChannel {
  final incoming = StreamController<Object?>.broadcast(sync: true);
  @override
  Stream<Object?> get stream => incoming.stream;
  @override
  void add(Object data) {}
  @override
  Future<void> close([int? code, String? reason]) async {}
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
}

final class _Connection extends DanmakuSocketConnection<String> {
  new(this.channel)
    : super(
        site: 'synthetic-chat',
        policy: const DanmakuSocketPolicy(heartbeatInterval: Duration.zero),
        connector: (endpoint, {required headers, required protocols, required route, required connectTimeout}) async =>
            channel,
      );
  final _Channel channel;
  Future<void> Function()? afterChunks;
  DanmakuSocketSession? currentSession;
  @override
  Future<DanmakuSocketTarget> target(String args, DanmakuRun run) async =>
      DanmakuSocketTarget(endpoints: [Uri.parse('ws://synthetic.invalid')]);
  @override
  void onOpen(DanmakuSocketSession session) {
    currentSession = session;
    session.ready();
  }

  @override
  Object? heartbeatFrame(DanmakuSocketSession session) => null;
  @override
  void onData(DanmakuSocketSession session, Object? data) {
    if (data is! List<int>) return;
    session.decodeChatFrame(data, _decode, (values, frame) async {
      if (!await frame.forEach(
        values,
        (value) => session.message(
          LiveMessage(
            type: LiveMessageType.chat,
            userName: 'synthetic',
            message: '$value',
            color: LiveMessageColor.white,
          ),
        ),
      )) {
        return;
      }
      await afterChunks?.call();
    });
  }
}

void main() {
  test('D04.3: costly synchronous listeners yield UI events before the batch ends', () async {
    final channel = _Channel();
    final connection = _Connection(channel);
    final uiEvent = ReceivePort();
    addTearDown(uiEvent.close);
    addTearDown(connection.close);
    var received = 0;
    final eventAt = Completer<int>();
    final done = Completer<void>();
    uiEvent.listen((_) {
      if (!eventAt.isCompleted) eventAt.complete(received);
    });
    connection.events.listen((event) {
      if (event is! DanmakuReceived) return;
      received++;
      if (received == 1) {
        uiEvent.sendPort.send(null);
        // Actual synchronous consumer work must count toward the turn budget.
        final cost = Stopwatch()..start();
        while (cost.elapsed < const Duration(milliseconds: 3)) {}
      }
      if (received == 1000) done.complete();
    });
    await connection.connect('test');
    channel.incoming.add(List<int>.generate(1000, (i) => i));
    await done.future.timeout(const Duration(seconds: 5));
    expect(
      await eventAt.future.timeout(const Duration(seconds: 5)),
      lessThan(32),
      reason: 'the 2ms consumer budget must yield before the count-only32 limit',
    );
    expect(received, 1000, reason: 'yielding preserves the full batch');
  });

  test('D04.3: rejoin of the same run cannot resume an old frame on its new epoch', () async {
    final channel = _Channel();
    final connection = _Connection(channel);
    addTearDown(connection.close);
    final reopened = Completer<void>();
    final finished = Completer<void>();
    final received = <String>[];
    var trailingActions = 0;
    connection.afterChunks = () async {
      trailingActions++;
      if (!finished.isCompleted) finished.complete();
    };
    connection.events.listen((event) {
      if (event is! DanmakuReceived) return;
      received.add(event.message.message);
      if (received.length == 1) {
        unawaited(
          connection.currentSession!
              .reopen(DanmakuSocketTarget(endpoints: [Uri.parse('ws://synthetic.invalid/rejoined')]))
              .then((_) => reopened.complete()),
        );
      }
    });
    await connection.connect('test');
    channel.incoming.add(List<int>.generate(1000, (i) => i));
    await reopened.future.timeout(const Duration(seconds: 5));
    channel.incoming.add([777]);
    await finished.future.timeout(const Duration(seconds: 5));
    expect(received, ['0', '777']);
    expect(trailingActions, 1, reason: 'only the new frame may run its post-message action');
  });

  test('D04.3: leaving inside a synchronous listener cancels the rest of that epoch', () async {
    final channel = _Channel();
    final connection = _Connection(channel);
    addTearDown(connection.close);
    final closed = Completer<void>();
    var received = 0;
    var trailingActions = 0;
    connection.afterChunks = () async {
      trailingActions++;
    };
    connection.events.listen((event) {
      if (event is! DanmakuReceived) return;
      received++;
      if (received == 1) unawaited(connection.close().then((_) => closed.complete()));
    });
    await connection.connect('test');
    channel.incoming.add(List<int>.generate(1000, (i) => i));
    await closed.future.timeout(const Duration(seconds: 5));
    expect(received, 1);
    expect(trailingActions, 0, reason: 'no old frame end/notices after its run was retired');
  });
}
