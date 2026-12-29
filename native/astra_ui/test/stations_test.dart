import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  const sites = <List<String>>[
    ["bilibili", "哔哩哔哩", "雪山之巅，徒步大本营", "山野阿澈", "landscape", "live"],
    ["douyu", "斗鱼", "深夜窑炉 · 手作披萨", "小北的厨房", "landscape", "live"],
    ["huya", "虎牙", "潮声与海岸边的灯塔", "林间的风", "landscape", "live"],
    ["douyin", "抖音", "开着小蓝去旅行", "日落放映社", "portrait", "live"],
    ["kuaishou", "快手", "街角的音乐小馆", "耳朵电台", "portrait", "live"],
    ["cc", "网易 CC", "晚霞与古城的钟声", "小鹿在路上", "landscape", "live"],
    ["twitch", "Twitch", "住在海风里 · 岛屿日记", "阿海漫游记", "landscape", "live"],
    ["soop", "SOOP", "画一座彩色的小镇", "小陆画室", "landscape", "live"],
    ["yy", "YY", "北境的冬天，雪中木屋", "无声剧场", "landscape", "live"],
    ["acfun", "AcFun", "海边集市的晚餐", "七号厨房", "landscape", "live"],
    ["picarto", "Picarto", "云端之城 · 风景速写", "阿南的背包", "landscape", "live"],
    ["twitcasting", "TwitCasting", "一杯咖啡的时间", "半夏咖啡", "landscape", "live"],
    ["missevan", "猫耳 FM", "今夜电台 · 山风入梦", "阿澈电台", "voice", "live"],
    ["inke", "映客", "深夜厨房 · 火候刚好", "小北的厨房", "portrait", "local"],
    ["kilakila", "克拉克拉", "潮汐夜话", "海岸来信", "voice", "live"],
    ["xiaohongshu", "小红书", "遇见老街的蓝色小车", "日落放映社", "portrait", "guest"],
    ["niconico", "Niconico", "城市小馆的周五演出", "耳朵电台", "landscape", "live"],
    ["weibo", "微博直播", "古城日落慢直播", "小鹿在路上", "landscape", "local"],
    ["showroom", "SHOWROOM", "海上小屋的一天", "阿海漫游记", "landscape", "live"],
    ["chzzk", "CHZZK", "古镇散步 · 红窗与青瓦", "小陆画室", "landscape", "live"],
    ["kick", "Kick", "雪国小屋 · 冬日慢行", "无声剧场", "landscape", "live"],
    ["liveme", "LiveMe", "今晚一起吃海鲜", "七号厨房", "landscape", "local"],
    ["tiktok", "TikTok", "徒步穿越云端之城", "阿南的背包", "portrait", "guest"],
    ["youtube", "YouTube", "清晨的手冲咖啡", "半夏咖啡", "landscape", "live"],
    ["bigo", "BIGO LIVE", "雪线上的经幡", "山野阿澈", "portrait", "live"],
    ["pandalive", "PandaLive", "手作窑炉 · 慢火披萨", "小北的厨房", "landscape", "live"],
    ["fc2live", "FC2 Live", "沿着海岸到灯塔", "林间的风", "landscape", "live"],
    ["steambroadcast", "Steam 直播", "小蓝的自由驾驶之旅", "日落放映社", "landscape", "live"],
    ["jdlive", "京东直播", "探店 · 我的音乐角落", "耳朵电台", "portrait", "live"],
    ["kugoulive", "酷狗直播", "晚霞里的音乐会", "小鹿在路上", "landscape", "live"],
    ["baidulive", "百度直播", "岛屿观察 · 海上栈道", "阿海漫游记", "landscape", "live"],
    ["sixroom", "六间房", "小镇的午后时光", "小陆画室", "portrait", "live"],
    ["looklive", "LOOK 直播", "雪落木屋 · 冬日歌单", "无声剧场", "landscape", "live"],
    ["17live", "17LIVE", "海鲜宵夜开桌啦", "七号厨房", "portrait", "live"],
    ["iptv", "IPTV", "风光频道 · 云端之城", "本地频道", "landscape", "guide"],
  ];
  final rows = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final x in rows.where((r) => r['view'] == 'station63')) {
    testWidgets(x['key'], (t) async {
      t.view.physicalSize = Size(x['width'] * 1.0, x['height'] * 1.0);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final v = sites.firstWhere(
        (s) => s[0] == (x['key'] as String).split('--').first.substring(5),
      );
      final state = LiveState.values.byName(x['stage']);
      final tv = x['platform'] == 'tv';
      final actions = <RoomAction>[];
      final commands = <StationCommand>[];
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: x['dark'] ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(
            body: PlatformStation(
              name: v[1],
              title: v[2],
              presenter: v[3],
              shape: StationShape.values.byName(v[4]),
              channel: StationChannel.values.byName(v[5]),
              video: const ColoredBox(color: Colors.black),
              state: state,
              onAction: actions.add,
              onCommand: commands.add,
              onLocalMessage: (_) {},
              television: tv,
              following: true,
              canReplay: const [
                'bilibili',
                'huya',
                'douyu',
                'chzzk',
                'soop',
              ].contains(v[0]),
              clock: '12:28',
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      if (!tv && (state == LiveState.main || state == LiveState.full)) {
        final play = t.getRect(find.byTooltip('暂停'));
        final video = t.getRect(
          find
              .ancestor(of: find.byTooltip('暂停'), matching: find.byType(Stack))
              .first,
        );
        expect(video.bottom - play.bottom, inInclusiveRange(0.0, 8.0));
        if (state == LiveState.full)
          expect(
            play.top,
            greaterThan(t.getRect(find.byTooltip('锁定控制栏')).bottom),
          );
      }
      if (state == LiveState.error) {
        await t.tap(find.text('重试'));
        expect(actions, [RoomAction.retry]);
      } else if (state == LiveState.loading) {
        expect(find.textContaining('正在连接'), findsOneWidget);
        expect(find.byType(LiveControlBar), findsNothing);
      } else if (state == LiveState.main && !tv && v[5] == 'guide') {
        await t.tap(find.text('导入节目单'));
        expect(commands, [StationCommand.importGuide]);
      } else if (tv) {
        expect(find.text('暂停'), findsOneWidget);
      } else if (state == LiveState.full) {
        await t.tap(find.byTooltip('锁定控制栏'));
        await t.pumpAndSettle();
        expect(find.byType(LiveControlBar), findsNothing);
        expect(find.byTooltip('解锁'), findsOneWidget);
      } else {
        expect(find.byType(LocalMessageBar), findsOneWidget);
        expect(
          find.text('醒目留言'),
          v[5] == 'live' ? findsOneWidget : findsNothing,
        );
      }
    });
  }
}
