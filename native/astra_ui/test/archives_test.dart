import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

const views = [
  "videoShelf",
  "douyuShelf",
  "huyaShelf",
  "replayShelf",
  "archiveWatch",
];
void main() {
  final matrix =
      jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final x in matrix.where((r) => views.contains(r['view']))) {
    testWidgets(x['key'], (t) async {
      t.view.physicalSize = Size(x['width'] * 1.0, x['height'] * 1.0);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final view = x['view'] as String, stage = x['stage'] as String;
      final collection = switch (view) {
        'videoShelf' => ArchiveCollection.videos,
        'huyaShelf' => ArchiveCollection.huya,
        'douyuShelf' => ArchiveCollection.douyu,
        _ => ArchiveCollection.replays,
      };
      final isVideo = view == 'videoShelf';
      final items = List.generate(
        12,
        (i) => ArchiveItem(
          id: 'archive-$i',
          title: '雪山之巅，徒步大本营完整版 $i',
          author: '山野阿澈',
          date: DateTime(2026, 11, 28 - i, 19, 30),
          duration: Duration(
            seconds: isVideo
                ? 192 + i * 43
                : i == 0
                ? 2700
                : 3681 + i * 112,
          ),
          category: i.isEven ? '旅行' : '生活',
          watched: !isVideo && i == 0
              ? const Duration(seconds: 1112)
              : Duration.zero,
          image: null,
        ),
      );
      final sites = <String, String>{
        'bilibili': '哔哩哔哩',
        'douyu': '斗鱼',
        'huya': '虎牙',
        'soop': 'SOOP',
        'chzzk': 'CHZZK',
        'douyin': '抖音',
        'kuaishou': '快手',
        'xiaohongshu': '小红书',
        'youtube': 'YouTube',
        'tiktok': 'TikTok',
      };
      final ordered = switch (collection) {
        ArchiveCollection.videos => [
          'bilibili',
          'huya',
          'douyu',
          'kuaishou',
          'douyin',
          'xiaohongshu',
          'youtube',
          'tiktok',
        ],
        ArchiveCollection.douyu => ['douyu'],
        ArchiveCollection.huya => ['huya'],
        _ => ['huya', 'douyu', 'bilibili', 'soop', 'chzzk'],
      };
      final child = view == 'archiveWatch'
          ? ArchivePlayback(
              items: items,
              video: const ColoredBox(color: Colors.black),
              onAction: (_) {},
              onEpisode: (_) {},
              onSeek: (_) {},
              onRate: (_) {},
              onQuality: (_) {},
              onLocal: (_) {},
              avatar: const CircleAvatar(),
              messages: const [],
              following: true,
              position: Duration(seconds: stage == 'seek' ? 1620 : 1112),
              phase: ArchivePhase.values.byName(stage),
            )
          : ArchiveShelf(
              collection: collection,
              items: items,
              sources: [
                for (final id in ordered)
                  (id: id, name: sites[id]!, image: null),
              ],
              onOpen: (_) {},
              onBack: () {},
              onRefresh: () {},
              onSource: (_) {},
              onCreator: (_) {},
              phase: ArchivePhase.values.byName(stage),
              today: DateTime(2026, 11, 28),
            );
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: x['dark'] ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(body: SafeArea(child: child)),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      if (stage == 'clean') {
        expect(find.byType(Slider), findsNothing);
        return;
      }
      final target = view == 'archiveWatch'
          ? switch (stage) {
              'error' => find.text('重试'),
              'loading' => find.text('正在缓冲回放'),
              'seek' => find.text('定位至 27:00 / 45:00'),
              _ => find.byType(Slider),
            }
          : switch (stage) {
              'error' => find.text('重试'),
              'empty' => find.text('清空筛选'),
              'loading' => find.text(isVideo ? '正在加载视频' : '正在加载回放'),
              _ => find.byType(TextField),
            };
      expect(
        t.getRect(target).center.dy,
        inInclusiveRange(0, t.view.physicalSize.height),
      );
    });
  }
  testWidgets('Double tap near replay start clamps rewind before seeking', (
    t,
  ) async {
    final seeks = <Duration>[];
    final item = ArchiveItem(
      id: 'one',
      title: '回放',
      author: '作者',
      date: DateTime(2026),
      duration: const Duration(seconds: 45),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArchivePlayback(
            items: [item],
            video: const SizedBox(),
            onAction: (_) {},
            onEpisode: (_) {},
            onSeek: seeks.add,
            onRate: (_) {},
            onQuality: (_) {},
            onLocal: (_) {},
            position: const Duration(seconds: 3),
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('后退 10 秒'));
    await t.tap(find.byTooltip('快进 10 秒'));
    expect(seeks, [Duration.zero, const Duration(seconds: 13)]);
  });
}
