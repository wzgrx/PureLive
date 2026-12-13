import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;

/// Anonymous public pages have no access to the application's account store.
/// No JS handlers or general native scripting methods are exposed to pages.
class PublicRedPages implements PublicLivePages, LiveTextPages {
  static const _port = MethodChannel('astra/public-visitor');
  static int _sequence = 0;
  static const _agent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/139.0.0.0 Safari/537.36';
  final _pending = <(String?,String),Future<Json>>{};
  final _feeds = <String,Stream<Json>>{};
  final _snapshots = <(String?,String),(DateTime,Json)>{};

  @override
  Future<Json> directory({String? category,String cursor = '0'}) {
    if ((category != null && !RegExp(r'^\d{1,8}$').hasMatch(category)) || cursor.isEmpty ||
        cursor.length > 128 || RegExp(r'[\x00-\x1f]').hasMatch(cursor)) {
      throw const Failure(Problem.malformed,'分区参数无效');
    }
    final key = (category,cursor);
    final previous = _snapshots[key];
    if (previous != null && DateTime.now().difference(previous.$1) <
        (category == null ? const Duration(minutes:5) : const Duration(seconds:24))) {
      return Future.value(previous.$2);
    }
    return _pending[key] ??= _page({'category':category,'cursor':cursor}).first.then((value) {
      if (value['kind'] != 'catalog') throw const Failure(Problem.unavailable,'未取得公开目录');
      _snapshots.remove(key);
      if (_snapshots.length >= 12) _snapshots.remove(_snapshots.keys.first);
      _snapshots[key] = (DateTime.now(),value);
      return value;
    }).whenComplete(() { _pending.remove(key); });
  }

  @override
  Stream<Json> messages(String room) {
    if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(room)) {
      throw const Failure(Problem.malformed,'小红书场次无效');
    }
    return _shared('xiaohongshu',room);
  }

  @override
  Stream<Json> comments(RoomId id) {
    final valid = switch (id.source) {
      'tiktok' => RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9._]{0,23}$').hasMatch(id.value) && !id.value.endsWith('.'),
      'jdlive' => RegExp(r'^[1-9]\d{4,17}$').hasMatch(id.value),
      _ => false,
    };
    if (!valid) throw const Failure(Problem.malformed,'无效的访客页面');
    return _shared(id.source,id.value);
  }

  Stream<Json> _shared(String site,String room) {
    final key = '$site/$room';
    return _feeds.putIfAbsent(key,() {
      late final StreamController<Json> output;
      late final Stream<Json> feed;
      StreamSubscription<Json>? events;
      void remove() {
        if (identical(_feeds[key],feed)) _feeds.remove(key);
      }
      output = StreamController<Json>.broadcast(
        onListen:() {
          events = _page({'room':room,'site':site}).listen(output.add,
              onDone:() { remove(); unawaited(output.close()); },
              onError:(Object error) { remove(); output.addError(error); unawaited(output.close()); },
              cancelOnError:true);
        },
        onCancel:() { remove(); unawaited(events?.cancel()); },
      );
      feed = output.stream;
      return feed;
    });
  }

  Stream<Json> _page(Json task) {
    final id = (++_sequence).toString();
    final room = task['room'] as String?;
    final site = task['site'] ?? 'xiaohongshu';
    final target = switch (site) {
      'tiktok' => Uri.https('www.tiktok.com','/@$room/live'),
      'jdlive' => Uri.https('lives.jd.com','/').replace(fragment:'/$room'),
      _ => Uri.https('www.xiaohongshu.com',room == null ? '/livelist' : '/livestream/$room'),
    };
    final command = <String,Object?>{'id':id,...task};
    late final StreamController<Json> output;
    web.HeadlessInAppWebView? view;
    Timer? wait,deadline;
    bool stopped = false, started = false;
    Future<void> stop() async {
      if (stopped) return;
      stopped = true;
      wait?.cancel();
      deadline?.cancel();
      try {
        if (Platform.isAndroid) {
          await _port.invokeMethod<void>('end',{'id':id});
        } else if (started || view?.webViewController != null) {
          await view?.dispose();
        }
      } catch (_) {}
    }
    void fail(Object problem) {
      if (stopped) return;
      final unsupported = problem is MissingPluginException ||
          problem is PlatformException && problem.code == 'unsupported';
      output.addError(unsupported
          ? const Failure(Problem.unsupported,'系统 WebView 缺少独立游客环境，请使用直播间链接')
          : problem is Failure ? problem : const Failure(Problem.unavailable,'直播访客页面暂不可用'));
      unawaited(stop());
      unawaited(output.close());
    }

    Future<void> read() async {
      if (stopped) return;
      try {
        final result = Platform.isAndroid
            ? await _port.invokeMethod<String>('read',{'id':id}).timeout(const Duration(seconds:6))
            : await view?.webViewController?.evaluateJavascript(
                source:"window.__astraPublicItems ? window.__astraPublicItems() : ''")
                .timeout(const Duration(seconds:6));
        if (stopped) return;
        final empty = result is! String || result.isEmpty;
        if (!empty) {
          if (result.length > 2097152) throw const FormatException('数据量过大');
          final message = jsonDecode(result);
          if (message is! Json) throw const FormatException('页面消息无效');
          if (message['kind'] == 'unavailable') throw const Failure(Problem.unavailable,'直播访客页面尚未就绪');
          if (message['kind'] == 'closed') throw const Failure(Problem.transport,'直播间消息已断开');
          if (room == null && message['kind'] == 'catalog' ||
              room != null && (message['kind'] == 'chat' || site != 'xiaohongshu' && message['kind'] == 'waiting') && message['room'] == room &&
              (site == 'xiaohongshu' || message['site'] == site)) {
            deadline?.cancel();
            output.add(message);
            if (room == null) { unawaited(output.close()); return; }
          }
        }
        wait = Timer(Duration(milliseconds:empty ? 250 : 50),() => unawaited(read()));
      } catch (e) { fail(e); }
    }

    Future<void> start() async {
      deadline = Timer(const Duration(seconds:28),() =>
          fail(const Failure(Problem.unavailable,'直播访客页面初始化超时')));
      try {
        if (Platform.isAndroid) {
          await _port.invokeMethod<void>('start',command);
        } else {
          final source = await rootBundle.loadString(site == 'xiaohongshu' ? 'assets/guest/xhs.js' : 'assets/guest/room_text.js');
          if (stopped) return;
          view = web.HeadlessInAppWebView(
            initialSize:const Size(1280,900),
            initialSettings:web.InAppWebViewSettings(
              incognito:true,userAgent:_agent,transparentBackground:true,
              mediaPlaybackRequiresUserGesture:true,useShouldOverrideUrlLoading:true,
              javaScriptCanOpenWindowsAutomatically:false,
            ),
            initialUrlRequest:web.URLRequest(url:web.WebUri.uri(target)),
            initialUserScripts:UnmodifiableListView([
              web.UserScript(source:source.replaceFirst('__VISITOR_TASK__',jsonEncode(task)),
                  injectionTime:web.UserScriptInjectionTime.AT_DOCUMENT_START,forMainFrameOnly:true),
            ]),
            shouldOverrideUrlLoading:(_,action) async {
              final link = action.request.url;
              final ok = link != null && link.scheme == 'https' && link.host == target.host &&
                  link.userInfo.isEmpty && !link.hasPort && link.path == target.path &&
                  (site != 'jdlive' || link.fragment.split('?').first.split('/').elementAtOrNull(1) == room);
              return ok ? web.NavigationActionPolicy.ALLOW : web.NavigationActionPolicy.CANCEL;
            },
          );
          await view!.run();
          started = true;
          if (stopped) { await view!.dispose(); return; }
        }
        if (!stopped) await read();
      } catch (e) { fail(e); }
    }
    output = StreamController<Json>(onListen:() => unawaited(start()),onCancel:stop);
    return output.stream;
  }
}
