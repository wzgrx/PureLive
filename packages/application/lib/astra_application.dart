import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import 'src/room_audio.dart';
import 'src/decoder_start.dart';
import 'src/playback_choices.dart';
export 'src/decoder_start.dart';
export 'src/playback_choices.dart';

export 'src/lanes.dart';
export 'src/room_audio.dart';
export 'src/room_picture.dart';
export 'src/mixer.dart';
export 'src/follows.dart';
export 'src/follow_work.dart';
export 'src/live_lookup.dart';
export 'src/live_alerts.dart';
export 'src/follow_import.dart';
export 'src/recorder.dart';
export 'src/conversation.dart';
export 'src/chat_filter.dart';
export 'src/chat_stats.dart';
export 'src/marks.dart';
export 'src/automatic.dart';
export 'src/room_book.dart';
export 'src/agenda.dart';
export 'src/interaction.dart';
export 'src/video_list.dart';
export 'src/music_library.dart';
export 'src/song_import.dart';
export 'src/media_browser.dart';

enum DataPath { other,mobile,offline }

final class Catalog {
  Catalog(Iterable<Source> providers, {this.expand,this.connection,this.livePlaylist}) {
    for (final source in providers) {
      if (_sources.containsKey(source.id))
        throw ArgumentError('来源重复 ' + source.id);
      _sources[source.id] = source;
    }
  }
  final Future<DataPath> Function()? connection;
  final Future<LocalPlaylist?> Function(String site,Line line)? livePlaylist;
  Future<DataPath> network() async {
    try {
      return await connection?.call().timeout(const Duration(milliseconds:850))??DataPath.other;
    } catch (_) {return DataPath.other;}
  }
  final Future<Uri?> Function(String)? expand;
  final _sources = <String, Source>{};
  Future<Room?> locate(String input) async {
    if (input.length > 16384) return null;
    final immediate = identify(input);
    if (immediate != null) return immediate;
    final resolved = await expand?.call(input);
    if (resolved == null) return null;
    final result = identify(resolved.toString());
    return result?.id.source == 'direct' ? null : result;
  }

  Iterable<Source> get all => _sources.values;
  Source lookup(String id, Capability capability) {
    final s = _sources[id];
    if (s == null || !s.capabilities.contains(capability)) {
      throw const Failure(Problem.unsupported, '此来源暂不支持该操作，已保留原有记录');
    }
    return s;
  }

  Room? identify(String input) {
    if(input.length>16384) return null;
    final shared=RoomShare.decode(input.trim());
    if(shared!=null) {
      return _sources[shared.id.source]?.capabilities.contains(Capability.playback)==true?shared:null;
    }
    for (final source in all) {
      final match = source.recognize(input.trim());
      if (match != null) return match;
    }
    return null;
  }
}

const videoCodecs = {
  'auto': '自动',
  'h264': 'H.264',
  'h265': 'H.265',
  'av1': 'AV1',
  'vp8': 'VP8',
  'vp9': 'VP9',
};
String normalizedCodec(String codec) {
  final v = codec.toLowerCase().replaceAll('.', '');
  if (v.startsWith('avc') || v == '264' || v.startsWith('h264')) return 'h264';
  if (v.startsWith('hev') || v.startsWith('hvc') || v.startsWith('h265') || v == '265') return 'h265';
  if (v.startsWith('av01')) return 'av1';
  if (v.startsWith('vp09')) return 'vp9';
  return v;
}

enum Stage { idle, resolving, buffering, playing, paused, failed, closing }

typedef Changed = void Function();

final class _LocalViewers {
  final sessions=<WatchSession>{};
  bool draining=false;
}

/// UI lifetime and transport lifetime are independent. Every event belongs to an
/// attempt. A late lookup, timeout or callback cannot act on its successor.
final class WatchSession {
  static final _viewers=Expando<_LocalViewers>();
  _LocalViewers get _local=>_viewers[store]??=_LocalViewers();

  /// Only sessions belonging to this instance can be closed here. The store
  /// writes observations synchronously. If window destruction fails the caller
  /// starts a fresh span for each session that is still actually playing.
  static void Function() finishJournal(Library store) {
    final local=_viewers[store]??=_LocalViewers();
    if (local.draining) return (){};
    local.draining=true;
    final closed=<WatchSession>{};
    void resume() {
      if (!local.draining) return;
      local.draining=false;
      for (final session in local.sessions.toList()) {
        final active=session.room;
        if (!session._disposed && session.stage==Stage.playing && active!=null &&
            (closed.contains(session) || session._observation==null)) {
          session._beginObservation(active);
        }
      }
    }
    try {
      for(final session in local.sessions.toList()) {
        final span=session._observation;
        if (span==null) continue;
        (store as WatchJournal).observe(span.$1,session.clock(),span.$2,reason:'exitRequested');
        session._observation=null;
        closed.add(session);
      }
    } catch (_) {
      resume();
      rethrow;
    }
    return resume;
  }

  WatchSession(
    this.catalog,
    this.store,
    this.create,
    this.changed, {
    DateTime Function()? clock,
    this.software,
    this.initialVolume,
    this.initialTrim,
    this.singleRoom=false,
    this.recordHistory=true,
    this.retireDecoder,
    this.firstFrameTimeout = const Duration(seconds: 22),
  }) : clock = clock ?? DateTime.now;
  final Catalog catalog;
  final Library store;
  final Decoder Function() create;
  final Decoder Function()? software;
  final double Function()? initialVolume;
  final int Function()? initialTrim;
  SessionAudio? _sound;
  Future<bool> adjustAudio({int? previewTrim}) async {
    final commands=_sound;
    if (commands==null || initialVolume==null) return true;
    return commands.apply(initialVolume!(),previewTrim??initialTrim?.call()??0);
  }
  final bool singleRoom,recordHistory;
  final void Function(Future<void> actual)? retireDecoder;
  late final choices=PlaybackChoices(store);

  String? _saveChoice(ChoiceTicket? ticket,StreamInfo data,int index) {
    try {return choices.save(ticket,data,index);}
    catch (_) {return '播放已切换，偏好保存失败';}
  }
  Future<String?> selectLine(int index,{required bool quality}) async {
    final current=info;
    if(current==null || index<0 || index>=current.lines.length || _disposed) return null;
    final ticket=choices.begin(current.room,quality?ChoiceField.quality:ChoiceField.line);
    final request=++_request;
    if(index==selected && (stage==Stage.playing || stage==Stage.paused && active!=null)) {
      return _saveChoice(ticket,current,index);
    }
    final expected=_epoch+1;
    await choose(index);
    if(!_owns(expected) || request!=_request || info!=current || stage!=Stage.playing) return null;
    return _saveChoice(ticket,current,index);
  }
  bool get canBuffer {
    final current=room;
    return singleRoom && current!=null && current.status != Broadcast.replay && !current.finitePlayback &&
        store.preference('livePlayRewind')==true;
  }
  final _attempted = <int>{};
  int _request = 0;
  bool _usedSoftware = false;
  bool _renewedLines=false;
  String? recovery;
  String get preferredCodec => store.playbackCodec;
  int? _preferred(Iterable<String> labels,String preference) {
    final choices=labels.toList();
    if (preference.isEmpty) return null;
    final exact=choices.indexWhere((name)=>name.trim().toLowerCase()==preference.toLowerCase());
    if (exact>=0) return exact;
    final pattern=switch(preference) {
      '流畅'=>r'流畅|标清|(?:^|\D)(?:360|480)p?|low\b',
      '超清'=>r'超清|720p?|high\b',
      '蓝光4M'=>r'4\s*m(?:bps)?|4000\s*k',
      '蓝光8M'=>r'8\s*m(?:bps)?|8000\s*k',
      _=>null,
    };
    if (pattern==null) return null;
    final index=choices.indexWhere(RegExp(pattern,caseSensitive:false).hasMatch);
    return index<0?null:index;
  }

  int _initial(StreamInfo data,{String quality=''}) {
    final key=preferredCodec;
    final chosen=_preferred(data.lines.map((v)=>v.quality),quality);
    if (key=='auto') return chosen??0;
    final match=data.lines.indexWhere((v)=>(chosen==null || v.quality==data.lines[chosen].quality) &&
        normalizedCodec(v.codec)==key);
    if (match>=0) return match;
    final hinted=data.lines.indexWhere((v)=>v.codec.isEmpty && normalizedCodec(v.requestedCodec)==key &&
        (chosen==null || v.quality==data.lines[chosen].quality));
    return hinted<0?(chosen??0):hinted;
  }

  Future<String?> changeVariant({String? level, String? route}) async {
    final current = info;
    if (current == null || _disposed) return null;
    final source = catalog.lookup(current.room.id.source, Capability.playback);
    if (source is! VariantSource) return '此平台没有其他档位';
    final ticket=choices.begin(current.room,level==null?ChoiceField.line:ChoiceField.quality);
    final request = ++_request;
    final epoch = _epoch;
    try {
      final updated = await (source as VariantSource)
          .variant(
            current.room,
            level: level ?? current.currentLevel,
            route: route ?? current.currentRoute,
            codec: preferredCodec,
          )
          .timeout(const Duration(seconds: 12));
      if (!_owns(epoch) || request != _request) return null;
      if (updated.room.id != current.room.id) return '房间已发生变化';
      info = updated;
      final preferred=choices.read(updated.room);
      final initial=_initial(updated);
      final index=route==null?preferred.select(updated,initial):initial;
      await choose(index);
      if(!_owns(epoch+1) || request!=_request || stage!=Stage.playing || info!=updated) return null;
      if (level != null && updated.currentLevel != level)
        return '平台实际返回 ' + updated.lines.first.quality;
      if (route != null && updated.currentRoute != route) return '平台当前未分配所选线路';
      return _saveChoice(ticket,updated,index);
    } catch (e) {
      if (!_owns(epoch) || request != _request) return null;
      return e is Failure ? e.description : '切换失败，继续使用原线路';
    }
  }

  final Changed changed;
  final DateTime Function() clock;
  final Duration firstFrameTimeout;
  int _epoch = 0;
  int _visit = 0;
  int? _recorded;
  static int _observationSequence = 0;
  (Room,String)? _observation;

  void _beginObservation(Room current) {
    final journal = store;
    if (_observation != null || journal is! WatchJournal) return;
    try {
      if (store.preference('localWatchJournalEnabled') != true) return;
      _local.sessions.add(this);
      if (_local.draining) return;
      final at = clock();
      final span = at.microsecondsSinceEpoch.toString() + '-' + (++_observationSequence).toString();
      (journal as WatchJournal).observe(current,at,span);
      _observation = (current,span);
    } catch (_) {
      // Optional journal failures never tear down a rendered player.
    }
  }

  void _endObservation(String reason) {
    _viewers[store]?.sessions.remove(this);
    final existing = _observation;
    _observation = null;
    if (existing == null) return;
    try {
      (store as WatchJournal).observe(existing.$1,clock(),existing.$2,reason:reason);
    } catch (_) {}
  }
  Future<void> _closing = Future.value();
  MediaLease? _held;
  void Function()? _detach;

  void _hold(MediaLease? lease) {
    if (identical(lease, _held)) return;
    final detach = lease?.acquire();
    final previous = _detach;
    _held = lease;
    _detach = detach;
    try { previous?.call(); } catch (_) {
      // Releasing a stale transport must not abort the new selection.
    }
  }

  Decoder? _active;
  Decoder? get active => _active;
  StreamSubscription<Failure>? _errors;
  StreamSubscription<void>? _end;
  Stage _stage = Stage.idle;
  Stage get stage => _stage;
  Room? room;
  StreamInfo? info;
  int selected = 0;
  Failure? problem;
  bool _disposed = false;
  void _set(Stage next) {
    if (!_disposed && next!=_stage) {
      final event=switch (next) {
        Stage.playing=>SystemEvent.playing,
        Stage.paused=>SystemEvent.paused,
        Stage.resolving=>SystemEvent.resolving,
        Stage.buffering=>SystemEvent.buffering,
        Stage.failed=>SystemEvent.stopped,
        _=>null,
      };
      if (event!=null) store.recordEvent(event);
    }
    _stage = next;
    if (!_disposed) changed();
  }

  bool _owns(int token) => !_disposed && _epoch == token;
  // Do not serialize subsequent starts behind a hung native deallocation.
  // Keep tracking the real close, including after the short hand-off expires.
  int _retiring = 0;
  LocalPlaylist? _playlist;
  bool _original = false;

  Future<Line> _prepare(int token, Room target, Line source) async {
    final relay = catalog.livePlaylist;
    if (_original || relay == null || source.label != 'hls' || target.finitePlayback ||
        target.status == Broadcast.replay || source.lease != null) return source;
    final local = await relay(target.id.source,source);
    if (local == null) return source;
    if (!_owns(token)) {
      local.close().ignore();
      return source;
    }
    _playlist = local;
    // This line only crosses the decoder boundary. No origin headers, proxy
    // rules or signed addresses are forwarded to a loopback player request.
    return Line(local.entry,label:'hls',quality:source.quality,codec:source.codec);
  }

  DecoderStart? _starting;
  Decoder? _pausing;
  Failure? _pausedFailure;

  bool get _allowStandby {
    if (!singleRoom || !recordHistory) return false;
    try {return store.preference('useHardStopOnExit')!=true;} catch (_) {return false;}
  }
  Future<void> _release({bool exiting=false}) {
    final reusable=exiting && _starting==null && _pausing==null && _pausedFailure==null &&
        (_stage==Stage.playing || _stage==Stage.paused) && _allowStandby;
    final sub = _errors, old = _active;
    _active = null;
    _errors = null;
    _end?.cancel().ignore();
    _end = null;
    _pausing = null;
    _pausedFailure = null;
    _sound?.close();
    _sound = null;
    _playlist?.close().ignore();
    _playlist = null;
    _starting?.cancel();
    _starting = null;
    if (sub != null) Future<void>.sync(sub.cancel).ignore();
    if (old == null) return _closing;
    _retiring++;
    final actual=Future<void>.sync(reusable && old is StandbyOutput
        ? (old as StandbyOutput).retireForReuse : old.close);
    retireDecoder?.call(actual);
    final retired = actual.then<void>((_) {}, onError:(Object _) {
      // Failure belongs to the old output, never replace the next room's status.
      if (!_disposed) {
        try { store.recordEvent(SystemEvent.decoder); } catch (_) {}
      }
    }).whenComplete(() { _retiring--; });
    return _closing = retired.timeout(const Duration(seconds:2), onTimeout:() {});
  }

  void _onFault(Decoder owner, Failure error) {
    if (_disposed || !identical(owner,_active)) return;
    if ((_stage == Stage.paused || identical(owner,_pausing)) &&
        error.kind != Problem.unavailable) {
      // Only an explicit resume may start recovery after a user pause.
      _pausedFailure ??= error;
      return;
    }
    _fail(_epoch,error);
  }

  void _fail(int token, Object error) {
    if (!_owns(token)) return;
    final lines = info?.lines;
    final kind = error is Failure ? error.kind : Problem.transport;
    store.recordEvent(kind==Problem.decoder?SystemEvent.decoder:SystemEvent.connection);
    if (lines != null &&
        store.preference('autoRecover') != false &&
        (_stage == Stage.playing || _stage == Stage.buffering) &&
        (kind == Problem.transport || kind == Problem.decoder)) {
      // Drop the optional relay once per choice, without spending a CDN
      // alternative. A direct retry and all its successors stay direct.
      if (_playlist != null && !_original) {
        _original = true;
        recovery = '正在切回平台原线路';
        unawaited(_play(selected));
        return;
      }
      // One software attempt and at most two distinct alternatives per explicit choice.
      final decoder = _active;
      if (kind == Problem.decoder &&
          (decoder is! ConfiguredDecoder || (decoder as ConfiguredDecoder).requestedHardware) &&
          !_usedSoftware &&
          software != null &&
          store.preference('hardware') != false) {
        _usedSoftware = true;
        recovery = '切换到软件解码';
        unawaited(_play(selected, soft: true));
        return;
      }
      final next = _alternative(lines);
      if (next != null) {
        recovery = '正在尝试线路 ' + (next + 1).toString();
        unawaited(_play(next));
        return;
      }
      if (kind==Problem.transport && !_renewedLines && info!=null &&
          const {'huya','douyu','bilibili','soop'}.contains(info!.room.id.source)) {
        _renewedLines=true;
        unawaited(_renew(info!,error));
        return;
      }
    }
    _endObservation(kind == Problem.offline ? 'offline' : 'failed');
    ++_epoch;
    recovery = null;
    problem = error is Failure
        ? error
        : const Failure(Problem.transport, '播放失败，请检查网络或切换线路');
    unawaited(_release());
    _hold(null);
    _set(Stage.failed);
  }

  Future<void> _renew(StreamInfo prior,Object problem) async {
    final turn=++_epoch;
    ++_request;
    recovery='正在重新获取当前画质的播放地址';
    final released=_release();
    _set(Stage.resolving);
    try {
      final site=catalog.lookup(prior.room.id.source,Capability.playback);
      if(site is! VariantSource) throw problem;
      final fresh=await (site as VariantSource).variant(prior.room,level:prior.currentLevel,
          route:prior.currentRoute,codec:preferredCodec).timeout(const Duration(seconds:9));
      if (!_owns(turn)) return;
      if (fresh.room.id!=prior.room.id || prior.currentLevel.isNotEmpty && fresh.currentLevel!=prior.currentLevel) {
        throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
      }
      final expired={for (final i in _attempted) prior.lines[i].uri};
      final preferred=_initial(fresh);
      final next=expired.contains(fresh.lines[preferred].uri)?
          fresh.lines.indexWhere((line)=>!expired.contains(line.uri)):preferred;
      if (next<0) throw problem;
      await released;
      if (!_owns(turn)) return;
      info=fresh;
      room=fresh.room;
      _attempted.clear();
      for (final e in fresh.lines.indexed) {
        if (expired.contains(e.$2.uri)) _attempted.add(e.$1);
      }
      await _play(next);
    } catch(e) {
      if (_owns(turn)) _fail(turn,e);
    }
  }

  int? _alternative(List<Line> lines) {
    if (_attempted.length >= 3) return null;
    final current = lines[selected];
    final oldUris = {for (final i in _attempted) lines[i].uri};
    final candidates = [
      for (int i = 0; i < lines.length; i++)
        if (!_attempted.contains(i) && !oldUris.contains(lines[i].uri)) i,
    ];
    int penalty(int i) {
      final v = lines[i];
      return (v.quality == current.quality ? 0 : 8) +
          (v.uri.host == current.uri.host ? 2 : 0) +
          (normalizedCodec(v.codec) == 'h264' ? 0 : 1);
    }

    candidates.sort((a, b) {
      final diff = penalty(a) - penalty(b);
      return diff != 0 ? diff : a.compareTo(b);
    });
    return candidates.firstOrNull;
  }

  Future<void> enter(Room target) {
    _endObservation('changed');
    _visit++;
    room = target;
    return retry();
  }

  Future<void> retry() async {
    final target = room;
    if (target == null || _disposed) return;
    final token = ++_epoch;
    recovery = null;
    selected = 0;
    _hold(null);
    info = null;
    problem = null;
    final freed = _release();
    _set(Stage.resolving);
    try {
      final s = catalog.lookup(target.id.source, Capability.playback);
      final network=target.link?.scheme=='file'?Future.value(DataPath.other):catalog.network();
      var result = await (s is PreferredPlayback ? s.resolveWith(target,preferredCodec) : s.resolve(target))
          .timeout(const Duration(seconds:20));
      if (!_owns(token)) return;
      final dataPath=await network;
      if (!_owns(token)) return;
      final preference=store.preference(dataPath==DataPath.mobile?
          'preferResolutionCellular':'preferResolution')?.toString()??'原画';
      final remembered=choices.read(result.room);
      final level=_preferred(result.levels.values,preference);
      final desired=remembered.level(result)??(level==null?result.currentLevel:result.levels.keys.elementAt(level));
      final route=remembered.route(result)??result.currentRoute;
      if(s is VariantSource && (desired!=result.currentLevel || route!=result.currentRoute) &&
          result.lines.every((l)=>l.lease==null)) {
        try {
          final updated=await (s as VariantSource).variant(result.room,level:desired,
              route:route,codec:preferredCodec).timeout(const Duration(seconds:8));
          if(updated.room.id==result.room.id) result=updated;
        } catch (_) {
          // The advertised set may have changed. Keep the usable initial stream.
        }
      }
      if (!_owns(token)) return;
      room = result.room;
      info = result;
      await freed;
      if (_owns(token)) {
        final wanted=remembered.label(result)??preference;
        await choose(remembered.select(result,_initial(result,quality:wanted)));
      }
    } catch (e) {
      _fail(token, e);
    }
  }

  Future<void> choose(int index) {
    recovery = null;
    _attempted.clear();
    _usedSoftware = false;
    _renewedLines=false;
    _original=false;
    return _play(index);
  }

  Future<void> _play(int index, {bool soft = false}) async {
    final result = info;
    if (_disposed ||
        result == null ||
        index < 0 ||
        index >= result.lines.length)
      return;
    final token = ++_epoch;
    final visit = _visit;
    _attempted.add(index);
    problem = null;
    selected = index;
    final freed = _release();
    _set(Stage.buffering);
    try {
      await freed;
      if (!_owns(token)) return;
      if (_retiring >= 2) {
        throw const Failure(Problem.unavailable,'之前的播放器仍在退出，请稍后重试');
      }
      _hold(result.lines[index].lease);
      final start = _starting = DecoderStart();
      final device = _active = soft ? software!() : create();
      if (!soft && _allowStandby && device is StandbyOutput) {
        (device as StandbyOutput).allowReuse();
      }
      if (singleRoom && device is AudioFocusOutput) {
        device.singleSession(allowMixing:store.preference('allowAudioMixing')==true,interrupted:() {
          if (!_owns(token) || !identical(device,_active) || _pausing!=null) return;
          if (stage==Stage.playing) {
            unawaited(toggle());
          } else if (stage==Stage.buffering) {
            unawaited(sleep());
          }
        });
      }
      _sound = SessionAudio(device);
      if (canBuffer && !result.lines[index].audioOnly && device is LiveBuffer) {
        final size=preferenceRules['livePlayRewindMiB']!.normalize(store.preference('livePlayRewindMiB')) as int;
        (device as LiveBuffer).enableRewind(size);
      }
      _errors = device.failures.listen((e) => _onFault(device,e),
          onError:(Object _) => _onFault(device,const Failure(Problem.decoder,'播放器输出异常')));
      if (device is MediaCompletion && !result.room.finitePlayback) {
        void eof() => _onFault(device,const Failure(Problem.transport,'直播信号已中断，请重试或切换线路'));
        _end = (device as MediaCompletion).completed.listen((_) => eof(),onError:(Object _) => eof());
      }
      changed();
      if (!_owns(token)) return;
      final ready = await start.run(device,result.lines[index],
          deadline:firstFrameTimeout,
          prepare:()=>_prepare(token,result.room,result.lines[index]),
          audio:initialVolume == null ? null : () async { await adjustAudio(); });
      if (!ready || !_owns(token)) return;
      _starting = null;
      if (recordHistory && _recorded != visit) {
        try {
          store.watched(result.room, clock());
          _recorded = visit;
        } catch (_) {
          problem = const Failure(Problem.unavailable, '播放正常，观看记录未保存');
        }
      }
      _beginObservation(result.room);
      recovery = null;
      _set(Stage.playing);
    } catch (e) {
      _fail(token, e is Failure ? e : const Failure(Problem.decoder,'播放器初始化失败，请重试或切换解码方式'));
    }
  }

  /// A timer may expire during a resolver or a decoder retry. Disown both
  /// before releasing the live transport. Keep the room for explicit resume.
  Future<void> sleep({bool keepPosition = false}) async {
    if (_disposed || room == null) return;
    _endObservation('sleep');
    final tick = ++_epoch;
    recovery = null;
    problem = null;
    final player = _active;
    final retain = keepPosition && (stage == Stage.playing || stage == Stage.paused);
    _set(Stage.paused);
    if (retain && player != null && _pausing == null) {
      _pausing = player;
      try {
        await player.pause(true).timeout(const Duration(seconds:2));
        return;
      } catch (_) {
        if (!_owns(tick)) return;
      } finally {
        if (_owns(tick)) _pausing = null;
      }
    }
    if (!_owns(tick)) return;
    _hold(null);
    info = null;
    final stopped = _release();
    _set(Stage.paused);
    await stopped;
  }

  Future<void> toggle() async {
    if (_disposed || _pausing != null || !{Stage.playing, Stage.paused}.contains(stage)) return;
    final player = _active;
    if (player == null) {
      if (stage == Stage.paused) await retry();
      return;
    }
    final token = _epoch;
    final stop = stage == Stage.playing;
    _pausing = player;
    try {
      if (stop || _pausedFailure == null) {
        await player.pause(stop).timeout(const Duration(seconds:3));
      }
      if (!_owns(token)) return;
      _pausing = null;
      if (stop) {
        _endObservation('paused');
        _set(Stage.paused);
      } else if (_pausedFailure != null) {
        final failure = _pausedFailure!;
        _set(Stage.buffering);
        _fail(token,failure);
      } else {
        if (room != null) _beginObservation(room!);
        _set(Stage.playing);
      }
    } catch (_) {
      if (!_owns(token)) return;
      if (stop) {
        // A failed pause must stop output, never trigger an audible retry.
        await sleep();
      } else {
        _set(Stage.buffering);
        _fail(token,const Failure(Problem.decoder,'播放器未能继续播放'));
      }
    } finally {
      if (_owns(token)) _pausing = null;
    }
  }

  Future<void> leave() async {
    _endObservation('closed');
    final token = ++_epoch;
    room = null;
    _hold(null);
    info = null;
    problem = null;
    final freed = _release(exiting:true);
    _set(Stage.closing);
    await freed;
    if (_owns(token)) _set(Stage.idle);
  }

  Future<void> dispose() {
    _disposed = true;
    return leave();
  }
}
