import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_adapters/local_exchange.dart' show DataPart;
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_media/astra_media.dart' show MpvDecoder;
import 'package:astra_providers/astra_providers.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';

final room = Room(RoomId('local', '1'), name: 'A', title: 'Live');

final class Example implements Source, VariantSource {
  final pending = Completer<StreamInfo>();
  @override
  String get id => 'local';
  @override
  String get title => 'local';
  @override
  Set<Capability> get capabilities => {Capability.playback};
  @override
  Room? recognize(String text) => null;
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async => [];
  @override
  Future<StreamInfo> resolve(Room r) async => StreamInfo(r, [
    for (final host in ['a', 'b', 'c', 'd'])
      Line(
        Uri.https(host + '.invalid', '/index'),
        codec: host == 'a' ? 'hevc' : 'avc',
      ),
  ]);
  @override
  Future<StreamInfo> variant(
    Room r, {
    required String level,
    required String route,
    required String codec,
  }) => pending.future;
}

class Output implements Decoder {
  Output(this.fail);
  final bool fail;
  bool disposed = false;
  @override
  Future<void> open(Line line) async {
    if (fail) throw const Failure(Problem.decoder, 'No video');
  }

  @override
  Future<void> get rendered => Future.value();
  @override
  Future<void> volume(double percent) async {}
  @override
  Stream<Failure> get failures => const Stream.empty();
  @override
  Future<void> pause(bool paused) async {}
  @override
  Future<void> close() async {
    disposed = true;
  }
}

final class _LookLists implements Transport {
  int audio = 0, video = 0;
  @override
  Future<String> read(Uri url, {Map<String, String> headers = const {},
      Map<String, String>? form, int maxBytes = 0}) async {
    final voice = url.path.contains('/listen/');
    if (voice && ++audio == 1) throw TimeoutException('voice');
    if (!voice) video++;
    final id = voice ? 123 : 456;
    return jsonEncode({'code': 200, 'data': {
      'itemList': [
        {'type': 1, 'liveData': {
          'liveType': voice ? 2 : 1, 'liveId': id,
          'userInfo': {'liveRoomNo': '$id', 'userId': id},
        }},
      ],
      'hasMore': false,
    }});
  }
}

final class _DouyuSearch implements Transport {
  @override
  Future<String> read(Uri url, {Map<String, String> headers = const {},
      Map<String, String>? form, int maxBytes = 0}) async {
    if (url.path == '/') return '''
      <article>
        <a data-preview-cover href="/show/featured1?ap=1" aria-label="game"><span>52:30</span></a>
        <a href="https://www.douyu.com/123">直播中</a>
        <a href="/author/A123">Name<!-- --> · 8-7</a>
      </article>
      <article>
        <a data-preview-cover href="/show/featured2" aria-label="other"></a>
        <a href="/author/B123">B</a><a href="/author/C123">C</a>
      </article>''';
    expect(url.path, '/japi/search/api/searchVideo');
    final uploads = url.queryParameters['tabType'] == '0';
    final second = url.queryParameters['page'] == '2';
    return jsonEncode({'error': 0, 'data': {
      'total': 21,
      (uploads ? 'relateVideo' : 'relateVideotape'): [
        if (!second) ...[
          {'hashId': 'replay01', 'publishTimestamp': 1630749709, 'publishTime': '5小时前'},
          {'hashId': 'replay02', 'publishTime': '昨天'},
          {'hashId': 'replay03', 'uploadDate': '2021-02-29'},
        ] else ...[
          {'hashId': 'replay02', 'publishTimestamp': '1630749710000'},
          {'hashId': 'replay04', 'publishTimestamp': 0, 'uploadDate': '2021-09-01'},
          {'hashId': 'replay05', 'publishTime': '2021-09-02'},
        ],
      ],
    }});
  }
}

final class _VideoResponse implements Transport {
  _VideoResponse(this.ids, this.split);
  final bool split;
  final List<int> ids;
  @override
  Future<String> read(Uri url, {Map<String, String> headers = const {},
      Map<String, String>? form, int maxBytes = 0}) async {
    final data = switch (url.path) {
      '/x/web-interface/view' => {
        'bvid': url.queryParameters['bvid'], 'aid': 42, 'title': 'archive',
        'pages': [for (final (i, cid) in ids.indexed)
          {'page': i+1, 'cid': cid, 'part': 'Part ${i+1}', 'duration': 120}],
      },
      '/x/player/playurl' => {
        'cid': url.queryParameters['cid'], 'quality': 80,
        'durl': [
          if (split) {'length': 20000, 'url': 'https://media.invalid/start.mp4'},
          {'length': split ? 100000 : 120000, 'url': 'https://media.invalid/video.mp4'},
        ],
      },
      _ => throw StateError('Unexpected call ${url.path}'),
    };
    return jsonEncode({'code': 0, 'data': data});
  }
}

final class _VideoOutput extends Output implements Timeline {
  _VideoOutput() : super(false);
  Duration position = Duration.zero;
  final seeks = <Duration>[];
  @override
  Future<({Duration position, Duration length})> readPosition() async =>
      (position: position, length: const Duration(minutes: 2));
  @override
  Future<void> seek(Duration target) async {
    seeks.add(target);
    position = target;
  }
  @override
  Future<void> rate(double value) async {}
}

final class _SwitchSite extends Example implements BatchStatusSource {
  _SwitchSite(this.id);
  @override
  final String id;
  final batches = <List<Room>>[];
  final singles = <RoomId>[];
  Room? confirmed;
  RoomId? offline;

  @override
  Future<StreamInfo> resolve(Room r) async {
    if (id == 'origin') throw const Failure(Problem.offline, 'offline');
    return super.resolve(r);
  }

  @override
  Future<Map<RoomId, Room>> statusBatch(List<Room> rooms) async {
    batches.add(rooms);
    if (confirmed case final live?) return {live.id: live};
    return Completer<Map<RoomId, Room>>().future;
  }

  @override
  Future<Room> status(Room r) async {
    singles.add(r.id);
    if (r.id == offline) return Room(r.id, name: r.name, title: r.title, status: Broadcast.offline);
    if (id == 'backup') return r;
    if (confirmed != null) throw const Failure(Problem.malformed, 'response');
    return Completer<Room>().future;
  }

  Room channel(int n) => Room(RoomId(id, '$n'), name: id, title: 'Live', status: Broadcast.live);
}

// Commit from another real connection exactly between the read and write.
class _ConcurrentSettings extends Fake implements Library, ConditionalPreferences {
  _ConcurrentSettings(this.store, this.beforeCommit);
  final RoomStore store;
  final void Function() beforeCommit;
  int attempts = 0;

  @override
  Object? preference(String key) => store.preference(key);
  @override
  bool replacePreferences(Json expected, Json updates) {
    if (++attempts == 1) beforeCommit();
    return store.replacePreferences(expected, updates);
  }
}

class _WindowOutput extends Output implements WindowedOutput {
  @override
  bool get standalone => true;
  @override
  void Function()? onWindowDismissed;
  _WindowOutput() : super(false);
  final frame = Completer<void>();
  final opened = Completer<void>();
  final levels = <double>[];
  double? levelAtOpen;
  double? get level => levels.lastOrNull;
  int resumes = 0;
  bool stopped = false;

  @override
  Future<void> get rendered => frame.future;
  @override
  Future<void> open(Line line) async {
    levelAtOpen = level;
    opened.complete();
  }
  @override
  Future<void> volume(double percent) async {
    levels.add(percent);
  }
  @override
  Future<void> pause(bool paused) async {
    stopped = paused;
    if (!paused) resumes++;
  }
}

final class _ClosingWindow extends _WindowOutput {
  final released = Completer<void>();

  @override
  Future<void> close() async {
    await released.future;
    await super.close();
  }
}

final class _SegmentSource extends Example {
  @override
  Future<StreamInfo> resolve(Room r) async => media(r, 0);
  StreamInfo media(Room target, int index) => StreamInfo(
    target, [Line(Uri.https('example.invalid', '/$index.mp4'))],
    videoFiles: VideoFiles(cid: 'part', index: index, count: 2,
        boundaries: const [0, 120000, 240000], open: (i) => media(target, i)),
  );
}

final class _LiveFlv extends Example {
  final uri = Uri.https('cdn.invalid', '/live.flv');
  @override
  Future<StreamInfo> resolve(Room r) async => StreamInfo(r, [
    Line(uri, headers: const {'Referer': 'https://example.invalid/'}, codec: 'avc'),
  ]);
}

final class _Pipe implements DirectLivePlaylist {
  @override
  int get observedBytes => 0;
  final choices = <int>[];
  @override
  void rankVariants(int Function(List<String>) choose) {
    choices.add(choose(['1080p', '720p', '360p']));
  }
  @override
  final entry = Uri.parse('http://127.0.0.1:12345/pipe.flv');
  int closes = 0;
  @override
  Future<void> close() async { closes++; }
}

final class _RemuxReader extends Output {
  _RemuxReader(this.opened) : super(false);
  final List<Line> opened;
  @override
  Future<void> open(Line line) async {
    opened.add(line);
    if (line.uri.host == '127.0.0.1') throw const Failure(Problem.transport, 'Relay ended');
  }
}

final class _RequiredPipe extends _Pipe implements RemuxedFlv {
  @override
  final entry = Uri.parse('http://127.0.0.1:12345/watch.mp4');
}

final class _LegacyFlv extends Example {
  @override
  String get id => 'douyu';
  @override
  Future<StreamInfo> resolve(Room r) async => StreamInfo(r, [
    Line(Uri.https('a.invalid', '/live.flv'), codec: 'hevc'),
    Line(Uri.https('b.invalid', '/live.flv'), codec: 'avc'),
  ]);
}

final class _PipeReader extends Output implements FlvAudioRelayProvider {
  _PipeReader(this.pipe, this.opened) : super(false);
  final _Pipe pipe;
  final List<Line> opened;
  LocalPlaylist? attached;
  @override
  Future<LocalPlaylist?> prepareFlvAudio(Line source) async => pipe;
  @override
  void bindTranslationInput(LocalPlaylist? relay, Uri? file) { attached = relay; }
  @override
  Future<void> open(Line line) async {
    opened.add(line);
    if (attached != null) throw const Failure(Problem.transport, 'Relay ended');
  }
}

final class _LiveWatch implements Transport, JsonPoster {
  static const video = 'aBCd1234567', owner = 'UC1234567890123456789012';
  bool direct = false, restricted = false, hls = false;
  String responseId = video, responseOwner = owner;
  int posts = 0, reads = 0;

  Json _page(String id, String channel, bool manifest) => {
    'videoDetails': {
      'author': 'Host', 'title': 'Live', 'videoId': id,
      'channelId': channel, 'isLive': true,
    },
    'playabilityStatus': {'status': restricted ? 'LOGIN_REQUIRED' : 'OK'},
    'streamingData': {
      'serverAbrStreamingUrl': 'https://video.googlevideo.com/control',
      'adaptiveFormats': [{'mimeType': 'video/mp4'}],
      if (manifest) 'dashManifestUrl': 'https://video.googlevideo.com/show.mpd',
      if (manifest && hls) 'hlsManifestUrl': 'https://video.googlevideo.com/show.m3u8',
    },
  };

  @override
  Future<String> read(Uri url, {Map<String,String> headers = const {},
      Map<String,String>? form, int maxBytes = 0}) async {
    if (url.host == 'video.googlevideo.com') {
      return '#EXTM3U\n'
          '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="sub",NAME="CC",URI="sub.m3u8"\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360,SUBTITLES="sub",'
          'CLOSED-CAPTIONS=NONE,CODECS="avc1.4d401e,mp4a.40.2"\n360.m3u8\n';
    }
    reads++;
    return 'var ytInitialPlayerResponse = ${jsonEncode(_page(video, owner, direct))};';
  }

  @override
  Future<String> postJson(Uri uri, Json body, {required Map<String,String> headers}) async {
    expect(uri.host, 'www.youtube.com');
    expect(uri.path, '/youtubei/v1/player');
    expect(body['videoId'], video);
    expect(headers.containsKey('Cookie'), isFalse);
    posts++;
    return jsonEncode(_page(responseId, responseOwner, true));
  }
}

final class _GuestFeed implements AccountContext, JsonPoster, PublicBinaryPoster {
  @override
  int generation = 1;
  @override
  Future<String?> deviceId() async => null;
  @override
  Future<bool> hasLogin() async => false;
  @override
  Transport get anonymous => this;
  int registrations = 0, calls = 0;
  bool paid = false, malformed = false, switchAccount = false, listed = true;
  Map<String, Object?>? profile;

  @override
  Future<String> read(Uri url, {Map<String,String> headers = const {},
      Map<String,String>? form, int maxBytes = 0}) async => jsonEncode({
    'status': 200,
    'data': profile ?? {
      'liveStatus': 'ON',
      'liveData': {
        'isRoomPay': paid,
        'bitRateInfo': [{'iBitRate': 500, 'sDisplayName': '流畅'}],
      },
      'stream': {
        'baseSteamInfoList': [
          if (listed) {'sStreamName': 'game-imgplus', 'sCdnType': 'HS'},
        ],
        for (final kind in ['flv','hls'])
          kind: {
            'multiLine': [
              for (final cdn in ['hs','tx'])
                {
                  'url': 'https://$cdn.$kind.huya.com/live/game-imgplus.${kind == 'flv' ? 'flv' : 'm3u8'}?media=raw',
                  'cdnType': cdn.toUpperCase(),
                },
            ],
          },
      },
    },
  });

  @override
  Future<String> postJson(Uri uri, Json body, {required Map<String,String> headers}) async {
    registrations++;
    expect(headers.containsKey('Cookie'), isFalse);
    return '{"data":{"uid":12345678901}}';
  }

  @override
  Future<Uint8List> postBinary(Uri uri, Uint8List body, {
    required Map<String,String> headers, required int maxBytes, required Duration timeout,
  }) async {
    calls++;
    expect(headers.containsKey('Cookie'), isFalse);
    if (switchAccount) generation++;
    if (malformed) return Uint8List(4);
    final now = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toRadixString(16);
    final template = Uri.encodeComponent(base64.encode(ascii.encode(r'$0_$1_$2_$3')));
    final token = ascii.encode('wsTime=$now&fm=$template&ctype=huya_webh5');
    // Synthetic TUP3 result with a 65-second lifetime and no transport override.
    List<int> blob(int tag, List<int> b) =>
        [tag << 4 | 13, 0, 1, b.length >> 8, b.length & 255, ...b];
    final params = [8, 0, 2, 6, 0, ...blob(1, [12]), 6, 4, ...ascii.encode('tRsp'),
      ...blob(1, [10, 6, token.length, ...token, 0x10, 65, 11])];
    final packet = [0x10, 3, ...blob(7, params)];
    final bytes = Uint8List(4 + packet.length)..setRange(4, 4 + packet.length, packet);
    ByteData.sublistView(bytes).setUint32(0, bytes.length);
    return bytes;
  }
}

final class _LegacyStreamFeed implements Transport {
  bool rejectExtra = false;
  final requests = <String>[];

  @override
  Future<String> read(Uri url, {Map<String, String> headers = const {},
      Map<String, String>? form, int maxBytes = 0}) async {
    if (url.host == 'mp.huya.com') {
      return jsonEncode({'data': {
        'liveStatus': 'ON',
        'liveData': {'bitRateInfo': [{'iBitRate': 0, 'sDisplayName': '原画'}]},
        'stream': {'flv': {'multiLine': [
          for (final cdn in ['AL', 'HS'])
            {'cdnType': cdn, 'url': 'https://$cdn.invalid/live-imgplus.flv?ratio=2000'},
        ]}},
      }});
    }
    if (form == null) return '{"data":{"key":"","rand_str":"","enc_data":"","enc_time":1}}';
    final extra = form['hevc'] == '1';
    requests.add(form['hevc']!);
    if (extra && rejectExtra) return '{"error":1}';
    return jsonEncode({'error': 0, 'data': {
      'rtmp_live': 'https://example.invalid/live_720.flv',
      if (extra) 'player_1': 'https://example.invalid/live_720h.flv',
      'rtmp_cdn': 'ws', 'cdnsWithName': [{'cdn': 'ws'}], 'rate': 3,
    }});
  }
}

final class _SoopFeed implements Transport {
  bool separateRoutes = false;
  final requested = <String>[];
  bool original = true;
  String broadcast = '123';

  @override
  Future<String> read(Uri url, {Map<String, String> headers = const {},
      Map<String, String>? form, int maxBytes = 0}) async {
    if (form == null) {
      final host = separateRoutes ? url.queryParameters['return_type']!.replaceAll('_', '-') : 'example';
      return jsonEncode({'result': 1, 'view_url': 'https://$host.invalid/live.m3u8'});
    }
    if (form['type'] == 'aid') {
      requested.add(form['quality']!);
      return '{"CHANNEL":{"RESULT":1,"AID":"fixture"}}';
    }
    return jsonEncode({
      'CHANNEL': {
        'RESULT': 1, 'BNO': broadcast, 'BTIME': 180 + requested.length,
        'RMD': 'https://fixture.sooplive.com',
        'VIEWPRESET': [
          {'name': 'sd', 'label': '360p', 'label_resolution': '360'},
          {'name': 'hd', 'label': '540p', 'label_resolution': 540},
          {'name': 'hd4k', 'label': '720p', 'vcodec': 'H264'},
          if (original) {'name': 'original', 'label': '1080p', 'label_resolution': '1080'},
          {'name': 'auto', 'label': '自动'},
        ],
      },
    });
  }
}

final class _TimedFlvSite extends Example {
  _TimedFlvSite(this.deadline);
  final DateTime deadline;
  int refreshes = 0;

  StreamInfo _answer(Room room) => StreamInfo(room, [
    for (final name in const ['a', 'b', 'c'])
      Line(Uri.https('$name.invalid', '/$refreshes.flv'),
          formatId: 'flv', qualityId: '500', routeId: name, codec: 'avc',
          validity: MediaValidity(deadline, mayDisconnect: true)),
  ], currentLevel: '500', levels: const {'500': '流畅'});

  @override
  Future<StreamInfo> resolve(Room room) async => _answer(room);

  @override
  Future<StreamInfo> variant(Room room, {
    required String level, required String route, required String codec,
  }) async {
    expect(level, '500');
    refreshes++;
    return _answer(room);
  }
}

final class _TimedOutput extends _WaitingOutput {
  _TimedOutput(this.opened);
  final List<Uri> opened;

  @override
  Future<void> open(Line line) async {
    opened.add(line.uri);
    if (line.routeId != 'a') {
      throw MpvDecoder.classifyFailure('Failed to open ${line.uri}', started: false);
    }
  }
}

final class _WaitingOutput extends Output implements BufferingEvents {
  _WaitingOutput() : super(false);
  final events = StreamController<bool>.broadcast(sync: true);
  final errors = StreamController<Failure>.broadcast();
  @override
  bool waitingForMedia = false;
  @override
  Stream<bool> get bufferingChanges => events.stream;
  @override
  Stream<Failure> get failures => errors.stream;
  void waitForData(bool waiting) {
    waitingForMedia = waiting;
    events.add(waiting);
  }
  @override
  Future<void> close() async {
    await events.close();
    await errors.close();
    await super.close();
  }
}

void main() {
  test('YouTube requests public media only for a playable watch page missing direct lines', () async {
    final feed = _LiveWatch();
    final site = YouTubeLive(feed);
    final target = Room(RoomId('youtube', _LiveWatch.video), name: 'Host', title: 'Live');
    final result = await site.resolve(target);
    expect(result.lines.single.uri.path, '/show.mpd');
    expect(result.currentLevel, 'dash:auto');
    expect(feed.posts, 1);
    await site.variant(result.room, level: 'dash:auto', route: '', codec: 'auto');
    expect([feed.posts, feed.reads], [2, 1]);
    feed.hls = true;
    final fixed = await site.variant(result.room, level: 'hls:360:0:h264', route: '', codec: 'auto');
    expect(fixed.lines.single.uri.path, '/360.m3u8');
    expect(fixed.levels, contains('hls:auto'));
    feed.hls = false;
    final changed = throwsA(isA<Failure>().having((e) => e.kind, 'kind', Problem.malformed));
    feed.responseId = 'bBCd1234567';
    await expectLater(site.resolve(target), changed);
    feed..responseId = _LiveWatch.video..responseOwner = 'UC2234567890123456789012';
    await expectLater(site.resolve(target), changed);
    feed.direct = true;
    expect((await site.resolve(target)).lines.single.formatId, 'dash');
    feed.restricted = true;
    await expectLater(site.resolve(target),
        throwsA(isA<Failure>().having((e) => e.kind, 'kind', Problem.login)));
    expect(feed.posts, 5);
  });

  final guestRoom = Room(RoomId('huya', '123456'), name: 'Host', title: 'Live');
  test('a frozen Huya room leaves Live and can return without following again', () async {
    final feed = _GuestFeed();
    final site = Huya(feed);
    final active = Room(guestRoom.id, name: 'Host', title: 'Live', status: Broadcast.live,
        started: DateTime.utc(2026), online: 23, popularity: 101);
    feed.profile = {
      'liveStatus': 'FREEZE', 'realLiveStatus': 'FREEZE',
      'profileInfo': {'profileRoom': active.id.value}, 'liveData': null,
    };
    final stopped = await site.status(active);
    expect(stopped.id, active.id);
    expect(stopped.name, active.name);
    expect(stopped.status, Broadcast.offline);
    expect([stopped.started, stopped.online, stopped.popularity], [null, null, null]);
    await expectLater(site.resolve(active),
        throwsA(isA<Failure>().having((e) => e.kind, 'kind', Problem.offline)));
    feed.profile!['realLiveStatus'] = 'ON';
    await expectLater(site.status(active),
        throwsA(isA<Failure>().having((e) => e.kind, 'kind', Problem.malformed)));
    feed.profile = null;
    expect((await site.status(stopped)).status, Broadcast.live);
    expect(feed.registrations, 0);
  });

  test('Huya shares a pending FLV lookup and renews without losing the saved line', () async {
    final feed = _GuestFeed();
    final site = Huya(feed);
    await site.status(guestRoom);
    expect(feed.registrations, 0);
    Future<StreamInfo> open() => site.variant(guestRoom, level:'500', route:'', codec:'auto');
    final media = (await Future.wait([open(), open()])).first;
    expect([feed.registrations, feed.calls], [1, 1]);
    final flv = media.lines.where((e) => e.formatId == 'flv');
    expect(flv.length, 4);
    for (final line in flv) {
      final q = line.uri.queryParameters;
      expect(q['ratio'], '500');
      expect(q['codec'], line.requestedCodec == 'h265' ? '265' : '264');
      expect(q['t'], '100');
      expect(q.containsKey('fm'), isFalse);
      final validity = line.validity!;
      expect(validity.invalidAt!.isBefore(DateTime.now().add(const Duration(seconds:66))), isTrue);
      expect(validity.refreshAt.isBefore(validity.invalidAt!), isTrue);
    }
    expect(media.lines.where((e) => e.formatId == 'hls').map((e) => e.uri.queryParameters['media']), ['raw','raw']);
    final saved = StreamChoice(line: StreamChoice.lineKey(media, flv.last));
    final renewed = await open();
    expect([feed.registrations, feed.calls], [1, 2]);
    final next = renewed.lines[saved.select(renewed, 0)];
    expect(next.routeId, flv.last.routeId);
    expect(next.uri, isNot(flv.last.uri));
  });

  test('Huya original is manual, has its own guest address, and fails closed on renewal', () async {
    final feed = _GuestFeed();
    final site = Huya(feed);
    Future<StreamInfo> pick(String level) =>
        site.variant(guestRoom, level: level, route: '', codec: 'auto');
    final regular = await pick('500');
    expect(regular.manualLevels, contains('source'));
    expect(regular.levelAliases['source'], contains('-1'));
    expect(regular.currentLevel, '500');
    expect(regular.lines.first.uri.path, '/live/game-imgplus.flv');
    expect(feed.calls, 1);
    final original = await pick('source');
    expect(original.currentLevel, 'source');
    expect(original.lines.length, 4);
    for (final line in original.lines) {
      expect(line.uri.path, '/live/game.flv');
      expect(line.uri.queryParameters.containsKey('ratio'), isFalse);
      expect(line.uri.queryParameters.containsKey('media'), isFalse);
      expect(line.qualityId, 'source');
    }
    final next = await pick('source');
    expect(next.lines.first.uri, isNot(original.lines.first.uri));
    expect(feed.calls, 3);
    feed.malformed = true;
    final unavailable = throwsA(isA<Failure>().having((e) => e.kind, 'kind', Problem.unavailable));
    await expectLater(pick('source'), unavailable);
    feed.listed = false;
    await expectLater(pick('source'), unavailable);
    expect(feed.calls, 4);
    expect((await pick('500')).levels.containsKey('source'), isFalse);
  });

  test('Huya respects restricted profiles, missing stream metadata and account changes', () async {
    final feed = _GuestFeed()..paid = true;
    final site = Huya(feed);
    Matcher fails(Problem p) => throwsA(isA<Failure>().having((e) => e.kind, 'kind', p));
    await expectLater(site.resolve(guestRoom), fails(Problem.login));
    feed..paid = false..listed = false;
    await site.resolve(guestRoom);
    expect(feed.registrations, 0);
    feed..listed = true..malformed = true;
    final fallback = await site.resolve(guestRoom);
    expect(feed.calls, 1);
    expect(fallback.lines.every((e) => e.uri.queryParameters['media'] == 'raw'), isTrue);
    feed..malformed = false..switchAccount = true;
    await expectLater(site.resolve(guestRoom), fails(Problem.cancelled));
  });

  test('Huya handoff uses only the public numeric room and round-trips', () {
    final site = Huya(_LegacyStreamFeed());
    final target = Room(RoomId('huya', '10086'), name: 'A', title: 'Live',
        userId: '311', link: Uri.parse('https://cdn.invalid/video.flv?private=value'));
    final page = target.shareId.sharePage;
    expect(page, Uri.parse('https://www.huya.com/10086'));
    expect(site.recognize(page.toString())?.id, target.id);
    expect(target.id.publicPage, isNull);
    for (final id in ['0', '123?foo=1', '1/2', '123#tag', 'room', '9999999999999999999']) {
      expect(RoomId('huya', id).sharePage, isNull);
    }
  });

  test('mpv HTTP open errors are transport failures and do not leak URLs', () {
    final error = MpvDecoder.classifyFailure(
        "Failed to open 'https://stream.invalid/a.flv?private=value'", started: false);
    expect(error.kind, Problem.transport);
    expect(error.playbackCode, PlaybackCode.transport);
    expect(error.description, isNot(contains('private')));
    for (final message in ['Failed to open C:/recording.mp4', 'Failed to open codec for https://stream.invalid']) {
      expect(MpvDecoder.classifyFailure(message, started: true).playbackCode, PlaybackCode.decoderRuntime);
    }
    expect(MpvDecoder.classifyFailure('Protocol not found', started: false).kind, Problem.unsupported);
  });

  test('timed FLV refresh prefers a previously rendered CDN and remains bounded', () async {
    final store = RoomStore.open(':memory:');
    addTearDown(store.close);
    final site = _TimedFlvSite(DateTime.now().add(const Duration(minutes: 2)));
    final opened = <Uri>[];
    Completer<void>? ready;
    late final WatchSession session;
    session = WatchSession(Catalog([site]), store, () => _TimedOutput(opened), () {
      if (session.stage == Stage.playing || session.stage == Stage.failed) {
        if (ready?.isCompleted == false) ready!.complete();
      }
    }, singleRoom: true);
    addTearDown(session.dispose);
    await session.enter(room);
    expect(session.stage, Stage.playing);
    Future<void> disconnect() async {
      ready = Completer<void>();
      (session.active! as _TimedOutput).errors.add(const Failure(Problem.transport, 'EOF'));
      await ready!.future.timeout(const Duration(seconds: 3));
    }
    await disconnect();
    expect(site.refreshes, 1, reason: '${session.stage} ${session.problem} $opened');
    expect(opened.map((uri) => uri.host), ['a.invalid', 'b.invalid', 'c.invalid', 'a.invalid']);
    expect(opened.last.path, '/1.flv');
    expect(session.stage, Stage.playing);
    await disconnect();
    expect(site.refreshes, 1);
    expect(session.stage, Stage.failed);
    expect(session.problem!.kind, Problem.transport);
    expect(opened.length, 6);
  });

  testWidgets('live recovery distinguishes isolated waits, repeated starvation and manual choices', (tester) async {
    final store = RoomStore.open(':memory:');
    final feed = _SoopFeed()..separateRoutes = true;
    final routes = <String?>[];
    var failNext = false;
    final catalog = Catalog([Soop(feed)], livePlaylist: (_, line) async {
      routes.add(line.routeId);
      if (failNext) {
        failNext = false;
        throw const Failure(Problem.transport, 'fixture');
      }
      return _Pipe();
    });
    final session = WatchSession(catalog, store, _WaitingOutput.new, () {},
        singleRoom: true, clock: tester.binding.clock.now);
    addTearDown(store.close);
    await session.enter(Room(RoomId('soop', 'sample'), name: 'Host', title: 'Live'));
    await session.selectLine(1, quality: false);
    final saved = jsonEncode(store.preference('roomPlaybackPreferences'));
    expect(session.choices.read(session.info!.room).select(session.info!, 0), 1);
    _WaitingOutput current() => session.active! as _WaitingOutput;
    Future<void> stall(int seconds) async {
      current().waitForData(true);
      await tester.pump(Duration(seconds: seconds));
      current().waitForData(false);
      await tester.pump(const Duration(seconds: 1));
    }
    await stall(6);
    expect(session.selected, 1);
    await tester.pump(const Duration(seconds: 31));
    await stall(3);
    await stall(3);
    expect(session.selected, 1);
    final previous = current();
    previous.waitForData(true);
    await tester.pump(const Duration(seconds: 1));
    previous.waitForData(true);
    expect(session.selected, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(session.selected, 0);
    expect(session.stage, Stage.playing);
    expect(previous.disposed, isTrue);
    expect(routes, ['gcp_cdn', 'gs_cdn_pc_web', 'gcp_cdn']);
    expect(session.info!.currentLevel, 'original');
    expect(jsonEncode(store.preference('roomPlaybackPreferences')), saved);
    for (var i = 0; i < 3; i++) { await stall(3); }
    expect(routes.length, 3);
    await session.selectLine(1, quality: false);
    await stall(3);
    await stall(3);
    current().waitForData(true);
    await session.toggle();
    await tester.pump(const Duration(seconds: 4));
    expect(session.stage, Stage.paused);
    current().waitForData(false);
    await session.toggle();
    await stall(3);
    expect(session.selected, 1);
    store.setPreference('autoRecover', false);
    for (var i = 0; i < 3; i++) { await stall(3); }
    expect(routes.length, 4);
    store.setPreference('autoRecover', true);
    await stall(3);
    await stall(3);
    failNext = true;
    await stall(3);
    expect(routes.sublist(4), ['gcp_cdn', 'gs_cdn_pc_web']);
    expect(session.selected, 1);
    expect(session.stage, Stage.playing);
    expect(jsonEncode(store.preference('roomPlaybackPreferences')), saved);
    await session.choose(1);
    current().errors.add(const Failure(Problem.transport, 'stall', playbackCode: PlaybackCode.bufferingStall));
    await tester.pump();
    expect(routes.last, 'gcp_cdn');
    expect(session.selected, 0);
    expect(session.stage, Stage.playing);
    expect(jsonEncode(store.preference('roomPlaybackPreferences')), saved);
    await session.dispose();
  });

  test('auto exposes legacy encodings without changing the default or H.264-only requests', () async {
    String digest(List<Object?> id) => sha256.convert(utf8.encode(jsonEncode(id))).toString();
    Room room(String site) => Room(RoomId(site, '123456'), name: 'Host', title: 'Live');
    final feed = _LegacyStreamFeed();
    Future<StreamInfo> douyu(String codec) =>
        Douyu(feed).variant(room('douyu'), level: '3', route: 'ws', codec: codec);
    final choice = StreamChoice(line: digest(['douyu:ws:hevc', 'flv', 'hevc', null]));
    final menu = await douyu('auto');
    expect(menu.lines.map((line) => line.codec), ['avc', 'hevc']);
    expect(choice.select(menu, 0), 1);
    expect((await douyu('h264')).lines.single.codec, 'avc');
    feed.rejectExtra = true;
    expect((await douyu('auto')).lines.single.codec, 'avc');
    expect(feed.requests, ['1', '0', '1', '0']);

    final site = Huya(feed);
    final profile = await site.resolveWith(room('huya'), 'auto');
    expect(profile.levels, isNot(contains('source')));
    expect(profile.lines.first.uri.queryParameters['codec'], '264');
    expect(profile.lines.every((line) => !line.uri.queryParameters.containsKey('ratio')), isTrue);
    final saved = StreamChoice(line: digest(['HS|flv|web|hevc', 'flv', null, 'hevc']));
    final line = profile.lines[saved.select(profile, 0)];
    expect(line.routeId, 'HS|flv|web|hevc');
    expect(line.codec, isEmpty); // Huya can still serve AVC.
    final early = StreamChoice(line: digest(['HS|flv|web|unknown', 'flv', null, null]));
    expect(profile.lines[early.select(profile, 0)].routeId, 'HS|flv|web|avc');
    final fixed = await site.resolveWith(room('huya'), 'h264');
    expect(fixed.lines.length, 2);
    expect(saved.select(fixed, 0), 0);
  });

  test('Neon choices resolve only to available tiers and unique matching encodings', () async {
    String digest(Object id) => sha256.convert(utf8.encode(jsonEncode(id))).toString();
    Room room(String site) => Room(RoomId(site, '123456'), name: 'Host', title: 'Live');
    final feed = _SoopFeed()..separateRoutes = true;
    final menu = await Soop(feed).variant(room('soop'), level:'hd4k', route:'', codec:'auto');
    int matched(String? codec) => StreamChoice(
      line:digest(['gs_cdn_pc_web', 'hls', codec, null]),
    ).select(menu, 0);
    expect(menu.lines[1].codec, 'avc');
    expect([matched('avc'), matched(null), matched('hevc')], [1, 1, 0]);

    Line video(String codec) => Line(Uri.https('test.invalid', '/$codec.flv'),
        routeId:'ws', formatId:'flv', codec:codec, qualityId:'3');
    final lines = [video('avc'), video('hevc')];
    StreamInfo routes(List<Line> items) => StreamInfo(room('douyu'), items,
        currentRoute:'ws', routes:const {'ws':'线路 2'}, currentLevel:'3', levels:const {'3':'高清'});
    final remembered = StreamChoice(line:digest(['douyu:ws:hevc', 'flv', 'hevc', null]));
    expect(remembered.route(routes(lines)), 'ws');
    expect(remembered.select(routes(lines), 0), 1);
    expect(remembered.select(routes([...lines, video('hevc')]), 0), 0);
    expect(remembered.route(routes([lines.first])), isNull);
    expect(StreamChoice(line:digest(['route','ws'])).select(routes(lines), 0), 0);

    final choice = StreamChoice(quality:digest(-1));
    String? original(Set<String> ids) => choice.level(StreamInfo(room('huya'), lines,
        levels:const {'source':'真原画', '0':'原画'}, levelAliases:{'source':ids}));
    expect([original({'-1'}), original({'-01'}), original({})], ['source', null, null]);
  });

  test('SOOP starts original once and keeps explicit and automatic tiers selectable', () async {
    final store = RoomStore.open(':memory:');
    addTearDown(store.close);
    final feed = _SoopFeed();
    final site = Soop(feed);
    final target = Room(RoomId('soop', 'sample'), name: 'Host', title: 'Live');
    final session = WatchSession(Catalog([site]), store, () => Output(false), () {});
    addTearDown(session.dispose);
    await session.enter(target);
    expect(feed.requested, ['original']);
    final info = session.info!;
    expect(info.currentLevel, 'original');
    expect(info.levels.keys, ['original', 'hd4k', 'hd', 'sd', 'auto']);
    expect(QualityOrder.initialLevel(info, '流畅', 'auto'), 'sd');
    expect(QualityOrder.initialLevel(info, '超清', 'auto'), 'hd4k');
    expect(info.room.started, isNotNull);
    expect(await session.changeVariant(level: 'hd4k'), isNull);
    expect(session.info!.currentLevel, 'hd4k');
    expect(session.info!.room.started, info.room.started);
    await session.changeVariant(level: 'auto');
    expect(session.info!.currentLevel, 'auto');
    feed.broadcast = '124';
    expect(await session.changeVariant(level: 'hd'), contains('场次已变化'));
    expect(session.info!.room.broadcastId, '123');
    feed.original = false;
    final limited = await site.detail(target);
    expect(limited.currentLevel, 'hd4k');
    expect(feed.requested, ['original', 'hd4k', 'auto', 'hd', 'hd4k']);
  });
  test('direct HLS respects cellular quality and falls back once without changing the link', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    db.setPreference('preferResolution', '原画');
    db.setPreference('preferResolutionCellular', '流畅');
    final target = DirectSource.media(Uri.https('media.example', '/master.m3u8'));
    final pipe = _Pipe(), opened = <Line>[];
    final catalog = Catalog([const DirectSource()],
      connection: () async => DataPath.mobile,
      livePlaylist: (site, line) async => pipe,
    );
    final session = WatchSession(catalog, db, () => _PipeReader(pipe, opened),
        () {}, singleRoom: true);
    addTearDown(session.dispose);
    await session.enter(target);
    for (var i = 0; i < 20 && session.stage != Stage.playing; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(pipe.choices, [2]);
    expect(session.stage, Stage.playing);
    expect(opened.map((line) => line.uri), [pipe.entry, target.link]);
    expect(session.info!.lines.single.uri, target.link);
    expect(pipe.closes, 1);
  });

  test('required MP4 relay failure skips the unsupported raw HEVC stream', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    db.setPreference('preferredVideoCodec', 'h265');
    final site = _LegacyFlv(), pipe = _RequiredPipe(), opened = <Line>[];
    final session = WatchSession(Catalog([site], livePlaylist: (_, line) async => pipe),
        db, () => _RemuxReader(opened), () {}, singleRoom: true);
    addTearDown(session.dispose);
    await session.enter(Room(RoomId(site.id, '1'), name: 'A', title: 'Live'));
    for (var i = 0; i < 20 && session.stage != Stage.playing; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(session.stage, Stage.playing);
    expect(opened.map((line) => line.uri), [pipe.entry, Uri.https('b.invalid', '/live.flv')]);
    expect(pipe.closes, 1);
  });

  test('failed FLV speech relay retires once and retries the same direct line', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final site = _LiveFlv(), pipe = _Pipe(), opened = <Line>[];
    final session = WatchSession(Catalog([site]), db, () => _PipeReader(pipe, opened),
        () {}, singleRoom: true);
    addTearDown(session.dispose);
    await session.enter(room);
    for (var i = 0; i < 20 && session.stage != Stage.playing; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(session.stage, Stage.playing);
    expect(opened.map((line) => line.uri), [pipe.entry, site.uri]);
    expect(opened.first.headers, isEmpty);
    expect(opened.first.isFlvStream, isTrue);
    expect(opened.last.headers, contains('Referer'));
    expect(pipe.closes, 1);
  });

  test('desktop exit joins active and already closing windows without a journal', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    db.setPreference('localWatchJournalEnabled', false);
    WatchSession open(Output output) {
      final session = WatchSession(Catalog([Example()]), db,
          () => output, () {}, singleRoom: true);
      addTearDown(session.dispose);
      return session;
    }
    final closing = _ClosingWindow()..frame.complete();
    final active = _WindowOutput()..frame.complete();
    final first = open(closing), second = open(active);
    final embedded = open(Output(false));
    await first.enter(room);
    await second.enter(room);
    await embedded.enter(room);
    closing.onWindowDismissed!();
    final rollback = WatchSession.finishJournal(db);
    var finished = false;
    final drain = WatchSession.closePlaybackWindows(db).then((_) { finished = true; });
    await Future<void>.delayed(Duration.zero);
    expect(finished, isFalse);
    expect(active.disposed, isTrue);
    expect(second.stage, Stage.paused);
    expect(embedded.stage, Stage.playing);
    final late = _WindowOutput()..frame.complete();
    final pending = open(late);
    await pending.enter(room);
    expect(late.opened.isCompleted, isFalse);
    expect(late.disposed, isTrue);
    closing.released.complete();
    await drain;
    expect(closing.disposed, isTrue);
    rollback();
    final resumed = _WindowOutput()..frame.complete();
    final retry = open(resumed);
    await retry.enter(room);
    expect(retry.stage, Stage.playing);
  });

  test('closing an mpv window retires only its own playback until explicit resume', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final first = _WindowOutput(), second = _WindowOutput();
    final outputs = [first, second];
    final session = WatchSession(Catalog([Example()]), db,
        () => outputs.removeAt(0), () {}, singleRoom: true);
    addTearDown(session.dispose);
    final opening = session.enter(room);
    await first.opened.future;
    final dismiss = first.onWindowDismissed!;
    dismiss();
    await opening;
    expect(first.disposed, isTrue);
    expect(session.stage, Stage.paused);
    expect(session.active, isNull);
    expect(session.problem, isNull);
    second.frame.complete();
    await session.toggle();
    dismiss();
    expect(session.active, same(second));
    expect(session.stage, Stage.playing);
    second.onWindowDismissed!();
    expect(second.disposed, isTrue);
    expect(session.stage, Stage.paused);
    expect(session.active, isNull);
    first.frame.complete();
  });

  test('a minimized room stays muted from open through first frame and level changes', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final output = _WindowOutput();
    var level = 76.0;
    final session = WatchSession(Catalog([Example()]), db, () => output, () {},
        singleRoom: true, initialVolume: () => level);
    addTearDown(session.dispose);
    session.setWindowPaused(true);
    final opening = session.enter(room);
    await output.opened.future;
    level = 38;
    await session.adjustAudio(previewLevel: 82);
    output.frame.complete();
    await opening;
    await Future<void>.delayed(Duration.zero);
    expect(output.levelAtOpen, 0);
    expect(output.levels, everyElement(0));
    expect(session.pausedByWindow, isTrue);
    expect(output.stopped, isTrue);
    session.setWindowPaused(false);
    await Future<void>.delayed(Duration.zero);
    expect(output.level, 38);
    expect(output.stopped, isFalse);
    expect(output.resumes, 1);
  });

  test('a window hidden during open cannot unmute or claim a manual pause', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final output = _WindowOutput();
    final session = WatchSession(Catalog([Example()]), db, () => output, () {},
        singleRoom: true, initialVolume: () => 65);
    addTearDown(session.dispose);
    final opening = session.enter(room);
    await output.opened.future;
    session.setWindowPaused(true);
    await Future<void>.delayed(Duration.zero);
    expect(output.level, 0);
    session.setWindowPaused(false);
    output.frame.complete();
    await opening;
    await Future<void>.delayed(Duration.zero);
    expect(output.level, 65);
    expect(session.stage, Stage.playing);
    await session.toggle();
    session.setWindowPaused(true);
    await Future<void>.delayed(Duration.zero);
    session.setWindowPaused(false);
    await Future<void>.delayed(Duration.zero);
    expect(output.stopped, isTrue);
    expect(session.pausedByWindow, isFalse);
    expect(output.resumes, 0);
  });

  test('late replay quality switch preserves the owner of a pause', () async {
    for (final manual in [false, true]) {
      final db = RoomStore.open(':memory:');
      final api = _SegmentSource();
      final item = Room(room.id, name: 'Test', title: 'Replay',
          status: Broadcast.replay, link: Uri.file('/example.mp4'));
      final session = WatchSession(Catalog([api]), db, _VideoOutput.new, () {},
          singleRoom: true, initialVolume: () => 42);
      try {
        await session.enter(item);
        expect(session.stage, Stage.playing);
        final choice = session.changeVariant(level: 'high');
        if (manual) await session.toggle();
        session.setWindowPaused(true);
        await Future<void>.delayed(Duration.zero);
        expect(session.stage, Stage.paused);
        final first = session.active;
        api.pending.complete(await api.resolve(item));
        await choice;
        await Future<void>.delayed(Duration.zero);
        expect(session.active, isNot(same(first)));
        expect(session.stage, Stage.paused);
        expect(session.pausedByWindow, !manual);
        session.setWindowPaused(false);
        await Future<void>.delayed(Duration.zero);
        expect(session.stage, manual ? Stage.paused : Stage.playing);
      } finally {
        await session.dispose();
        db.close();
      }
    }
  });

  test('a hidden wall restores only the newly selected audio source', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final mixer = Mixer(Catalog([Example()]), db,
        () => _WindowOutput()..frame.complete(), () {});
    addTearDown(mixer.dispose);
    final other = Room(RoomId('local', '2'), name: 'B', title: 'Live');
    final a = room.id.key, b = other.id.key;
    mixer.setHidden(true);
    await mixer.reconcile([room, other], {a: 75, b: 0});
    expect((mixer[a]!.active, mixer[b]!.active), (null, null));
    mixer.setHidden(false);
    await Future<void>.delayed(Duration.zero);
    final left = mixer[a]!.active! as _WindowOutput;
    final right = mixer[b]!.active! as _WindowOutput;
    expect((left.level, right.level), (75, 0));
    mixer.setHidden(true);
    await mixer.reconcile([room, other], {a: 0, b: 55});
    await Future<void>.delayed(Duration.zero);
    expect((left.level, right.level), (0, 0));
    expect((left.stopped, right.stopped), (true, true));
    mixer.setHidden(false);
    await Future<void>.delayed(Duration.zero);
    expect((left.level, right.level), (0, 55));
    expect((left.stopped, right.stopped), (false, false));
  });

  test('LOOK keeps a good feed and retries the missing one without reopening finished pages', () async {
    final transport = _LookLists();
    final read = LookLive(transport).openDirectory();
    final page = await read(1);
    expect(page.rooms.single.id.value, '456');
    expect(page.more, isTrue);
    final other = await read(2);
    expect(other.rooms.single.id.value, '123');
    expect(other.more, isFalse);
    expect((transport.audio, transport.video), (2, 1));
    final voice = LookLive(_LookLists()).openDirectory(area: 'audio');
    await expectLater(voice(1), throwsA(isA<TimeoutException>()));
    expect((await voice(1)).rooms.single.id.value, '123');
  });
  test('legacy room maps survive edits, backup merge and reopen', () async {
    final root = await Directory.systemTemp.createTemp('astra-room-restore-');
    addTearDown(() => root.delete(recursive:true));
    final path = root.uri.resolve('library.db').toFilePath();
    final source = RoomStore.open(':memory:');
    addTearDown(source.close);
    final local = RoomStore.open(path);
    final a = Room(RoomId('douyin', '41'), name:'A', title:'');
    final b = Room(RoomId('douyin', '42'), name:'B', title:'');
    final c = Room(RoomId('douyin', '43'), name:'C', title:'');
    final choices = PlaybackChoices(local);
    final key = choices.begin(a, ChoiceField.line)!.room;
    final oldLine = '1' * 64, newLine = '2' * 64, quality = '3' * 64;
    try {
      local.setPreferences({
        'portraitRoomOverrides': jsonEncode({a.id.key:'landscape'}),
        'roomVolumes': jsonEncode({'room_vol_douyin_41':0.0, 'room_vol_file_local':0.4}),
        'roomVolumeGains': jsonEncode({a.id.key:0, 'file:local':-3}),
        'roomPlaybackPreferences': jsonEncode({key:{'line':oldLine}}),
      });
      source.setPreferences({
        'portraitRoomOverrides': {a.id.key:'portrait', b.id.key:'portrait'},
        'roomVolumes': {'room_vol_douyin_41':0.7, 'room_vol_douyin_42':0.8},
        'roomVolumeGains': {a.id.key:7, b.id.key:4},
        'roomPlaybackPreferences': {key:{'line':newLine, 'quality':quality}},
      });
      final plan = local.previewBackup(source.exportProfile()).selecting({DataPart.settings});
      expect((choices.count, choices.read(a).line), (1, oldLine));
      expect(RoomAudio(local).level(a.id, desktop:true, television:false), 0);
      final review = local.reviewTransfer(plan);
      final peer = RoomStore.open(path);
      try {
        RoomAudio(peer).setTrim(c.id, -2, level:20);
      } finally {
        peer.close();
      }
      local.merge(plan, reviewed:review);
    } finally {
      local.close();
    }

    final db = RoomStore.open(path);
    addTearDown(db.close);
    final audio = RoomAudio(db);
    double level(Room room) => audio.level(room.id, desktop:true, television:false);
    final choice = PlaybackChoices(db).read(a);
    expect([RoomPicture(db, a.id).choice, RoomPicture(db, b.id).choice],
        [RoomAxis.landscape, RoomAxis.portrait]);
    expect([level(a),level(b),level(c)], [0,80,20]);
    expect([for (final r in [a,b,c]) audio.overrideFor(r.id)], [0,4,-2]);
    expect((choice.line, choice.quality), (oldLine,quality));
    expect(audio.overrideFor(RoomId('file','local')), -3);
    final backup = db.exportProfile();
    expect(backup, isNot(contains('file:local')));
    expect(backup, isNot(contains('room_vol_file_local')));

    // Replacing the public rooms must retain private media stored in the old encoding.
    db.setPreferences({
      'roomVolumeGains': jsonEncode({'file:local':-3}),
      'roomVolumes': jsonEncode({'room_vol_file_local':0.4}),
    });
    final replace = db.previewBackup(source.exportProfile()).selecting({DataPart.settings});
    db.merge(replace, reviewed:db.reviewTransfer(replace, replacing:true), replaceSelected:true);
    expect(level(a), 70);
    expect(audio.level(RoomId('file','local'), desktop:true, television:false), 40);
    expect(audio.overrideFor(RoomId('file','local')), -3);
  });

  test('room settings preserve legacy boosts, literal IDs and fresh cross-window changes', () async {
    final dir = await Directory.systemTemp.createTemp('astra-room-settings-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/rooms.db';
    final db = RoomStore.open(path), other = RoomStore.open(path);
    addTearDown(db.close);
    addTearDown(other.close);
    final item = Room(RoomId('twitch', 'Li.Ve'), name: 'Host', title: 'Live');
    final id = item.id;
    final audio = RoomAudio(db);
    final player = PlaybackChoices(db);
    final digest = player.begin(item, ChoiceField.line)!.room;
    final peer = RoomId('douyin', '42');
    other.setPreferences({
      'volume.${id.key}': 150,
      'portraitRoomOverrides': jsonEncode({id.key: 'portrait'}),
      'roomPlaybackPreferences': {digest: {'line': 'a' * 64, 'quality': 'invalid'}},
    });
    expect(audio.overrideFor(id), 4);
    expect(RoomPicture(db, id).choice, RoomAxis.portrait);
    expect(player.read(item).line, 'a' * 64);
    expect(player.read(item).quality, isNull);
    other.setPreference('roomVolumes', {'room_vol_twitch_Li.Ve': null});
    expect(audio.overrideFor(id), isNull);
    other.setPreferences({
      'roomVolumes': {'room_vol_twitch_Li.Ve': 0.25},
      'roomVolumeGains': {id.key: 0, 'douyin:a"b': -2},
      'roomPlaybackPreferences': {},
    });
    expect(audio.level(id, desktop: true, television: false), 25);
    expect(audio.overrideFor(id), 0);
    expect(audio.overrideFor(RoomId('douyin', 'a"b')), -2);
    expect(player.read(item).line, isNull);
    final race = _ConcurrentSettings(db, () => RoomPicture(other, peer).choose(RoomAxis.portrait));
    RoomPicture(race, id).choose(RoomAxis.landscape);
    expect(race.attempts, 2);
    expect(RoomPicture(db, peer).choice, RoomAxis.portrait);
    expect(RoomPicture(other, id).choice, RoomAxis.landscape);
    RoomPicture(db, id).choose(RoomAxis.portrait, keep: false);
    expect(RoomPicture(db, id).choice, RoomAxis.portrait);
    expect(RoomPicture(other, id).choice, RoomAxis.automatic);
    expect(RoomPicture(other, peer).choice, RoomAxis.portrait);
  });

  testWidgets('page playback stays in the selected snapshot after retries, even with unrelated follows', (t) async {
    final db = RoomStore.open(':memory:');
    final first = _SwitchSite('origin'), next = _SwitchSite('backup');
    final catalog = Catalog([first, next]);
    final origin = first.channel(1), target = next.channel(2), outside = next.channel(3);
    db.writeFollowing([outside], remove: false);
    db.setPreference('autoSwitchLiveFollows', false);
    RoomQueue(db).add([outside]);
    final rows = [
      target, target, Room(RoomId('backup', '4'), name: 'off', title: '', status: Broadcast.offline),
      Room(RoomId('replay', '5'), name: 'recorded', title: ''), origin,
    ];
    final page = PageChannels(rows, timed: false, shuffled: false);
    final timer = RotationPlan.forPage(db, PageChannels(rows, timed: true, shuffled: true));
    rows.clear();
    expect(page.rooms, [target, origin]);
    expect(timer.linked, isFalse);
    expect(timer.resolve(db), unorderedEquals([target, origin]));
    expect(timer.shuffled, isTrue);
    late WatchSession session;
    final chosen = <RoomId>[];
    final advance = AutoAdvance(catalog, db, canMove: () => true, occupied: (_) => false,
        replace: (fresh) { chosen.add(fresh.id); unawaited(session.enter(fresh)); },
        exhausted: () => fail('the selected page has another live room'));
    session = WatchSession(catalog, db, () => Output(false), () => advance.observe(session));
    try {
      advance.usePage(page);
      await session.enter(origin);
      await t.pump(const Duration(seconds: 5));
      expect(chosen, [target.id]);
      expect(session.stage, Stage.playing);
      expect(next.singles, [target.id]);
      expect(RoomQueue(db).read().single.id, outside.id);
      expect(db.preference('autoSwitchLiveFollows'), isFalse);
      await session.enter(origin);
      await t.pump(const Duration(seconds: 1));
      advance.usePage(null);
      await t.pump(const Duration(seconds: 6));
      expect(advance.enabled, isFalse);
      expect(chosen, [target.id]);
    } finally {
      advance.dispose();
      await session.dispose();
      db.close();
    }
  });

  testWidgets('an unresponsive platform cannot take every switch slot before a healthy follow', (t) async {
    final db = RoomStore.open(':memory:');
    final first = _SwitchSite('origin');
    final broken = _SwitchSite('slow');
    final next = _SwitchSite('backup');
    final catalog = Catalog([first, broken, next]);
    final origin = first.channel(1);
    db.writeFollowing([
      origin,
      for (var i = 1; i <= 23; i++) broken.channel(i),
      next.channel(1),
    ], remove: false);
    db.setPreference('autoSwitchLiveFollows', true);
    db.setPreference('autoSwitchCandidateLimit', 20);
    late WatchSession session;
    final advance = AutoAdvance(catalog, db, canMove: () => true, occupied: (_) => false,
        replace: (fresh) => unawaited(session.enter(fresh)), exhausted: () {});
    session = WatchSession(catalog, db, () => Output(false), () => advance.observe(session));
    try {
      await session.enter(origin);
      await t.pump(const Duration(seconds: 5)); // Original room retries.
      expect(broken.batches.single.length, 19);
      expect(next.singles, isEmpty);
      await t.pump(const Duration(seconds: 5)); // Batch deadline.
      expect(broken.singles, [broken.channel(1).id]);
      expect(next.singles, isEmpty);
      await t.pump(const Duration(seconds: 9)); // Independent confirmation.
      expect(next.singles, [next.channel(1).id]);
      expect(session.room?.id, next.channel(1).id);
      expect(session.stage, Stage.playing);
    } finally {
      advance.dispose();
      await session.dispose();
      db.close();
    }
  });

  testWidgets('a second live follow survives an earlier auto-switch retry timer', (t) async {
    final db = RoomStore.open(':memory:');
    final first = _SwitchSite('origin');
    final next = _SwitchSite('backup');
    final catalog = Catalog([first, next]);
    final origin = first.channel(1);
    final a = next.channel(2), b = next.channel(3);
    next.offline = a.id;
    Room idle(Room r) => Room(r.id, name: r.name, title: r.title, status: Broadcast.offline);
    db.writeFollowing([origin, idle(a), idle(b)], remove: false);
    db.setPreference('autoSwitchLiveFollows', true);
    late WatchSession session;
    final chosen = <RoomId>[];
    final advance = AutoAdvance(catalog, db, canMove: () => true, occupied: (_) => false,
        replace: (fresh) { chosen.add(fresh.id); unawaited(session.enter(fresh)); }, exhausted: () {});
    session = WatchSession(catalog, db, () => Output(false), () => advance.observe(session));
    try {
      await session.enter(origin);
      await t.pump(const Duration(seconds: 5));
      expect(session.stage, Stage.failed);
      void update(Room fresh) {
        final row = db.readForRefresh({fresh.id}).single;
        db.commitRefresh(() => expect(row.apply(fresh), isTrue));
      }
      update(a);
      await t.pump(const Duration(milliseconds: 180));
      await t.pump(const Duration(milliseconds: 950));
      // The second status lands before A is checked, but its batched
      // notification isn't due until after A's negative reply.
      update(b);
      await t.pump(const Duration(milliseconds: 50));
      expect(next.singles, [a.id]);
      await t.pump(const Duration(seconds: 2));
      expect(chosen, [b.id]);
      expect(next.singles, [a.id, b.id]);
      expect(session.stage, Stage.playing);
    } finally {
      advance.dispose();
      await session.dispose();
      db.close();
    }
  });

  test('failed lookups for missing rows preserve a verified room in the batch', () async {
    final site = _SwitchSite('partial');
    final next = _SwitchSite('backup');
    final rooms = [for (var i = 1; i <= 6; i++) site.channel(i)];
    site.confirmed = rooms.last;
    final checks = RoomStatusChecks([site, next]);
    final selected = await checks.ranked([...rooms, next.channel(1)],
        current: () => true, wanted: (_) => true, blocked: {}).first;
    expect(selected.id, rooms.last.id);
    expect(site.singles, [rooms.first.id, rooms[1].id]);
    expect(next.singles, isEmpty);
  });

  test('Douyu recommendations identify the card author only when unambiguous', () async {
    final api = ReplayArchive(_DouyuSearch());
    final batch = await api.douyuVideos(const DouyuListing(), 1);
    final first = batch.items.first;
    expect([first.name, first.userId, first.group, first.started], ['Name', 'A123', '52:30', null]);
    expect(batch.items.last.userId, isEmpty);
  });

  test('Douyu replay and upload searches keep exact publication dates across pages', () async {
    final api = ReplayArchive(_DouyuSearch());
    final published = DateTime.fromMillisecondsSinceEpoch(1630749709000);
    final filter = ArchiveFilter('', start: published, end: published);
    for (final uploads in [false, true]) {
      final catalog = ArchiveCatalog.douyu(api, DouyuListing(query: 'example', uploads: uploads));
      addTearDown(catalog.dispose);
      await catalog.next();
      expect(catalog.visible(filter, newest: true).single.started, published);
      await catalog.next();
      expect(catalog.visible(filter, newest: true).map((r) => r.started),
          [published.add(const Duration(seconds: 1)), published]);
      expect(catalog.visible(ArchiveFilter(''), newest: false).map((r) => r.started),
          [DateTime(2021, 9, 1), DateTime(2021, 9, 2), published,
            published.add(const Duration(seconds: 1)), null]);
      expect(catalog.more, isFalse);
    }
  });

  for (final (shared, split) in [(true, false), (false, false), (true, true), (false, true)]) {
    final kind = split ? 'segmented' : 'single file';
    test(shared ? '$kind reused CID cannot restore or replace another page bookmark'
        : '$kind moved CID still restores and saves at its new page', () async {
      const series = 'BV1234567890';
      const mark = VideoBookmark(series: series, page: 1, cid: '774', episode: '',
          positionMs: 30000, durationMs: 120000, updated: 1000);
      final db = RoomStore.open(':memory:');
      addTearDown(db.close);
      db.setPreference(VideoBookmark.key, {series: mark.encode()});
      final parts = ReplayParts.of(RoomId('replay', 'bilibili:$series'))!;
      db.setPreference(parts.positionKey('774'), 30000);
      db.setPreference(parts.recentKey, '774');
      final api = ReplayArchive(_VideoResponse([shared ? 774 : 773, 774, 775], split));
      final output = _VideoOutput();
      final session = WatchSession(Catalog([api]), db, () => output, () {}, singleRoom: true);
      addTearDown(session.dispose);
      final requested = Room(RoomId('replay', 'bilibili:$series~p2'), name: 'author',
          title: 'Part 2', status: Broadcast.replay, episodeCid: '774', fromArchive: true);
      await session.enter(requested);
      await Future<void>.delayed(Duration.zero);
      expect(session.stage, Stage.playing, reason: session.problem?.toString());
      expect(session.info!.annotations!.chapter!.page, 2);
      expect(session.info!.episodeContentIds, hasLength(3));
      expect(session.info!.videoFiles?.index, split ? (shared ? 0 : 1) : null);
      expect(output.seeks, shared ? isEmpty : [Duration(seconds: split ? 10 : 30)]);
      final clock = session.replay!;
      await clock.poll();
      final target = shared && split ? 12000 : 42000;
      expect(await clock.seekChapter(target), isTrue);
      await clock.poll();
      // The first sample may echo the requested timestamp. Only an advancing
      // second sample confirms a seek during playback.
      output.position += const Duration(milliseconds: 250);
      await clock.poll();
      expect(clock.sampled, isTrue);
      expect(clock.chapterTarget, target + 250);
      clock.checkpoint();
      final saved = VideoBookmark.read(db.preference(VideoBookmark.key))[series]!;
      expect(saved.page, shared ? 1 : 2);
      expect(saved.positionMs, shared ? 30000 : 42250);
      expect(db.preference(parts.positionKey('774')), saved.positionMs);
    });
  }
  test('decoder fallback stops after one software retry and two alternate sources, no false watch', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final devices = <Output>[];
    int soft = 0;
    Output make() {
      expect(devices.every((d) => d.disposed), isTrue);
      final d = Output(true);
      devices.add(d);
      return d;
    }

    final player = WatchSession(
      Catalog([Example()]),
      db,
      make,
      () {},
      software: () {
        soft++;
        return make();
      },
    );
    await player.enter(room);
    await Future<void>.delayed(Duration.zero);
    expect(soft, 1);
    expect(devices.length, 4);
    expect(player.stage, Stage.failed);
    expect(db.history, isEmpty);
    await player.dispose();
    expect(devices.every((d) => d.disposed), isTrue);
  });
  test(
    'late quality response cannot replace a manual line or a new room',
    () async {
      final db = RoomStore.open(':memory:');
      addTearDown(db.close);
      db.setPreference('preferredVideoCodec', 'h264');
      final provider = Example();
      var attempts = 0;
      final player = WatchSession(
        Catalog([provider]),
        db,
        () => Output(attempts++ == 0),
        () {},
      );
      await player.enter(room);
      await Future<void>.delayed(Duration.zero);
      expect(player.selected, 2);
      expect(player.stage, Stage.playing);
      final late = player.changeVariant(level: 'high');
      await player.choose(3);
      provider.pending.complete(await provider.resolve(room));
      await late;
      expect(player.selected, 3);
      expect(db.history.single.id, room.id);
      await player.dispose();
    },
  );
}
