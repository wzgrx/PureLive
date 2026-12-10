import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/intake/clipboard_rooms.dart';
import 'package:pure_live/app/intake/text_input.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/links/input_intake.dart';
import 'package:pure_live/shared/rooms/room_prompt.dart';
import 'package:pure_live/shared/rooms/share_code.dart';

import '../support.dart';

final class _Links extends LiveSite with LiveSiteLinks {
  new({this.pending});
  final Future<LinkResolution?> Function()? pending;
  @override
  String get id => 'bilibili';
  @override
  String get name => 'Test';
  @override
  String? roomIdFromUrl(String url) =>
      pending == null && Uri.tryParse(url)?.host == 'bilibili.test' ? Uri.parse(url).pathSegments.lastOrNull : null;
  @override
  bool needsResolving(String url) => pending != null && Uri.tryParse(url)?.host == 'bilibili.test';
  @override
  Future<LinkResolution?> resolveUrl(String url, ShortLinkSession session) async => await pending?.call();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TextInputIntake handler({
    Future<LinkResolution?> Function()? pending,
    Future<void> Function(LiveRoom)? open,
    Future<TextResourceResult> Function(TextInputIntent, CancelToken)? resource,
    void Function(String)? notify,
  }) => TextInputIntake(
    links: LinkParser(SiteRegistry({'bilibili': () => _Links(pending: pending)}), NoNetworkHttp()),
    openRoom: open ?? (_) async {},
    resource: resource,
    notify: notify ?? (_) {},
    timeout: const Duration(seconds: 1),
  );

  test('classifies signed resources locally, retaining their exact spelling', () {
    final input = handler();
    addTearDown(input.dispose);
    expect(input.classify('ordinary words').kind, TextInputKind.keyword);
    const list = 'https://media.example/list.M3U?sig=A%2Fb%2Bz';
    expect((input.classify(list).kind, input.classify(list).location), (TextInputKind.playlist, list));
    expect(input.classify('https://media.example/live.m3u8').kind, TextInputKind.playlist);
    expect(input.classify('https://media.example/epg.xml.gz').kind, TextInputKind.guide);
    expect(input.classify('https://media.example/movie.mp4').kind, TextInputKind.media);
    expect(input.classify('udp://239.1.2.3:1234').kind, TextInputKind.media);
    expect(input.classify('https://unknown.example/api?sig=opaque').kind, TextInputKind.web);
    expect(input.classify('javascript:alert(1)').kind, TextInputKind.unsupported);
    expect(input.classify('file:///private/not-media').kind, TextInputKind.unsupported);
    expect(input.classify('https://user:secret@example.test/room').kind, TextInputKind.unsupported);
  });

  test('share codes and supported embedded links use the same room callback', () async {
    final rooms = <LiveRoom>[];
    final input = handler(open: (room) async => rooms.add(room));
    addTearDown(input.dispose);
    expect(await input.submit(encodeRoomShareCode(LiveRoom(platform: 'bilibili', roomId: '88'))), isTrue);
    expect(await input.submit('look https://bilibili.test/99。'), isTrue);
    expect(rooms.map((r) => r.roomId), ['88', '99']);
  });

  test('own deep-link share text is unwrapped with bounded depth', () async {
    final rooms = <LiveRoom>[];
    final input = handler(open: (room) async => rooms.add(room));
    addTearDown(input.dispose);
    expect(await input.submit('purelive-share://share?text=https%3A%2F%2Fbilibili.test%2F88'), isTrue);
    expect(rooms.single.roomId, '88');
    expect(input.classify('purelive-share://share?text=%FF').kind, TextInputKind.unsupported);
  });

  test('direct media opens a raw IPTV room without importing persistent channels', () async {
    final rooms = <LiveRoom>[];
    final input = handler(open: (r) async => rooms.add(r));
    addTearDown(input.dispose);
    const url = 'https://media.example/watch.mp4?sig=A%2Fb';
    expect(await input.submit(url), isTrue);
    expect((rooms.single.platform, rooms.single.roomId), ('iptv', url));
  });

  test('only an explicit search-as-text resource choice returns keyword', () async {
    final seen = <TextInputIntent>[];
    final input = handler(
      resource: (intent, _) async {
        seen.add(intent);
        return TextResourceResult.keyword;
      },
    );
    addTearDown(input.dispose);
    expect(await input.submit('https://unknown.example/path'), isFalse);
    expect(seen.single.kind, TextInputKind.web);
  });

  test('failed resolution and unavailable resources remain consumed', () async {
    final notices = <String>[];
    final input = handler(pending: () async => null, notify: notices.add);
    addTearDown(input.dispose);
    expect(await input.submit('https://bilibili.test/gone'), isTrue);
    expect(await input.submit('https://media.example/list.m3u'), isTrue);
    expect(notices, ['search_link_not_found', 'input_link_unsupported']);
  });

  test('cancellation prevents stale room dispatch and does not clear newer busy state', () async {
    final first = Completer<LinkResolution?>();
    final second = Completer<LinkResolution?>();
    var calls = 0;
    final rooms = <LiveRoom>[];
    final input = handler(pending: () => calls++ == 0 ? first.future : second.future, open: (r) async => rooms.add(r));
    addTearDown(input.dispose);
    final a = input.submit('https://bilibili.test/first');
    final b = input.submit('https://bilibili.test/second');
    first.complete(const LinkRoom('old'));
    await a;
    expect(input.isBusy, isTrue);
    second.complete(const LinkRoom('new'));
    await b;
    expect(rooms.map((r) => r.roomId), ['new']);
    expect(input.isBusy, isFalse);
  });

  test('duplicate submission joins the same pending intent', () async {
    final pending = Completer<LinkResolution?>();
    var calls = 0;
    final rooms = <LiveRoom>[];
    final input = handler(
      pending: () {
        calls++;
        return pending.future;
      },
      open: (r) async => rooms.add(r),
    );
    addTearDown(input.dispose);
    final a = input.submit('https://bilibili.test/one');
    expect(await input.submit('https://bilibili.test/one'), isTrue);
    pending.complete(const LinkRoom('one'));
    await a;
    expect(calls, 1);
    expect(rooms, hasLength(1));
  });

  test('legacy share-code platform casing is normalized before dispatch', () async {
    final rooms = <LiveRoom>[];
    final input = handler(open: (r) async => rooms.add(r));
    addTearDown(input.dispose);
    await input.submit(encodeRoomShareCode(LiveRoom(platform: 'BILIBILI', roomId: '99')));
    expect(rooms.single.platform, 'bilibili');
  });

  test('resource play dispatches once through the same late-error and dispose fence as live links', () async {
    final opened = <LiveRoom>[];
    final errors = <String>[];
    final held = Completer<void>();
    final input = handler(
      notify: errors.add,
      resource: (_, _) async => TextResourceResult.play,
      open: (room) {
        opened.add(room);
        return held.future;
      },
    );
    expect(await input.submit('https://media.example/unknown'), isTrue);
    expect(opened.single.roomId, 'https://media.example/unknown');
    input.dispose();
    held.completeError(StateError('synthetic late dispatch failure'));
    await pumpEventQueue();
    expect(errors, isEmpty);
  });

  test('resource cancellation completes the owning submit even if a callback is slow', () async {
    final stalled = Completer<TextResourceResult>();
    final input = handler(resource: (_, _) => stalled.future);
    addTearDown(input.dispose);
    final result = input.submit('https://media.example/playlist.m3u');
    input.cancel();
    expect(await result, isTrue);
    expect(input.isBusy, isFalse);
    stalled.complete(TextResourceResult.imported);
  });

  test('clipboard optional URL action offers before handling and deduplicates', () async {
    final services = await testServices();
    addTearDown(services.close);
    var offers = 0;
    var handled = 0;
    final watcher = ClipboardRoomWatcher(
      settings: services.store.settings,
      prompt: (_) async => RoomPromptChoice.dismiss,
      open: (_) async {},
      read: () async => 'https://bilibili.test/99',
      supportsText: (t) => t.startsWith('https:'),
      promptText: (_) async {
        offers++;
        return true;
      },
      openText: (_) async {
        handled++;
      },
    );
    addTearDown(watcher.dispose);
    await watcher.check();
    await watcher.check();
    expect((offers, handled), (1, 1));
  });

  test('declining a clipboard URL never resolves or imports it', () async {
    final services = await testServices();
    addTearDown(services.close);
    var handled = 0;
    final watcher = ClipboardRoomWatcher(
      settings: services.store.settings,
      prompt: (_) async => RoomPromptChoice.dismiss,
      open: (_) async {},
      read: () async => 'https://media.example/list.m3u',
      supportsText: (_) => true,
      promptText: (_) async => false,
      openText: (_) async {
        handled++;
      },
    );
    addTearDown(watcher.dispose);
    await watcher.check();
    expect(handled, 0);
  });

  testWidgets('BR-135: clipboard link action picker uses AppModalDialog + DialogOptionRow with hairline dividers', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    await tester.runAsync(() async => currentStrings = await loadStrings());
    final openedExternal = <Uri>[];
    late BuildContext dialogContext;

    await tester.pumpWidget(
      MaterialApp(
        theme: const LiveTheme().light,
        home: Builder(
          builder: (context) {
            dialogContext = context;
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
      ),
    );
    await tester.pump();

    final intake = createTextInputIntake(
      services: services,
      context: dialogContext,
      openRoom: (_) async {},
      notify: (_) {},
      openExternal: (uri) async {
        openedExternal.add(uri);
        return true;
      },
    );
    addTearDown(intake.dispose);

    final pending = intake.submit('https://example.com/stream');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('text-input-actions')), findsOneWidget);
    expect(find.byType(AppModalDialog), findsOneWidget);
    expect(find.byType(DialogOptionRow), findsNWidgets(5));
    expect(find.byType(ListTile), findsNothing);
    // 4 hairline dividers between the 5 rows (plus AppModalDialog section dividers).
    final rowDividers = find.byWidgetPredicate((w) => w is Divider && w.key == null);
    expect(rowDividers, findsNWidgets(4));

    await tester.tap(find.byKey(const ValueKey('text-input-action-browser')));
    await tester.pumpAndSettle();
    expect(await pending, isTrue);
    expect(openedExternal, [Uri.parse('https://example.com/stream')]);

    // offerClipboardLink uses AppModalDialog with 12 px buttons too.
    final offered = offerClipboardLink(dialogContext);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clipboard-link-prompt')), findsOneWidget);
    expect(find.byType(AppModalDialog), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('clipboard-link-open')));
    await tester.pumpAndSettle();
    expect(await offered, isTrue);
  });
}
