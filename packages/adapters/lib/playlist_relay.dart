import 'dart:async';
import 'routes.dart';
import 'hls_ranges.dart';
import 'hls_session.dart';
import 'live_sequence.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'recordings.dart' show LiveFragment,splitLiveFlv,pipeLiveFlv,liveFragmentMaxSeconds,hasTransportPayload;
import 'dart:math';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';

part 'live_prefetch.dart';
part 'observed_media.dart';
part 'packet_stream.dart';
part 'live_reader.dart';
part 'live_window.dart';
part 'live_ahead.dart';
part 'live_refresh.dart';
part 'archive_window.dart';
part 'rewind_segments.dart';
part 'rewind_fragment.dart';
part 'rewind_flv.dart';

/// Expose only provider-approved resources on a private loopback port.
/// Player and recorder see opaque handles rather than upstream credentials.
final class LocalHls implements PlaylistRelay {
  const LocalHls({this.settings,this.cacheRoot});
  final Future<Directory> Function()? cacheRoot;
  final Library? settings;

  /// Preserve the original line for casting, recording and manual delivery.
  /// Use only known live origins with public playback headers.
  Future<ArchivePlaylist?> archive(Line line) {
    final timeline=line.vodSequence;
    return timeline==null?_openHuyaWindow(this,line):_openVodWindow(this,line,timeline);
  }
  Future<LocalPlaylist?> live(String site,Line line,
      {bool speech=false,bool rankVariants=false}) {
    if (site!='direct' && site!='iptv') return _start(site,line);
    if ((!speech && !rankVariants) || !line.isLivePlaylist ||
        line.audioOnly || line.headers.isNotEmpty || line.lease!=null ||
        line.hlsPair!=null || line.validity!=null || line.audioFile!=null) {
      return Future.value();
    }
    return _observeDirect(line.uri);
  }

  // A user-supplied origin is valid only for this playback. Never inherit
  // provider trust, forward credentials, follow another host or prefetch.
  Future<LocalPlaylist?> _observeDirect(Uri entry) async {
    bool accepts(Uri uri) => uri.scheme=='https' && uri.port==443 &&
        uri.host.isNotEmpty && uri.host==entry.host && uri.userInfo.isEmpty &&
        !uri.hasFragment && uri.toString().length<=16384;
    if (!accepts(entry)) return null;
    try {
      final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
      return _DirectLiveHls(server,entry,accepts,settings);
    } on SocketException {
      return null;
    }
  }

  Future<LocalPlaylist?> buffered(String site,Line line,int mib) => _start(site,line,mib:mib);

  // Only a redirect from the official FLV endpoint can select an edge.
  // Never admit an edge URL as the initial provider URL.
  static bool _huyaEdge(Uri origin,Uri next) =>
      origin.host.endsWith('.flv.huya.com') && origin.path.endsWith('.flv') &&
      next.pathSegments.isNotEmpty && next.pathSegments.last==origin.pathSegments.last &&
      (next.host.endsWith('.mobgslb.tbcache.com') || next.host.endsWith('.bytefcdnrd.com'));

  Future<LocalPlaylist?> _start(String site,Line line,{int? mib}) async {
    final pair=line.hlsPair;
    if (line.lease!=null || line.audioOnly) return null;
    final flv=line.isFlvStream;
    // The Windows player cannot demux the legacy CodecID 12 used on
    // these two public FLV sources. Keep this fallback off the disk and
    // leave platform-native playback alone on all other hosts.
    final pipe=flv && mib==null && Platform.isWindows &&
        (site=='douyu' && line.codec=='hevc' || site=='huya' && line.requestedCodec=='h265');
    if(flv ? !pipe && (mib==null || cacheRoot==null) : !line.isLivePlaylist) return null;
    final guest=TwitCastingSession.open(site,line.uri);
    final zones = switch (site) {
      'bilibili' when mib!=null => const ['bilivideo.com','bilivideo.cn','bilibili.com'],
      'douyu' when mib!=null || pipe => const ['douyucdn.cn','douyucdn2.cn','douyu.com'],
      'huya' when mib!=null || pipe => const ['huya.com','huyalive.com','msstatic.com'],
      'chzzk' when pair!=null => const ['akamaized.net'],
      'chzzk' when mib!=null => const ['pstatic.net','naver.com','naver.net','akamaized.net'],
      'picarto' when mib!=null || pair!=null => const ['picarto.tv'],
      'soop' => const ['sooplive.com','sooplive.co.kr','afreecatv.com','afreecatv.co.kr'],
      'twitch' => const ['ttvnw.net','live-video.net','twitch.tv','twitchcdn.net'],
      'youtube' => const ['googlevideo.com','youtube.com','youtube-nocookie.com'],
      _ => const <String>[],
    };
    bool accepts(Uri uri) => guest!=null?guest.allows(uri):pair!=null?HlsPair.permits(site,uri,master:line.uri):uri.scheme == 'https' && uri.userInfo.isEmpty &&
        uri.port == 443 && !uri.hasFragment && uri.toString().length <= 16384 &&
        (zones.any((zone) => uri.host == zone || uri.host.endsWith('.' + zone)) ||
            pipe && site=='huya' && _huyaEdge(line.uri,uri));
    const allowed = {'user-agent','referer','origin','accept','accept-language'};
    if (!accepts(line.uri) || line.headers.keys.any((k)=>!allowed.contains(k.toLowerCase()))) return null;
    try {
      final root=cacheRoot;
      if (pair!=null && (flv || !accepts(pair.video) || !accepts(pair.audio) ||
          pair.video==pair.audio || pair.video==line.uri || pair.audio==line.uri ||
          pair.bandwidth<=0 || pair.version<0 || pair.version>99)) return null;
      // The single-stream spool and refresh cursor cannot combine independent
      // sequence spaces. Let the native decoder retain its own live buffer.
      final spool=mib!=null && root!=null && pair==null ? _SegmentStore(root,mib) : null;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4,0);
      final parallel=!flv && (guest!=null || const {'soop','twitch','youtube'}.contains(site));
      if (pipe) return _FlvPipe(server,line,accepts,settings);
      return _LocalHls(server,line.uri,accepts,(_)=>line.headers,settings,
          youtubeEdges:site=='youtube' && guest==null,
          parallel:parallel,guest:guest,ahead:!parallel && !flv && pair==null,store:spool,flv:flv,pair:pair,
          refresh:line.validity==null || pair!=null?null:_RelayRefresh(line));
    } on SocketException {
      return null;
    }
  }

  @override
  Future<LocalPlaylist> open(Uri entry, {required bool Function(Uri) accepts,
      required Map<String,String> Function(Uri) headers,HlsPacketReader? packets}) async {
    if (!accepts(entry)) throw const Failure(Problem.malformed,'播放清单不在允许范围内');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _LocalHls(server,entry,accepts,headers,settings,packets:packets);
  }
}

typedef _Rendition=({String id,int width,int height,int bandwidth,String codec,
    String header,String child,Map<String,String> fields});

/// Reduce a multivariant playlist to one rendition. Its declared audio and
/// subtitle groups must survive selection. Re-read on every request because
/// live providers can rotate the individual references and their order.
final class _RenditionMenu {
  const _RenditionMenu(this.variants,this.preamble,this.groups);
  final List<_Rendition> variants;
  final List<String> preamble;
  final Map<(String,String),List<String>> groups;

  static _RenditionMenu? read(String body,Uri parent,bool Function(Uri) accepts) {
    final rows=const LineSplitter().convert(body.trimLeft());
    if (rows.isEmpty || rows.first.trim()!='#EXTM3U' || rows.length>4096) return null;
    final preamble=<String>['#EXTM3U'];
    final groups=<(String,String),List<String>>{};
    final entries=<_Rendition>[];
    final ids=<String>{};
    String? pending;
    bool valid(String value) {
      if (value.isEmpty || value.length>8192 || value.contains(r'{$')) return false;
      final link=parent.resolve(value);
      return link!=parent && accepts(link);
    }
    for (final raw in rows.skip(1)) {
      final line=raw.trim();
      if (line.isEmpty) continue;
      if (line.length>16384) return null;
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        if (pending!=null) return null;
        pending=line;
      } else if (line.startsWith('#EXT-X-MEDIA:')) {
        final attrs=HlsReferences.attributes(line.substring(13));
        final type=attrs['TYPE'],id=attrs['GROUP-ID'],uri=attrs['URI'];
        if (type==null || id==null || id.isEmpty || uri!=null && !valid(uri)) return null;
        groups.putIfAbsent((type,id),()=>[]).add(line);
      } else if (line.startsWith('#')) {
        if (line.startsWith('#EXT-X-I-FRAME-STREAM-INF:')) continue;
        if (line.startsWith('#EXT-X-VERSION:') || line=='#EXT-X-INDEPENDENT-SEGMENTS') {
          preamble.add(line);
        } else if (line.startsWith('#EXT')) {
          // Never strip an unknown dependency from a user-selected master.
          return null;
        }
      } else {
        final header=pending;
        if (header==null || !valid(line)) return null;
        pending=null;
        final fields=HlsReferences.attributes(header.substring(18));
        final size=RegExp(r'^([1-9]\d{1,4})x([1-9]\d{1,4})$').firstMatch(fields['RESOLUTION']??'');
        final bits=int.tryParse(fields['BANDWIDTH']??'');
        if (size==null) continue;
        if (bits==null || bits<1 || bits>1000000000) return null;
        final w=int.parse(size[1]!),h=int.parse(size[2]!);
        final id=w.toString()+'x$h@$bits';
        if (w>16384 || h>16384 || !ids.add(id) || ids.length>32) return null;
        final codecs=(fields['CODECS']??'').toLowerCase().split(',').map((v)=>v.trim().split('.').first);
        final codec=codecs.any((s)=>s=='avc1' || s=='avc3')?'avc':
            codecs.any((s)=>s=='hvc1' || s=='hev1')?'hevc':codecs.contains('av01')?'av1':'';
        entries.add((id:id,width:w,height:h,bandwidth:bits,codec:codec,header:header,child:line,fields:fields));
      }
    }
    if (pending!=null || entries.isEmpty) return null;
    for (final option in entries) {
      for (final type in const ['AUDIO','VIDEO','SUBTITLES','CLOSED-CAPTIONS']) {
        final ref=option.fields[type];
        if (ref==null || type=='CLOSED-CAPTIONS' && ref=='NONE') continue;
        if (!groups.containsKey((type,ref))) return null;
      }
    }
    entries.sort((a,b) {
      if (a.height!=b.height) return b.height.compareTo(a.height);
      if (a.width!=b.width) return b.width.compareTo(a.width);
      return b.bandwidth.compareTo(a.bandwidth);
    });
    return _RenditionMenu(entries,preamble,groups);
  }

  String? select(String id) {
    final target=variants.where((v)=>v.id==id).singleOrNull;
    if (target==null) return null;
    final rows=[
      ...preamble,
      for (final item in groups.entries)
        if (target.fields[item.key.$1]==item.key.$2) ...item.value,
      target.header,target.child,
    ];
    return rows.join('\n')+'\n';
  }
}

/// Playlist-derived metadata attached to an observed HLS media segment (P1-24).
final class HlsObservedSegment {
  const HlsObservedSegment({
    required this.uri,
    required this.bytes,
    required this.sequence,
    required this.durationUs,
    required this.mediaStartUs,
    required this.discontinuity,
    this.contentType,
    this.includesMp4Init = false,
  });

  final Uri uri;
  final Uint8List bytes;
  final int sequence;
  final int durationUs;
  final int mediaStartUs;
  final bool discontinuity;
  final String? contentType;

  /// The payload contains a validated init segment followed by a complete
  /// fragmented MP4 media object. Never infer this from a server MIME type.
  final bool includesMp4Init;
}

/// Non-destructive observer notified whenever playback fetches an HLS media segment.
/// Never initiates extra upstream connections or evicts playback cache entries.
typedef HlsSegmentObserver = void Function(
  Uri segmentUri,
  Uint8List bytes,
  String? contentType,
  int sequence,
  bool discontinuity,
);

/// Rich metadata observer providing playlist-derived duration and media position.
typedef HlsObservedSegmentObserver = void Function(HlsObservedSegment segment);

/// Optional extension on [LocalPlaylist] allowing runtime attachment/detachment of a
/// passive observer. No segment bytes are captured while detached.
abstract interface class ObservableLocalPlaylist implements LocalPlaylist {
  /// True when the relay converts FLV into local fragmented MP4.
  bool get fragmentedFlv;
  void setSegmentObserver(HlsSegmentObserver? observer);
  void setObservedSegmentObserver(HlsObservedSegmentObserver? observer);
}

final class _PlaylistSegmentMeta {
  const _PlaylistSegmentMeta({
    required this.renditionKey,
    required this.sequence,
    required this.durationUs,
    required this.mediaStartUs,
    required this.discontinuity,
    this.initPath,
  });

  final String renditionKey;
  final int sequence;
  final int durationUs;
  final int mediaStartUs;
  final bool discontinuity;
  final String? initPath;
}

/// Isolated per-rendition media-sequence and reorder state (P1-19, P1-20).
final class _RenditionObserverState {
  int? timelineUs;
  int? nextExpectedMediaSequence;
  final Set<int> deliveredSequences = <int>{};
  final Map<int, HlsObservedSegment> reorderBuffer =
      <int, HlsObservedSegment>{};
}

final class _FlvPipe extends _LocalHls implements RemuxedFlv {
  _FlvPipe(HttpServer server,Line line,bool Function(Uri) accepts,Library? settings)
      : super(server,line.uri,accepts,(_)=>line.headers,settings,flv:true);
}

final class _DirectLiveHls extends _LocalHls implements DirectLivePlaylist {
  _DirectLiveHls(HttpServer server,Uri entry,bool Function(Uri) accepts,Library? settings)
      : super(server,entry,accepts,(_)=>const {},settings);

  @override
  void rankVariants(int Function(List<String>) choose) => _chooseVariant=choose;

  @override
  int observedBytes = 0;
}

final class _LocalHls implements ObservableLocalPlaylist, RollingPlaylist, RefreshablePlaylist, LiveReadControl, SelectablePlaylist {
  _LocalHls(this._server, this._master, this._accepts, this._headers,this.settings,{this.youtubeEdges=false,bool parallel=false,bool ahead=false,this.store,bool flv=false,this.refresh,this.pair,this.packets,this.guest}) {
    if(flv) _flv=_FlvWindow(this);
    if (parallel) _live = _LiveAhead(this);
    if (ahead) _ahead = _LookAhead(this);
    _server.idleTimeout = const Duration(seconds:30);
    _server.listen(_serve, onError:(Object _) => unawaited(close()));
  }
  @override
  bool get fragmentedFlv => _flv!=null;
  HlsSegmentObserver? _observer;
  HlsObservedSegmentObserver? _richObserver;
  final _audioMaps = <String, Uint8List>{};
  int _observerGeneration = 0;
  int _tapReads = 0;
  bool _hasRequestedMedia = false;
  static const _maxTapReads = 3;
  static const _tapLimit = 8 << 20;
  static final _nonAudio = RegExp(
    r'\.(m3u8?|vtt|srt|ttml|xml|jpg|png|webp)$', caseSensitive: false,
  );
  final Map<String, _RenditionObserverState> _observedRenditions =
      <String, _RenditionObserverState>{};

  bool get _hasObserver => _observer != null || _richObserver != null;

  _RenditionObserverState _renditionFor(String key) {
    final existing = _observedRenditions[key];
    if (existing != null) return existing;
    if (_observedRenditions.length >= 32) {
      _observedRenditions.remove(_observedRenditions.keys.first);
    }
    return _observedRenditions[key] = _RenditionObserverState();
  }

  static String _renditionKeyFor(Uri playlistUri) =>
      playlistUri.replace(fragment: '').toString();

  @override
  void setSegmentObserver(HlsSegmentObserver? observer) {
    if (identical(_observer, observer)) return;
    _observer = observer;
    _resetObservation();
  }

  @override
  void setObservedSegmentObserver(HlsObservedSegmentObserver? observer) {
    if (identical(_richObserver, observer)) return;
    _richObserver = observer;
    _resetObservation();
  }

  void _resetObservation() {
    ++_observerGeneration;
    _observedRenditions.clear();
    _audioMaps.clear();
  }

  void _notifySegment(int generation, _PlaylistSegmentMeta meta,
      Uri remote, Uint8List bytes, String? contentType, {Uint8List? localInit}) {
    if (generation != _observerGeneration || !_hasObserver || _closed ||
        bytes.isEmpty || bytes.length > _tapLimit) return;
    final mime = contentType?.split(';').first.trim().toLowerCase() ?? '';
    if (mime.startsWith('text/') || mime.startsWith('image/') ||
        mime.contains('mpegurl') || mime.contains('ttml') ||
        mime.contains('json') || mime.contains('xml')) return;
    final initialized = meta.initPath != null || localInit != null;
    if (initialized) {
      final header = localInit ?? _audioMaps[meta.initPath] ??
          (store?._map?.path == meta.initPath ? store?._init : null);
      if (header == null || !_FragmentShape(bytes).valid(initialization: false)) return;
      // The time-shift store checks the video track; speech also needs audio.
      if (!identical(header, _audioMaps[meta.initPath]) &&
          !_FragmentShape(header).valid(initialization: true, requireAudio: true)) return;
      bytes = (BytesBuilder(copy: false)..add(header)..add(bytes)).takeBytes();
    }
    final rendition = _renditionFor(meta.renditionKey);
    final seq = meta.sequence;
    if (!rendition.deliveredSequences.add(seq)) {
      // Deduplicate retries / duplicate reads of the same media sequence (P1-24).
      return;
    }
    if (rendition.deliveredSequences.length > 512) {
      rendition.deliveredSequences.remove(rendition.deliveredSequences.first);
    }

    final observed = HlsObservedSegment(
      uri: remote,
      bytes: bytes,
      sequence: seq,
      durationUs: meta.durationUs,
      mediaStartUs: meta.mediaStartUs,
      discontinuity: meta.discontinuity,
      contentType: initialized ? 'video/mp4' : contentType,
      includesMp4Init: initialized,
    );

    // `nextExpectedMediaSequence` is initialized from the playlist's initial
    // `#EXT-X-MEDIA-SEQUENCE` in `_rewrite` (P1-19), so out-of-order first
    // arrivals (e.g. 102 before 101) buffer 102 and emit 101 then 102 in order!
    rendition.nextExpectedMediaSequence ??= seq;
    if (seq < rendition.nextExpectedMediaSequence!) {
      return;
    }
    rendition.reorderBuffer[seq] = observed;

    // Players may begin at the live edge. Two consecutive arrivals without
    // an earlier request establish the cursor without accumulating a burst.
    if (rendition.reorderBuffer.length >= 2 &&
        !rendition.reorderBuffer.containsKey(
          rendition.nextExpectedMediaSequence,
        )) {
      final minBuffered = rendition.reorderBuffer.keys.reduce(
        (a, b) => a < b ? a : b,
      );
      rendition.nextExpectedMediaSequence = minBuffered;
    }

    while (generation == _observerGeneration && rendition.reorderBuffer.containsKey(
      rendition.nextExpectedMediaSequence,
    )) {
      final next = rendition.reorderBuffer.remove(
        rendition.nextExpectedMediaSequence!,
      )!;
      rendition.nextExpectedMediaSequence =
          rendition.nextExpectedMediaSequence! + 1;
      final start = archive != null ? next.mediaStartUs :
          (rendition.timelineUs ?? next.mediaStartUs);
      rendition.timelineUs = start + next.durationUs;
      _dispatchObserved(HlsObservedSegment(
        uri: next.uri,
        bytes: next.bytes,
        contentType: next.contentType,
        includesMp4Init: next.includesMp4Init,
        sequence: next.sequence,
        durationUs: next.durationUs,
        mediaStartUs: start,
        discontinuity: next.discontinuity,
      ));
    }
  }

  void _dispatchObserved(HlsObservedSegment segment) {
    final generation = _observerGeneration;
    try {
      _observer?.call(
        segment.uri,
        segment.bytes,
        segment.contentType,
        segment.sequence,
        segment.discontinuity,
      );
    } catch (_) {
      // A legacy observer must not interrupt caption delivery.
    }
    if (_closed || generation != _observerGeneration) return;
    try {
      _richObserver?.call(segment);
    } catch (_) {
      // Observer failures must never disrupt playback delivery.
    }
  }

  final HlsPair? pair;
  final HlsPacketReader? packets;
  final _SegmentStore? store;
  final _RelayRefresh? refresh;
  @override
  void offer(Line line, bool Function() current) {
    if (!_closed && _accepts(line.uri)) refresh?.offer(line,current);
  }
  _FlvWindow? _flv;
  _ArchiveWindow? archive;
  @override
  // For a continuous MP4 the decoder sees EOF itself, after its buffered
  // frames. A playlist reader instead needs the producer's explicit signal.
  Future<bool>? get producerLost=>store==null?null:_flv?._lost.future;
  @override
  RewindUsage? get usage=>store?.usage;
  _LookAhead? _ahead;
  _LiveAhead? _live;
  bool _suspended=false;
  @override
  void suspendReads(bool suspended) {
    _suspended=suspended;
    _live?.pause(suspended);
    if (suspended) {
      _forgetOpening();
      _ahead?.close();
    }
  }
  final HttpServer _server;
  final Uri _master;
  final bool youtubeEdges;
  int Function(List<String> labels)? _chooseVariant;
  final bool Function(Uri) _accepts;
  final TwitCastingSession? guest;
  ({Uri uri,_Piece piece})? _guestInit;
  final Map<String,String> Function(Uri) _headers;
  final Library? settings;
  late final _client = routed(settings,scope:RouteScope.video)
    ..connectionTimeout = const Duration(seconds:10)
    ..maxConnectionsPerHost = 12
    ..autoUncompress = false;
  // Retain identifiers alongside existing routes so enabling captions
  // mid-playlist works even for static manifests. No audio is retained.
  final _items = <String,({Uri remote,HlsPacketLayout? layout,_PlaylistSegmentMeta? media,bool isInit})>{};
  static final _random = Random.secure();
  final _prefix = base64UrlEncode(List.generate(24, (_) => _random.nextInt(256)));
  bool _closed = false;
  int _pending = 0;
  String get _origin => 'http://127.0.0.1:' + _server.port.toString();

  @override
  late final Uri entry = Uri.parse(_flv!=null && store==null
      ? '$_origin/$_prefix/watch.mp4' : '$_origin/$_prefix/master.m3u8');

  // Only opt-in local playlists need a menu. A choice is bound to a
  // resolution and bandwidth, not the position of a variant in a response.
  final _renditions=<String,String>{};
  @override
  Future<List<LocalRendition>> renditions() async {
    if (_closed || pair!=null || store!=null || refresh!=null || packets!=null || archive!=null) return const [];
    final response=await _request(_master);
    if (response.statusCode!=200) {
      await response.listen(null,onError:(Object _) {}).cancel();
      return const [];
    }
    final buffer=BytesBuilder(copy:false);
    await for (final chunk in response.timeout(const Duration(seconds:3))) {
      if (_closed || buffer.length+chunk.length>2097152) return const [];
      buffer.add(chunk);
    }
    final menu=_RenditionMenu.read(utf8.decode(buffer.takeBytes()),_master,_accepts);
    if (_closed || menu==null) return const [];
    final values=<LocalRendition>[];
    for (final tier in menu.variants) {
      final path='/$_prefix/fixed/'+sha256.convert(utf8.encode(tier.id)).toString()+'.m3u8';
      _renditions[path]=tier.id;
      values.add((id:tier.id,entry:entry.replace(path:path),width:tier.width,
          height:tier.height,bandwidth:tier.bandwidth,codec:tier.codec));
    }
    return List.unmodifiable(values);
  }

  // Steam and TwitCasting publish extensionless fMP4 objects. Keep local
  // aliases identical when a cached segment reappears on a later playlist.
  String _segmentSuffix(bool mapped) =>
      mapped && (pair!=null || guest!=null)?'.m4s':'.bin';

  String _alias(Uri uri,{bool playlist=false,Uri? seed,HlsPacketLayout? layout,String fallback='.bin',
      _PlaylistSegmentMeta? media, bool reuseMedia = false, bool isInit = false}) {
    if (!_accepts(uri) || uri.toString().length > 16384) {
      throw const FormatException('清单资源超出平台范围');
    }
    final name=(seed??uri).toString();
    final keyInput=layout==null?name:layout.identity+'\n'+name;
    final digest = sha256.convert(utf8.encode(keyInput)).toString();
    final suffix = playlist ? '.m3u8' : layout!=null?'.ts':RegExp(r'\.[a-zA-Z0-9]{1,8}$').firstMatch(uri.path)?[0] ?? fallback;
    final key = '/$_prefix/$digest$suffix';
    final prior = _items.remove(key);
    if (_items.length >= 4096) _items.remove(_items.keys.first);
    _items[key] = (remote:uri,layout:layout,isInit:isInit,
        media:reuseMedia && prior?.remote == uri ? prior?.media : media);
    return _origin + key;
  }

  // Packet layouts are local to one response. A manifest refresh may
  // change the format before all requests for the previous list complete.
  HlsPacketLayout? _layoutOf(List<String> lines,HlsPacketReader reader) {
    HlsPacketLayout? layout;
    var otherContainer=false;
    for (final line in lines) {
      final text=line.trim();
      if (!text.startsWith('#')) continue;
      final colon=text.indexOf(':');
      final name=(colon<0?text:text.substring(0,colon)).toUpperCase();
      if (name==reader.tag) {
        if (layout!=null || colon<0 || text.length>4096) {
          throw const FormatException('媒体分片格式声明冲突');
        }
        layout=reader.read(text.substring(colon+1));
      } else if (const {'#EXT-X-STREAM-INF','#EXT-X-MAP','#EXT-X-BYTERANGE',
          '#EXT-X-KEY','#EXT-X-PART','#EXT-X-PRELOAD-HINT','#EXT-X-I-FRAMES-ONLY',
          '#EXT-X-I-FRAME-STREAM-INF'}.contains(name)) {
        otherContainer=true;
      }
    }
    if (layout!=null && (otherContainer || layout.prefixLength<=0 || layout.prefixLength>65536)) {
      throw const FormatException('不支持的媒体分片组合');
    }
    return layout;
  }

  String _rewrite(Uri base, String raw,{Uri? identity,LiveSequence? sequence,bool playback=true}) {
    if (!raw.trimLeft().startsWith('#EXTM3U')) throw const FormatException('无效清单');
    final attribute = RegExp(r'\bURI="([^"]+)"');
    final eligible = _ahead != null && raw.contains('#EXTINF:') &&
        !RegExp(r'#EXT-X-(?:STREAM-INF|ENDLIST|KEY|I-FRAMES-ONLY|BYTERANGE|PART|SKIP|GAP|DEFINE|PLAYLIST-TYPE|PRELOAD-HINT)').hasMatch(raw);
    final pieces = <Uri>[];
    final output = StringBuffer();
    final lines=const LineSplitter().convert(raw);
    final reader=packets;
    final layout=reader==null?null:_layoutOf(lines,reader);
    var variant = false, segment = false, pendingDiscontinuity = false;
    var references = 0;
    var mediaSequence = 0;
    var currentSegmentDurationUs = 2000000;
    final renditionKey = _renditionKeyFor(identity ?? base);
    final canObserve = playback && layout == null && base != pair?.video &&
        !raw.contains('#EXT-X-I-FRAMES-ONLY') && !raw.contains('#EXT-X-SKIP:');
    final rendition = canObserve && _hasObserver ? _renditionFor(renditionKey) : null;
    var protected = false, partial = false, mapped = false;
    String? initPath;
    var timelineUs = 0;
    String rewrite(String reference,{bool list=false,bool media=false,bool init=false,
        _PlaylistSegmentMeta? metadata, bool isInit = false}) {
      if (++references > 4096) throw const FormatException('清单条目过多');
      final link = base.resolve(reference);
      final fallback=init && (pair!=null || guest!=null)?'.mp4':_segmentSuffix(media && mapped);
      return _alias(link,playlist:list,seed:list?null:sequence?.seeds[link],layout:media?layout:null,
          media:metadata,isInit:isInit,fallback:fallback);
    }
    for (final line in lines) {
      final text = line.trim();
      if (text.isEmpty) continue;
      if (layout!=null && text.toUpperCase().startsWith(reader!.tag+':')) continue;
      if (!text.startsWith('#')) {
        if (layout!=null && (!segment || variant)) {
          throw const FormatException('分片缺少媒体声明');
        }
        final uri = base.resolve(text);
        _PlaylistSegmentMeta? metadata;
        if (canObserve && segment && !variant) {
          final seq = mediaSequence++;
          if (!protected && !partial && (!mapped || initPath != null) &&
              !_nonAudio.hasMatch(uri.path)) {
            if (rendition != null && !_hasRequestedMedia) {
              rendition.nextExpectedMediaSequence ??= seq;
            }
            metadata = _PlaylistSegmentMeta(
              renditionKey: renditionKey,
              sequence: seq,
              durationUs: currentSegmentDurationUs,
              mediaStartUs: timelineUs,
              discontinuity: pendingDiscontinuity,
              initPath: initPath,
            );
            pendingDiscontinuity = false;
          } else {
            pendingDiscontinuity = true;
          }
          timelineUs += currentSegmentDurationUs;
        }
        partial = false;
        output.writeln(rewrite(text,list:variant,media:segment && !variant,metadata:metadata));
        if (output.length > 4194304) throw const FormatException('播放清单过大');
        if (eligible && segment && !variant && !uri.path.toLowerCase().endsWith('.m3u8')) {
          pieces.add(uri);
        }
        variant = false;
        segment = false;
        continue;
      }
      if (text.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        final parsed = int.tryParse(
          text.substring('#EXT-X-MEDIA-SEQUENCE:'.length).trim(),
        );
        if (parsed != null && parsed >= 0) mediaSequence = parsed;
      }
      if (text.startsWith('#EXT-X-STREAM-INF:')) variant = true;
      if (text.startsWith('#EXT-X-KEY:')) {
        protected = text != '#EXT-X-KEY:METHOD=NONE';
      }
      final isMap = text.startsWith('#EXT-X-MAP:');
      if (isMap) {
        mapped = true;
        initPath = null;
      }
      if (text.startsWith('#EXT-X-BYTERANGE:') || text == '#EXT-X-GAP') partial = true;
      if (text.startsWith('#EXTINF:')) {
        segment = true;
        final rawDur = text
            .substring('#EXTINF:'.length)
            .split(',')
            .first
            .trim();
        final seconds = double.tryParse(rawDur);
        if (seconds != null && seconds.isFinite && seconds > 0) {
          currentSegmentDurationUs = (seconds * 1000000).round();
        }
      }
      // Exact tag match only — NEVER match `#EXT-X-DISCONTINUITY-SEQUENCE` (P1-25 / RFC 8216 §4.3.3.3).
      if (text == '#EXT-X-DISCONTINUITY') {
        pieces.clear();
        pendingDiscontinuity = true;
      }
      final playlist = text.startsWith('#EXT-X-MEDIA:') || text.startsWith('#EXT-X-I-FRAME-STREAM-INF:') ||
          text.startsWith('#EXT-X-RENDITION-REPORT:');
      final observeMap = isMap && canObserve && !protected &&
          !text.contains('BYTERANGE=') && attribute.allMatches(text).length == 1;
      output.writeln(text.replaceAllMapped(attribute, (match) {
        final local = rewrite(match[1]!,list:playlist,init:isMap,isInit:observeMap);
        if (observeMap) initPath = Uri.parse(local).path;
        return 'URI="' + local + '"';
      }));
      if (output.length > 4194304) throw const FormatException('播放清单过大');
    }
    var result=output.toString();
    if (playback && _live!=null) {
      result=_live!.serve(identity??base,base,raw,result);
    }
    if (!playback) return result;
    final disk=store;
    final before=disk?.generation;
    if (disk!=null) result=disk.extend(identity??base,result,'$_origin/$_prefix/rewind');
    // Do not deliver a speculative read from a retired media timeline,
    // even if the upstream reuses an identical segment URL.
    if (disk?.generation!=before) _ahead?.close();
    if (!_suspended && pieces.length>1) _ahead?.index(pieces);
    return result;
  }

  // The chosen pair is a snapshot of one validated master, independent
  // of CDN order. Both child paths stay valid even when segment aliases
  // roll out of the bounded map during long sessions.
  String _boundRoot(HlsPair pair) {
    final root='$_origin/$_prefix';
    final lang=RegExp(r'^[A-Za-z0-9-]{1,35}$').hasMatch(pair.language)
        ?',LANGUAGE="'+pair.language+'"':'';
    final attrs=<String>[
      'BANDWIDTH='+pair.bandwidth.toString(),
      if(pair.width>0 && pair.height>0)
        'RESOLUTION='+pair.width.toString()+'x'+pair.height.toString(),
      if(pair.frameRate.isFinite && pair.frameRate>0 && pair.frameRate<=480)
        'FRAME-RATE='+pair.frameRate.toStringAsFixed(3),
      if(RegExp(r'^[A-Za-z0-9._, -]{1,160}$').hasMatch(pair.codecs))
        'CODECS="'+pair.codecs+'"',
      'AUDIO="selected"',
    ];
    return [
      '#EXTM3U',
      '#EXT-X-VERSION:'+max(4,pair.version).toString(),
      if(pair.independent) '#EXT-X-INDEPENDENT-SEGMENTS',
      '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="selected",NAME="Audio",DEFAULT=YES,AUTOSELECT=YES'+
          lang+',URI="'+root+'/audio.m3u8"',
      '#EXT-X-STREAM-INF:'+attrs.join(','),
      root+'/video.m3u8',
      '',
    ].join('\n');
  }

  // A demuxer can finish probing audio before it asks for the video
  // playlist. Start the matching manifest at the same time as the first
  // GET. Never prefetch media or replay this snapshot on a later refresh.
  bool _pairStarted=false;
  ({Uri uri,Future<({int status,String text})> read})? _opening;
  Timer? _expires;

  Future<({int status,String text})> _pairedPlaylist(HlsPair binding,Uri remote) {
    if (!_pairStarted) {
      _pairStarted=true;
      final other=remote==binding.audio?binding.video:binding.audio;
      _opening=(uri:other,read:_readCompanion(other));
      _expires=Timer(const Duration(seconds:12),_forgetOpening);
    } else {
      final snapshot=_opening;
      _forgetOpening();
      if (snapshot!=null && snapshot.uri==remote) return snapshot.read;
    }
    return _readCompanion(remote);
  }

  void _forgetOpening() {
    _expires?.cancel();
    _expires=null;
    _opening=null;
  }

  Future<({int status,String text})> _readCompanion(Uri uri) async {
    try {
      final response=await _request(uri);
      if (response.statusCode!=200 && response.statusCode!=206) {
        await response.listen(null).cancel();
        return (status:response.isRedirect?HttpStatus.badGateway:response.statusCode,text:'');
      }
      final text=await _playlistText(response.timeout(const Duration(seconds:20)));
      return (status:200,text:text);
    } catch (_) {
      return (status:HttpStatus.badGateway,text:'');
    }
  }

  Future<String> _playlistText(Stream<List<int>> payload) async {
    final buffer=BytesBuilder(copy:false);
    await for (final chunk in payload) {
      if (buffer.length+chunk.length>2097152) throw const FormatException('播放清单过大');
      buffer.add(chunk);
    }
    return utf8.decode(buffer.takeBytes());
  }

  Future<void> _serve(HttpRequest request) async {
    final sink = request.response;
    _PlaybackDemand? demand;
    _PlaybackTrack? refreshing;
    ({_ArchiveOpening opening,int index})? openingRead;
    var delivered=false;
    StreamIterator<List<int>>? probe;
    _pending++;
    try {
      final path = request.uri.path;
      final window=archive;
      final selection=_renditions[path];
      final root=window==null && (path==entry.path || selection!=null);
      if (_closed || request.headers.host != '127.0.0.1' ||
          request.headers.port != _server.port ||
          !['GET','HEAD'].contains(request.method) || request.uri.hasQuery) {
        sink.statusCode = HttpStatus.notFound;
        return;
      }
      if (_pending > 24) {
        sink.statusCode = HttpStatus.serviceUnavailable;
        return;
      }
      final range = request.headers.value('range');
      if (window!=null && window.manifest(request)) return;
      final producer=_flv;
      if(producer!=null) {
        await producer.serve(request,path,range);
        return;
      }
      final binding=pair;
      if(root && binding!=null) {
        final content=utf8.encode(_boundRoot(binding));
        sink.headers.set('Cache-Control','no-store');
        sink.headers.set('Content-Type','application/vnd.apple.mpegurl');
        sink.contentLength=content.length;
        if(request.method=='GET') sink.add(content);
        return;
      }
      final update = root ? refresh : null;
      if (update != null && request.method == 'GET') {
        final roll = update.roll(this);
        if (roll != null) {
          final bytes = await roll;
          if (_closed) return;
          if (bytes != null) {
            sink.headers.set('Cache-Control','no-store');
            sink.headers.set('Content-Type','application/vnd.apple.mpegurl');
            sink.contentLength = bytes.length;
            sink.add(bytes);
            return;
          }
        }
      }
      final item=_items[path];
      final observerGeneration = _observerGeneration;
      final whole = request.method == 'GET' && (range == null || range == 'bytes=0-');
      if (whole && window!=null) {
        openingRead=window.openingRead(path);
        final read=openingRead;
        // mpv can exhaust all its retries in a few milliseconds. Space
        // existing retries only. Never fetch or buffer an extra segment.
        if (read!=null && read.index==read.opening.first && read.opening.failures>0) {
          await Future<void>.delayed(Duration(milliseconds:100*min(3,read.opening.failures)));
          if (_closed || !identical(window._opening,read.opening)) {
            sink.statusCode=HttpStatus.gone;
            return;
          }
        }
      }
      final metadata = whole && _hasObserver && window != null
          ? window.mediaFor(path) : whole ? item?.media : null;
      if (metadata != null && !_hasRequestedMedia) {
        _hasRequestedMedia = true;
        if (_hasObserver && this is _DirectLiveHls) {
          // A live player can start hundreds of segments after the start of
          // the manifest. Anchor on demand, before concurrent reads finish.
          // Keep the nearby reorder window for players requesting 2 before 1.
          final state = _renditionFor(metadata.renditionKey);
          final first = state.nextExpectedMediaSequence;
          if (first == null || metadata.sequence - first >= _maxTapReads) {
            state.nextExpectedMediaSequence = metadata.sequence;
          }
        }
      }
      final tap = _hasObserver ? metadata : null;
      final captureMap = _hasObserver && whole && item?.isInit == true;
      final remote = window!=null ? window.segment(path) :
          root ? (update?.active ?? _master) :
          binding!=null && path=='/$_prefix/video.m3u8' ? binding.video :
          binding!=null && path=='/$_prefix/audio.m3u8' ? binding.audio : item?.remote;
      final disk=store;
      final generation=disk?.generation;
      if (disk!=null && await disk.serve(request,path,range,observer:this)) {
        if (!_closed && request.method=='GET' && disk.generation==generation && disk.historical(path) &&
            (sink.statusCode==200 || sink.statusCode==206)) {
          // Only a historical read may cause a catch-up fetch. No extra
          // downloads on playlist refresh, pause or after this line closes.
          disk.catchUp((local,slice) async {
            final uri=_items[local]?.remote;
            return uri==null || _closed ? null : await _fetch(uri,slice:slice);
          });
        }
        return;
      }
      if (_closed || remote==null) {
        sink.statusCode=HttpStatus.notFound;
        return;
      }
      if (item?.layout case final framing?) {
        await _servePacketStream(request,remote,framing,range);
        return;
      }
      String? manifest;
      if (request.method=='GET' && !_suspended) {
        if (root && whole && selection==null) {
          final track=_live?._tracks[remote];
          if (track!=null && track.canShareRefresh) {
            refreshing=track;
            track._foregroundRefreshes++;
            manifest=await track.takeRefresh();
          }
        } else if (binding!=null && (remote==binding.audio || remote==binding.video)) {
          final reply=await _pairedPlaylist(binding,remote);
          if (_closed || reply.status!=200) {
            sink.statusCode=_closed?HttpStatus.gone:reply.status;
            return;
          }
          manifest=reply.text;
        }
      }
      if (manifest!=null && !_closed) {
        final content=utf8.encode(_rewrite(remote,manifest));
        sink.headers.set('Cache-Control','no-store');
        sink.headers.set('Content-Type','application/vnd.apple.mpegurl');
        sink.contentLength=content.length;
        sink.add(content);
        return;
      }
      final playlist = root || path.toLowerCase().endsWith('.m3u8');
      if (!_suspended && (_ahead!=null || _live!=null) && !playlist && request.method == 'GET' &&
          (range == null || range == 'bytes=0-')) {
        demand=_live?.request(remote);
        final track=demand?.track;
        final init=_guestInit;
        var sent=false;
        void send(int length,String? type,Uint8List bytes) {
          if (!sent) {
            sink.headers.set('Cache-Control','no-store');
            sink.headers.set('Accept-Ranges','bytes');
            if (type!=null) sink.headers.set('Content-Type',type);
            if (range!=null) {
              sink.statusCode=HttpStatus.partialContent;
              sink.headers.set('Content-Range','bytes 0-'+(length-1).toString()+'/'+length.toString());
            }
            sink.contentLength=length;
            sink.bufferOutput=false;
            sent=true;
          }
          sink.add(bytes);
        }
        final cached=item?.isInit==true && init?.uri==remote ? init!.piece :
            track!=null?await track.take(remote,send):await _ahead?.read(remote);
        // Never append a second GET to a partial response after a failed or
        // cancelled read. The declared length makes truncation visible.
        if (_closed || sent && cached==null) return;
        if (cached != null) {
          if (!sent) send(cached.bytes.length,cached.type,cached.bytes);
          if (captureMap) _ObservedMedia(this)._rememberMap(path,cached.bytes);
          disk?.accept(path,cached.bytes,generation);
          if (tap != null && cached.bytes.length <= _tapLimit &&
              observerGeneration == _observerGeneration) {
            _notifySegment(observerGeneration, tap, remote,
                Uint8List.fromList(cached.bytes), cached.type);
          }
          delivered=true;
          return;
        }
      }
      final result = await _request(remote,media:!playlist,range:!playlist && range != null &&
          RegExp(r'^bytes=\d+-\d*$').hasMatch(range) ? range : null);
      sink.headers.set('Cache-Control','no-store');
      if (![200,206].contains(result.statusCode)) {
        sink.statusCode = result.isRedirect ? HttpStatus.badGateway : result.statusCode;
        await result.drain<void>().timeout(const Duration(seconds:5));
        return;
      }
      // Give the player the warm connection first. Once the current
      // segment is accepted, fetch its successors alongside its body.
      if (demand!=null) demand.track?.beginFixedRead(demand);
      Stream<List<int>> payload = result.timeout(const Duration(seconds:20));
      if (openingRead!=null && openingRead.index==openingRead.opening.first) {
        if (HlsReferences.isDocument(result.headers) || result.contentLength==0) {
          await result.listen(null).cancel();
          sink.statusCode=HttpStatus.badGateway;
          return;
        }
        if (remote.path.toLowerCase().endsWith('.ts') && result.contentLength<=_ArchiveOpening.probeLimit) {
          probe=StreamIterator(payload);
          payload=await _ArchiveOpening.checkTransport(probe);
        }
      }
      if (playlist) {
        var raw=await _playlistText(payload);
        if (update != null && (update.active ?? _master) != remote) {
          sink.statusCode = HttpStatus.serviceUnavailable;
          return;
        }
        if (selection!=null) {
          final single=_RenditionMenu.read(raw,remote,_accepts)?.select(selection);
          if (single==null) {
            sink.statusCode=HttpStatus.notFound;
            return;
          }
          raw=single;
        } else if (root && _chooseVariant!=null && raw.contains('#EXT-X-STREAM-INF:')) {
          // A single decoder must not probe every quality (or feed their
          // audio to the same observer). Retain dependent tracks and tags.
          final menu=_RenditionMenu.read(raw,remote,_accepts);
          if (menu!=null && menu.variants.length>1) {
            final tiers=menu.variants;
            final index=_chooseVariant!([for(final tier in tiers) '${tier.height}p']);
            if (index>=0 && index<tiers.length) raw=menu.select(tiers[index].id)??raw;
          }
        }
        final next = update==null ? null : LiveSequence.read(raw,remote,_accepts);
        final prior = update?.last;
        if (next!=null && prior!=null) next.continues(prior);
        final content = utf8.encode(_rewrite(remote,raw,identity:root?_master:null,
            sequence:next,playback:request.method=='GET'));
        if (update!=null && request.method=='GET') update.last=next;
        sink.headers.set('Content-Type','application/vnd.apple.mpegurl');
        sink.contentLength = content.length;
        if (request.method == 'GET') sink.add(content);
      } else {
        sink.statusCode = result.statusCode;
        for (final name in ['content-type','content-range','accept-ranges']) {
          final value = result.headers.value(name);
          if (value != null) sink.headers.set(name,value);
        }
        if (result.contentLength >= 0) sink.contentLength = result.contentLength;
        if (request.method == 'GET') {
          final size=result.contentLength;
          final fullRange=result.statusCode==206 && size>0 &&
              result.headers.value('content-range')=='bytes 0-'+(size-1).toString()+'/'+size.toString();
          final complete=(result.statusCode==200 || fullRange) &&
              (result.headers.value('content-encoding') ?? 'identity')=='identity';
          final requested=HlsReferences.requested(range);
          final matched=requested!=null && HlsReferences.matches(requested,result);
          // FFmpeg requests the same init on each reload. Keep only a
          // complete, small, validated initialization for this exact URI.
          if (guest!=null && whole && item?.isInit==true && complete && size>0 && size<=65536) {
            final data=BytesBuilder(copy:false);
            await for (final chunk in payload) { data.add(chunk); }
            final bytes=data.takeBytes();
            if (!_closed && size==bytes.length && _FragmentShape(bytes).valid(initialization:true,requireAudio:true)) {
              _guestInit=(uri:remote,piece:(bytes:bytes,type:result.headers.value('content-type')));
            }
            payload=Stream.value(bytes);
          }
          if (complete && (tap != null || captureMap)) {
            final observedUri = window == null ? remote : entry.replace(path: path);
            payload = _ObservedMedia(this)._observeResponse(payload, size, observerGeneration,
                captureMap ? _SegmentStore._mapLimit : _tapLimit, (bytes) {
              if (captureMap) {
                _ObservedMedia(this)._rememberMap(path, bytes);
              } else {
                _notifySegment(observerGeneration, tap!, observedUri, bytes,
                    result.headers.value('content-type'));
              }
            });
          }
          if (disk!=null && (complete || matched)) {
            await sink.addStream(disk.copy(path,payload,size,matched?requested:null,generation));
          } else {
            await sink.addStream(payload);
          }
          delivered=complete && size!=0;
        } else {
          await payload.drain<void>();
        }
      }
    } catch (_) {
      try { sink.statusCode = HttpStatus.badGateway; } catch (_) {}
    } finally {
      _pending--;
      try { await probe?.cancel(); } catch (_) {}
      if (openingRead!=null) openingRead.opening.received(openingRead.index,delivered);
      try { await sink.close(); } catch (_) { delivered=false; }
      if (refreshing!=null) refreshing._foregroundRefreshes--;
      if (demand!=null) _live?.release(demand,delivered:delivered);
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _observer = null;
    _richObserver = null;
    _resetObservation();
    _renditions.clear();
    refresh?._pending=null;
    archive=null;
    _flv?.stop();
    _ahead?.close();
    _live?.close();
    _forgetOpening();
    _items.clear();
    _guestInit=null;
    guest?.clear();
    _client.close(force:true);
    try { await _server.close(force:true); }
    finally { await store?.close(); }
  }
}
