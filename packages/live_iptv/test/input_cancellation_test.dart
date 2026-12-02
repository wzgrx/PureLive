import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:live_iptv/live_iptv.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

final class _Http implements LiveHttp {
  new(this.answer);
  final Future<LiveResponse> Function(LiveRequest request) answer;
  final calls = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest request) {
    calls.add(request);
    return answer(request);
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) async => throw StateError('Unexpected stream request');
  @override
  void close() {}
}

void main() {
  late Directory folder;
  late MemoryIptvLibrary library;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('purelive-intake-cancel-');
    library = MemoryIptvLibrary();
  });
  tearDown(() async {
    if (folder.existsSync()) await folder.delete(recursive: true);
  });
  IptvImporter importer(_Http http) => IptvImporter(
    library: library,
    http: http,
    playlistDirectory: folder,
    selectedGuideSourceId: () => '',
    now: () => DateTime.utc(2026, 12),
  );
  LiveResponse response(LiveRequest request, String body) =>
      LiveResponse(status: 200, bytes: utf8.encode(body), url: request.url);
  const first = '#EXTM3U\n#EXTINF:-1,One\nhttps://media.example/one.m3u8\n';
  const second = '#EXTM3U\n#EXTINF:-1,Two\nhttps://media.example/two.m3u8\n';
  const guide = '<tv><channel id="one"><display-name>One</display-name></channel></tv>';

  test('pre-cancelled explicit imports make no request or write', () async {
    final http = _Http((_) async => throw StateError('Must not send'));
    final input = importer(http);
    final token = CancelToken()..cancel();
    expect(
      (await input.importPlaylistFromUrl('https://media.example/list.m3u', cancel: token)).status,
      IptvImportStatus.cancelled,
    );
    expect(
      (await input.importGuideFromUrl('https://media.example/guide.xml', cancel: token)).status,
      IptvImportStatus.cancelled,
    );
    expect(http.calls, isEmpty);
    expect(await library.playlists(), isEmpty);
    expect(await library.guideSources(), isEmpty);
  });

  test('cancelled in-flight download is bound to the submitted token', () async {
    final started = Completer<void>();
    final http = _Http((request) async {
      started.complete();
      await request.cancel!.whenCancelled;
      throw const TransportFailure('iptv', TransportReason.cancelled, 'test');
    });
    final input = importer(http);
    final token = CancelToken();
    final result = input.importPlaylistFromUrl('https://media.example/list.m3u?sig=A%2Fb', cancel: token);
    await started.future;
    expect(http.calls.single.cancel, same(token));
    token.cancel();
    expect((await result).status, IptvImportStatus.cancelled);
    expect(await library.playlists(), isEmpty);
  });

  test('cancelling while replacing a playlist preserves its original channels', () async {
    final http = _Http((request) async => response(request, second));
    final input = importer(http);
    final original = await input.importPlaylistText(first, 'channels');
    expect(original.isImported, isTrue);
    final asked = Completer<void>();
    final choice = Completer<bool>();
    final token = CancelToken();
    final result = input.importPlaylistFromUrl(
      'https://media.example/channels.m3u',
      cancel: token,
      confirmReplace: (_) {
        asked.complete();
        return choice.future;
      },
    );
    await asked.future;
    token.cancel();
    choice.complete(true);
    expect((await result).status, IptvImportStatus.cancelled);
    expect((await library.channels(original.id!)).single.name, 'One');
  });

  test('cancelling while replacing a guide preserves its original source', () async {
    final http = _Http((request) async => response(request, guide));
    final input = importer(http);
    final original = await input.importGuide(bytes: utf8.encode(guide), name: 'guide', source: 'original');
    expect(original.isImported, isTrue);
    final asked = Completer<void>();
    final choice = Completer<bool>();
    final token = CancelToken();
    final result = input.importGuideFromUrl(
      'https://media.example/guide.xml',
      cancel: token,
      confirmReplace: (_) {
        asked.complete();
        return choice.future;
      },
    );
    await asked.future;
    token.cancel();
    choice.complete(true);
    expect((await result).status, IptvImportStatus.cancelled);
    expect((await library.guideSource(original.id!))!.source, 'original');
  });
}
