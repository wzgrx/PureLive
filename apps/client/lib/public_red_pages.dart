import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;

import 'linux_guest.dart';

part 'public_chat_delivery.dart';

/// Anonymous public pages have no access to the application's account store.
/// No JS handlers or general native scripting methods are exposed to pages.
class PublicRedPages implements ProgrammeTextPages, TikTokDirectory, BaiduDirectory, GuestVideos {
  static const _port = MethodChannel('astra/public-visitor');
  static int _sequence = 0;
  static const _agent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/139.0.0.0 Safari/537.36';
  final _pending = <(String?,String),Future<Json>>{};
  final _feeds = <(String,String,ChatBroadcast?),Stream<Json>>{};
  final _snapshots = <(String?,String),(DateTime,Json)>{};

  @override
  Future<Json> directory({String? category,String cursor = '0'}) {
    if ((category != null && !RegExp(r'^\d{1,8}$').hasMatch(category)) || cursor.isEmpty ||
        cursor.length > 128 || RegExp(r'[\x00-\x1f]').hasMatch(cursor)) {
      throw const Failure(Problem.malformed,'分区已变更，请刷新');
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
      throw const Failure(Problem.malformed,'房间标识无效');
    }
    return _shared('xiaohongshu',room);
  }

  @override
  Stream<Json> comments(RoomId id)=>_comments(id,null);

  @override
  Stream<Json> commentsFor(ChatBroadcast programme)=>_comments(programme.room,programme);

  Stream<Json> _comments(RoomId id,ChatBroadcast? programme) {
    final valid = switch (id.source) {
      'tiktok' => RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9._]{0,23}$').hasMatch(id.value) && !id.value.endsWith('.'),
      'jdlive' => RegExp(r'^[1-9]\d{4,17}$').hasMatch(id.value),
      _ => false,
    };
    if (!valid) throw const Failure(Problem.malformed,'房间标识无效');
    if (id.source=='jdlive' && programme!=null) {
      if (programme.replay || programme.occurrence.isNotEmpty && programme.occurrence!=id.value ||
          programme.channel.isNotEmpty && programme.channel!=id.value) {
        throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
      }
      // The host projects raw rows, not sender identities. Leave the
      // per-listener binding to PageComments so the recorder and player
      // never open two web views solely because one lacks a shop name.
      return _shared(id.source,id.value,(room:id,channel:id.value,anchor:'',
          occurrence:id.value,started:null,replay:false));
    }
    return _shared(id.source,id.value,programme);
  }

  Stream<Json> _shared(String site,String room,[ChatBroadcast? programme]) {
    // A public occurrence number can bind a TikTok entry confirmation.
    // The rest of the programme metadata stays local to the subscription.
    final key=(site,room,programme);
    return _feeds.putIfAbsent(key,() {
      late final StreamController<Json> output;
      late final Stream<Json> feed;
      StreamSubscription<Json>? events;
      int readers=0,slow=0;
      bool held=false;
      void balance() {
        final pause=readers>0 && slow==readers;
        if (pause==held) return;
        held=pause;
        if (held) {
          events?.pause();
        } else {
          events?.resume();
        }
      }
      Timer? check;
      void remove() {
        check?.cancel();
        check=null;
        if (identical(_feeds[key],feed)) _feeds.remove(key);
      }
      // Share an isolated page, not the subscriber's transcript. A recorder
      // opened halfway through a programme only needs current readiness and
      // audience values. Replaying earlier rows here would duplicate XML.
      final counts=<String,Object?>{};
      var observed=0;
      String broadcast='';
      bool waiting=false,ready=false;
      // One timer per shared document. A quiet list can outlive a JD
      // broadcast or a TikTok programme on a stable presenter page.
      void monitorProgramme() {
        if (programme==null || !waiting || check!=null) return;
        final bound=site=='tiktok' && (programme.occurrence.isNotEmpty || programme.started!=null);
        if (site!='jdlive' && !bound) return;
        check=Timer.periodic(const Duration(minutes:3),(_) {
          if (output.isClosed || !output.hasListener || !waiting || held) return;
          output.add({'site':site,'room':room,'kind':'verifyProgramme',
            'view':observed,'broadcast':broadcast});
        });
      }
      void forward(Json page) {
        if (output.isClosed || !output.hasListener) return;
        if (site=='xiaohongshu' && page['kind']=='chat') {
          final items=page['events'];
          if (items is List && items.isNotEmpty) {
            ready=true;
            for (final item in items.whereType<Json>().take(256)) {
              if (item['type']!='refresh') continue;
              for (final field in const ['online','total']) {
                final number=Room.count(item[field]);
                if (number!=null) counts[field]=number;
              }
            }
          }
        } else if (programme!=null) {
          final view=page['view'];
          if (view is int && view<observed) return;
          final show=page['broadcast'];
          if (show is String && show.isNotEmpty) {
            if (programme.occurrence.isNotEmpty && show!=programme.occurrence ||
                broadcast.isNotEmpty && show!=broadcast) {
              remove();
              output.addError(const Failure(Problem.offline,'直播场次已变化，请刷新房间'));
              unawaited(events?.cancel());
              unawaited(output.close());
              return;
            }
            broadcast=show;
          }
          if (view is int && view>observed) {
            // Keep explicit withdrawals for subscribers joining after a
            // remount, without replaying the previous document's numbers.
            for (final key in counts.keys.toList()) { counts[key]=null; }
            // A replacement can signal only its counters before its
            // first row. Continue monitoring the already opened page.
            waiting=waiting && observed>0;
            observed=view;
            ready=false;
          }
          final update=page['counts'];
          if (update is Map) {
            for (final field in const ['online','total']) {
              if (!update.containsKey(field)) continue;
              final number=Room.count(update[field]);
              if (number!=null || update[field]==null) counts[field]=number;
            }
          }
          final rows=page['events'];
          final entered=page['kind']=='ready' &&
              PublicComment.confirmsDelivery(site,room,programme.occurrence,page);
          if (entered) ready=true;
          if (entered || page['kind']=='waiting' || page['kind']=='chat') {
            waiting=true;
            monitorProgramme();
          }
          if (!ready && rows is List) {
            ready=rows.whereType<Json>().take(64).any((row) {
              if (row['history']==true || row['removed']==true) return false;
              return PublicComment.read(programme,row)?.kind==ChatKind.text;
            });
          }
        }
        output.add(page);
      }
      output = StreamController<Json>.broadcast(
        onListen:() {
          // Only the public numeric programme ID is needed to reject a
          // different room on a reused TikTok presenter page.
          final live=programme?.occurrence??'';
          final expected=site=='tiktok'?TikTokLiveLink.number(live):'';
          events = _page({'room':room,'site':site,if (expected.isNotEmpty) 'broadcast':expected}).listen(forward,
              onDone:() { remove(); unawaited(output.close()); },
              onError:(Object error) {
                remove();
                if (output.isClosed) return;
                output.addError(error);
                unawaited(output.close());
              },
              cancelOnError:true);
        },
        onCancel:() {
          remove();
          counts.clear();
          waiting=false;
          ready=false;
          observed=0;
          broadcast='';
          unawaited(events?.cancel());
        },
      );
      feed=Stream<Json>.multi((sink) {
        if (site=='xiaohongshu' && ready) {
          sink.add({'kind':'chat','room':room,'events':[{'type':'refresh',...counts}]});
        } else if (waiting || counts.isNotEmpty) {
          sink.add({'site':site,'room':room,'view':observed,'broadcast':broadcast,
            'kind':ready?'ready':waiting?'waiting':'audience',
            'counts':Map<String,Object?>.of(counts)});
        }
        readers++;
        final delivery=_VisitorDelivery(sink,(paused) {
          slow+=paused?1:-1;
          balance();
        },(pressed) {
          if (pressed) slow--;
          readers--;
          if (readers>0) {
            balance();
          } else {
            // Let broadcast.onCancel dispose the last reader's page
            // without waking its polling loop for one extra read.
            held=false;
          }
        });
        delivery.listen(output.stream);
        // A late listener can wake a visitor held by a slower recorder.
        balance();
      },isBroadcast:true);
      return feed;
    });
  }

  @override
  Future<Json> publicBaidu(String category) {
    final channel=DirectoryArea('baidulive',category);
    if (!channel.valid || channel.code!=category) {
      throw const Failure(Problem.malformed,'未找到当前频道');
    }
    return _page({'site':'baidulive','category':category}).first;
  }

  @override
  Future<Json> publicLive(String category) {
    if (category.isNotEmpty && !DirectoryArea('tiktok',category).valid) {
      throw const Failure(Problem.malformed,'无效的 TikTok 直播分区');
    }
    return _page({'site':'tiktok','category':category}).first;
  }

  @override
  Future<Json> videoPage(String site,String identity) {
    if (!const {'douyu','douyin','tiktok','xiaohongshu','kuaishou','instagram'}.contains(site) ||
        publicVideoPage(site,identity) == null) {
      throw const Failure(Problem.malformed,'视频页面无效');
    }
    return _page({'site':'videos','videoSite':site,'identity':identity}).first;
  }

  // Compare the same public resource as the document observer. A server
  // may append a slash, preserve the presenter's case or spell a gaming
  // tag with spaces. Never normalize another category or a video URL.
  static bool _sameVisit(Uri target,Uri? link,{required bool directoryOrChat,
      bool resource=false}) {
    if (link==null || link.scheme!='https' || link.host!=target.host ||
        link.userInfo.isNotEmpty || link.hasPort) return false;
    if (directoryOrChat && target.host=='www.tiktok.com') {
      String? key(Uri uri) {
        try {
          if (RegExp(r'%(?:2f|5c)',caseSensitive:false).hasMatch(uri.path)) return null;
          final path=Uri.decodeComponent(uri.path).replaceFirst(RegExp(r'/$'),'');
          if (path.startsWith('/live/category/gaming/')) return path.replaceAll(RegExp(r'\s+'),'_');
          if (path.startsWith('/@') && path.endsWith('/live')) return path.toLowerCase();
          return path;
        } on FormatException { return null; }
        on ArgumentError { return null; }
      }
      final expected=key(target);
      return expected!=null && key(link)==expected;
    }
    if (link.path!=target.path) return false;
    if (target.host!='lives.jd.com') return true;
    if (!link.hasFragment) return resource;
    final path=link.fragment.split(RegExp(r'[?&]')).first;
    return path==target.fragment || path==target.fragment+'/' || path==target.fragment+'/live';
  }

  Stream<Json> _page(Json task) {
    final id = (++_sequence).toString();
    final room = task['room'] as String?;
    final site = task['site'] as String? ?? 'xiaohongshu';
    final target = switch (site) {
      'videos' => publicVideoPage(task['videoSite'] as String,task['identity'] as String)!,
      'baidulive' => Uri.https('live.baidu.com','/'),
      'tiktok' when room == null => TikTokLiveLink.directory(task['category'] as String) ??
          (throw const Failure(Problem.malformed,'无效的 TikTok 直播分区')),
      'tiktok' => Uri.https('www.tiktok.com','/@$room/live'),
      'jdlive' => Uri.https('lives.jd.com','/').replace(fragment:'/$room'),
      _ => Uri.https('www.xiaohongshu.com',room == null ? '/livelist' : '/livestream/$room'),
    };
    final command = <String,Object?>{'id':id,...task};
    late final StreamController<Json> output;
    LinuxPublicPage? linux;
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
        } else if (Platform.isLinux) {
          await linux?.close();
        } else if (started || view?.webViewController != null) {
          await view?.dispose();
        }
      } catch (_) {}
    }
    Failure pageFailure(int? status) => switch (status) {
      429 => const Failure(Problem.throttled,'请求频繁，请稍后再试'),
      451 => const Failure(Problem.unavailable,'平台未在当前地区提供此内容'),
      401 => const Failure(Problem.login,'平台要求登录后查看'),
      403 => const Failure(Problem.unavailable,'平台未开放该访客页面，请在官网查看'),
      _ => const Failure(Problem.transport,'访客页面加载失败，请稍后重试'),
    };

    void fail(Object problem) {
      if (stopped || output.isClosed) return;
      if (problem is TimeoutException) {
        problem=const Failure(Problem.transport,'访客页面连接已中断');
      }
      if (problem is PlatformException) {
        if (problem.code=='pageStatus') {
          problem=pageFailure(problem.details is int ? problem.details as int : null);
        } else if (problem.code=='busy') {
          problem=const Failure(Problem.throttled,'访客页面正在加载，请稍后重试');
        } else if (problem.code=='oversize') {
          problem=const Failure(Problem.malformed,'访客页面数据量过大');
        }
      }
      final unsupported = problem is MissingPluginException || problem is UnsupportedError ||
          problem is UnimplementedError ||
          problem is PlatformException && problem.code == 'unsupported';
      output.addError(unsupported
          ? const Failure(Problem.unsupported,'系统 WebView 缺少独立游客环境，请使用直播间链接')
          : problem is Failure ? problem : const Failure(Problem.unavailable,'直播访客页面暂不可用'));
      unawaited(stop());
      unawaited(output.close());
    }

    var silentReads=0;
    bool waitingForReader=false;
    // A long-lived visitor can lose its document after initialization.
    // The hosts return an empty string for a missing reader. Count only
    // consecutive foreground polls, never time asleep or under pressure.
    final readClock=Stopwatch()..start();
    int? missingSince;
    int? lastMissing;
    // A top-level reload restarts the in-page view counter. Translate
    // document-local counters to one sequence for all host subscribers.
    String? mountedDocument;
    int mountedList=0,sequence=0;
    final departed=<String>{};
    Future<void> read() async {
      if (stopped) return;
      // Do not transfer pressure into the controller's private buffer.
      // Only the scheduled read can park here. A read already awaiting
      // a platform response still owns the next timer.
      if (output.isPaused) {
        waitingForReader=true;
        return;
      }
      try {
        final result = Platform.isAndroid
            ? await _port.invokeMethod<String>('read',{'id':id}).timeout(const Duration(seconds:6))
            : Platform.isLinux
            ? await linux!.read().timeout(const Duration(seconds:6))
            : await view?.webViewController?.evaluateJavascript(
                source:"window.__astraPublicItems ? window.__astraPublicItems() : ''")
                .timeout(const Duration(seconds:6));
        if (stopped) return;
        final missing=result is! String || result.isEmpty;
        if (room!=null && missing) {
          final tick=readClock.elapsedMilliseconds;
          final previous=lastMissing;
          if (previous==null || tick-previous>1500) missingSince=tick;
          lastMissing=tick;
          if (tick-missingSince!>=28000) {
            throw const Failure(Problem.transport,'访客页面连接已中断');
          }
        } else {
          missingSince=null;
          lastMissing=null;
        }
        // Idle is a response from the document, not a proof of a working
        // chat subscription. Never publish it or extend the startup timer.
        final empty=missing || room!=null && result=='{"kind":"idle"}';
        var queued=false;
        if (!empty) {
          if (result.length > 2097152) throw const FormatException('数据量过大');
          final message = jsonDecode(result);
          if (message is! Json) throw const FormatException('页面消息无效');
          if (site == 'videos' || site == 'baidulive' || site == 'tiktok' && room == null) {
            if (site == 'videos' ?
                message['site'] != task['videoSite'] || message['identity'] != task['identity'] :
                message['site'] != site || message['category'] != task['category']) {
              throw const Failure(Problem.unavailable,'网页内容已变化，请刷新');
            }
            switch (message['kind']) {
              case 'region': throw const Failure(Problem.unavailable,'平台未在当前地区提供此内容',httpStatus:451);
              case 'throttled': throw const Failure(Problem.throttled,'请求频繁，请稍后再试',httpStatus:429);
              case 'incomplete': throw const Failure(Problem.transport,'TikTok 直播目录加载超时，请重试');
              case 'login': throw const Failure(Problem.login,'平台要求登录后查看');
              case 'verify': throw const Failure(Problem.unavailable,'平台要求网页验证，请在官网查看');
              case 'unavailable': throw const Failure(Problem.unavailable,'当前网页没有可用的公开内容');
            }
          }
          if (message['kind'] == 'unavailable') throw const Failure(Problem.unavailable,'直播访客页面尚未就绪');
          final entry=message['kind']=='ready' || message['kind']=='serverClosed';
          final matches=room!=null && site!='xiaohongshu' &&
              message['room']==room && message['site']==site;
          final document=message['documentStart'],list=message['view'];
          final sameShow=entry && matches &&
              document is String && document.isNotEmpty && document.length<=48 &&
              PublicComment.confirmsDelivery(site,room,task['broadcast'] as String?,message);
          if (matches && (!entry || sameShow)) {
            if (document is String && document.isNotEmpty && document.length<=48 &&
                list is int && list>0) {
              if (document==mountedDocument && list<mountedList || departed.contains(document)) {
                wait=Timer(const Duration(milliseconds:40),()=>unawaited(read()));
                return;
              }
              if (mountedDocument!=null && document!=mountedDocument) {
                if (departed.length>=16) departed.remove(departed.first);
                departed.add(mountedDocument!);
              }
              if (document!=mountedDocument || list!=mountedList) {
                mountedDocument=document;
                mountedList=list;
                sequence++;
              }
              message['view']=sequence;
              message.remove('documentStart');
            }
            if (sameShow && message['kind']=='serverClosed') {
              // Stop automatic retries for chat only. The stream and its
              // recording can continue and the user can still retry.
              throw const Failure(Problem.transport,'服务器已关闭弹幕连接',joinRetryLimit:0);
            }
            if (message['kind']=='changedProgramme') {
              throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
            }
            if (site=='jdlive' && message['kind']=='ended' && message['broadcast']==room &&
                document is String && document.isNotEmpty && document.length<=48 &&
                list is int && list>0) {
              // The last batch is drained by the page before this signal.
              throw const Failure(Problem.offline,'本场直播已结束');
            }
          }
          if (message['kind']=='closed' && (matches || document==null)) {
            throw const Failure(Problem.transport,'直播间消息已断开');
          }
          // A counter can appear before the comment list. It does not
          // acknowledge the connection or extend the initialization deadline.
          if (room!=null && site=='xiaohongshu' && message['kind']=='batches' &&
              message['room']==room && message['items'] is List) {
            final batch=_VisitorBatch(result.length);
            for (final part in (message['items'] as List).take(8).whereType<Json>()) {
              if (stopped) return;
              if (part['kind']!='chat' || part['room']!=room || part['events'] is! List) continue;
              deadline?.cancel();
              _pageBatch[part]=batch;
              output.add(part);
            }
            queued=message['more']==true;
          } else if (room!=null && site!='xiaohongshu' && message['kind']=='audience' &&
              message['site']==site && message['room']==room) {
            _pageBatch[message]=_VisitorBatch(result.length);
            output.add(message);
          } else if (sameShow || room == null && message['kind'] == 'catalog' ||
              room != null && (message['kind'] == 'chat' ||
                  site != 'xiaohongshu' && message['kind'] == 'waiting') &&
                  message['room'] == room && (site == 'xiaohongshu' || message['site'] == site)) {
            deadline?.cancel();
            if (room!=null) _pageBatch[message]=_VisitorBatch(result.length);
            output.add(message);
            queued=room!=null && message['more']==true;
            if (room == null) { unawaited(output.close()); return; }
          }
        }
        if (stopped) return;
        silentReads=empty ? silentReads+1 : 0;
        // Only the dedicated live page needs low latency. Never overlap
        // platform reads or accelerate polling of catalogues and video pages.
        final delay=queued?16:room==null?280:switch (silentReads) {
          0=>40, <=3=>60, <=9=>100, <=15=>160, _=>260,
        };
        wait = Timer(Duration(milliseconds:delay),() => unawaited(read()));
      } catch (e) { fail(e); }
    }

    Future<void> start() async {
      deadline = Timer(site=='baidulive'?const Duration(seconds:10):const Duration(seconds:28),() =>
          fail(site=='tiktok' && room==null
              ? const Failure(Problem.transport,'TikTok 直播目录加载超时，请重试')
              : const Failure(Problem.unavailable,'直播访客页面初始化超时')));
      try {
        if (Platform.isAndroid) {
          await _port.invokeMethod<void>('start',command);
        } else if (Platform.isLinux) {
          final handle=await LinuxPublicPage.open(target,task);
          linux=handle;
          if (stopped) { await handle.close(); return; }
        } else {
          final source = await rootBundle.loadString(site == 'videos' ? 'assets/guest/public_videos.js' :
              site == 'xiaohongshu' ? 'assets/guest/xhs.js' :
              site == 'baidulive' ? 'assets/guest/baidu_live.js' :
              site == 'tiktok' && room == null ? 'assets/guest/tiktok_live.js' : 'assets/guest/room_text.js');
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
            onReceivedHttpError:(_,request,error) {
              if (request.isForMainFrame==true && _sameVisit(target,request.url,
                  directoryOrChat:site=='tiktok',resource:true)) {
                fail(pageFailure(error.statusCode));
              }
            },
            shouldOverrideUrlLoading:(_,action) async {
              final ok=_sameVisit(target,action.request.url,directoryOrChat:site=='tiktok');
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
    output = StreamController<Json>(onListen:() => unawaited(start()),onCancel:stop,
        onResume:() {
          if (stopped || !waitingForReader) return;
          waitingForReader=false;
          unawaited(read());
        });
    return output.stream;
  }
}
