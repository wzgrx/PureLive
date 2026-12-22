import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_media/android_stream.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Settings extends Fake implements Library {
  @override
  bool preference(String key) => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('only eligible Kuaishou live AVC uses the Android compatibility engine', () async {
    const channel = MethodChannel('astra/stream-output');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    var legacy = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'legacyAvc') return legacy;
      // Verify the ordinary decoder stays available on a failed native load.
      if (call.method == 'prepare') return false;
      fail('unexpected ${call.method}');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final settings = _Settings();
    Room live(String source) => Room(RoomId(source, 'one'),
        name: 'test', title: 'live', status: Broadcast.live);
    final room = live('kuaishou');
    final url = Uri.parse('https://cdn.example.org/video.flv');
    final avc = Line(url, codec: 'avc');
    expect(AndroidStreamDecoder.select(live('douyu'), avc, true, settings, null), isNull);
    for (final other in [
      Line(url, audioOnly: true),
      Line(url, codec: 'hevc'),
      Line(url.resolve('index.m3u8')),
    ]) {
      expect(AndroidStreamDecoder.select(room, other, true, settings, null), isNull);
    }
    expect(calls, isEmpty);
    expect(await AndroidStreamDecoder.select(room, avc, false, settings, null), isNull);
    expect(calls, ['legacyAvc']);
    calls.clear();
    legacy = true;
    expect(await AndroidStreamDecoder.select(room, Line(url), false, settings, null), isNull);
    expect(calls, ['legacyAvc', 'prepare']);
    calls.clear();
    legacy = false;
    expect(await AndroidStreamDecoder.select(room, avc, true, settings, null), isNull);
    expect(calls, ['prepare']);
  });
}
