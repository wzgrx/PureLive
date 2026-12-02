import 'dart:async';
import 'dart:isolate';

import 'package:live_danmaku/src/frame_decode.dart';
import 'package:test/test.dart';

({int size, SendPort worker}) _where(List<int> bytes) => (size: bytes.length, worker: Isolate.current.controlPort);
int _length(List<int> bytes) => bytes.length;
int _exitWorker(List<int> bytes) => Isolate.exit();

final class _UnsendableDecoder {
  new(this.port);
  final ReceivePort port;
  int calls = 0;
  int call(List<int> bytes) {
    calls++;
    return bytes.length;
  }
}

void main() {
  test('D04.3: tiny costly frames really decode off UI and reuse one worker', () async {
    final frames = FrameDecode();
    addTearDown(frames.close);
    final results = <({int size, SendPort worker})>[];
    frames
      ..run([1], _where, results.add, requireOffload: true)
      ..run([1, 2], _where, results.add, requireOffload: true);
    expect(results, isEmpty);
    await frames.idle;
    expect(results.map((result) => result.size), [1, 2]);
    expect(results.first.worker, isNot(Isolate.current.controlPort));
    expect(results.last.worker, results.first.worker, reason: 'one session does not spawn an isolate per chat frame');
    expect(frames.pendingBytes, 0);
    expect(frames.pendingFrames, 0);
  });

  test('D04.3: required worker failure cannot silently re-run the decoder on UI', () async {
    final port = ReceivePort();
    addTearDown(port.close);
    final decoder = _UnsendableDecoder(port);
    var failures = 0;
    final frames = FrameDecode(onFailure: () => failures++);
    addTearDown(frames.close);
    final results = <int>[];
    frames
      ..run([1], decoder.call, results.add, requireOffload: true)
      ..run([2], _length, results.add, requireOffload: true);
    await frames.idle;
    expect(failures, 1);
    expect(decoder.calls, 0, reason: 'a non-sendable task is a visible failure, never a synchronous fallback');
    expect(results, isEmpty, reason: 'a failed strict decoder retires queued frames');
    expect(frames.pendingBytes, 0);
    expect(frames.pendingFrames, 0);
  });

  test('D04.3: async dispatch retains wire pressure and orders the next worker frame', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    final pressure = <bool>[];
    final frames = FrameDecode(maxBacklogBytes: 4, onPressure: pressure.add);
    addTearDown(frames.close);
    final order = <int>[];
    frames
      ..run([1], _length, (value) async {
        order.add(1);
        started.complete();
        await release.future;
        order.add(2);
      }, requireOffload: true)
      ..run([2], _length, (value) => order.add(3), requireOffload: true);
    await started.future.timeout(const Duration(seconds: 5));
    expect(order, [1]);
    expect(frames.pendingFrames, 2);
    expect(frames.pendingBytes, 2);
    expect(pressure, [true]);
    release.complete();
    await frames.idle;
    expect(order, [1, 2, 3]);
    expect(pressure.last, isFalse);
    expect(frames.pendingBytes, 0);
  });

  test('D04.3: generic small async dispatch also serializes reentrant arrivals', () async {
    final release = Completer<void>();
    final frames = FrameDecode();
    addTearDown(frames.close);
    final order = <int>[];
    frames
      ..run([1], _length, (value) async {
        order.add(value);
        await release.future;
        order.add(10);
      })
      ..run([2, 2], _length, order.add);
    expect(order, [1], reason: 'small generic control reply remains immediate');
    expect(frames.pendingFrames, 2);
    release.complete();
    await frames.idle;
    expect(order, [1, 10, 2]);
    expect(frames.pendingBytes, 0);
  });

  test('D04.3: worker exit releases its waiter and reports a strict failure', () async {
    var failures = 0;
    final frames = FrameDecode(onFailure: () => failures++);
    addTearDown(frames.close);
    final results = <int>[];
    frames.run([1], _exitWorker, results.add, requireOffload: true);
    await frames.idle.timeout(const Duration(seconds: 5));
    expect(failures, 1);
    expect(results, isEmpty);
    expect(frames.pendingBytes, 0);
    expect(frames.pendingFrames, 0);
  });

  test('D04.3: close before worker startup drops queued work and settles idle', () async {
    final frames = FrameDecode();
    final results = <int>[];
    frames
      ..run([1], _length, results.add, requireOffload: true)
      ..close();
    await frames.idle;
    expect(results, isEmpty);
    expect(frames.pendingBytes, 0);
    expect(frames.pendingFrames, 0);
  });
}
