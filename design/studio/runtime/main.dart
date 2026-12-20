// Snapshot host. Only bundled fixture data is used. No access to OS accounts or live services.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
part 'fixtures.dart';

const platforms = ['哔哩哔哩', '斗鱼', '虎牙', '抖音', '快手'];
late final List<ReleaseEntry> releases;
late final AssetImage sampleBrand;
late final Set<String> bundledAssets;
AssetImage sampleMark(String name)=>name=='app'?sampleBrand:AssetImage('samples/mark_$name.webp');
AssetImage? sampleReaction(String name) {
  final path='samples/reaction_'+name+'.webp';
  return bundledAssets.contains(path)?AssetImage(path):null;
}
const sampleBackups = [
  BackupRecord('a', '周末看播', '11 月 27 日 · 268 KB'),
  BackupRecord('b', '我的关注', '11 月 26 日 · 32 KB', followingOnly: true),
  BackupRecord('c', '出发前备份', '11 月 24 日 · 246 KB'),
  BackupRecord('d', '旧手机关注', '11 月 22 日 · 29 KB', followingOnly: true),
];
const games = [
  '英雄联盟',
  '王者荣耀',
  '无畏契约',
  '原神',
  'CS2',
  '户外',
  '音乐',
  '舞蹈',
  '美食',
  '旅行',
  '我的世界',
  '主机游戏',
];
AssetImage image(String id) => AssetImage('samples/$id.jpg');
AssetImage cover(int i) => image(shows[i % shows.length][0]);
AssetImage avatar(int i) => image('avatar_' + ((i + 6) % 11).toString());
final rooms = List.generate(23, (i) {
  final x = shows[i % shows.length];
  return FollowRoom(
    id: 'room-$i',
    title: x[1],
    host: x[2],
    platform: platforms[i % 4],
    lane: i < 12
        ? FollowLane.live
        : i < 15
        ? FollowLane.recorded
        : FollowLane.offline,
    cover: cover(i),
    avatar: avatar(i),
    audience: x[3],
    elapsed: Duration(hours: i + 1, minutes: 17, seconds: 22),
  );
});
final areas = List.generate(
  games.length,
  (i) => LiveArea(
    id: 'area-$i',
    name: games[i],
    mark: '分区',
    platform: platforms.first,
    cover: cover(i),
  ),
);
final hits = List.generate(
  shows.length,
  (i) => SearchHit(
    id: 'r$i',
    title: shows[i][1],
    host: shows[i][2],
    platform: platforms[i % 4],
    live: i != 8,
    avatar: avatar(i),
    thumbnail: cover(i),
    tags: [
      if ([0, 2, 3, 5, 6, 8, 10].contains(i)) '旅行',
    ],
  ),
);
const chat = [
  '夜航：上次去一直在下雨',
  '蓝莓汽水：今天的天气真好',
  '小北：刚进来，第一眼以为是照片',
  '雪川：太美了',
  '向远方：声画同步了',
  '林间小路：主播辛苦了',
  '小夏：好想去旅行',
  '星光：下一站去哪里？',
  '泡泡：声音很清楚',
];

class _StudioMirrorScreen extends StatefulWidget {
  const _StudioMirrorScreen({super.key,required this.frame,required this.android});
  final Widget frame;
  final bool android;
  @override
  State<_StudioMirrorScreen> createState() => _StudioMirrorState();
}

class _StudioMirrorState extends State<_StudioMirrorScreen> {
  Timer? ticker;
  bool ended=false;
  String message='';
  void record() {
    if (ticker != null) {
      ticker!.cancel();
      setState(() {ticker=null;message='镜像录像已保存至录制中心 · 预览';});
      return;
    }
    setState(() {
      message='';
      ticker=Timer.periodic(const Duration(seconds:1),(tick) {
        if (tick.tick >= 600) {record();return;}
        setState(() {});
      });
    });
  }
  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    if (ended) return Center(child: TextButton(
      onPressed: () => setState(() {ended=false;message='';}),
      child: const Text('已停止接收 · 重新预览'),
    ));
    final seconds=ticker?.tick ?? 0;
    final time=(seconds~/60).toString().padLeft(2,'0')+':'+(seconds%60).toString().padLeft(2,'0');
    return IncomingMirror(
      source:'客厅电视',frame:widget.frame,localTools:true,note:message,
      snapshotLabel:widget.android?'截图存相册':'镜像截图',
      onSnapshot:() => setState(() => message='镜像截图已保存 · 预览'),
      movieLabel:ticker==null?null:ClientWords.of(context,'无声录像 · {time}',args:{'time':time}),
      elapsedLabel:ticker==null?null:time,
      onMovie:record,
      onStop:() async {
        ticker?.cancel();
        setState(() {ticker=null;ended=true;});
      },
    );
  }
}

class CanvasSample extends StatelessWidget {
  const CanvasSample(this.info, {super.key});
  final Map info;
  @override
  Widget build(BuildContext context) {
    final stage = info['stage'] as String,
        profile = (info['key'] as String).split('--')[1];
    final dark = info['dark'] as bool,
        w = (info['width'] as num).toDouble(),
        h = (info['height'] as num).toDouble();
    final platform = switch (profile) {
      'mac' => TargetPlatform.macOS,
      'ipad' || 'ios' || 'iosland' => TargetPlatform.iOS,
      'linux' => TargetPlatform.linux,
      'windows' || 'miniwin' => TargetPlatform.windows,
      _ => TargetPlatform.android,
    };
    final size = Size(w, h);
    final empty = stage == 'empty', bulk = stage == 'batch';
    final phase = switch (stage) {
      'error' => FollowPhase.error,
      'loading' => FollowPhase.loading,
      _ => FollowPhase.ready,
    };
    Widget follow([Widget? dock]) => AstraHomeShell(
      index: 0,
      onSelect: (_) {},
      selecting: bulk,
      body: (_, changed) => FollowingView(
        rooms: empty ? const [] : rooms,
        dockedPlayer: dock,
        phase: phase,
        initialLane: stage == 'offline' ? FollowLane.offline : FollowLane.live,
        initialSelection: bulk ? const {'room-0', 'room-3'} : const {},
        onSearch: () {},
        onOpen: (_) {},
        onRefresh: () {},
        onMenu: w < 600 ? () {} : null,
        onBulkChanged: changed,
        onTags: (ids, {required bool remove}) async => true,
        showElapsed: stage == 'time',
        scrollHost: stage == 'marquee',
      ),
    );
    Widget page(Widget widget) => Scaffold(body: SafeArea(child: widget));
    Widget inside(int index, Widget widget) => w >= 900
        ? AstraHomeShell(index: index, onSelect: (_) {}, body: (_, _) => widget)
        : page(widget);
    Widget roomFrame(int i) => SizedBox.expand(
      child: Image(image: cover(i), fit: BoxFit.cover),
    );
    Widget screen;
    switch (info['view']) {
      case null:
        screen = stage == 'splash' ? const AstraLaunchView() : follow();
        break;
      case 'popular':
      case 'savedAreas':
      case 'areas':
      case 'areaRooms':
        final view = BrowseView.values.byName(info['view'] as String),
            deep =
                view == BrowseView.areaRooms || view == BrowseView.savedAreas;
        screen = AstraHomeShell(
          index: view == BrowseView.popular ? 1 : 2,
          selecting: deep,
          onSelect: (_) {},
          body: (_, changed) => BrowsePanel(
            view: view,
            phase: phase,
            platforms: platforms,
            platform: platforms.first,
            choosePlatform: (_) {},
            onBack: () {},
            onFind: () {},
            onRefresh: () {},
            onSaved: () {},
            onMenu: () {},
            onBookmark: () {},
            onOrder: (_) {},
            onCategory: (_) {},
            categories: const ['网游', '手游', '单机游戏', '娱乐', '生活'],
            category: '网游',
            area: areas.first,
            areas: empty ? const [] : areas,
            rooms: empty ? const [] : rooms.take(12).toList(),
            onSelection: (active) => changed(active || deep),
            onOpenRoom: (_) {},
            onOpenArea: (_) {},
            updateSelection: (keys, {required bool removing}) async => true,
          ),
        );
        break;
      case 'live':
        final state = stage == 'super'
            ? LiveState.highlighted
            : LiveState.values.byName(stage);
        screen = page(
          LiveRoomSurface(
            state: state,
            title: shows[0][1],
            host: shows[0][2],
            onLocalMessage: (_) {},
            onAction: (_) {},
            avatar: CircleAvatar(backgroundImage: avatar(0)),
            video: roomFrame(stage == 'vertical' ? 3 : 0),
            quality: '原画1080P60',
            line: '线路 1',
            indicators: const Text(
              '12:28  1.8 MB/s',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            danmaku: const Align(
              alignment: Alignment(.4, -.48),
              child: Text(
                '山顶的风景真好',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  shadows: [Shadow(blurRadius: 4)],
                ),
              ),
            ),
            messages: state == LiveState.loading
                ? const []
                : [
                    for (final line in chat)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(line),
                      ),
                  ],
            highlights: const [Text('林间的风   感谢带我们看雪山'), Text('海盐   一路平安')],
            dockedPage: (mini) => follow(mini),
          ),
        );
        break;
      case 'multi':
        final matrix = ViewingSelection(
          slots: ['a', stage == 'add' ? null : 'b', 'c', 'd'],
          active: stage == 'add' ? 1 : 0,
          layout: switch (stage) {
            'duo' => MatrixLayout.duo,
            'overlay' => MatrixLayout.overlay,
            _ => MatrixLayout.grid,
          },
          full: stage == 'full',
        );
        screen = page(
          MultiRoomPanel(
            value: matrix,
            onChange: (_) {},
            video: (id, audible) => roomFrame(id.codeUnitAt(0) - 97),
            sources: const {
              '关注': ['a', 'b', 'c', 'd', 'e'],
              '历史记录': ['a', 'c'],
              '热门': ['e'],
            },
            catalogue: [
              for (var i = 0; i < 5; i++)
                Channel(String.fromCharCode(97 + i), shows[i][2], shows[i][1]),
            ],
            onBack: () {},
            onSettings: () {},
          ),
        );
        break;
      case 'find':
        screen = inside(
          4,
          AstraSearchPanel(
            hits: hits,
            platforms: platforms,
            watched: hits,
            following: const {'r0'},
            phase: SearchPhase.values.byName(stage),
            query: stage == 'main' || stage == 'recent' ? '' : '旅行',
            recents: const ['山野阿澈', '手作披萨', '旅行'],
            onBack: () {},
            onVisit: (_) {},
            onHistory: () {},
            onFollow: (_, _) {},
            onRecent: (_) {},
            onOpenRoom: (_) {},
          ),
        );
        break;
      case 'options':
        screen = inside(
          6,
          AstraSettingsPanel(
            entries: entries(profile),
            query: stage == 'results' ? '弹幕' : '',
            accountLabel: '未登录',
            onOpen: (_) {},
            onBack: () {},
            onToggle: (_, _) {},
            onNumber: (_, _) {},
            onTheme: (_) {},
            toggles: const {
              'setting.pure_black': false,
              'setting.liquid_glass': true,
              'setting.dynamic_color': true,
              'setting.page_scroll_top': true,
            },
            numbers: const {
              'setting.text_scale': 100,
              'setting.cross_spacing': 8,
              'setting.main_spacing': 8,
            },
            values: const {
              'setting.ui_mode': '自动',
              'setting.app_font': '系统默认',
              'setting.language': '简体中文',
              'setting.theme_color': '海蓝',
            },
            position: stage.startsWith('scroll')
                ? (stage == 'scroll1' && profile == 'land' ? 0.5 : 1)
                : 0,
          ),
        );
        break;
      case 'myData':
      case 'oldSignIn':
      case 'oldAccount':
        screen = page(
          LegacyAccountPanel(
            origin: switch (info['view']) {
              'myData' => AccountBookmark.mine,
              'oldSignIn' => AccountBookmark.signIn,
              _ => AccountBookmark.manage,
            },
            onOpen: (_) {},
            onBack: () {},
          ),
        );
        break;
      case 'importList':
        screen = page(
          FollowImportPanel(
            source: '我的关注.json',
            entries: [
              for (int i = 0; i < 12; i++)
                FollowCandidate(
                  key: 'line-$i',
                  room: rooms[i],
                  number: (32001 + i).toString(),
                  selected: true,
                  status: switch (i) {
                    2 => FollowCandidateStatus.existing,
                    4 => FollowCandidateStatus.duplicate,
                    6 => FollowCandidateStatus.unknown,
                    10 => FollowCandidateStatus.failed,
                    _ => FollowCandidateStatus.ready,
                  },
                ),
            ],
            showTail: stage == 'scroll1',
            onBack: () {},
            onEdit: () {},
            onResolve: (_) {},
            onCommit: (_) async => true,
          ),
        );
        break;

      case 'danmuPreferences':
        screen = page(
          DanmakuPreferences(
            onBack: () {},
            onUpdate: (_) {},
            onOpen: (_) {},
            section: stage == 'scroll1'
                ? 1
                : stage == 'scroll2'
                ? 2
                : 0,
          ),
        );
        break;
      case 'shieldEditor':
        screen = page(
          ShieldEditor(
            onBack: () {},
            onManage: (_) {},
            onUpdate: (_, _) {},
            keywords: const ['签到', '打卡'],
            revealLevels: stage == 'scroll1',
          ),
        );
        break;
      case 'platformOrder':
        final providers = <PlatformOption>[
          (
            id: 'bilibili',
            name: '哔哩哔哩',
            icon: const AssetImage('samples/mark_bilibili.webp'),
          ),
          (
            id: 'douyu',
            name: '斗鱼',
            icon: const AssetImage('samples/mark_douyu.webp'),
          ),
          (
            id: 'huya',
            name: '虎牙',
            icon: const AssetImage('samples/mark_huya.webp'),
          ),
          (
            id: 'douyin',
            name: '抖音',
            icon: const AssetImage('samples/mark_douyin.webp'),
          ),
          (
            id: 'kuaishou',
            name: '快手',
            icon: const AssetImage('samples/mark_kuaishou.webp'),
          ),
          (
            id: 'cc',
            name: '网易 CC',
            icon: const AssetImage('samples/mark_cc.webp'),
          ),
          (
            id: 'twitch',
            name: 'Twitch',
            icon: const AssetImage('samples/mark_twitch.webp'),
          ),
          (
            id: 'soop',
            name: 'SOOP',
            icon: const AssetImage('samples/mark_soop.webp'),
          ),
          (
            id: 'yy',
            name: 'YY',
            icon: const AssetImage('samples/mark_yy.webp'),
          ),
          (
            id: 'acfun',
            name: 'AcFun',
            icon: const AssetImage('samples/mark_acfun.webp'),
          ),
          (
            id: 'picarto',
            name: 'Picarto',
            icon: const AssetImage('samples/mark_picarto.webp'),
          ),
          (
            id: 'twitcasting',
            name: 'TwitCasting',
            icon: const AssetImage('samples/mark_twitcasting.webp'),
          ),
          (
            id: 'missevan',
            name: '猫耳 FM',
            icon: const AssetImage('samples/mark_missevan.webp'),
          ),
          (
            id: 'inke',
            name: '映客',
            icon: const AssetImage('samples/mark_inke.webp'),
          ),
          (
            id: 'kilakila',
            name: '克拉克拉',
            icon: const AssetImage('samples/mark_kilakila.webp'),
          ),
          (
            id: 'xiaohongshu',
            name: '小红书',
            icon: const AssetImage('samples/mark_xiaohongshu.webp'),
          ),
          (
            id: 'niconico',
            name: 'Niconico',
            icon: const AssetImage('samples/mark_niconico.webp'),
          ),
          (
            id: 'weibo',
            name: '微博',
            icon: const AssetImage('samples/mark_weibo.webp'),
          ),
          (
            id: 'showroom',
            name: 'SHOWROOM',
            icon: const AssetImage('samples/mark_showroom.webp'),
          ),
          (
            id: 'chzzk',
            name: 'CHZZK',
            icon: const AssetImage('samples/mark_chzzk.webp'),
          ),
          (
            id: 'kick',
            name: 'Kick',
            icon: const AssetImage('samples/mark_kick.webp'),
          ),
          (
            id: 'liveme',
            name: 'LiveMe',
            icon: const AssetImage('samples/mark_liveme.webp'),
          ),
          (
            id: 'tiktok',
            name: 'TikTok',
            icon: const AssetImage('samples/mark_tiktok.webp'),
          ),
          (
            id: 'youtube',
            name: 'YouTube',
            icon: const AssetImage('samples/mark_youtube.webp'),
          ),
          (
            id: 'bigo',
            name: 'BIGO LIVE',
            icon: const AssetImage('samples/mark_bigo.webp'),
          ),
          (
            id: 'pandalive',
            name: 'PandaLive',
            icon: const AssetImage('samples/mark_pandalive.webp'),
          ),
          (
            id: 'fc2live',
            name: 'FC2 Live',
            icon: const AssetImage('samples/mark_fc2live.webp'),
          ),
          (
            id: 'steambroadcast',
            name: 'Steam 直播',
            icon: const AssetImage('samples/mark_steambroadcast.webp'),
          ),
          (
            id: 'jdlive',
            name: '京东直播',
            icon: const AssetImage('samples/mark_jdlive.webp'),
          ),
          (
            id: 'kugoulive',
            name: '酷狗直播',
            icon: const AssetImage('samples/mark_kugoulive.webp'),
          ),
          (
            id: 'baidulive',
            name: '百度直播',
            icon: const AssetImage('samples/mark_baidulive.webp'),
          ),
          (
            id: 'sixroom',
            name: '六间房',
            icon: const AssetImage('samples/mark_sixroom.webp'),
          ),
          (
            id: 'looklive',
            name: 'LOOK 直播',
            icon: const AssetImage('samples/mark_looklive.webp'),
          ),
          (
            id: '17live',
            name: '17LIVE',
            icon: const AssetImage('samples/mark_17live.webp'),
          ),
          (
            id: 'iptv',
            name: 'IPTV',
            icon: const AssetImage('samples/mark_iptv.webp'),
          ),
        ];
        screen = page(
          PlatformOrderPanel(
            onBack: () {},
            onUpdate: (_, _) {},
            sites: providers,
            visible: providers.take(34).map((e) => e.id).toList(),
            preferred: providers.first.id,
            section: stage == 'scroll1'
                ? 1
                : stage == 'scroll2'
                ? 2
                : 0,
          ),
        );
        break;
      case 'platformCenter':
        screen = page(
          PlatformHub(
            onBack: () {},
            onOpen: (_) {},
            logos: {
              for (final p in LoginProvider.values)
                p: AssetImage('samples/mark_${p.id}.webp'),
            },
            section: int.tryParse(stage.replaceFirst('scroll', '')) ?? 0,
          ),
        );
        break;
      case 'biliScan':
      case 'biliWebsite':
        screen = page(
          BiliLoginChoice(
            onBack: () {},
            expired: stage == 'error',
            fromWeb: info['view'] == 'biliWebsite',
            logo: const AssetImage('samples/mark_bilibili.webp'),
          ),
        );
        break;
      case 'linkBox':
        screen = page(
          RoomLinkTools(onBack: () {}, onOpen: (_) {}, onTool: (_) {}),
        );
        break;
      case 'platformHuyaCookie':
      case 'platformDouyuAccountCookie':
      case 'platformDouyinCookie':
      case 'platformTwitchCookie':
      case 'platformYyCookie':
      case 'platformSoop':
      case 'platformDouyuCookie':
      case 'platformKuaishouCookie':
        final provider = LoginProvider.fromPage(info['view'] as String);
        screen = page(
          PlatformAccountView(
            provider: provider,
            onBack: () {},
            logo: AssetImage('samples/mark_${provider.id}.webp'),
            invalid: stage == 'error',
            showRenewal: stage == 'scroll1',
          ),
        );
        break;

      case 'videoShelf':
      case 'douyuShelf':
      case 'huyaShelf':
      case 'replayShelf':
      case 'archiveWatch':
        final view = info['view'] as String;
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
            title: shows[i][1],
            author: shows[i][2],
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
            image: cover(i),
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
                video: Image(image: cover(0), fit: BoxFit.cover),
                onAction: (_) {},
                onEpisode: (_) {},
                onSeek: (_) {},
                onRate: (_) {},
                onQuality: (_) {},
                onLocal: (_) {},
                avatar: CircleAvatar(backgroundImage: avatar(0)),
                messages: [for (final line in chat) Text(line)],
                following: true,
                position: Duration(seconds: stage == 'seek' ? 1620 : 1112),
                phase: ArchivePhase.values.byName(stage),
              )
            : ArchiveShelf(
                collection: collection,
                items: items,
                sources: [
                  for (final id in ordered)
                    (
                      id: id,
                      name: sites[id]!,
                      image: AssetImage('samples/mark_$id.webp'),
                    ),
                ],
                onOpen: (_) {},
                onBack: () {},
                onRefresh: () {},
                onSource: (_) {},
                onCreator: (_) {},
                phase: ArchivePhase.values.byName(stage),
                today: DateTime(2026, 11, 28),
              );
        screen = page(child);
        break;

      case 'station63':
        const sites = <List<String>>[
          [
            "bilibili",
            "哔哩哔哩",
            "雪山之巅，徒步大本营",
            "山野阿澈",
            "山顶的风景真好",
            "云都在脚下了",
            "landscape",
            "live",
          ],
          [
            "douyu",
            "斗鱼",
            "深夜窑炉 · 手作披萨",
            "小北的厨房",
            "刚出炉的边好脆",
            "想看揉面的过程",
            "landscape",
            "live",
          ],
          [
            "huya",
            "虎牙",
            "潮声与海岸边的灯塔",
            "林间的风",
            "听见海浪了",
            "沿着海岸一直走",
            "landscape",
            "live",
          ],
          [
            "douyin",
            "抖音",
            "开着小蓝去旅行",
            "日落放映社",
            "这条街太有电影感",
            "蓝色车身好漂亮",
            "portrait",
            "live",
          ],
          [
            "kuaishou",
            "快手",
            "街角的音乐小馆",
            "耳朵电台",
            "下一首是什么",
            "门口的座位不错",
            "portrait",
            "live",
          ],
          [
            "cc",
            "网易 CC",
            "晚霞与古城的钟声",
            "小鹿在路上",
            "天空变橙色了",
            "听到了远处的钟声",
            "landscape",
            "live",
          ],
          [
            "twitch",
            "Twitch",
            "住在海风里 · 岛屿日记",
            "阿海漫游记",
            "海水好清澈",
            "这个机位很舒服",
            "landscape",
            "live",
          ],
          [
            "soop",
            "SOOP",
            "画一座彩色的小镇",
            "小陆画室",
            "红色窗台好看",
            "想看最后的成稿",
            "landscape",
            "live",
          ],
          [
            "yy",
            "YY",
            "北境的冬天，雪中木屋",
            "无声剧场",
            "下雪了",
            "屋里应该很暖和",
            "landscape",
            "live",
          ],
          [
            "acfun",
            "AcFun",
            "海边集市的晚餐",
            "七号厨房",
            "今天吃什么",
            "夏天就要配柠檬",
            "landscape",
            "live",
          ],
          [
            "picarto",
            "Picarto",
            "云端之城 · 风景速写",
            "阿南的背包",
            "这片绿色好有层次",
            "想学画远山",
            "landscape",
            "live",
          ],
          [
            "twitcasting",
            "TwitCasting",
            "一杯咖啡的时间",
            "半夏咖啡",
            "窗边有阳光",
            "今天用什么豆子",
            "landscape",
            "live",
          ],
          [
            "missevan",
            "猫耳 FM",
            "今夜电台 · 山风入梦",
            "阿澈电台",
            "耳机准备好了",
            "晚上好",
            "voice",
            "live",
          ],
          ["inke", "映客", "深夜厨房 · 火候刚好", "小北的厨房", "", "", "portrait", "local"],
          [
            "kilakila",
            "克拉克拉",
            "潮汐夜话",
            "海岸来信",
            "这一段真好听",
            "安静听你说",
            "voice",
            "live",
          ],
          [
            "xiaohongshu",
            "小红书",
            "遇见老街的蓝色小车",
            "日落放映社",
            "",
            "",
            "portrait",
            "guest",
          ],
          [
            "niconico",
            "Niconico",
            "城市小馆的周五演出",
            "耳朵电台",
            "坐等开场",
            "来了来了",
            "landscape",
            "live",
          ],
          ["weibo", "微博直播", "古城日落慢直播", "小鹿在路上", "", "", "landscape", "local"],
          [
            "showroom",
            "SHOWROOM",
            "海上小屋的一天",
            "阿海漫游记",
            "今天很安静",
            "海的颜色真好看",
            "landscape",
            "live",
          ],
          [
            "chzzk",
            "CHZZK",
            "古镇散步 · 红窗与青瓦",
            "小陆画室",
            "这栋房子有故事",
            "喜欢屋檐的线条",
            "landscape",
            "live",
          ],
          [
            "kick",
            "Kick",
            "雪国小屋 · 冬日慢行",
            "无声剧场",
            "这里好安静",
            "窗外一直在下雪",
            "landscape",
            "live",
          ],
          ["liveme", "LiveMe", "今晚一起吃海鲜", "七号厨房", "", "", "landscape", "local"],
          [
            "tiktok",
            "TikTok",
            "徒步穿越云端之城",
            "阿南的背包",
            "",
            "",
            "portrait",
            "guest",
          ],
          [
            "youtube",
            "YouTube",
            "清晨的手冲咖啡",
            "半夏咖啡",
            "闻到香气了",
            "喜欢这里的木桌",
            "landscape",
            "live",
          ],
          [
            "bigo",
            "BIGO LIVE",
            "雪线上的经幡",
            "山野阿澈",
            "风吹起来了",
            "天空好蓝",
            "portrait",
            "live",
          ],
          [
            "pandalive",
            "PandaLive",
            "手作窑炉 · 慢火披萨",
            "小北的厨房",
            "再烤一分钟",
            "芝士融化了",
            "landscape",
            "live",
          ],
          [
            "fc2live",
            "FC2 Live",
            "沿着海岸到灯塔",
            "林间的风",
            "水面在发光",
            "远处是灯塔吗",
            "landscape",
            "live",
          ],
          [
            "steambroadcast",
            "Steam 直播",
            "小蓝的自由驾驶之旅",
            "日落放映社",
            "这车颜色好看",
            "下一站去哪里",
            "landscape",
            "live",
          ],
          [
            "jdlive",
            "京东直播",
            "探店 · 我的音乐角落",
            "耳朵电台",
            "音响摆在哪里",
            "墙上的装饰真好看",
            "portrait",
            "live",
          ],
          [
            "kugoulive",
            "酷狗直播",
            "晚霞里的音乐会",
            "小鹿在路上",
            "歌声配上了晚霞",
            "再来一首",
            "landscape",
            "live",
          ],
          [
            "baidulive",
            "百度直播",
            "岛屿观察 · 海上栈道",
            "阿海漫游记",
            "栈道通向哪里",
            "蓝色的海真漂亮",
            "landscape",
            "live",
          ],
          [
            "sixroom",
            "六间房",
            "小镇的午后时光",
            "小陆画室",
            "窗台的颜色好暖",
            "午后阳光正好",
            "portrait",
            "live",
          ],
          [
            "looklive",
            "LOOK 直播",
            "雪落木屋 · 冬日歌单",
            "无声剧场",
            "适合围炉听歌",
            "这首叫什么名字",
            "landscape",
            "live",
          ],
          [
            "17live",
            "17LIVE",
            "海鲜宵夜开桌啦",
            "七号厨房",
            "加点柠檬汁",
            "看饿了",
            "portrait",
            "live",
          ],
          ["iptv", "IPTV", "风光频道 · 云端之城", "本地频道", "", "", "landscape", "guide"],
        ];
        final id = (info['key'] as String).split('--').first.substring(5);
        final i = sites.indexWhere((v) => v[0] == id);
        final v = sites[i];
        final connected =
            v[7] == 'live' && stage != 'loading' && stage != 'error';
        final lines = ['晚上好，刚进来', v[4], '这个角度很特别', v[5], '来啦，今天能待到最后'];
        const names = ['远行', '小北', '晴空', '星河', '一杯茶'];
        screen = page(
          PlatformStation(
            name: v[1],
            title: v[2],
            presenter: v[3],
            shape: StationShape.values.byName(v[6]),
            channel: StationChannel.values.byName(v[7]),
            video: Image(image: cover(i), fit: BoxFit.cover),
            state: LiveState.values.byName(stage),
            onAction: (_) {},
            onCommand: (_) {},
            onLocalMessage: (_) {},
            logo: AssetImage('samples/mark_$id.webp'),
            avatar: avatar(i),
            portraitBackdrop: cover(i),
            television: profile == 'tv',
            following: true,
            canReplay: const [0, 1, 2, 7, 19].contains(i),
            clock: '12:28',
            clockIndicator: ['land', 'iosland'].contains(profile)
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.battery_full, color: Colors.white, size: 15),
                      Text(
                        '12:28',
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ],
                  )
                : null,
            danmaku: connected
                ? Text(
                    v[4],
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      shadows: [Shadow(blurRadius: 4, color: Colors.black)],
                    ),
                  )
                : null,
            messages: [
              if (connected)
                for (int j = 0; j < lines.length; j++)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: names[j] + '  ',
                          style: TextStyle(
                            color: info['dark'] == true
                                ? const Color(0xffa4c7ff)
                                : const Color(0xff315d9a),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(text: lines[j]),
                      ],
                    ),
                  ),
            ],
          ),
        );
        break;

      case 'locator63':
        final value = (info['key'] as String).split('--').first;
        final available = lookupDirectory
            .where((x) => applies(x.availability, profile))
            .toList();
        final target = available.firstWhere((x) => x.id == value);
        screen = page(
          SettingsLookup(
            entries: available,
            categories: lookupGroups,
            onOpen: (_) {},
            onBack: () {},
            onCategory: (_) {},
            initialQuery: target.title,
            preferredId: value,
            siteMark: (id) => ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.asset(
                'samples/mark_$id.webp',
                width: 25,
                height: 25,
              ),
            ),
          ),
        );
        break;
      case 'prefDetail':
        screen = page(
          PreferencesView(
            profile: profile,
            target: (info['key'] as String).split('--').first,
            secondary: stage == 'scroll1',
            onBack: () {},
            onOpen: (_) {},
            onSearch: () {},
            siteMark: (id) => ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.asset(
                'samples/mark_$id.webp',
                width: id == 'app' ? 40 : 25,
                height: id == 'app' ? 40 : 25,
              ),
            ),
          ),
        );
        break;
      case 'workspace63':
        screen = page(
          WorkspacePanel(
            target: (info['key'] as String).split('--').first,
            stage: stage,
            profile: profile,
            onBack: () {},
            onOpen: (_) {},
            image: (i) => cover(i),
            avatar: (i) => avatar(i),
            titles: shows.map((s) => s[1]).toList(),
            hosts: shows.map((s) => s[2]).toList(),
          ),
        );
        break;
      case 'tv63':
        screen = page(
          TelevisionWalkthrough(
            reaction:sampleReaction,
            target: (info['key'] as String).split('--').first,
            stage: stage,
            profile: profile,
            image: cover,
            avatar: avatar,
          ),
        );
        break;

      case 'shelves63':
        screen = page(
          ShelvesPanel(
            marks: sampleMark,
            target: (info['key'] as String).split('--').first,
            stage: stage,
            profile: profile,
            image: cover,
            avatar: avatar,
            onBack: () {},
            onOpen: (_) {},
          ),
        );
        break;
      case 'tools63':
        screen = page(
          ToolsPanel(
            marks: sampleMark,
            reaction:sampleReaction,
            target: (info['key'] as String).split('--').first,
            stage: stage,
            profile: profile,
            image: cover,
            avatar: avatar,
            onBack: () {},
            onOpen: (_) {},
          ),
        );
        break;
      case 'theater63':
        screen = page(
          TheaterPanel(
            target: (info['key'] as String).split('--').first,
            stage: stage,
            profile: profile,
            image: cover,
            avatar: avatar,
            onBack: () {},
            onOpen: (_) {},
          ),
        );
        break;
      case 'recent':
      case 'journal':
        String at(int i, bool end) {
          final minute = 744 - i % 6 * 53 + (end ? 22 : 0);
          return '${minute ~/ 60}:${(minute % 60).toString().padLeft(2, '0')}';
        }
        screen = page(
          HistorySurface(
            visits: [
              if (!empty)
                for (int i = 0; i < 10; i++)
                  (
                    room: rooms[i],
                    day: i < 6 ? '今天' : '昨天',
                    from: at(i, false),
                    until: at(i, true),
                  ),
            ],
            events: [
              for (final i in [0, 1, 6, 7, 8])
                for (final end in [true, false])
                  (
                    room: rooms[i],
                    time:
                        '${i == 8
                            ? '11 月 21 日'
                            : i < 6
                            ? '今天'
                            : '昨天'} ${at(i, end)}',
                    stopped: end,
                    daysAgo: i == 8
                        ? 21
                        : i < 6
                        ? 0
                        : 1,
                  ),
            ],
            journal: info['view'] == 'journal',
            phase: phase,
            preferences: (enabled: true, starts: true, stops: true),
            onBack: () {},
            onOpen: (_) {},
            onRequest: (_) {},
            onFollow: (_) {},
            onPreferences: (_) {},
          ),
        );
        break;
      case 'product':
        screen = page(
          ProductInfoPanel(
            name: '纯粹直播',
            buildLabel: 'PureLive · Astra 6.3',
            logo: Image(image:sampleBrand),
            preview: true,
            automatic: true,
            onAutomatic: (_) {},
            onAction: (_) {},
            projectHost: 'github.com/wzgrx/PureLive',
            onBack: () {},
            revealProject: stage == 'scroll1',
          ),
        );
        break;
      case 'archive':
        screen = page(
          ReleaseIndexPanel(
            entries: releases,
            offline: true,
            onBack: () {},
            onRefresh: () {},
            onSource: (_) {},
            onFile: (_, _) {},
          ),
        );
        break;
      case 'sync':
      case 'remote':
        final sync = info['view'] == 'sync';
        screen = page(
          PeerPanel(
            role: sync ? PeerRole.sync : PeerRole.remote,
            link: stage == 'error'
                ? PeerLink.disconnected
                : stage == 'connected'
                ? PeerLink.connected
                : PeerLink.available,
            device: '客厅电视',
            other: '书房电脑',
            program: shows[0][1],
            art: cover(0),
            local: sync && stage != 'error',
            canScan: !['windows', 'mac', 'linux', 'miniwin'].contains(profile),
            manual: stage == 'scroll1',
            code: '000 000',
            onBack: () {},
            onCommand: (_) {},
            onManual: (_, _) {},
          ),
        );
        break;
      case 'mirror':
        screen = page(
          _StudioMirrorScreen(
            key: ValueKey(profile),
            android: !profile.startsWith('ios') &&
                !['ipad','windows','mac','linux','miniwin'].contains(profile),
            frame: Image(image: cover(0), fit: BoxFit.contain),
          ),
        );
        break;
      case 'backup':
        final desk = ['windows', 'mac', 'linux', 'miniwin'].contains(profile);
        screen = inside(
          6,
          BackupPanel(
            files: sampleBackups,
            allowScan: !desk,
            canReveal: desk,
            initialPage: stage.startsWith('scroll')
                ? int.parse(stage.substring(6))
                : 0,
            twoColumns: [
              'windows',
              'mac',
              'padmini',
              'ipad',
              'iosland',
            ].contains(profile),
            side: w < 900
                ? null
                : SizedBox(
                    width: 215,
                    child: ListView(
                      children: [
                        const ListTile(
                          title: Text('设置'),
                          leading: Icon(Icons.arrow_back),
                        ),
                        for (final v in entries(
                          profile,
                        ).where((e) => e.category))
                          ListTile(
                            dense: true,
                            leading: Icon(v.icon, size: 19),
                            title: Text(v.title),
                            selected: v.id == 'category.backupSync',
                          ),
                      ],
                    ),
                  ),
            onBack: () {},
            onCommand: (_, _) async {},
          ),
        );
        break;
      default:
        throw StateError('No component for ' + info['key']);
    }
    final theme = ThemeData(
      fontFamily: 'StudioSans',
      colorSchemeSeed: const Color(0xff235fd0),
      platform: platform,
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox.fromSize(
          size: size,
          child: RepaintBoundary(
            key: keyForFrame,
            child: MediaQuery(
              data: MediaQueryData(size: size, devicePixelRatio: 1),
              child: MaterialApp(
                themeAnimationDuration: Duration.zero,
                debugShowCheckedModeBanner: false,
                theme: theme,
                builder: (_, child) => MediaQuery(
                  data: MediaQueryData(size: size, devicePixelRatio: 1),
                  child: Material(
                    color: theme.colorScheme.surface,
                    child: child!,
                  ),
                ),
                home: screen,
              ),
            ),
          ),
        ),
      ),
    );
  }

  GlobalKey get keyForFrame => captureKey;
}

late GlobalKey captureKey;
final errors = <String>[];
Future<void> frame(Map spec, Directory dir, bool android) async {
  errors.clear();
  captureKey = GlobalKey();
  final label = spec['key'] as String;
  // A desktop mouse parked over the host can trigger a tooltip on a
  // simulated touch layout. Keep Android's interactive path unchanged.
  final sample = CanvasSample(spec, key: ValueKey(label));
  runApp(android ? sample : IgnorePointer(child: sample));
  await WidgetsBinding.instance.endOfFrame;
  final ctx = captureKey.currentContext!;
  await Future.wait(
    {
      if (spec['view'] == 'station63')
        AssetImage(
          'samples/mark_${(spec['key'] as String).split('--').first.substring(5)}.webp',
        ),
      if (spec['view'] == 'biliScan' || spec['view'] == 'biliWebsite')
        const AssetImage('samples/mark_bilibili.webp'),
      if ((spec['view'] as String? ?? '').startsWith('platform') &&
          !const ['platformOrder', 'platformCenter'].contains(spec['view']))
        AssetImage(
          'samples/mark_${LoginProvider.fromPage(spec['view'] as String).id}.webp',
        ),
      if (spec['view'] == 'prefDetail' &&
          (spec['key'] as String).startsWith('category.about--'))
        sampleBrand,
      if ((spec['key'] as String).startsWith('ui.system.android-float--')) ...[
        ?sampleReaction('like'),?sampleReaction('playful'),
      ],
      if ((spec['key'] as String).startsWith('ui.tv.chat--')) ...[
        ?sampleReaction('thumb'),?sampleReaction('applause'),
      ],
      if (spec['view'] == 'prefDetail' &&
              ((spec['key'] as String).startsWith('category.accounts--') ||
                  (spec['key'] as String).startsWith('category.platforms--') ||
                  (spec['key'] as String).startsWith('setting.')) ||
          spec['view'] == 'locator63' ||
          spec['view'] == 'platformOrder' ||
          spec['view'] == 'platformCenter' ||
          const [
            'videoShelf',
            'douyuShelf',
            'huyaShelf',
            'replayShelf',
          ].contains(spec['view']))
        for (final id in const [
          'bilibili',
          'douyu',
          'huya',
          'douyin',
          'kuaishou',
          'cc',
          'twitch',
          'soop',
          'yy',
          'acfun',
          'picarto',
          'twitcasting',
          'missevan',
          'inke',
          'kilakila',
          'xiaohongshu',
          'niconico',
          'weibo',
          'showroom',
          'chzzk',
          'kick',
          'liveme',
          'tiktok',
          'youtube',
          'bigo',
          'pandalive',
          'fc2live',
          'steambroadcast',
          'jdlive',
          'kugoulive',
          'baidulive',
          'sixroom',
          'looklive',
          '17live',
          'iptv',
        ])
          AssetImage('samples/mark_$id.webp'),
      for (var i = 0; i < 12; i++) cover(i),
      for (var i = 0; i < 11; i++) avatar(i),
    }.map(
      (source) => precacheImage(
        source,
        ctx,
        onError: (e, st) => errors.add(e.toString()),
      ),
    ),
  );
  await Future<void>.delayed(
    Duration(
      milliseconds:
          const {
            'tv63',
            'shelves63',
            'tools63',
            'theater63',
          }.contains(spec['view'])
          ? (android ? 210 : 42)
          : android
          ? 460
          : 145,
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  final area = ctx.findRenderObject()! as RenderRepaintBoundary;
  // The emulator is captured at the compositor by adb. Encoding a second
  // in-app PNG for that surface wastes a readback, disk space and CPU.
  if (android) {
    if (area.size.width != spec['width'] ||
        area.size.height != spec['height']) {
      throw StateError('wrong frame $label');
    }
    if (errors.isNotEmpty) throw StateError('$label : ' + errors.join('\n'));
  } else {
    final out = await area.toImage(pixelRatio: 1);
    if (out.width != spec['width'] || out.height != spec['height'])
      throw StateError('wrong frame $label');
    final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
    out.dispose();
    if (errors.isNotEmpty) throw StateError('$label : ' + errors.join('\n'));
    await File(dir.path + '/$label.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
  }
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final line = jsonEncode({
    'key': label,
    'os': Platform.operatingSystem,
    'width': spec['width'],
    'height': spec['height'],
    'surface': [view.physicalSize.width, view.physicalSize.height],
    'density': view.devicePixelRatio,
  });
  await File(dir.path + '/run.jsonl')
      .writeAsString(line + '\n', mode: FileMode.append);
  stdout.writeln(line);
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (report) {
    errors.add(report.toString());
    FlutterError.presentError(report);
  };
  final android = Platform.isAndroid;
  final dir = Directory(
    android
        ? '/data/user/0/dev.purelive.studio.preview_host/files/proof'
        : Platform.environment['STUDIO_OUTPUT']!,
  );
  await dir.create(recursive: true);
  try {
    if (android)
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    bundledAssets=(await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets().toSet();
    sampleBrand=bundledAssets.contains('samples/mark_app.webp')
        ?const AssetImage('samples/mark_app.webp')
        :const AssetImage('assets/brand.png',package:'purelive_astra_ui');
    final data = jsonDecode(
      await rootBundle.loadString('samples/releases.json'),
    ) as List;
    releases = [
      for (final r in data)
        ReleaseEntry(
          version: r['version'],
          build: r['build'],
          date: r['date'],
          notes: r['notes'],
          files: [
            for (final f in r['files'])
              (name: f['name'] as String, size: f['size'] as String),
          ],
        ),
    ];
    catalog = jsonDecode(
      await rootBundle.loadString('samples/options_catalog.json'),
    ) as List;
    final boards =
        jsonDecode(await rootBundle.loadString('samples/boards.json')) as List;
    if (android) {
      final queue = File(dir.path + '/request');
      while (true) {
        if (!await queue.exists()) {
          await Future<void>.delayed(const Duration(milliseconds: 110));
          continue;
        }
        final name = (await queue.readAsString()).trim();
        await queue.delete();
        if (name == 'done') break;
        final spec = boards.firstWhere((b) => b['key'] == name);
        await frame(spec, dir, true);
        await File(dir.path + '/ready').writeAsString(name, flush: true);
      }
    } else {
      final names = (Platform.environment['STUDIO_KEYS'] ?? '')
          .split(',')
          .where((v) => v.isNotEmpty)
          .toSet();
      final selection = boards
          .where((b) => names.isEmpty || names.contains(b['key']))
          .toList();
      if (names.isNotEmpty && selection.length != names.length)
        throw StateError('Missing renderer');
      for (final spec in selection) {
        await frame(spec, dir, false);
      }
    }
    exit(0);
  } catch (e, st) {
    await File(dir.path + '/failure.log').writeAsString('$e\n$st');
    stderr.writeln('$e\n$st');
    exit(1);
  }
}
