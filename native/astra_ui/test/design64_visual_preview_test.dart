import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

bool _fontsLoaded = false;

Future<void> _loadRealFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  final root = Directory.current.parent.parent.path;
  Future<void> load(String family, List<String> candidates) async {
    final loader = FontLoader(family);
    bool added = false;
    for (final rel in candidates) {
      final file = File('$root${Platform.pathSeparator}$rel');
      if (file.existsSync()) {
        final bytes = await file.readAsBytes();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        added = true;
        break;
      }
    }
    if (added) await loader.load();
  }

  await load('NotoSansSC', [
    'design/assets/NotoSansSC.ttf',
  ]);
  await load('MaterialIcons', [
    'design/assets/material.otf',
  ]);
  await load('packages/purelive_astra_ui/PureLiveMedia', [
    'native/astra_ui/assets/PureLiveMedia.ttf',
  ]);
  await load('PureLiveMedia', [
    'native/astra_ui/assets/PureLiveMedia.ttf',
  ]);
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  final outDir = Platform.environment['PURELIVE_PREVIEW_DIR'];
  if (outDir == null || outDir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) return;
    final dir = Directory(outDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}$filename');
    await file.writeAsBytes(data.buffer.asUint8List());
  });
}

Widget _sampleCover(Color a, Color b, String tag) => DecoratedBox(
  decoration: BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [a, b],
    ),
  ),
  child: Align(
    alignment: Alignment.bottomLeft,
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Text(
        tag,
        style: const TextStyle(
          color: Color(0xCCFFFFFF),
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  ),
);

Widget _sampleAvatar(Color color, String ch) => CircleAvatar(
  radius: 13,
  backgroundColor: color,
  child: Text(
    ch,
    style: const TextStyle(
      color: Colors.white,
      fontSize: 11,
      fontWeight: FontWeight.w700,
    ),
  ),
);

List<FollowRoom> _sampleRooms() => [
  FollowRoom(
    id: 'r1',
    title: '夜航阿尔卑斯 · 4K 航拍慢直播',
    host: '星尘航拍站',
    platform: '哔哩哔哩',
    lane: FollowLane.live,
    audience: '12.6万',
    elapsed: const Duration(hours: 2, minutes: 14),
    visibleCover: _sampleCover(const Color(0xFF1A3A6E), const Color(0xFF3E78C9), 'LIVE · 4K60'),
    visibleAvatar: _sampleAvatar(const Color(0xFF235BC6), '星'),
  ),
  FollowRoom(
    id: 'r2',
    title: '深夜爵士黑胶与雨声电台',
    host: 'VinylCafe',
    platform: '斗鱼',
    lane: FollowLane.live,
    audience: '4.8万',
    elapsed: const Duration(hours: 1, minutes: 35),
    visibleCover: _sampleCover(const Color(0xFF4A2545), const Color(0xFF914D76), 'Hi-Res Audio'),
    visibleAvatar: _sampleAvatar(const Color(0xFF7C3AED), 'V'),
  ),
  FollowRoom(
    id: 'r3',
    title: '环岛公路日落骑行第一视角',
    host: '山野阿澈',
    platform: '虎牙',
    lane: FollowLane.live,
    audience: '3.1万',
    elapsed: const Duration(minutes: 48),
    visibleCover: _sampleCover(const Color(0xFF8A3E24), const Color(0xFFDB7C48), '1080P60'),
    visibleAvatar: _sampleAvatar(const Color(0xFFD97706), '澈'),
  ),
  FollowRoom(
    id: 'r4',
    title: '独立游戏像素美术实时绘制',
    host: 'MochiPixels',
    platform: 'Twitch',
    lane: FollowLane.live,
    audience: '8,420',
    elapsed: const Duration(hours: 3, minutes: 8),
    visibleCover: _sampleCover(const Color(0xFF165B50), const Color(0xFF2FA38A), 'Art Stream'),
    visibleAvatar: _sampleAvatar(const Color(0xFF059669), 'M'),
  ),
  FollowRoom(
    id: 'r5',
    title: '昨晚演唱会高清录播回放',
    host: 'LiveArchive',
    platform: '哔哩哔哩',
    lane: FollowLane.recorded,
    audience: '1.9万',
    visibleCover: _sampleCover(const Color(0xFF2C3E50), const Color(0xFF4CA1AF), '录播'),
    visibleAvatar: _sampleAvatar(const Color(0xFF0284C7), 'L'),
  ),
  FollowRoom(
    id: 'r6',
    title: '下周三晚八点见',
    host: '小悦的厨房',
    platform: '抖音',
    lane: FollowLane.offline,
  ),
];

void main() {
  testWidgets('Render PureLive 6.4 visual audit scenes (Light/OLED/320dp/Drawer/Room/Settings)', (tester) async {
    await tester.runAsync(_loadRealFonts);
    final rooms = _sampleRooms();

    Future<void> pumpScene(
      String name,
      Size size,
      Widget child, {
      Brightness brightness = Brightness.light,
      bool oled = false,
      double textScale = 1.0,
      Future<void> Function()? afterPump,
    }) async {
      final key = GlobalKey();
      tester.view.physicalSize = size * 2.0;
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final theme = AstraTheme.build(
        brightness: brightness,
        oled: oled,
        fontFamily: 'NotoSansSC',
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            builder: (ctx, c) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: TextScaler.linear(textScale),
              ),
              child: InteractionConfig64(
                data: const InteractionConfigData64(),
                child: FeedbackIslandHost64(child: c!),
              ),
            ),
            home: child,
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (afterPump != null) {
        await afterPump();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull, reason: 'Exception in $name');
      await _capture(tester, key, name);
    }

    Widget buildFollowingShell() => AstraHomeShell(
      index: 0,
      onSelect: (_) {},
      body: (ctx, bulk) => FollowingView(
        rooms: rooms,
        onSearch: () {},
        onOpen: (_) {},
        onRefresh: () {},
        onMenu: () {},
        onTags: (_, {required remove}) async => true,
        onBulkChanged: bulk,
        style: const AstraCardStyle(radius: 16),
      ),
    );

    await pumpScene('01_following_light_393.png', const Size(393, 852), buildFollowingShell());
    await pumpScene('02_following_oled_393.png', const Size(393, 852), buildFollowingShell(), brightness: Brightness.dark, oled: true);
    await pumpScene('03_following_narrow_320_135.png', const Size(320, 680), buildFollowingShell(), textScale: 1.35);

    // Drawer over Following
    await pumpScene(
      '04_side_drawer_light_393.png',
      const Size(393, 852),
      Builder(
        builder: (ctx) => AstraHomeShell(
          index: 0,
          onSelect: (_) {},
          body: (c, bulk) => FollowingView(
            rooms: rooms,
            onSearch: () {},
            onOpen: (_) {},
            onRefresh: () {},
            onTags: (_, {required remove}) async => true,
            onMenu: () {
              PanelHost64.open<void>(
                c,
                mode: PanelMode64.navigation,
                left: true,
                width: 304,
                label: '关闭菜单',
                builder: (sheet) => AstraHomeMenu(
                  settings: () => Navigator.pop(sheet),
                  dismiss: () => Navigator.pop(sheet),
                  actions: {
                    HomeCommand.history: () {},
                    HomeCommand.link: () {},
                    HomeCommand.search: () {},
                    HomeCommand.tools: () {},
                    HomeCommand.wall: () {},
                    HomeCommand.popular: () {},
                    HomeCommand.replay: () {},
                    HomeCommand.file: () {},
                    HomeCommand.follow: () {},
                    HomeCommand.unfollow: () {},
                    HomeCommand.export: () {},
                    HomeCommand.data: () {},
                  },
                ),
              );
            },
            onBulkChanged: bulk,
            style: const AstraCardStyle(radius: 16),
          ),
        ),
      ),
      afterPump: () async {
        await tester.tap(find.byTooltip('菜单'));
      },
    );

    // Portrait Live Room 6.4
    await pumpScene(
      '05_portrait_room_light_393.png',
      const Size(393, 852),
      PortraitRoom64(
        title: '夜航阿尔卑斯 · 4K 航拍慢直播',
        host: '星尘航拍站 · 哔哩哔哩',
        avatar: _sampleAvatar(const Color(0xFF235BC6), '星'),
        following: true,
        quality: '原画',
        line: '线路1',
        video: _sampleCover(const Color(0xFF0E1D36), const Color(0xFF254D85), ''),
        onBack: () {},
        onMore: () {},
        actions: {
          'follow': () {},
          'play': () {},
          'full': () {},
          'dan': () {},
          'tune': () {},
          'quality': () {},
          'line': () {},
          'listen': () {},
          'pip': () {},
          'reload': () {},
        },
        discussion: LiveDiscussionPanel(
          messagesLabel: '弹幕',
          onMessages: () {},
          onHighlights: () {},
          count: 3,
          settings: DiscussionAction('弹幕设置', const Icon(AstraIcons.tune), () {}),
          actions: [
            DiscussionAction('本场历史', const Icon(AstraIcons.recent), () {}),
          ],
          messages: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            children: const [
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('星河漫游：这个雪山夜景画质太清晰了！', style: TextStyle(fontSize: 14)),
              ),
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('阿澈：6.4 的顶部和底栏间距看着舒服多了', style: TextStyle(fontSize: 14)),
              ),
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('本地 · 我：测试 6.4 竖屏六分区自定义布局', style: TextStyle(fontSize: 14, color: Color(0xFF235BC6))),
              ),
            ],
          ),
          composer: LocalMessageBar(onSend: (_) {}),
        ),
      ),
    );

    // Settings Index Light & Dark
    Widget buildSettings(Brightness brightness) {
      final dark = brightness == Brightness.dark;
      final tokens = PureLiveTokens64.resolve(brightness: brightness);
      return Scaffold(
        backgroundColor: tokens.canvas,
        appBar: AppBar(title: const Text('设置')),
        body: AstraSettingsIndex(
          controller: ScrollController(),
          rail: false,
          groups: {
            '界面与外观': [
              AstraSettingsDestination(
                title: '外观与主题',
                icon: Icons.palette_outlined,
                iconColor: dark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
                value: dark ? '深色' : '浅色',
                summary: const ['主题颜色', '材质质感', '动效与字体'],
                onOpen: () {},
              ),
              AstraSettingsDestination(
                title: '导航与布局',
                icon: Icons.dashboard_outlined,
                iconColor: dark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488),
                value: '均衡',
                summary: const ['工作区密度', '左手模式', '首页菜单'],
                onOpen: () {},
              ),
            ],
            '播放与互动': [
              AstraSettingsDestination(
                title: '播放与解码',
                icon: Icons.play_circle_outline,
                iconColor: dark ? const Color(0xFF60A5FA) : const Color(0xFF235BC6),
                value: '原画',
                summary: const ['画质', '画面比例', '播放器内核'],
                onOpen: () {},
              ),
              AstraSettingsDestination(
                title: '弹幕设置',
                icon: AstraIcons.danActive,
                iconColor: dark ? const Color(0xFFC084FC) : const Color(0xFF7C3AED),
                value: '已开启',
                summary: const ['弹幕样式', '实时字幕与翻译'],
                onOpen: () {},
              ),
              AstraSettingsDestination(
                title: '录制与通知',
                icon: AstraIcons.rec,
                iconColor: dark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
                summary: const ['录制目录', '开播提醒'],
                onOpen: () {},
              ),
            ],
            '平台与来源': [
              AstraSettingsDestination(
                title: '账号与隐私',
                icon: Icons.manage_accounts_outlined,
                iconColor: dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
                value: '未登录',
                summary: const ['平台账号', '本地观看记录'],
                onOpen: () {},
              ),
              AstraSettingsDestination(
                title: '平台与刷新',
                icon: Icons.public,
                iconColor: dark ? const Color(0xFF34D399) : const Color(0xFF059669),
                value: '自动选择',
                summary: const ['平台显示与排序', '关注分页与刷新'],
                onOpen: () {},
              ),
            ],
          },
        ),
      );
    }

    await pumpScene('06_settings_light_393.png', const Size(393, 852), buildSettings(Brightness.light));
    await pumpScene('07_settings_dark_393.png', const Size(393, 852), buildSettings(Brightness.dark), brightness: Brightness.dark);
  });
}
