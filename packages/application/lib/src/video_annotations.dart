import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import 'replay_progress.dart';

part 'cursor_comments.dart';

enum VideoTextStatus { idle, loading, ready, absent, failed }

/// A seekable cue index. The prefix of latest end times also handles a long
/// line underneath a shorter one, and gaps between adjacent caption ranges.
final class VideoCueIndex {
  VideoCueIndex(List<VideoCue> values):_rows=List.of(values) {
    _rows.sort((a,b)=>a.fromMs.compareTo(b.fromMs));
    var last=0;
    for (final row in _rows) {
      if (row.untilMs>last) last=row.untilMs;
      _until.add(last);
    }
  }
  final List<VideoCue> _rows;
  final List<int> _until=[];
  String at(int ms) => cueAt(ms)?.text ?? '';

  VideoCue? cueAt(int ms) {
    var left=0,right=_rows.length;
    while (left<right) {
      final mid=(left+right)~/2;
      if (_rows[mid].fromMs<=ms) {
        left=mid+1;
      } else {
        right=mid;
      }
    }
    final hits=<String>[];
    int? start,end;
    for (var i=left-1;i>=0 && _until[i]>ms && hits.length<2;i--) {
      final row=_rows[i];
      if (row.untilMs>ms && !hits.contains(row.text)) {
        hits.add(row.text);
        start??=row.fromMs;
        if (end==null || end>row.untilMs) end=row.untilMs;
      }
    }
    if (start==null || end==null) return null;
    if (left<_rows.length && _rows[left].fromMs<end) end=_rows[left].fromMs;
    return (text:hits.reversed.join('\n'),fromMs:start,untilMs:end);
  }
}

/// The decoder is the only source of time. No periodic timer is started by
/// this class and no message is forwarded to live chat, logs or gift counters.
final class VideoTextClock implements SubtitleTrackDiscovery {
  VideoTextClock(this.clock,this.source,this.store,{
      required this.present,required this.resetScreen,required this.language,this.expire}) {
    _showCaptions=hasCaptions && store.preference('video.caption.enabled')!=false;
    _showComments=store.preference('video.comments.enabled')!=false;
    final saved=store.preference('video.caption.language');
    if (saved is String && saved.length<=48) _preferred=saved;
    _watch=clock.changes.listen((_)=>_tick());
  }

  final ReplayProgress clock;
  final VideoTextSource source;
  late final VideoAnnotations? _annotations=switch (source) {
    VideoAnnotations value=>value,
    CursorComments _=>null,
  };
  late final _CursorQueue? _cursor=switch (source) {
    CursorComments value=>_CursorQueue(this,value),
    VideoAnnotations _=>null,
  };
  bool get hasCaptions=>_annotations!=null;
  VideoPartSource? get _partSource=>source is VideoPartSource?source as VideoPartSource:null;
  String get archiveTitle=>current?(_partSource?.archiveTitle??''):'';
  int? get online=>current?_online:null;
  int? _online;
  Future<VideoPartInfo>? _info;

  // Each decoder clock belongs to one resolved part and account. Share the
  // metadata with subtitles even if the controls open while a read is pending.
  Future<VideoPartInfo> _readInfo(VideoPartSource provider) async {
    final result=await provider.partInfo().timeout(const Duration(seconds:12));
    if (current && _online!=result.online) {
      _online=result.online;
      _notify();
    }
    return result;
  }

  void _requestHeader() {
    if (_info!=null) return;
    final provider=_partSource;
    if (provider==null) return;
    // A missing optional count must not fail playback or start a poll loop.
    // A subsequent subtitle request can still observe the same failure.
    final pending=_readInfo(provider);
    _info=pending;
    pending.ignore();
  }
  final Library store;
  final void Function(VideoComment item) present;
  final void Function() resetScreen;
  final void Function(int now)? expire;
  final String language;
  late final StreamSubscription<void> _watch;
  final _events=StreamController<void>.broadcast();
  Stream<void> get changes=>_events.stream;
  final _frames=StreamController<String>.broadcast();
  Stream<String> get captions=>_frames.stream;
  String _caption='';
  String get caption=>_caption;
  String _preferred='';
  bool _showCaptions=true,_showComments=true;
  bool _dead=false,_active=false,_play=false,_chat=true,_invalid=false;
  bool get closed=>_dead;
  bool get current=>!_dead && !clock.closed && (_annotations?.current??true) && !_invalid;
  bool get showCaptions=>_showCaptions;
  bool get showComments=>_showComments;
  bool _paused=false;
  bool get waitingForPlayback=>_cursor!=null && _paused && commentState==VideoTextStatus.idle;
  bool _portraitHidden=false;
  bool get portraitHidden=>_portraitHidden;
  bool get globalChat=>_chat;
  bool get commentsEnabled=>_chat && _showComments && !_portraitHidden;
  bool get _wantsMessages=>_active && commentsEnabled && current;
  VideoTextStatus subtitleState=VideoTextStatus.idle;
  VideoTextStatus commentState=VideoTextStatus.idle;
  List<CaptionTrack> tracks=const [];
  int selected=-1;
  int _captionTicket=0,_commentTicket=0,_intent=-1;
  int? _last;
  VideoCueIndex? _index;
  final _segments=<int,List<VideoComment>>{};
  final _waiting=<int>{},_failed=<int>{};
  bool _limited=false;
  bool get limited=>_limited;
  static const _span=VideoAnnotations.segmentMs;

  void _notify() {
    if (!_dead) _events.add(null);
  }
  VideoCue? _currentCue;
  void _line(String text, [VideoCue? cue]) {
    if (_dead || (_caption==text && _currentCue==cue)) return;
    _currentCue=cue;
    _caption=text;
    _frames.add(text);
  }
  // The VOD player owns language selection, data loading and the presentation
  // clock. Translation follows that selection without loading a second copy.
  TranslationEpoch _epoch=const TranslationEpoch();
  bool _nativeVisible=true;
  bool get nativeSubtitleVisible=>_nativeVisible;
  @override
  bool get subtitleDiscoveryPending=>current && _showCaptions && !clock.ended &&
      (subtitleState==VideoTextStatus.loading ||
          (_active && subtitleState==VideoTextStatus.idle));
  String get _trackId=>'vod.$selected.$_captionTicket';
  bool get _selectedReady=>current && _showCaptions &&
      subtitleState==VideoTextStatus.ready && selected>=0 && selected<tracks.length;

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async=>_trackSnapshot();
  List<SubtitleTrackInfo> _trackSnapshot() {
    if (!_selectedReady) return const [];
    final selectedTrack=tracks[selected];
    return [SubtitleTrackInfo(id:_trackId,language:selectedTrack.language,
        title:selectedTrack.label,isSelected:true,isExternal:true,codec:'text')];
  }

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks=>Stream.multi((out) {
    var last=(_selectedReady?_trackId:null,subtitleDiscoveryPending);
    void publish() {
      final key=(_selectedReady?_trackId:null,subtitleDiscoveryPending);
      if (key==last) return;
      last=key;
      out.add(_trackSnapshot());
    }
    final subscription=changes.listen((_)=>publish(),onDone:out.close);
    out.onCancel=subscription.cancel;
    // Reconcile the discovery/listen gap without repeating this event on
    // unrelated comment updates.
    out.add(_trackSnapshot());
  });

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async =>
      _selectedReady && trackId==_trackId;

  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async {
    if (_dead || (!visible && !_selectedReady)) return false;
    if (_nativeVisible!=visible) {
      _nativeVisible=visible;
      _frames.add(_caption);
    }
    return true;
  }

  @override
  void updateSubtitleEpoch(TranslationEpoch epoch) {
    if (_dead || _epoch==epoch) return;
    _epoch=epoch;
    if (_frames.hasListener) _frames.add(_caption);
  }

  @override
  Stream<SubtitleCueEvent> get subtitleCues=>Stream.multi((out) {
    (String,TranslationEpoch,VideoCue?)? last;
    void publish() {
      if (!_selectedReady) return;
      final cue=_currentCue;
      final key=(_trackId,_epoch,cue);
      if (last==key || (cue==null && last==null)) return;
      last=key;
      final offset=_annotations?.offsetMs??0;
      int local(int value)=>value>offset?(value-offset)*1000:0;
      out.add(SubtitleCueEvent(trackId:_trackId,text:cue?.text??'',
          startUs:MediaTimeUs(cue==null?clock.position*1000:local(cue.fromMs)),
          endUs:cue==null?null:MediaTimeUs(local(cue.untilMs)),
          hasMediaTiming:cue!=null && cue.fromMs>=offset && cue.untilMs>cue.fromMs,
          language:tracks[selected].language,epoch:_epoch,isFromVod:true,
          clearsScreen:cue==null));
    }
    final subscription=captions.listen((_)=>publish(),onDone:out.close);
    out.onCancel=subscription.cancel;
    publish();
  });

  void _clearMessages() {
    _last=null;
    _cursor?.reset();
    resetScreen();
  }
  void configure({required bool visible,required bool playing,required bool globalChat,
      required bool portraitHidden,bool buffering=false}) {
    if (_dead) return;
    final reset=_active && !visible || _chat && !globalChat || !_portraitHidden && portraitHidden;
    // Buffering also stops delivery, but needs no action from the viewer.
    final paused=visible && !playing && !buffering;
    final changed=_chat!=globalChat || _portraitHidden!=portraitHidden || _play!=playing || _paused!=paused;
    _paused=paused;
    _portraitHidden=portraitHidden;
    _active=visible;
    _play=playing;
    _chat=globalChat;
    if (reset) _clearMessages();
    if (changed) _notify();
    _tick();
  }
  void _store(String key,Object value) {
    try {store.setPreference(key,value);} catch (_) { /* Effective for this viewing. */ }
  }
  void enableComments(bool value) {
    if (!current || _showComments==value) return;
    _store('video.comments.enabled',value);
    _showComments=value;
    _commentTicket++;
    _waiting.clear();
    _clearMessages();
    if (!value) {
      _segments.clear();
      commentState=_limited?VideoTextStatus.failed:VideoTextStatus.idle;
    }
    _notify();
    _tick();
  }
  void enableCaptions(bool value) {
    if (!current || !hasCaptions || _showCaptions==value) return;
    _store('video.caption.enabled',value);
    _showCaptions=value;
    _captionTicket++;
    if (!value) {
      _index=null;
      _line('');
    }
    subtitleState=VideoTextStatus.idle;
    _notify();
    _tick();
  }
  void choose(int number) {
    if (!current || number<0 || number>=tracks.length) return;
    _preferred=tracks[number].language;
    _store('video.caption.language',_preferred);
    _store('video.caption.enabled',true);
    _showCaptions=true;
    selected=number;
    unawaited(_loadCaptions(number));
  }
  void retry() {
    if (!current) return;
    if (subtitleState==VideoTextStatus.failed || subtitleState==VideoTextStatus.absent) {
      subtitleState=VideoTextStatus.idle;
      _online=null;
      _info=null;
      tracks=const [];
      selected=-1;
    }
    if (!_limited) _failed.clear();
    _cursor?.retry();
    _tick();
  }

  int _choice() {
    final preferred=_preferred.toLowerCase();
    final system=language.toLowerCase().split('-').first;
    int score(CaptionTrack item) {
      final code=item.language.toLowerCase();
      if (preferred.isNotEmpty && code==preferred) return 0;
      final same=code.replaceFirst(RegExp('^ai-'),'').split('-').first==system;
      return (same?1:3)+(item.automatic?1:0);
    }
    var best=0;
    for (var i=1;i<tracks.length;i++) {
      if (score(tracks[i])<score(tracks[best])) best=i;
    }
    return best;
  }

  Future<void> _loadCaptions([int? explicit]) async {
    final ticket=++_captionTicket;
    bool valid()=>current && _showCaptions && ticket==_captionTicket;
    _index=null;
    _line('');
    subtitleState=VideoTextStatus.loading;
    _notify();
    try {
      if (tracks.isEmpty) {
        final pending=_info;
        final list=pending==null
            ?await _annotations!.captions().timeout(const Duration(seconds:12))
            :(await pending).tracks;
        if (!valid()) return;
        tracks=List.unmodifiable(list);
      }
      if (tracks.isEmpty) {
        subtitleState=VideoTextStatus.absent;
      } else {
        selected=explicit??_choice();
        _notify();
        final lines=await tracks[selected].load().timeout(const Duration(seconds:12));
        if (!valid()) return;
        if (lines.isNotEmpty) _index=VideoCueIndex(lines);
        subtitleState=lines.isEmpty?VideoTextStatus.absent:VideoTextStatus.ready;
      }
    } catch (_) {
      if (!valid()) return;
      subtitleState=VideoTextStatus.failed;
    }
    if (valid()) {
      _notify();
      _tick();
    }
  }

  void _status(int part) {
    final ready=_segments[part];
    final state=ready!=null?(ready.isEmpty?VideoTextStatus.absent:VideoTextStatus.ready):
        _limited || _failed.contains(part)?VideoTextStatus.failed:VideoTextStatus.loading;
    if (state==commentState) return;
    commentState=state;
    _notify();
  }

  bool _restricted(Object error)=>error is Failure &&
      (error.kind==Problem.throttled || error.kind==Problem.unavailable ||
      error.kind==Problem.login || const {401,403,412,429,451}.contains(error.httpStatus));

  int get _time=>(_annotations?.offsetMs??0)+clock.position;
  int get _part=>_time~/_span+1;
  Future<void> _load(int part) async {
    if (_limited || _waiting.length>=2 || _segments.containsKey(part) ||
        _failed.contains(part) || !_waiting.add(part)) return;
    final ticket=_commentTicket;
    bool valid()=>current && ticket==_commentTicket;
    try {
      final list=await _annotations!.comments(part).timeout(const Duration(seconds:14));
      if (!valid()) return;
      if ((part-_part).abs()<=1) {
        final begin=(part-1)*_span;
        final rows=list.where((e)=>e.atMs>=begin && e.atMs<begin+_span).take(20000).toList();
        rows.sort((a,b)=>a.atMs.compareTo(b.atMs));
        _segments[part]=rows;
      }
    } catch (error) {
      if (!valid()) return;
      _failed.add(part);
      if (_restricted(error)) _limited=true;
    } finally {
      if (ticket==_commentTicket) _waiting.remove(part);
      if (valid() && _wantsMessages && clock.presentationMs!=null) {
        // Loading late must not replay a backlog of old comments.
        if (part==_part) _last=_time;
        _status(_part);
      }
    }
  }

  void _between(int after,int now) {
    var remaining=32;
    for(var p=after~/_span+1;p<=now~/_span+1;p++) {
      final values=_segments[p];
      if (values==null) continue;
      var low=0,high=values.length;
      while(low<high) {
        final i=(low+high)~/2;
        if (values[i].atMs<=after) {
          low=i+1;
        } else {
          high=i;
        }
      }
      for (var i=low;i<values.length && values[i].atMs<=now;i++) {
        if (remaining--<=0) return;
        present(values[i]);
      }
    }
  }

  void _tick() {
    if (_dead || _invalid) return;
    if (!current) {
      _invalid=true;
      _index=null;
      tracks=const [];
      _segments.clear();
      _line('');
      _clearMessages();
      _notify();
      clock.precise(false);
      return;
    }
    final active=_active && !clock.ended;
    final cursor=_cursor;
    final timed=cursor?.needsTicks??(!_limited || _segments.containsKey(_part));
    clock.precise(active && _play && (commentsEnabled && timed || _showCaptions && _index!=null));
    if (!active) {
      if (_last!=null) _clearMessages();
      _line('');
      return;
    }
    _requestHeader();
    if (_showCaptions && subtitleState==VideoTextStatus.idle) unawaited(_loadCaptions());
    final sample=clock.presentationMs;
    if (clock.intent!=_intent || sample==null) {
      _intent=clock.intent;
      if (_last!=null) _clearMessages();
      _line('');
      if (sample==null) return;
    }
    final now=(_annotations?.offsetMs??0)+sample;
    final cue = _showCaptions ? _index?.cueAt(now) : null;
    _line(cue?.text ?? '',cue);
    if (!_wantsMessages) return;
    if (cursor!=null) {
      final before=_last;
      if (before!=null && (now<before || now-before>3000)) _clearMessages();
      _last=now;
      cursor.tick(now);
      expire?.call(now);
      return;
    }
    final part=now~/_span+1;
    _segments.removeWhere((i,_)=>i<part-1 || i>part+1);
    unawaited(_load(part));
    final next=part*_span;
    if (_play && next-now<=12000 && next<_annotations!.offsetMs+clock.length) {
      unawaited(_load(part+1));
    }
    _status(part);
    final before=_last;
    if (before!=null && (now<before || now-before>2200)) {
      _clearMessages();
    } else if (_play && before!=null && now>before) {
      _between(before,now);
    }
    _last=now;
    expire?.call(now);
  }

  void close() {
    if (_dead) return;
    _dead=true;
    _info=null;
    _online=null;
    _captionTicket++;
    _commentTicket++;
    clock.precise(false);
    _watch.cancel().ignore();
    _cursor?.reset();
    _segments.clear();
    _waiting.clear();
    _index=null;
    tracks=const [];
    unawaited(_events.close());
    unawaited(_frames.close());
  }
}
