import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

final class _BudgetHttp implements LiveHttp {
  int activations = 0;
  int reads = 0;
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    Object body;
    var status = 200;
    if (request.url.host == 'as.xiaohongshu.com') {
      return LiveResponse(status: 200, bytes: utf8.encode("function getdss(){return '12345'}"), url: request.url);
    }
    if (request.url.path.endsWith('/activate')) {
      activations++;
      if (activations > 4) throw StateError('Guest activation escaped its request budget');
      body = {
        'code': 0,
        'success': true,
        'data': {'user_id': '111111111111111111111111', 'session': 'synthetic-session-$activations'},
      };
    } else {
      reads++;
      if (reads > 5) throw StateError('Signed reads escaped their request budget');
      final code = reads == 2 ? -100 : -101;
      status = reads == 2 ? 200 : 406;
      body = {'code': code, 'success': false};
    }
    return LiveResponse(status: status, bytes: utf8.encode(jsonEncode(body)), url: request.url);
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}

final class _ControlledHttp implements LiveHttp {
  int activations = 0;
  int reads = 0;
  int ltReads = 0;
  bool blockActivation = false;
  bool blockDirectory = false;
  bool rotateNext = false;
  bool blockFirstLt = false;
  final activated = Completer<void>();
  final directoryStarted = Completer<void>();
  final ltStarted = Completer<void>();
  final activationGate = Completer<void>();
  final directoryGate = Completer<void>();
  final ltGate = Completer<void>();
  LiveRequest? blockedRequest;
  LiveResponse response(LiveRequest request, Object body, {int status = 200}) =>
      LiveResponse(status: status, bytes: utf8.encode(jsonEncode(body)), url: request.url);
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    if (request.url.host == 'as.xiaohongshu.com') {
      return LiveResponse(status: 200, bytes: utf8.encode("function getdss(){return '12345'}"), url: request.url);
    }
    if (request.url.path.endsWith('/activate')) {
      activations++;
      final id = activations;
      if (!activated.isCompleted) activated.complete();
      if (blockActivation) await activationGate.future;
      return response(request, {
        'code': 0,
        'success': true,
        'data': {
          'user_id': id == 1 ? '111111111111111111111111' : '222222222222222222222222',
          'session': 'synthetic-guest-$id',
        },
      });
    }
    if (request.url.path.endsWith('/lt')) {
      ltReads++;
      final id = ltReads;
      if (!ltStarted.isCompleted) ltStarted.complete();
      if (blockFirstLt && id == 1) await ltGate.future;
      return response(request, {
        'code': 0,
        'success': true,
        'data': {'a_lt': 'synthetic-token-$id'},
      });
    }
    reads++;
    if (rotateNext) {
      rotateNext = false;
      return response(request, {'code': -101, 'success': false}, status: 406);
    }
    if (blockDirectory && request.url.path.endsWith('/squarefeed')) {
      blockedRequest = request;
      if (!directoryStarted.isCompleted) directoryStarted.complete();
      await Future.any<void>([
        directoryGate.future,
        request.cancel!.whenCancelled.then<void>(
          (_) => throw const TransportFailure('xiaohongshu', TransportReason.cancelled),
        ),
      ]);
    }
    return response(request, {'code': 0, 'success': true, 'data': <Object?>[]});
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}

void main() {
  test('login expiry cannot skip the one guest-renewal budget', () async {
    final http = _BudgetHttp();
    final vault = MemoryCookieVault()..set('xiaohongshu', 'web_session=synthetic-login');
    final api = XiaohongshuRoomApi(http, loginCookies: vault, random: Random(1));
    await expectLater(api.categories(), throwsA(isA<RiskControl>()));
    expect(http.activations, 2);
    expect(http.reads, 3);
  });
  test('concurrent readers share one anonymous activation', () async {
    final http = _ControlledHttp()..blockActivation = true;
    final api = XiaohongshuRoomApi(http, random: Random(2));
    final a = api.categories();
    final b = api.categories();
    await http.activated.future;
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(http.activations, 1);
    http.activationGate.complete();
    await Future.wait([a, b]);
    expect(http.reads, 2);
    api.close();
  });
  test('caller cancellation reaches the current business request', () async {
    final http = _ControlledHttp();
    final api = XiaohongshuRoomApi(http, random: Random(3));
    await api.categories();
    http.blockDirectory = true;
    final cancel = CancelToken();
    final pending = api.directory(category: '0', cursor: '0', cancel: cancel);
    await http.directoryStarted.future;
    cancel.cancel();
    await expectLater(
      pending,
      throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.cancelled)),
    );
    expect(http.blockedRequest!.cancel!.isCancelled, true);
    api.close();
  });
  test('late LT cannot combine a retired session token with a new uid', () async {
    final http = _ControlledHttp()..blockFirstLt = true;
    final api = XiaohongshuRoomApi(http, random: Random(4));
    final old = api.pushIdentity('570565765145275512');
    await http.ltStarted.future;
    http.rotateNext = true;
    await api.categories();
    expect(http.activations, 2);
    final oldCheck = expectLater(
      old,
      throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.cancelled)),
    );
    http.ltGate.complete();
    await oldCheck;
    final current = await api.pushIdentity('570565765145275512');
    expect(current.uid, '222222222222222222222222');
    expect(current.cookie, contains('synthetic-guest-2'));
    expect(current.sid, 'synthetic-token-2');
    api.close();
  });
  test('one cancelled waiter cannot cancel another shared activation', () async {
    final http = _ControlledHttp()..blockActivation = true;
    final api = XiaohongshuRoomApi(http, random: Random(8));
    final cancel = CancelToken();
    final a = api.categories(cancel: cancel);
    final b = api.categories();
    await http.activated.future;
    final cancelled = expectLater(
      a,
      throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.cancelled)),
    );
    cancel.cancel();
    await cancelled;
    expect(http.activations, 1);
    http.activationGate.complete();
    await b;
    expect(http.reads, 1);
    api.close();
  });
}
