import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import 'src/room_audio.dart';
import 'src/fresh_line.dart';
import 'src/replay_progress.dart';
import 'src/video_progress.dart' show VideoProgressVisit;
import 'src/replay_marks.dart';
import 'src/cloud_progress.dart';
import 'src/status_checks.dart';
import 'src/decoder_start.dart';
import 'src/carousel.dart';
import 'src/playback_choices.dart';
export 'src/replay_progress.dart';
export 'src/system_replay.dart';
export 'src/cloud_progress.dart';
export 'src/replay_scrub.dart';
export 'src/archive_catalog.dart';
export 'src/replay_marks.dart';
export 'src/video_annotations.dart';
export 'src/decoder_start.dart';
export 'src/playback_choices.dart';

export 'src/lanes.dart';
export 'src/room_audio.dart';
export 'src/room_picture.dart';
export 'src/mixer.dart';
export 'src/wall_turn.dart';
export 'src/background_watch.dart';
export 'src/follows.dart';
export 'src/status_checks.dart';
export 'src/follow_work.dart';
export 'src/live_lookup.dart';
export 'src/live_alerts.dart';
export 'src/follow_import.dart';
export 'src/recorder.dart';
export 'src/conversation.dart';
export 'src/rewind_comments.dart';
export 'src/chat_filter.dart';
export 'src/chat_stats.dart';
export 'src/highlight_report.dart';
export 'src/watch_span.dart';
export 'src/watch_document.dart';
export 'src/marks.dart';
export 'src/automatic.dart';
export 'src/area_artwork.dart';
export 'src/room_rotation.dart';
export 'src/room_book.dart';
export 'src/agenda.dart';
export 'src/interaction.dart';
export 'src/video_list.dart';
export 'src/music_library.dart';
export 'src/music_folders.dart';
export 'src/song_import.dart';
export 'src/media_browser.dart';
export 'src/translation/subtitle_normalizer.dart';
export 'src/translation/translation_timeline.dart';
export 'src/translation/media_resource_arbiter.dart';
export 'src/translation/silence_hallucination_gate.dart';
export 'src/translation/message_batcher.dart';
export 'src/translation/bilingual_srt_exporter.dart';
export 'src/translation/translation_session_controller.dart';
export 'src/media_link.dart';

part 'src/wall_quality.dart';
part 'src/line_preparation.dart';
part 'src/quality_order.dart';
part 'src/live_line_trial.dart';
part 'src/live_recovery.dart';
part 'src/video_segments.dart';

enum DataPath { other,mobile,offline }

final class Catalog {
  Catalog(Iterable<Source> providers, {this.profileRevision,this.profileChanges,this.expand,this.expandWhile,this.connection,this.connectivity,this.dataPaths,this.livePlaylist,this.bufferedPlaylist,this.archivePlaylist,this.streamDecoder}) {
    for (final source in providers) {
      if (_sources.containsKey(source.id))
        throw ArgumentError('来源重复 ' + source.id);
      _sources[source.id] = source;
    }
  }
  final int Function(String site)? profileRevision;
  /// Platform name only. Account labels and inactive profile edits are silent.
  final Stream<String>? profileChanges;
  final Future<DataPath> Function()? connection;
  final Stream<bool>? connectivity;
  // Online/offline alone loses handovers between Wi-Fi and mobile data.
  final Stream<DataPath>? dataPaths;
  final Future<ArchivePlaylist?> Function(Line line)? archivePlaylist;
  /// Route by verified room and media type, never by a CDN hostname.
  /// A null selection keeps the normal decoder. Allocate only after checking
  /// that the same playback visit still owns the result.
  final Future<Decoder Function()?>? Function(Room room,Line line,bool software)? streamDecoder;
  final Future<LocalPlaylist?> Function(String site,Line line)? livePlaylist;
  final Future<LocalPlaylist?> Function(String site,Line line,int mib)? bufferedPlaylist;
  Future<DataPath> network() async {
    try {
      return await connection?.call().timeout(const Duration(milliseconds:850))??DataPath.other;
    } catch (_) {return DataPath.other;}
  }
  final Future<Uri?> Function(String)? expand;
  final Future<Uri?> Function(String text,void Function() check)? expandWhile;
  final _sources = <String, Source>{};
  late final statusChecks=RoomStatusChecks(_sources.values,profileRevision:profileRevision);
  Future<Room?> locate(String input,{bool Function()? current}) async {
    if (current?.call()==false) return null;
    final text=SharedText.unwrap(input);
    if (text==null || text.isEmpty) return null;
    var match=identify(text);
    if (match==null) {
      final scoped=expandWhile;
      void check() {
        if (current?.call()==false) throw const Failure(Problem.cancelled,'已取消');
      }
      final resolved=scoped!=null?await scoped(text,check):await expand?.call(text);
      if (resolved==null || current?.call()==false) return null;
      match=identify(resolved.toString());
      if(match==null || match.id.source=='direct') return null;
    }
    final source=_sources[match.id.source];
    if(source is! SharedRoomSource) return match;
    final room=source is ScopedPresenterLookup
        ?await source.resolveSharedRoom(match,current:current)
        :await source.resolveSharedRoom(match);
    if (current?.call()==false) return null;
    if(room.id.source!=match.id.source) {
      throw const Failure(Problem.malformed,'分享链接与主播平台不符');
    }
    return room;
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
    final text=SharedText.unwrap(input);
    if(text==null || text.isEmpty) return null;
    final shared=RoomShare.decode(text);
    if(shared!=null) {
      return _sources[shared.id.source]?.capabilities.contains(Capability.playback)==true?shared:null;
    }
    for (final source in all) {
      final match = source.recognize(text);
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
  final v = codec.trim().toLowerCase().replaceFirst(RegExp('^live-'),'').replaceAll(RegExp(r'[.\-_]'), '');
  if (v.startsWith('avc') || v == '264' || v.startsWith('h264')) return 'h264';
  if (v=='bytevc1' || v.startsWith('hev') || v.startsWith('hvc') || v.startsWith('h265') || v == '265') return 'h265';
  if (v.startsWith('av01')) return 'av1';
  if (v.startsWith('vp09')) return 'vp9';
  if (v.startsWith('vp08')) return 'vp8';
  return v;
}

enum Stage { idle, resolving, buffering, playing, paused, failed, closing }

typedef Changed = void Function();

final class _LocalViewers {
  final sessions=<WatchSession>{};
  // Window ownership is independent of the optional watch journal.
  final windows=<WatchSession>{};
  final closingWindows=<Future<void>>{};
  bool draining=false;
}

/// UI lifetime and transport lifetime are independent. Every event belongs to an
/// attempt. A late lookup, timeout or callback cannot act on its successor.
final class WatchSession {
  static final _viewers=Expando<_LocalViewers>();
  _LocalViewers get _local=>_viewers[store]??=_LocalViewers();

  /// Release native video windows before the desktop engine disappears.
  /// Also join windows that the user dismissed just before quitting.
  static Future<void> closePlaybackWindows(Library store) async {
    final local=_viewers[store];
    if (local==null) return;
    final players=local.windows.toList();
    await Future.wait<void>([
      for (final session in players) session.sleep(),
      ...local.closingWindows,
    ]).timeout(const Duration(seconds:3));
  }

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
    this.replayFinished,this.replayResumed,this.musicStart,this.musicStartCid,
    this.canReopenPausedReplay,
    this.retireDecoder,this.decoderWait,
    this.firstFrameTimeout = const Duration(seconds: 22),
  }) : clock = clock ?? DateTime.now;
  final Catalog catalog;
  final Library store;
  StreamSubscription<String>? _loginEvents;

  // A replay room is routed through the replay provider even when the
  // account that controls its playback belongs to the original platform.
  static String _viewerSite(RoomId id) {
    if (id.source!='replay') return id.source;
    final origin=id.value.split(':').first;
    return origin=='episode' || origin=='music'?'bilibili':origin;
  }

  int? viewerRevision(RoomId target)=>catalog.profileRevision?.call(_viewerSite(target));

  void _viewerChanged(String site) {
    final current=room;
    if (_disposed || current==null || _viewerSite(current.id)!=site) return;
    ++_request;
    _prepared.clear();
    _trial=null;
    _cloudPlayback=null;
    if (_stage==Stage.idle || _stage==Stage.closing) return;
    if (_stage==Stage.failed) {
      // An error page must not offer a stale line or start on its own.
      ++_epoch;
      _hold(null);
      info=null;
      changed();
      return;
    }
    if (_stage==Stage.paused || systemPausing || _windowSilent) {
      // Resume through the normal resolver, never the old account's URL.
      unawaited(sleep());
      return;
    }
    // Invalidate the old epoch before a delayed lookup or first frame
    // arrives. Retry keeps the visit, selected room and replay position.
    unawaited(retry());
  }
  final Decoder Function() create;
  final Decoder Function()? software;
  final double Function()? initialVolume;
  final int Function()? initialTrim;
  SessionAudio? _sound;
  bool _startingMuted=false;
  Future<bool> adjustAudio({int? previewTrim,double? previewLevel}) async {
    final commands=_sound;
    if (commands==null || initialVolume==null) return true;
    // A newly opened decoder may produce audio before its first video
    // frame. Enforce window silence here, including previews and retries.
    if (_startingMuted || _windowSilent) return commands.apply(0,0);
    return commands.apply(previewLevel??initialVolume!(),previewTrim??initialTrim?.call()??0);
  }
  final bool singleRoom,recordHistory;
  final Duration Function()? musicStart;
  final String? Function()? musicStartCid;

  Duration? _songPosition(StreamInfo media) {
    final start=musicStart?.call();
    if (start==null) return null;
    final bound=musicStartCid?.call();
    if (bound!=null && bound!=media.songContentId) return Duration.zero;
    return start;
  }
  final void Function(Decoder player)? replayFinished,replayResumed;
  // Only the foreground player may authorize a muted replacement during
  // an explicit paused seek. Background controls never opt themselves in.
  final bool Function()? canReopenPausedReplay;
  int _decoderGeneration=0;
  final _sequence=CarouselSequence();
  Timer? _carouselTurn;
  Decoder? _endingCarousel;

  void _slotEnded(Decoder device) {
    final slot=info?.carousel;
    if (_disposed || slot==null || !identical(device,_active) ||
        identical(_endingCarousel,device) || stage==Stage.paused) return;
    _endingCarousel=device;
    final ticket=_epoch;
    _carouselTurn=Timer(const Duration(milliseconds:320),() {
      _carouselTurn=null;
      if (!_owns(ticket) || !identical(_active,device)) return;
      if (_pausing!=null || stage==Stage.paused) return;
      if (_windowSilent) {
        // Even a file which ended before the first frame must stay muted.
        // Keep a paused owner so the window can resynchronize on return.
        ++_epoch;
        _starting?.cancel();
        _starting=null;
        _endObservation('paused');
        _windowOwner=device;
        _set(Stage.paused);
        return;
      }
      if (!_sequence.advance()) {
        _fail(ticket,const Failure(Problem.unavailable,'轮播节目尚未更新，请稍后刷新房间'));
        return;
      }
      unawaited(_resolveRoom(after:slot));
    });
  }
  ReplayProgress? _replay;
  CloudPlayback? _cloudPlayback;
  VideoProgressVisit? _videoVisit;
  int? _timelineVisit;
  // Playback preferences are shared between windows. A replacement decoder
  // in this visit must keep the current player's rate, even after a failed
  // storage write. The media identity also distinguishes two recordings
  // behind the same channel and two different IPTV schedule entries.
  ({int visit,RoomId id,double speed})? _retiredRate;
  VideoBookmark? _openingMark;
  bool _fromBeginning=false;
  int? _fileStartMs;
  bool _filePaused=false;
  ReplayProgress? get replay=>_replay;
  bool get canAutoAdvance=>!_disposed && _stage==Stage.playing && _pausing==null &&
      _windowOwner==null && !_windowSilent && _replay?.episodeEnded==true;
  final void Function(Future<void> actual)? retireDecoder;
  /// A null result permits allocation in this same event-loop turn.
  /// After a wake or a cancelled request, callers must recheck ownership.
  final Future<void>? Function()? decoderWait;
  late final choices=PlaybackChoices(store);
  _WallQuality? _wallQuality;
  int _playbackCells=0;
  void setSmallCell(bool value,{int cells=2}) {
    if (_disposed || singleRoom) return;
    final slots=cells.clamp(1,9).toInt();
    if (slots!=_playbackCells) {
      _playbackCells=slots;
      final device=_active;
      if (device is CellAwareDecoder) (device as CellAwareDecoder).playbackCells(slots);
    }
    (_wallQuality??=_WallQuality()).role(this,value);
  }

  String? _saveChoice(ChoiceTicket? ticket,StreamInfo data,int index) {
    try {return choices.save(ticket,data,index);}
    catch (_) {return '播放已切换，偏好保存失败';}
  }
  Future<String?> selectLine(int index,{required bool quality}) async {
    final current = info;
    if (current == null || index < 0 || index >= current.lines.length || _disposed) return null;
    _trial=null;
    final ticket = choices.begin(current.room, quality ? ChoiceField.quality : ChoiceField.line);
    final request = ++_request, epoch = _epoch;
    _lineRequest=request;
    final wall = _wallQuality;
    wall?.switching = request;
    try {
      var media = current;
      if (index != selected || !(stage == Stage.playing || stage == Stage.paused && active != null)) {
        final target = current.lines[index];
        // Resolve before retiring the working decoder. A failed manual
        // switch must leave its picture, sound and saved selection intact.
        if (FreshLine.due(target, clock())) {
          final origin = stage;
          final site = current.room.id.source;
          final account = catalog.profileRevision?.call(site);
          final codec = preferredCodec;
          bool unchanged() => _owns(epoch) && request == _request && identical(info,current) &&
              stage == origin && _pausing == null && account == catalog.profileRevision?.call(site) &&
              codec == preferredCodec;
          try {
            final hit = _prepared.ready(this,current,target) ?? await FreshLine.reopen(
                catalog.lookup(site,Capability.playback),current.room,target,codec,
                before:current,clock:clock);
            if (!unchanged()) return null;
            media = hit.media;
            index = hit.index;
            info = media;
            room = media.room;
          } catch (e) {
            if (!unchanged()) return null;
            return e is Failure ? e.description : '切换失败，继续使用原线路';
          }
        }
        await choose(index);
        if (!_owns(epoch + 1) || request != _request || !identical(info,media) ||
            selected != index || stage != Stage.playing) return null;
      }
      if (quality) wall?._manual = true;
      return _saveChoice(ticket,media,index);
    } finally {
      if (_lineRequest==request) _lineRequest=null;
      if (wall != null && wall.switching == request) {
        wall.switching = null;
        wall.ready(this);
      }
    }
  }
  // This is a property of the opened line. Changing a preference mid-session
  // must neither advertise a non-existent window nor strand a delayed viewer.
  int? _rewindMiB;
  RewindUsage? get rewindUsage {
    final relay=_playlist;
    return relay is BufferedPlaylist ? relay.usage : null;
  }
  LiveBuffer? _liveBuffer;
  LiveBuffer? get liveBuffer => _liveBuffer;
  bool get canBuffer => _liveBuffer != null;
  int _liveSeekVersion=0;
  int get liveSeekVersion=>_liveSeekVersion;
  bool get canSeekBuffer=>!_disposed && canBuffer && identical(_active,_liveBuffer) &&
      !sourceAudioOnly && !systemPausing && !_windowSilent && !pausedByWindow &&
      _pausedFailure==null && (_stage==Stage.playing || _stage==Stage.paused);
  bool get rewindAwaitingResume => canBuffer && _pausedFailure!=null;
  bool get directRewindFallback => canBuffer && _original && _playlist==null;
  bool get _enableBuffer {
    final current=room;
    return singleRoom && current!=null && current.status != Broadcast.replay && !current.finitePlayback &&
        store.preference('livePlayRewind')==true;
  }
  final _attempted = <int>{};
  WeakReference<Line>? _lastRenderedLine;
  int _request = 0;
  int? _variantRequest, _lineRequest;
  bool _usedSoftware = false;
  int? _compatibilityVisit;
  bool get softwareForVisit=>_compatibilityVisit==_visit;
  bool get canChangeLiveDecoder {
    // An automatic software route has no second software decoder to offer.
    // Keep the restore action for a viewer's explicit per-visit override.
    if (_active case ConfiguredDecoder(requestedHardware:false) when !softwareForVisit) return false;
    final media=info;
    return !_disposed && singleRoom && software!=null && musicStart==null &&
        (stage==Stage.playing || stage==Stage.failed) && !systemPausing &&
        !pausedByWindow && !_windowSilent && media!=null && media.carousel==null &&
        media.room.id==room?.id && !media.room.finitePlayback && !media.room.roomRecording &&
        selected>=0 && selected<media.lines.length && !media.lines[selected].audioOnly &&
        !sourceAudioOnly && (softwareForVisit || store.preference('hardware')!=false);
  }

  // Some hardware decoders report successful frames even when their
  // pixels are corrupt. Let the viewer re-open only the current line in
  // software. Changing room restores the installation's output policy.
  Future<void> changeLiveDecoder() {
    if (!canChangeLiveDecoder) return Future<void>.value();
    _compatibilityVisit=softwareForVisit?null:_visit;
    final line=info!.lines[selected];
    if (line.validity?.expired(clock())==true) return retry();
    return choose(selected);
  }
  bool _renewedLines=false;
  _LineTrial? _trial;
  String? _replayReturnLevel;

  // Initial failure: one different public tier. Manual change: return to
  // the known working tier. Never infer a new part or use a cached URL.
  String? _replayBackup(StreamInfo? media) {
    if (media==null || !media.replayFallback || !media.room.finitePlayback ||
        _stage!=Stage.buffering || _renewedLines) return null;
    final old=_replayReturnLevel;
    if (old!=null && old!=media.currentLevel) return old;
    if (_timelineVisit==_visit) return null;
    return media.levels.keys.where((key)=>key!=media.currentLevel &&
        !media.manualLevels.contains(key) && !media.levelNotes.containsKey(key)).firstOrNull;
  }
  DateTime? _stableFrom;
  final _prepared = _LinePreparation();
  String? recovery;
  String get preferredCodec => store.playbackCodec;
  String _initialQuality = '原画';
  int _initial(StreamInfo data,{String quality='',String? pinned}) =>
      QualityOrder.initialLine(data,preferredCodec,quality:quality,pinned:pinned);

  void resetChoice(ChoiceField field) {
    final current=info;
    if(current==null || _disposed) return;
    choices.reset(current.room,field);
    ++_request;
    if(field==ChoiceField.quality) _wallQuality?._manual=false;
  }

  String _activeRoute(StreamInfo media) {
    // A resolved list can switch to a fallback without another provider call.
    // Remote route menus instead use their own provider-level selector.
    if (media.routes.isEmpty && media.currentRoute.isNotEmpty &&
        selected>=0 && selected<media.lines.length) {
      final actual=media.lines[selected].routeId;
      if (actual!=null && actual.isNotEmpty) return actual;
    }
    return media.currentRoute;
  }

  Future<String?> changeVariant({String? level, String? route}) async {
    final current = info;
    if (current == null || _disposed) return null;
    final source = catalog.lookup(current.room.id.source, Capability.playback);
    if (source is! VariantSource) return '此平台没有其他档位';
    if (level!=null && current.unavailableLevels.contains(level)) {
      return current.levelNotes[level]??'平台未开放此画质';
    }
    final ticket=choices.begin(current.room,level==null?ChoiceField.line:ChoiceField.quality);
    final request = ++_request;
    _variantRequest=request;
    final wall=_wallQuality;
    wall?.switching=request;
    final epoch = _epoch;
    StreamInfo? candidate;
    try {
      var updated = await FreshLine.bounded((source as VariantSource).variant(
          current.room,
          level: level ?? current.currentLevel,
          route: route ?? _activeRoute(current),
          codec: preferredCodec,
        ),const Duration(seconds:12));
      candidate=updated;
      if (!_owns(epoch) || request != _request || !identical(info,current) ||
          selected<0 || selected>=current.lines.length) return null;
      if (!FreshLine.sameVariant(current.room,updated.room)) return '直播场次已变化，请刷新房间';
      if (updated.unratedFallback && !current.unratedFallback) return '原画质或线路已变化，请重新选择';
      final savedStart=_fileStartMs,pausedBeforeChoice=_filePaused;
      updated=this._keepChapter(current,updated,this._chapterPosition(current));
      // A variant request may finish after the window has been minimized.
      // Only a deliberate pause belongs to the replacement file.
      if (current.videoFiles!=null || updated.videoFiles!=null) _filePaused=_deliberatelyPaused;
      final active=current.lines[selected];
      final track=active.audioIdentity??_interruptedAudio;
      final preferred=choices.read(updated.room);
      final initial=_initial(updated);
      final matched=track==null || route!=null?null:updated.audioIndex(track,route:active.routeId);
      if (route==null && track!=null && matched==null &&
          updated.lines.any((item)=>item.hlsPair!=null)) {
        _fileStartMs=savedStart;
        _filePaused=pausedBeforeChoice;
        return '该画质没有当前音轨，已保留原画质';
      }
      info = updated;
      candidate=null;
      room = updated.room;
      final index=matched??(route==null?preferred.select(updated,initial):initial);
      await choose(index,restoreLevel:level!=null && current.replayFallback?current.currentLevel:null);
      if(!_owns(epoch+1) || request!=_request || stage!=Stage.playing && stage!=Stage.paused || info!=updated) return null;
      if (level != null && updated.currentLevel != level)
        return '平台实际返回 ' + updated.lines.first.quality;
      if (route != null && updated.currentRoute != route) return '平台当前未分配所选线路';
      if(level!=null) wall?._manual=true;
      if (level!=null && updated.annotations!=null && musicStart==null &&
          RegExp(r'^[1-9]\d{0,3}$').hasMatch(level)) {
        try {store.setPreference('video.quality',level);} catch (_) { /* Keep playing. */ }
      }
      return _saveChoice(ticket,updated,index);
    } catch (e) {
      if (!_owns(epoch) || request != _request) return null;
      return e is Failure ? e.description : '切换失败，继续使用原线路';
    } finally {
      if (_variantRequest==request) _variantRequest=null;
      FreshLine.abandonUnused(candidate);
      if (wall!=null && wall.switching==request) {
        wall.switching=null;
        wall.ready(this);
      }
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
    if (musicStart!=null || _observation != null || journal is! WatchJournal) return;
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
    if (lease==null) FreshLine.abandonUnused(info);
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
  bool get sourceAudioOnly {
    final lines=info?.lines;
    if (lines==null || selected<0 || selected>=lines.length) return false;
    final line=lines[selected],device=_active;
    return line.audioOnly || line.mayBeVoice && device is DetectedVoiceInput && device.audioOnlyInput;
  }
  StreamSubscription<Failure>? _errors;
  _LiveWaits? _waits;
  StreamSubscription<void>? _end;
  Stage _stage = Stage.idle;
  Stage get stage => _stage;
  Room? room;
  StreamInfo? info;
  int selected = 0;
  Failure? problem;
  bool _disposed = false;
  void _set(Stage next,{PlaybackReport? playback,int? httpStatus}) {
    if (!_disposed && next!=_stage) {
      _liveSeekVersion++;
      final event=switch (next) {
        Stage.playing=>SystemEvent.playing,
        Stage.paused=>SystemEvent.paused,
        Stage.resolving=>SystemEvent.resolving,
        Stage.buffering=>SystemEvent.buffering,
        Stage.failed=>SystemEvent.stopped,
        _=>null,
      };
      if (event!=null) store.recordEvent(event,status:httpStatus,playback:playback);
    }
    final entered = _stage != Stage.playing && next == Stage.playing;
    _stage = next;
    if (entered || _waits!=null && next!=Stage.playing) _observeLiveWaits();
    final relay=_playlist;
    if (relay is LiveReadControl) {
      relay.suspendReads(next!=Stage.playing && next!=Stage.buffering);
    }
    if (next != Stage.playing) _prepared.clear();
    if (!_disposed) {
      if (entered) {
        final lines=info?.lines;
        if (lines!=null && selected>=0 && selected<lines.length) {
          _lastRenderedLine=WeakReference(lines[selected]);
        }
        _stableFrom = clock();
        _prepared.arm(this);
      }
      if (_windowSilent && next==Stage.playing || !_windowSilent && next==Stage.paused && _windowOwner!=null) {
        scheduleMicrotask(_syncWindowPause);
      }
      changed();
      if (next==Stage.playing) _wallQuality?.ready(this);
    }
  }

  bool _owns(int token) => !_disposed && _epoch == token;
  // Do not serialize subsequent starts behind a hung native deallocation.
  // Keep tracking the real close, including after the short hand-off expires.
  int _retiring = 0;
  LocalPlaylist? _playlist;
  bool _original = false;
  bool _retriedRelay=false;
  bool _retriedAudioOutput=false;
  AudioIdentity? _interruptedAudio;
  bool get automaticAudio=>_interruptedAudio!=null;

  Line _nativeMaster(int token,Line source) {
    final current=info;
    if(!_owns(token) || source.hlsPair==null || current==null ||
        selected<0 || selected>=current.lines.length || !identical(current.lines[selected],source)) return source;
    // The local selector is unavailable. Do not label an adaptive master
    // as fixed quality or save that quality as a successful manual pick.
    final (fallback,index)=current.forExternal(selected);
    if(identical(fallback,current) || fallback.lines[index].hlsPair!=null) {
      throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
    }
    // The native master can still work without the relay. Keep every
    // original tier selectable so a user can retry that track later.
    _interruptedAudio=source.audioIdentity;
    recovery='音轨暂不可用，已切换自动音轨';
    info=StreamInfo(current.room,fallback.lines,levels:current.levels,
        currentLevel:fallback.currentLevel,currentRoute:fallback.currentRoute,
        levelNotes:current.levelNotes,levelCodecs:current.levelCodecs,levelAliases:current.levelAliases,
        internalLevels:current.internalLevels,manualLevels:current.manualLevels,
        unavailableLevels:current.unavailableLevels,cursorComments:current.cursorComments,
        episodes:current.episodes,replayFallback:current.replayFallback);
    selected=index;
    _attempted..clear()..add(index);
    return fallback.lines[index];
  }

  Future<Line> _prepare(int token, Room target, Line source) async {
    if (source.vodSequence!=null) {
      if (target.id.source!='replay' || !target.id.value.startsWith('chzzk:')) {
        throw const Failure(Problem.malformed,'视频标识已变更');
      }
      final open=catalog.archivePlaylist;
      final window=_original || open==null?null:await open(source);
      if (!_owns(token)) {
        window?.close().ignore();
        throw const Failure(Problem.cancelled,'播放来源已更换');
      }
      if (window!=null) {
        _playlist=window;
        return Line(window.entry,label:'hls',formatId:'hls',quality:source.quality,
            qualityId:source.qualityId,codec:source.codec,declaredSize:source.declaredSize);
      }
      // The first TS file is not a substitute for the whole programme.
      if (source.fragmentsOnly) throw const Failure(Problem.transport,'回放分片读取失败');
      return source;
    }
    if (_original) return _nativeMaster(token,source);
    if (source.audioOnly || source.lease!=null) return source;
    if (target.finitePlayback || target.status==Broadcast.replay) {
      final archive=catalog.archivePlaylist;
      if (!singleRoom || archive==null || _active is! ArchiveDecoder || !target.finitePlayback ||
          !target.huyaRecording && (target.id.source!='replay' || !target.id.value.startsWith('huya:')) ||
          !source.isLivePlaylist) return source;
      final window=await archive(source);
      if (window==null) return source;
      if (!_owns(token)) {
        window.close().ignore();
        return source;
      }
      _playlist=window;
      return Line(window.entry,label:'hls',quality:source.quality,codec:source.codec);
    }
    LocalPlaylist? local;
    final archive=catalog.bufferedPlaylist, size=_rewindMiB;
    if (archive!=null && size!=null && (source.isLivePlaylist || source.isFlvStream)) {
      local=await archive(target.id.source,source,size);
    }
    final relay=catalog.livePlaylist;
    final legacyFlv=source.isFlvStream && (source.codec=='hevc' || source.requestedCodec=='h265') &&
        const {'douyu','huya'}.contains(target.id.source);
    if (local==null && _owns(token) && (source.isLivePlaylist || source.hlsPair!=null || legacyFlv) && relay!=null) {
      local=await relay(target.id.source,source);
      if (local is DirectLivePlaylist && _owns(token)) {
        final quality=_initialQuality;
        local.rankVariants((labels)=>QualityOrder.rankLabels(labels,quality));
      }
    }
    final device=_active;
    var label=local is RemuxedFlv?'mp4':'hls';
    if (local==null && _owns(token) && source.isFlvStream && device is FlvAudioRelayProvider) {
      local=await (device as FlvAudioRelayProvider).prepareFlvAudio(source);
      label='flv';
    }
    if (local == null) return _nativeMaster(token,source);
    if (!_owns(token)) {
      local.close().ignore();
      return source;
    }
    _playlist = local;
    final owner=_active;
    if(owner!=null && local is RollingPlaylist) {
      final lost=local.producerLost;
      if(lost!=null) {
        unawaited(lost.then((failed) {
          if(failed && _owns(token) && identical(_playlist,local)) {
            _onFault(owner,const Failure(Problem.transport,'本地回退已停止'));
          }
        }));
      }
    }
    // This line only crosses the decoder boundary. No origin headers, proxy
    // rules or signed addresses are forwarded to a loopback player request.
    return Line(local.entry,label:label,quality:source.quality,codec:source.codec);
  }

  DecoderStart? _starting;
  Decoder? _pausing;
  Failure? _pausedFailure;
  bool _windowHidden=false;
  bool _mirrorHeld=false;
  bool get _windowSilent=>_windowHidden || _mirrorHeld;
  Decoder? _windowOwner;
  bool get pausedByWindow=>_windowOwner!=null && identical(_windowOwner,_active);

  // An interruption owns only the pause it caused. Explicit pause, decoder
  // replacement and the sleep timer revoke any pending system resume.
  Decoder? _interrupted;
  Decoder? _transportPause;
  bool _pauseRequested=false;
  bool _resumeRecommended=false;
  bool get systemPausing=>_pausing!=null || _pauseRequested || _interrupted!=null;

  void _forgetInterruption() {
    _interrupted=null;
    _transportPause=null;
    _resumeRecommended=false;
    _pauseRequested=false;
  }

  void pauseFromSystem({bool temporary=false, bool policyPaused=false,bool transport=false}) {
    final current=_active;
    if (_disposed || current==null) return;
    _liveSeekVersion++;
    _windowOwner=null;
    final mayResume=stage==Stage.playing && _pausing==null ||
        policyPaused || identical(_interrupted,current);
    // A system Play may arrive before the native pause completes. It only
    // owns cells paused by transport, never a cell the user already paused.
    if (transport && mayResume) _transportPause=current;
    _interrupted=temporary && mayResume && _transportPause==null?current:null;
    _resumeRecommended=false;
    _pauseRequested=true;
    _syncInterruption();
  }

  void playAfterTransportPause() {
    if (_disposed) return;
    if (_transportPause!=null && identical(_transportPause,_active)) {
      _interrupted=_transportPause;
      _transportPause=null;
    }
    resumeAfterInterruption();
  }

  void resumeAfterInterruption() {
    if (_disposed || _interrupted==null || !identical(_interrupted,_active)) return;
    _resumeRecommended=true;
    _syncInterruption();
  }

  void _syncInterruption() {
    if (_disposed || _active==null || _pausing!=null) return;
    if (_pauseRequested) {
      _pauseRequested=false;
      if (stage==Stage.playing) {
        unawaited(_togglePlayback());
        return;
      }
    }
    if (_resumeRecommended && !_windowSilent && identical(_active,_interrupted)) {
      _forgetInterruption();
      if (stage==Stage.paused &&
          (_replay?.ended!=true || info?.videoFiles?.last==false)) {
        unawaited(_togglePlayback());
      }
    }
  }

  /// A minimized window and an incoming mirror can overlap. Keep each
  /// reason until its owner releases it, including during open and retries.
  void setWindowPaused(bool silent) {
    if (_disposed || _windowHidden==silent) return;
    final before=_windowSilent;
    _windowHidden=silent;
    if (before!=_windowSilent) {
      _updateSilence();
      scheduleMicrotask(_syncWindowPause);
    }
  }

  Future<void> setMirrorPaused(bool held,{bool resume=true}) async {
    if (_disposed || _mirrorHeld==held) return;
    final before=_windowSilent;
    _mirrorHeld=held;
    // Explicit transport commands, sleep and a room change revoke the
    // return. Never let the queued foreground event undo such an action.
    if (!held && !resume) _windowOwner=null;
    if (before==_windowSilent) return;
    _updateSilence();
    await _syncWindowPause();
  }

  void _updateSilence() {
    _liveSeekVersion++;
    // Pause cannot run until the decoder is ready. Mute an in-flight open
    // immediately and restore the latest room/mixer settings on return.
    if (_sound!=null) adjustAudio().ignore();
    if (!_windowSilent && _resumeRecommended) scheduleMicrotask(_syncInterruption);
  }

  Future<void> _syncWindowPause() async {
    final current=_active;
    if (_disposed || current==null || _pausing!=null) return;
    if (_windowSilent && stage==Stage.playing && _windowOwner==null) {
      _windowOwner=current;
      await _togglePlayback();
    } else if (!_windowSilent && stage==Stage.paused && identical(_windowOwner,current)) {
      _windowOwner=null;
      await _togglePlayback();
    }
  }

  bool get _allowStandby {
    if (!singleRoom || !recordHistory) return false;
    try {return store.preference('useHardStopOnExit')!=true;} catch (_) {return false;}
  }
  Future<void> _release({bool exiting=false}) {
    final reusable=exiting && _starting==null && _pausing==null && _pausedFailure==null &&
        (_stage==Stage.playing || _stage==Stage.paused) && _allowStandby;
    _waits?.close();
    _waits=null;
    final sub = _errors, old = _active;
    final windows=_viewers[store];
    final wasWindow=windows?.windows.remove(this)??false;
    _prepared.clear();
    _stableFrom = null;
    _decoderGeneration++;
    _carouselTurn?.cancel();
    _carouselTurn=null;
    _endingCarousel=null;
    // A replay quality switch, a direct retry after a window failure and
    // a refreshed URL all stay in the current visit. Carry the in-flight
    // target before closing the old clock, never across a room or episode.
    final playbackRoom=room,progress=_replay;
    if (exiting || _disposed || _timelineVisit!=_visit || musicStart!=null) {
      _retiredRate=null;
    } else if (progress!=null) {
      // More than one release can occur while trying backup lines. Only
      // a real clock may update a rate held through a failed first frame.
      _retiredRate=(visit:_visit,id:progress.rateIdentity,speed:progress.speed);
    }
    if (!exiting && !_disposed && _timelineVisit==_visit &&
        playbackRoom!=null && (playbackRoom.id.source=='replay' || playbackRoom.roomRecording) &&
        progress!=null && progress.id==ReplayProgress.identity(playbackRoom)) {
      _fileStartMs??=progress.sameFilePosition(info?.videoFiles,info?.annotations?.chapter);
    }
    // Early quality changes can replace a decoder before it has established
    // a new position. Do not revive the old local mark during that interval.
    if (_fileStartMs==null && _timelineVisit==_visit && _replay?.restartPending==true) _fromBeginning=true;
    _replay?.close();
    _replay=null;
    _active = null;
    _liveBuffer = null;
    _rewindMiB = null;
    _errors = null;
    _end?.cancel().ignore();
    _end = null;
    _pausing = null;
    _pausedFailure = null;
    _windowOwner=null;
    _forgetInterruption();
    _sound?.close();
    _sound = null;
    _startingMuted=false;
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
    if (wasWindow && windows!=null) {
      windows.closingWindows.add(retired);
      unawaited(retired.whenComplete(()=>windows.closingWindows.remove(retired)));
    }
    return _closing = retired.timeout(const Duration(seconds:2), onTimeout:() {});
  }

  bool _canRefreshArchive(Room item)=>singleRoom && initialVolume!=null &&
      canReopenPausedReplay!=null && musicStart==null &&
      (item.hasHuyaVideo || item.id.source=='replay' && item.id.value.startsWith('huya:'));

  // A paused decoder can acknowledge seekTo while continuing to report
  // its former position. Resolve one fresh copy of the SAME recording
  // and tier before releasing the old surface. A normal line failure
  // forbids reuse of its URI; here the stale state is decoder-local.
  Future<void> _refreshPausedArchive(Decoder owner,StreamInfo before) async {
    if (_disposed || !identical(owner,_active) || !identical(before,info)) return;
    const failure=Failure(Problem.transport,'回放跳转失败，请重试或切换线路');
    final progress=_replay;
    final target=progress?.replacementPosition;
    if (progress==null || target==null || _stage!=Stage.paused || _pausedFailure!=null ||
        selected<0 || selected>=before.lines.length) {
      _onFault(owner,failure);
      return;
    }
    // An explicit Play while the lookup is pending follows the ordinary
    // resume policy; it invalidates this request and must never re-pause.
    _pausedFailure=failure;
    final epoch=_epoch,request=_request;
    bool current()=>_owns(epoch) && _request==request && _variantRequest!=request &&
        _stage==Stage.paused && identical(_active,owner) && identical(info,before) &&
        identical(progress,_replay) && identical(_pausedFailure,failure) &&
        !progress.closed && progress.replacementPosition==target && !systemPausing &&
        !_windowSilent && !pausedByWindow && _trial==null && canReopenPausedReplay?.call()==true;
    StreamInfo? unused;
    try {
      if (!current() || store.preference('autoRecover')==false) return;
      final item=before.room,level=before.currentLevel,line=before.lines[selected];
      final site=catalog.lookup(item.id.source,Capability.playback);
      if (site is! VariantSource) return;
      final revision=catalog.profileRevision?.call(_viewerSite(item.id));
      final fresh=await FreshLine.bounded((site as VariantSource).variant(item,
          level:level,route:_activeRoute(before),codec:preferredCodec),const Duration(seconds:9));
      unused=fresh;
      if (!current() || revision!=catalog.profileRevision?.call(_viewerSite(item.id)) ||
          !FreshLine.sameVariant(item,fresh.room) || fresh.lines.isEmpty ||
          (level.isNotEmpty && level!=fresh.currentLevel) ||
          (item.userId.isNotEmpty && fresh.room.userId.isNotEmpty && item.userId!=fresh.room.userId)) return;
      final now=clock();
      bool usable(Line candidate)=>!candidate.audioOnly && candidate.validity?.expired(now)!=true;
      var index=fresh.lines.indexWhere((candidate)=>usable(candidate) &&
          candidate.formatId==line.formatId && candidate.routeId==line.routeId);
      if (index<0) index=fresh.lines.indexWhere(usable);
      if (index<0) return;
      // Retain the target for this decoder hand-off only. ReplayProgress
      // remains responsible for committing confirmed samples to history.
      _fileStartMs=target;
      _filePaused=true;
      _attempted.clear();
      _renewedLines=true;
      _original=false;
      _replayReturnLevel=null;
      info=fresh;
      room=fresh.room;
      unused=null;
      recovery='正在重新获取当前画质的播放地址';
      await _play(index);
    } catch (_) {
      // Retain the original paused failure for an explicit Play or Retry.
    } finally {
      FreshLine.abandonUnused(unused);
      if (!_disposed && _stage==Stage.paused && identical(owner,_active) &&
          identical(progress,_replay) && identical(_pausedFailure,failure)) {
        progress.pausedRecoveryFailed();
      }
    }
  }

  void _onFault(Decoder owner, Failure error) {
    if (_disposed || !identical(owner,_active)) return;
    if ((_stage == Stage.paused || identical(owner,_pausing)) &&
        error.kind != Problem.unavailable) {
      // Only an explicit resume may start recovery after a user pause.
      _pausedFailure ??= error;
      return;
    }
    if (error.playbackCode==PlaybackCode.bufferingStall && _recoverLiveWait(timedOut:true)) return;
    _fail(_epoch,error);
  }

  void _fail(int token, Object error) {
    if (!_owns(token)) return;
    final lines = info?.lines;
    final kind = error is Failure ? error.kind : Problem.transport;
    final owner=_active;
    // Some native players signal both EOF and a transport failure. While
    // the turn is pending they describe the same end of the same file.
    if (_carouselTurn!=null && identical(owner,_endingCarousel) &&
        (kind==Problem.transport || kind==Problem.decoder || kind==Problem.unavailable)) return;
    if (owner!=null && _endingCarousel==null && info?.carousel?.expired==true &&
        (_stage==Stage.playing || _stage==Stage.buffering) &&
        (kind==Problem.transport || kind==Problem.decoder || kind==Problem.unavailable)) {
      _slotEnded(owner);
      return;
    }
    store.recordEvent(kind==Problem.decoder?SystemEvent.decoder:SystemEvent.connection);
    if (_restoreTrial(error is Failure?error:null)) return;
    final relay=_playlist;
    final localWindow=relay is RollingPlaylist && relay.producerLost!=null;
    final backupLevel=_replayBackup(info);
    if (lines != null &&
        (store.preference('autoRecover') != false || localWindow) &&
        (_stage == Stage.playing || _stage == Stage.buffering) &&
        (kind == Problem.transport || kind == Problem.decoder ||
            kind==Problem.unavailable && backupLevel!=null)) {
      final activeLine = lines[selected];
      final now = clock(), since = _stableFrom;
      // A recovered line may complete many valid transport windows during
      // a single broadcast. A startup failure does not buy a new retry budget.
      final provider=catalog._sources[info!.room.id.source];
      final presenter=provider is PresenterRecovery;
      final tierRecovery=FreshLine.byLine(provider,info!,activeLine);
      final directoryRefresh=FreshLine.refreshableList(provider,info!,activeLine);
      final skippedOrigin=_replay?.skippedArchiveOrigin==true;
      final rollingMaster=const {'cc','twitch'}.contains(info!.room.id.source) && !info!.room.finitePlayback;
      if ((activeLine.validity != null || activeLine.lease is DedicatedInput || presenter || rollingMaster || tierRecovery || directoryRefresh || skippedOrigin) && since != null &&
          now.difference(since) >= const Duration(seconds: 30)) {
        _attempted..clear()..add(selected);
        _retriedRelay=false;
        _renewedLines = false;
      }
      if (!_renewedLines && FreshLine.due(activeLine,now) &&
          (kind == Problem.transport || activeLine.validity!.expired(now))) {
        _renewedLines = true;
        unawaited(_renew(info!,error));
        return;
      }
      // Media3's software switch filters video codecs only. If AudioTrack
      // failed, rebuild the output once on the same line, retaining the
      // selected language and the current decoder request.
      final audioFault=error is Failure && error.playbackCode==PlaybackCode.audioOutput;
      if (audioFault && !_retriedAudioOutput) {
        _retriedAudioOutput=true;
        final keepSoftware=software!=null && owner is ConfiguredDecoder &&
            !(owner as ConfiguredDecoder).requestedHardware;
        recovery='正在重新连接';
        unawaited(_play(selected,soft:keepSoftware));
        return;
      }
      // Keep the selected audio track or indexed video clock on a bounded
      // reconnect. A raw playlist cannot recover a verified missing origin:
      // after a timestamp reset it may seek to an entirely different period.
      final remux=relay is RemuxedFlv;
      if (relay!=null && !_original && !_retriedRelay &&
          (activeLine.hlsPair!=null || skippedOrigin || remux && since!=null)) {
        _retriedRelay=true;
        recovery=skippedOrigin || remux?'正在重新连接':'正在重新连接原音轨';
        unawaited(_play(selected));
        return;
      }
      if (relay != null && !remux && !_original && !skippedOrigin && !activeLine.fragmentsOnly &&
          (activeLine.hlsPair==null || kind!=Problem.transport || _renewedLines)) {
        _original = true;
        recovery = '正在切回平台原线路';
        unawaited(_play(selected));
        return;
      }
      // One software attempt and at most two distinct alternatives per explicit choice.
      final decoder = _active;
      if (kind == Problem.decoder && !audioFault && !sourceAudioOnly &&
          (decoder is! ConfiguredDecoder || (decoder as ConfiguredDecoder).requestedHardware) &&
          !_usedSoftware &&
          software != null &&
          store.preference('hardware') != false) {
        _usedSoftware = true;
        recovery = '切换到软件解码';
        unawaited(_play(selected, soft: true));
        return;
      }
      final next = _alternative(lines,keepTier:tierRecovery);
      if (next != null) {
        recovery = '正在尝试线路 ' + QualityOrder.lineNumber(info!,next).toString();
        unawaited(_play(next));
        return;
      }
      if (activeLine.audioFile!=null && !_renewedLines && info?.progressive!=null) {
        _renewedLines=true;
        unawaited(_renew(info!,error));
        return;
      }
      if (backupLevel!=null && info!=null && catalog._sources[info!.room.id.source] is VariantSource) {
        _renewedLines=true;
        unawaited(_renew(info!,error,replayLevel:backupLevel));
        return;
      }
      if (kind==Problem.transport && !_renewedLines && info!=null &&
          (activeLine.validity!=null || activeLine.lease is DedicatedInput ||
              presenter || tierRecovery || directoryRefresh || provider is VariantSource)) {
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
    // Only a terminal transition is reported. Automatic recovery attempts
    // return above. The current output is detached synchronously by _release.
    final fault=problem!;
    final code=error is! Failure || fault.playbackCode!=PlaybackCode.unknown?fault.playbackCode:
        kind==Problem.transport?PlaybackCode.transport:
        kind==Problem.offline?PlaybackCode.noSource:PlaybackCode.unknown;
    final detail=PlaybackReport.capture(fault.kind,code,owner,
        audioOnly:lines!=null && selected>=0 && selected<lines.length && lines[selected].audioOnly);
    unawaited(_release());
    _hold(null);
    _set(Stage.failed,playback:detail,httpStatus:fault.httpStatus);
  }

  Future<void> _renew(StreamInfo prior,Object problem,{String? replayLevel}) async {
    final route = _activeRoute(prior);
    final previous = prior.lines[selected];
    final attempted = {for (final i in _attempted) prior.lines[i].deliveryKey};
    final timed = previous.validity != null;
    StreamInfo? dedicated;
    final tierRecovery=FreshLine.byLine(catalog._sources[prior.room.id.source],prior,previous);
    final prepared = timed && !tierRecovery ? _prepared.ready(this,prior,previous,exact:false,failed:attempted) : null;
    final carry = this._chapterPosition(prior);
    final provider = prior.room.id.source;
    final account = viewerRevision(prior.room.id);
    final turn = ++_epoch;
    ++_request;
    recovery = replayLevel==null?'正在重新获取当前画质的播放地址':
        _replayReturnLevel!=null?'正在恢复之前的画质':'正在尝试其他回放画质';
    final released = _release();
    _set(Stage.resolving);
    try {
      final site = catalog.lookup(provider,Capability.playback);
      StreamInfo fresh;
      int next;
      var restarted=false;
      final whole=prior.progressive;
      if (previous.audioFile!=null && whole!=null && replayLevel==null) {
        // The old DASH audio and video are one failed attempt. Resolve a
        // new, permitted progressive response for this exact part and tier.
        // Its file boundaries may differ, so carry the episode clock.
        fresh=await whole().timeout(const Duration(seconds:10));
        dedicated=fresh;
        if (!_owns(turn)) return;
        if (!prior.room.sameEpisode(fresh.room) || fresh.currentLevel!=prior.currentLevel ||
            fresh.lines.any((line)=>line.audioFile!=null || line.audioOnly)) {
          throw const Failure(Problem.unavailable,'原视频分集已变化');
        }
        fresh=this._keepChapter(prior,fresh,carry);
        next=_initial(fresh);
      } else if (previous.lease is DedicatedInput) {
        final reopened=await FreshLine.reopenDedicated(site,prior.room,previous);
        fresh=reopened.media;
        dedicated=fresh;
        next=reopened.index;
        if (!_owns(turn)) return;
      } else if (site is PresenterRecovery && prepared==null && replayLevel==null &&
          prior.room.liveOccurrence.isNotEmpty && prior.room.userId.isNotEmpty) {
        // A staged, same-show replacement wins. Without one, timed live
        // URLs still need presenter recovery when a host has restarted.
        // Preserve the initial choice, not the last lower-quality CDN
        // attempted during the failure. Only a verified new show gets a visit.
        final chosen=_attempted.isEmpty?previous:prior.lines[_attempted.first];
        final hit=await FreshLine.reopenPresenter(site,prior.room,chosen,attempted,clock);
        if (!_owns(turn)) {
          FreshLine.abandonUnused(hit.media);
          return;
        }
        fresh=hit.media;
        next=hit.index;
        restarted=fresh.room.liveOccurrence!=prior.room.liveOccurrence;
      } else if (tierRecovery) {
        final hit=await FreshLine.renewTier(site as RecoverySource,prior,previous,
            preferredCodec,attempted,clock);
        dedicated=hit.media;
        if (!_owns(turn)) return;
        fresh=hit.media;
        next=hit.index;
        // The renewed input was confirmed by its provider, even when the
        // public manifest URL did not change. _renewedLines stays set.
      } else if (timed || FreshLine.refreshableList(site,prior,previous)) {
        final data = prepared?.media ?? await FreshLine.fetch(
            site,prior.room,previous,preferredCodec,before:prior,recovering:true);
        dedicated=data;
        if (!_owns(turn)) return;
        // A CDN which never opened should not outrank the one that
        // rendered. Only rank fresh addresses in this same timed FLV
        // response. Do not carry a preference into another user choice.
        final shown=_lastRenderedLine?.target;
        final preferred=shown!=null && !identical(shown,previous) &&
            prior.routes.isEmpty && shown.validity?.mayDisconnect==true &&
            shown.isFlvStream && previous.isFlvStream &&
            shown.routeId?.isNotEmpty==true && shown.sameTier(previous) &&
            shown.audioIdentity==previous.audioIdentity &&
            _attempted.any((index)=>identical(prior.lines[index],shown))
            ? shown : previous;
        final hit = FreshLine.match(prior.room, preferred, data, clock(),
            before:prior,exact:false,failed:attempted,recovering:true);
        if (hit == null) throw problem;
        fresh = hit.media;
        next = hit.index;
      } else {
        if (site is! VariantSource) throw problem;
        final renewal = site is RecoverySource ? (site as RecoverySource).recover : (site as VariantSource).variant;
        final expected=replayLevel??prior.currentLevel;
        fresh = await renewal(prior.room,level:expected,
            route:route,codec:preferredCodec).timeout(const Duration(seconds:9));
        if (!_owns(turn)) return;
        if (!FreshLine.sameVariant(prior.room,fresh.room) ||
            expected.isNotEmpty && fresh.currentLevel!=expected && !fresh.unratedFallback &&
                !(expected=='auto' && fresh.replayFallback && prior.room.finitePlayback)) {
          throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
        }
        fresh = this._keepChapter(prior,fresh,carry);
        final preferred = _initial(fresh);
        bool unused(Line line)=>!attempted.contains(line.deliveryKey) &&
            (!fresh.unratedFallback || previous.audioOnly==line.audioOnly) &&
            (previous.audioIdentity==null || previous.audioIdentity==line.audioIdentity);
        next = unused(fresh.lines[preferred])?preferred:fresh.lines.indexWhere(unused);
        if (next < 0) throw problem;
      }
      await released;
      if (!_owns(turn)) return;
      if (account != viewerRevision(prior.room.id)) {
        throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      }
      if (restarted) {
        _endObservation('changed');
        _visit++;
        _sequence.clear();
        _original=false;
        _usedSoftware=false;
        _retriedAudioOutput=false;
        _interruptedAudio=null;
      }
      if (replayLevel!=null) _original=false;
      info = fresh;
      room = fresh.room;
      _attempted.clear();
      // A different broadcast owns a fresh set of delivery failures. Keep
      // the renewal budget until we see stable playback to prevent loops.
      if (!restarted) {
        for (final e in fresh.lines.indexed) {
          if (attempted.contains(e.$2.deliveryKey)) _attempted.add(e.$1);
        }
      }
      await _play(next);
    } catch (e) {
      if (!_owns(turn)) return;
      // If only the optional lookup failed, a different unexpired CDN in
      // the original answer is still a valid last resort for this show.
      if (timed && account == viewerRevision(prior.room.id) &&
          (e is! Failure || e.kind == Problem.transport || e.kind == Problem.throttled)) {
        final backup = _alternative(prior.lines,keepTier:tierRecovery);
        if (backup != null) {
          await _play(backup);
          return;
        }
      }
      if (previous.hlsPair!=null && !_original && identical(info,prior) &&
          account==viewerRevision(prior.room.id) &&
          previous.validity?.expired(clock())!=true &&
          (e is TimeoutException || e is Failure &&
              (e.kind==Problem.transport || e.kind==Problem.throttled))) {
        _original=true;
        recovery='音轨暂不可用，已切换自动音轨';
        await _play(selected);
        return;
      }
      _fail(turn,e);
    } finally {
      if (!identical(dedicated,info)) FreshLine.abandonUnused(dedicated);
    }
  }

  int? _alternative(List<Line> lines,{bool keepTier=false,bool Function(Line)? eligible}) {
    if (_attempted.length >= 3) return null;
    final current = lines[selected];
    final failed = {for (final i in _attempted) lines[i].deliveryKey};
    final now = clock();
    final candidates = [
      for (int i = 0; i < lines.length; i++)
        if (!_attempted.contains(i) && !failed.contains(lines[i].deliveryKey) &&
            (eligible==null || eligible(lines[i])) &&
            (!keepTier || current.sameTier(lines[i]) && current.audioIdentity==lines[i].audioIdentity &&
                lines[i].lease==null && lines[i].carousel==null) &&
            (current.audioIdentity==null || current.audioIdentity==lines[i].audioIdentity) &&
            lines[i].validity?.expired(now) != true) i,
    ];
    int penalty(int i) {
      final v = lines[i];
      return (v.sameTier(current) ? 0 : 8) + (FreshLine.due(v,now) ? 4 : 0) +
          (v.uri.host == current.uri.host ? 2 : 0) +
          (normalizedCodec(v.codec) == 'h264' ? 0 : 1);
    }

    candidates.sort((a, b) {
      final diff = penalty(a) - penalty(b);
      return diff != 0 ? diff : a.compareTo(b);
    });
    return candidates.firstOrNull;
  }

  Future<void> enter(Room target,{bool keepPaused=false,bool startHeld=false,
      bool interrupting=false}) {
    if (_disposed) return Future<void>.value();
    _loginEvents??=catalog.profileChanges?.listen(_viewerChanged);
    _endObservation(interrupting && room?.id!=target.id?'interrupted':'changed');
    _visit++;
    if (room?.id!=target.id) _wallQuality?._manual=false;
    _cloudPlayback=null;
    _videoVisit=singleRoom && musicStart==null && target.id.source=='replay' &&
        (target.id.value.startsWith('bilibili:') || target.id.value.startsWith('episode:'))
        ?VideoProgressVisit(store):null;
    _fileStartMs=null;
    _filePaused=keepPaused && target.finitePlayback;
    // A shared SOOP link names the entire recording. Explicit ~f numbers
    // and a user's request to start over always take precedence.
    if (singleRoom && !target.startVideoOver && target.archivePart.isEmpty &&
        target.id.source=='replay' && target.id.value.startsWith('soop:') &&
        !target.id.value.contains('~')) {
      final recent=ArchiveStart.read(store,target);
      if (recent!=null) target=recent.apply(target);
    }
    _openingMark=target.videoResume;
    _fromBeginning=target.startVideoOver;
    room=_fromBeginning?target.videoAtStart(request:false):target;
    // A new wall cell can still be waiting on another decoder's release
    // when a system stop arrives. Preserve the channel without opening it.
    if (startHeld && !singleRoom && stage==Stage.idle && _active==null) {
      _set(Stage.paused);
      return Future<void>.value();
    }
    return retry();
  }

  Future<void> retry() {
    _sequence.clear();
    return _resolveRoom();
  }

  bool get _deliberatelyPaused=>_active!=null && _stage==Stage.paused && _windowOwner==null;

  Future<void> _resolveRoom({CarouselSlot? after}) async {
    final target = room;
    if (target == null || _disposed) return;
    _trial=null;
    final prior=_timelineVisit==_visit &&
        (info?.videoFiles!=null || info?.annotations?.chapter!=null)?info:null;
    final carry=prior==null?null:this._chapterPosition(prior);
    // Retrying a paused recording releases its decoder before _play
    // can inspect it. Only carry a deliberate pause in the same visit.
    if (singleRoom && target.finitePlayback && _timelineVisit==_visit &&
        _deliberatelyPaused) {
      _filePaused=true;
    }
    final token = ++_epoch;
    recovery = after==null?null:'正在同步轮播节目';
    selected = 0;
    _hold(null);
    info = null;
    problem = null;
    final freed = _release();
    _set(Stage.resolving);
    StreamInfo? pending;
    try {
      final s = catalog.lookup(target.id.source, Capability.playback);
      final network=target.link?.scheme=='file'?Future.value(DataPath.other):catalog.network();
      Future<StreamInfo> lookup()=>FreshLine.bounded(
          s is PreferredPlayback ? s.resolveWith(target,preferredCodec) : s.resolve(target),
          const Duration(seconds:20));
      var result=await lookup();
      pending=result;
      if (!_owns(token)) return;
      if (target.roomRecording && !FreshLine.sameVariant(target,result.room)) {
        _filePaused=false;
        _fileStartMs=null;
        _fromBeginning=false;
      }
      if (after!=null && _sequence.waitingForNext(after,result)) {
        await Future<void>.delayed(const Duration(milliseconds:1100));
        if (!_owns(token)) return;
        result=await lookup();
        if (!identical(pending,result)) FreshLine.abandonUnused(pending);
        pending=result;
        if (!_owns(token)) return;
        if (_sequence.waitingForNext(after,result)) {
          throw const Failure(Problem.unavailable,'轮播节目尚未更新，请稍后刷新房间');
        }
      }
      final dataPath=await network;
      if (!_owns(token)) return;
      final preference=store.preference(dataPath==DataPath.mobile?
          'preferResolutionCellular':'preferResolution')?.toString()??'原画';
      _initialQuality=preference;
      final remembered=choices.read(result.room);
      final level=QualityOrder.initialLevel(result,preference,preferredCodec);
      final videoQuality=result.annotations!=null && musicStart==null?store.preference('video.quality'):null;
      final availableVideo=videoQuality is String && result.levels.containsKey(videoQuality) &&
          !result.levelNotes.containsKey(videoQuality)?videoQuality:null;
      final normal=remembered.level(result)??availableVideo??level??result.currentLevel;
      final wall=_wallQuality?.prepare(this,result,remembered,normal,preference);
      final desired=wall?.level??normal;
      final route=remembered.route(result)??result.currentRoute;
      final numbered=target.id.value.contains('~s') && _openingMark==null?result.videoFiles:null;
      if(s is VariantSource && (numbered==null || numbered.timed) &&
          (desired!=result.currentLevel || route!=result.currentRoute) &&
          result.lines.every((l)=>l.lease==null)) {
        try {
          final available=route==result.currentRoute?result.initialLevel?.call(desired):null;
          final updated=available??await FreshLine.bounded((s as VariantSource).variant(
              result.room,level:desired,route:route,codec:preferredCodec),const Duration(seconds:8));
          if (!_owns(token)) {
            FreshLine.abandonUnused(updated);
            return;
          }
          if(!updated.unratedFallback && FreshLine.sameVariant(result.room,updated.room) && (desired==normal ||
              updated.currentLevel==desired && _WallQuality._eligible(updated) &&
              (!result.routes.containsKey(route) || updated.currentRoute==route))) {
            pending=updated;
            result=numbered==null?updated:this._keepChapter(result,updated,numbered.start);
          } else {
            FreshLine.abandonUnused(updated);
          }
        } catch (error) {
          if (error is Failure && error.kind==Problem.cancelled) rethrow;
          // The advertised set may have changed. Keep the usable initial stream.
        }
      }
      if (!_owns(token)) return;
      if (singleRoom) {
        result=prior!=null && carry!=null && prior.room.sameEpisode(result.room) &&
            !target.hasVideoPosition && !_fromBeginning
            ? this._keepChapter(prior,result,carry) : this._openChapter(result,target);
      }
      await freed;
      if (_owns(token)) {
        room = result.room;
        info = result;
        pending=null;
        final pinned=remembered.tier(result)??wall?.local;
        final first=_initial(result,quality:preference,pinned:pinned);
        await choose(remembered.select(result,first));
      }
    } catch (e) {
      // A preview is a real resolved room without a decoder. Only the
      // current request may publish it, and only for the same room/owner.
      final card=e is Failure?e.roomDetails:null;
      if (_owns(token) && info==null && card!=null && !card.lookupHint &&
          card.id==target.id && (target.userId.isEmpty || target.userId==card.userId)) {
        room=card;
      }
      _fail(token, e);
    } finally {
      if (!identical(pending,info)) FreshLine.abandonUnused(pending);
    }
  }

  /// Replay is a play command even when the last file ended while paused.
  /// A slider release at zero, by contrast, only changes the position.
  Future<bool> restartFinishedReplay(ReplayProgress clock) {
    if (_disposed || !identical(_replay,clock) || clock.closed || !clock.episodeEnded ||
        clock.seeking || _pausing!=null || _pauseRequested || _windowSilent) return Future.value(false);
    final media=info;
    if (media!=null && clock.files!=null) {
      _forgetInterruption();
      _windowOwner=null;
      return this._jumpFile(media,clock,0,0,continuing:true);
    }
    return clock.seekChapter(0);
  }

  Future<void> choose(int index,{String? restoreLevel}) {
    _trial=null;
    final media=info,clock=_replay;
    final plan=media?.videoFiles;
    // Only a direct line change of the current file enters here. A new
    // rendition has already been located on its own episode clock.
    if (media!=null && plan!=null && !plan.last && clock!=null && clock.ended &&
        !clock.seeking && identical(clock.files,plan) && stage==Stage.paused &&
        index>=0 && index<media.lines.length) {
      return this._jumpFile(media,clock,plan.index+1,0,preferredLine:index).then<void>((_) {});
    }
    return _chooseLine(index,restoreLevel:restoreLevel);
  }

  Future<void> _chooseLine(int index,{String? restoreLevel,bool resumeFile=false}) {
    recovery = null;
    _replayReturnLevel=restoreLevel;
    _attempted.clear();
    _lastRenderedLine=null;
    _retriedRelay=false;
    _retriedAudioOutput=false;
    _interruptedAudio=null;
    _usedSoftware = false;
    _renewedLines=false;
    _original=false;
    return _play(index,resumeFile:resumeFile);
  }

  Future<void> _play(int index, {bool soft = false,bool resumeFile=false}) async {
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
    // Direct line switches do not go through changeVariant. Respect a
    // deliberate pause on either path without pausing a later new visit.
    if (!resumeFile && singleRoom && result.room.finitePlayback && _timelineVisit==visit &&
        _deliberatelyPaused) {
      _filePaused=true;
    }
    selected = index;
    final freed = _release();
    _set(Stage.buffering);
    try {
      await freed;
      if (!_owns(token)) return;
      final compatibility=softwareForVisit && !result.room.finitePlayback &&
          !result.lines[index].audioOnly && software!=null;
      final useSoftware=soft || compatibility;
      if (compatibility) _usedSoftware=true;
      final prepare=catalog.streamDecoder?.call(result.room,result.lines[index],useSoftware);
      final route=prepare==null?null:await prepare;
      // Native loading can outlive the room, a manual line change, or
      // removal of a wall cell. An obsolete visit never creates an output.
      if (!_owns(token)) return;
      // Session retirement has a short UI deadline. The native surface may
      // still count against a wall's decoder limit after that deadline.
      final waiting=decoderWait;
      if (waiting!=null) {
        Stopwatch? elapsed;
        while (true) {
          final wake=waiting();
          if (wake==null) break;
          final clock=elapsed??=(Stopwatch()..start());
          final remaining=const Duration(seconds:6)-clock.elapsed;
          if (remaining<=Duration.zero) {
            throw const Failure(Problem.unavailable,'之前的播放器仍在退出，请稍后重试');
          }
          try {
            await wake.timeout(remaining);
          } on TimeoutException {
            throw const Failure(Problem.unavailable,'之前的播放器仍在退出，请稍后重试');
          }
          if (!_owns(token)) return;
        }
      }
      if (_retiring >= 2) {
        throw const Failure(Problem.unavailable,'之前的播放器仍在退出，请稍后重试');
      }
      if (result.lines[index].validity?.expired(clock()) == true) {
        throw const Failure(Problem.transport,'播放地址已过期，请重新获取');
      }
      _hold(result.lines[index].lease);
      final start = _starting = DecoderStart();
      final device = _active = route!=null?route():useSoftware?software!():create();
      if (_playbackCells>0 && device is CellAwareDecoder) {
        (device as CellAwareDecoder).playbackCells(_playbackCells);
      }
      if (singleRoom && (result.room.id.source=='replay' || result.room.roomRecording) &&
          musicStart==null && !result.lines[index].audioOnly && device is ReplayFrameMonitor) {
        (device as ReplayFrameMonitor).watchReplayFrames();
      }
      // A retained timer pause invalidates work in progress, not this decoder.
      final generation=_decoderGeneration;
      bool activeOwner()=>!_disposed && generation==_decoderGeneration && identical(device,_active);
      if (device case WindowedOutput(standalone:true)) {
        // An in-flight resolver can finish after shutdown has started.
        if (_local.draining) {
          await sleep();
          return;
        }
        _local.windows.add(this);
        (device as WindowedOutput).onWindowDismissed=() {
          if (activeOwner()) unawaited(sleep());
        };
      }
      if (singleRoom && musicStart==null && !result.lines[index].audioOnly && device is PictureOutput &&
          (store.preference('useSystemPip') ?? store.preference('autoPip')) == true) {
        (device as PictureOutput).enablePicture();
      }
      if (!useSoftware && _allowStandby && !result.lines[index].mayBeVoice &&
          result.lines[index].uri.scheme!='file' && device is StandbyOutput) {
        (device as StandbyOutput).allowReuse();
      }
      if ((singleRoom || _playbackCells>0) && device is AudioFocusOutput) {
        device.singleSession(allowMixing:store.preference('allowAudioMixing')==true,interrupted:() {
          if (!activeOwner()) return;
          if (!singleRoom) {
            // The wall has already stopped this output. An interruption can
            // also arrive while a user resume is still crossing the channel.
            if (stage==Stage.buffering) {
              unawaited(sleep());
            } else if (stage==Stage.playing || _pausing!=null) {
              pauseFromSystem();
            }
            return;
          }
          if (_pausing!=null) return;
          if (stage==Stage.playing) {
            unawaited(toggle());
          } else if (stage==Stage.buffering) {
            unawaited(sleep());
          }
        });
      }
      _sound = SessionAudio(device);
      _startingMuted=_filePaused && singleRoom && result.room.finitePlayback;
      if (_enableBuffer && !result.lines[index].audioOnly && device is LiveBuffer) {
        final size=preferenceRules['livePlayRewindMiB']!.normalize(store.preference('livePlayRewindMiB')) as int;
        _liveBuffer = device as LiveBuffer;
        _rewindMiB = size;
        _liveBuffer!.enableRewind(size);
      }
      _errors = device.failures.listen((e) => _onFault(device,e),
          onError:(Object _) => _onFault(device,const Failure(Problem.decoder,'播放器输出异常')));
      var endedDuringStartup=false;
      void finiteEnd() {
        if (!activeOwner()) return;
        if (_starting!=null) {
          endedDuringStartup=true;
          return;
        }
        final clock=_replay;
        if (clock!=null) unawaited(clock.complete());
      }
      if (result.carousel!=null && device is MediaCompletion) {
        _end=(device as MediaCompletion).completed.listen((_) {
          if (activeOwner()) _slotEnded(device);
        },onError:(Object _) => _onFault(device,const Failure(Problem.transport,'轮播播放中断')));
      } else if (singleRoom && result.room.finitePlayback && device is Timeline && device is MediaCompletion) {
        _end=(device as MediaCompletion).completed.listen((_)=>finiteEnd(),
            onError:(Object error)=>_onFault(device,const Failure(Problem.decoder,'回放完成状态读取失败')));
      } else if (device is MediaCompletion && !result.room.finitePlayback) {
        void eof() => _onFault(device,const Failure(Problem.transport,'直播信号已中断，请重试或切换线路',
            playbackCode:PlaybackCode.liveEnded));
        _end = (device as MediaCompletion).completed.listen((_) => eof(),onError:(Object _) => eof());
      }
      changed();
      if (!_owns(token)) return;
      final ready = await start.run(device,result.lines[index],
          deadline:firstFrameTimeout,
          prepare:() async {
            final prepared=await _prepare(token,result.room,result.lines[index]);
            if (activeOwner() && _owns(token) && device is PreparedTranslationInput) {
              (device as PreparedTranslationInput).bindTranslationInput(_playlist,
                  prepared.uri.scheme=='file'?prepared.uri:null);
            }
            return prepared;
          },
          audio:initialVolume == null ? null : () async { await adjustAudio(); });
      if (!ready || !_owns(token)) return;
      _starting = null;
      final holdAfterSwitch=_filePaused && singleRoom && result.room.finitePlayback;
      if (holdAfterSwitch) {
        await device.pause(true).timeout(const Duration(seconds:2));
        if (!_owns(token)) return;
        // Native readiness can require playback. Restore gain only once
        // pause was acknowledged, using the latest mixer values.
        _startingMuted=false;
        if (initialVolume!=null) {
          await adjustAudio().timeout(const Duration(seconds:3));
          if (!_owns(token)) return;
        }
      }
      if (recordHistory && _recorded != visit) {
        try {
          store.watched(result.room, clock());
          _recorded = visit;
        } catch (_) {
          problem = const Failure(Problem.unavailable, '播放正常，观看记录未保存');
        }
      }
      if (singleRoom && result.room.finitePlayback && device is Timeline) {
        final window=_playlist;
        final progressTarget=result.sharedVideoPage?null:result.cloudProgress;
        if (_timelineVisit!=visit) {
          _timelineVisit=visit;
          _cloudPlayback=recordHistory || musicStart!=null?
              CloudPlayback.begin(store,progressTarget,music:musicStart!=null):null;
        }
        final savedRate=_retiredRate;
        final retainedSpeed=savedRate!=null && savedRate.visit==visit &&
            savedRate.id==ReplayProgress.rateKey(result.room)?savedRate.speed:null;
        _replay=ReplayProgress(device as Timeline,result.room,store,
          archive:window is ArchivePlaylist?window:null,musicStart:_songPosition(result),
          chapter:result.annotations?.chapter,allowBookmarks:!result.sharedVideoPage,
          opening:_openingMark,fromBeginning:_fromBeginning,videoVisit:_videoVisit,
          files:result.videoFiles,localStartMs:_fileStartMs,retainedSpeed:retainedSpeed,
          onPausedWindowFailure:_canRefreshArchive(result.room)?(){
            if (activeOwner()) unawaited(_refreshPausedArchive(device,result));
          }:null,
          changeFile:(file,offset) async {
            final active=_replay;
            if (!activeOwner() || active==null) return false;
            return this._jumpFile(result,active,file,offset);
          },
          cloud:_cloudPlayback?.matches(progressTarget)==true?_cloudPlayback:null,
          onWindowFailure:(){
            if (activeOwner()) _onFault(device,Failure(Problem.transport,window is ArchivePlaylist
                ?'回放分片读取失败':'回放跳转失败，请重试或切换线路'));
          },
          wantsPlayback:()=>activeOwner() && _stage==Stage.playing &&
              _pausing==null && !_windowSilent,
          onFinish:(){
            if (!activeOwner()) return;
            if (this._atFileEnd()) return;
            _endObservation('completed');
            replayFinished?.call(device);
          },
          onResume:(){
            if (!activeOwner()) return;
            if (_stage==Stage.playing && _pausing==null) _beginObservation(result.room);
            replayResumed?.call(device);
          });
        _retiredRate=null;
      }
      _openingMark=null;
      _replayReturnLevel=null;
      _fromBeginning=false;
      _fileStartMs=null;
      _filePaused=false;
      if (!holdAfterSwitch) _beginObservation(result.room);
      recovery = null;
      if (_trial?.automatic==true) _trial=null;
      _trial?.opening=null;
      _set(holdAfterSwitch?Stage.paused:Stage.playing);
      if (!_owns(token)) return;
      if (endedDuringStartup) {
        scheduleMicrotask(finiteEnd);
      } else {
        _replay?.start();
      }
    } catch (e) {
      _fail(token, e is Failure ? e : const Failure(Problem.decoder,'播放器初始化失败，请重试或切换解码方式',
          playbackCode:PlaybackCode.decoderInit));
    }
  }

  /// A timer may expire during a resolver or a decoder retry. Disown both
  /// before releasing the live transport. Keep the room for explicit resume.
  Future<void> sleep({bool keepPosition = false}) async {
    if (_disposed || room == null) return;
    _windowOwner=null;
    _forgetInterruption();
    _replay?.checkpoint();
    _endObservation('paused');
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

  Future<void> toggle() {
    _forgetInterruption();
    if (_pausing==null) _windowOwner=null;
    return _togglePlayback();
  }

  Future<void> _togglePlayback() async {
    if (_disposed || _pausing != null || !{Stage.playing, Stage.paused}.contains(stage)) return;
    final player = _active;
    if (player == null) {
      if (stage == Stage.paused) await retry();
      return;
    }
    final token = _epoch;
    final stop = stage == Stage.playing;
    final at=info,clock=_replay;
    final files=at?.videoFiles;
    if (!stop && at!=null && clock!=null && clock.ended && files!=null && !files.last) {
      await this._jumpFile(at,clock,files.index+1,0,continuing:true);
      return;
    }
    if (!stop && info?.carousel!=null) {
      // The host can move to a new part, end the carousel or go live while
      // this window is paused. Resume against the room's current schedule.
      await retry();
      return;
    }
    _pausing = player;
    final relay=_playlist;
    if (stop && relay is LiveReadControl) relay.suspendReads(true);
    try {
      if (stop || _pausedFailure == null) {
        await player.pause(stop).timeout(const Duration(seconds:3));
      }
      if (!_owns(token)) return;
      _pausing = null;
      if (stop) {
        _replay?.checkpoint();
        _endObservation('paused');
        _set(Stage.paused);
      } else if (_pausedFailure != null) {
        final failure = _pausedFailure!;
        _set(Stage.buffering);
        _fail(token,failure);
      } else {
        if (room != null) _beginObservation(room!);
        _set(Stage.playing);
        // EOF may have arrived during the native resume call. The first
        // notification deliberately held the cut while pause was in flight.
        if (_owns(token) && identical(clock,_replay) && clock?.ended==true) this._atFileEnd();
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
      if (_owns(token)) {
        _pausing = null;
        if (_pauseRequested || _resumeRecommended) scheduleMicrotask(_syncInterruption);
      }
    }
  }

  Future<void> leave() async {
    final events=_loginEvents;
    _loginEvents=null;
    unawaited(events?.cancel());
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
