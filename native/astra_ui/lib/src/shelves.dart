import 'visual_elements.dart';
import 'components/home_menu.dart';
import 'media_icons.dart';
import 'words.dart';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'scene_panel.dart';
import 'shelves_index.dart';
import 'rotation_options.dart';

final _catalog = jsonDecode(shelvesScenes) as PanelData;

/// Responsive, local component. The host handles navigation and accepts
/// committed values. Use a new target/stage to reset temporary selections.
class ShelvesPanel extends StatelessWidget {
  const ShelvesPanel({
    super.key,
    required this.target,
    this.stage = 'main',
    this.profile = '',
    required this.onBack,
    required this.onOpen,
    this.onAccept,
    this.image,
    this.avatar,
    this.marks,
    this.areaPlatform,
    this.areaLabels=const [],
  });
  static int columns(double offered, bool compact) =>
      compact ? 2 : ((offered + 12) / 217).floor().clamp(2, 9);
  final String target, stage, profile;
  final String? areaPlatform;
  final List<String> areaLabels;
  final VoidCallback onBack;
  final ValueChanged<String> onOpen;
  final PanelIntent? onAccept;
  final ImageProvider Function(int)? image, avatar;
  final ImageProvider? Function(String)? marks;
  @override
  Widget build(BuildContext context) {
    final key = '$target@$stage';
    final spec = _catalog[key] as PanelData?;
    if (spec == null) throw ArgumentError.value(key, 'target');
    return ScenePanel(
      key: ValueKey(key),
      profile: profile,
      data: spec,
      image: image,
      avatar: avatar,
      marks: marks,
      onOpen: onOpen,
      onBack: onBack,
      onAccept: onAccept,
      builder: (s) => _View(s,areaPlatform,areaLabels,target).build(),
    );
  }
}

const _nav = ['关注', '热门', '分区', '录制中心', '观看历史', '设置'];
const _navIcons = [
  AstraIcons.heart,
  AstraIcons.hot,
  AstraIcons.area,
  AstraIcons.record,
  AstraIcons.recent,
  AstraIcons.prefs,
];
const _selectedNavIcons = [
  AstraIcons.heartActive,
  AstraIcons.hotActive,
  AstraIcons.areaActive,
  AstraIcons.recordActive,
  AstraIcons.recentActive,
  AstraIcons.prefsActive,
];
const _navRoutes = [
  'route.Favorite',
  'route.Popular',
  'route.Areas',
  'route.RecordPage',
  'route.History',
  'route.Settings',
];
const _names = [
  '山野阿澈',
  '小北的厨房',
  '林间的风',
  '日落放映社',
  '耳朵电台',
  '小鹿在路上',
  '阿海漫游记',
  '小陆画室',
  '无声剧场',
  '七号厨房',
  '阿南的背包',
  '半夏咖啡',
];
const _titles = [
  '雪山之巅，徒步大本营',
  '深夜窑炉 · 手作披萨',
  '潮起时，远方的灯塔',
  '开着小蓝去旅行',
  '周五的城市音乐会',
  '晚霞与古城的钟声',
  '住进海风里 | 慢直播',
  '直播画一座彩色小镇',
  '北境的冬天，雪中木屋',
  '海边集市的晚餐',
  '徒步穿越云端之城',
  '一杯咖啡的时间',
];
const _viewers = [
  '12.6万',
  '8.5万',
  '6.7万',
  '3.8万',
  '2.9万',
  '2.3万',
  '1.9万',
  '1.3万',
  '9286',
  '8660',
  '5231',
  '3270',
];
const _areas = [
  '徒步旅行',
  '美食',
  '户外生活',
  '汽车',
  '音乐',
  '聊天',
  '慢直播',
  '绘画',
  '冰雪运动',
  '深夜厨房',
  '摄影',
  '学习',
];
const _sites = {
  '哔哩哔哩': 'bilibili',
  '斗鱼': 'douyu',
  '虎牙': 'huya',
  '抖音': 'douyin',
  '快手': 'kuaishou',
  '网易CC': 'cc',
  'Twitch': 'twitch',
  'SOOP': 'soop',
  'YY': 'yy',
  'AcFun': 'acfun',
  'Picarto': 'picarto',
  'YouTube': 'youtube',
  'TwitCasting': 'twitcasting',
  '猫耳 FM': 'missevan',
  '映客': 'inke',
  '克拉克拉': 'kilakila',
  '小红书': 'xiaohongshu',
  'Niconico': 'niconico',
  '微博直播': 'weibo',
  'SHOWROOM': 'showroom',
  'CHZZK': 'chzzk',
  'Kick': 'kick',
  'TikTok': 'tiktok',
  'BIGO LIVE': 'bigo',
  'PandaLive': 'pandalive',
  'FC2 Live': 'fc2live',
  'Steam 直播': 'steambroadcast',
  '京东直播': 'jdlive',
  '酷狗直播': 'kugoulive',
  '百度直播': 'baidulive',
  '六间房': 'sixroom',
  'LOOK 直播': 'looklive',
  '17LIVE': '17live',
};
const _routes = {
  '前往登录': 'route.SettingsAccount',
  '调整所选房间顺序': 'ui.home.manual-order',
  '移除标签': 'ui.home.room-tags',
  '添加标签': 'ui.home.batch-tags',
  '我的数据': 'route.Mine',
  '选择关注并导出': 'ui.home.export',
  '批量取消关注': 'ui.home.batch',
  '批量关注': 'route.FollowBatch',
  '直播回放': 'route.ReplayArchives',
  '热门视频': 'route.VideoCatalog',
  '工具箱': 'route.Toolbox',
  '搜索或粘贴链接': 'route.Search',
  '链接播放': 'route.Toolbox',
  '观看历史': 'route.History',
  '观看记录': 'route.History',
  '多画面': 'route.Multiview',
  '设置': 'route.Settings',
  '刷新范围': 'ui.home.refresh-range',
  '按标签刷新': 'ui.home.refresh-tag',
  '编辑分类页': 'ui.home.refresh-view-editor',
  '删除计划': 'ui.home.refresh-delete',
  '编辑刷新计划': 'ui.home.refresh-job-editor',
  '执行时间': 'ui.home.refresh-time',
  '匹配标签': 'ui.home.choose-tags',
  '清空历史': 'ui.home.clear-history',
  '保留数量': 'ui.home.history-limit',
  '新建标签': 'ui.home.tag-editor',
  '编辑标签': 'ui.home.tag-editor',
  '导出关注列表': 'ui.home.export',
  '导入关注列表': 'detail.batchFile',
  '新建特别关注标签': 'ui.home.create-special',
  '加入标签': 'ui.home.batch-tags',
  '移出标签': 'ui.home.room-tags',
  '批量管理': 'ui.home.batch',
  '卡片大小': 'ui.home.cards',
  '手动排序': 'ui.home.manual-order',
  '关联房间': 'ui.home.related',
  '解除关联': 'ui.home.relate-remove',
  '设置标签': 'ui.home.card-tags',
  '修改时间': 'ui.home.appointment-time',
  '取消定时': 'ui.home.appointment-remove',
  '删除预设': 'ui.home.preset-delete',
  '按标签预设': 'ui.home.preset-by-tag',
  '添加直播间': 'ui.home.add-queue',
  '修改目标房间': 'ui.home.edit-targets',
  '插播规则': 'ui.home.live-policy',
  '已关注分区': 'ui.home.fallback-followed',
  '浏览平台分区': 'ui.home.fallback-platform',
  '修改本地名称': 'ui.discover.custom-name',
  '搜索范围': 'ui.search.scope',
  '调整范围': 'ui.search.scope',
  '搜索全部平台': 'ui.search.rooms',
  '继续加载': 'ui.search.rooms',
  '进入房间': 'route.LivePlay',
  '进入直播间': 'route.LivePlay',
  '打开直播间': 'route.LivePlay',
  '清空选择': 'ui.home.choose-tags',
};

class _View {
  _View(this.s,this.areaPlatform,this.areaLabels,this.target);
  final String target;
  final String? areaPlatform;
  final List<String> areaLabels;
  bool get alertPreview=>const {'android','pad','tv'}.contains(s.widget.profile);
  String get noticeRule=>s.fields['noticeRule']??'all';
  Future<void> previewAlert() async {
    final single=noticeRule=='one';
    String word(String key)=>ClientWords.of(s.context,key);
    final result=noticeRule=='paused'?'one':await showDialog<String>(
      context:s.context,builder:(ctx)=>AlertDialog(
        scrollable:true,
        title:AstraText(single?'移除最后一个单独提醒？':'只提醒这位主播？'),
        content:AstraText(single?'选择全部关注后，将提醒 {count} 位主播。':'其他 {count} 位主播将不再提醒。',
            args:{'count':single?12:11}),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(word('取消'))),
          if(single) TextButton(onPressed:()=>Navigator.pop(ctx,'paused'),child:Text(word('暂停提醒'))),
          FilledButton(onPressed:()=>Navigator.pop(ctx,single?'all':'one'),
            child:Text(word(single?'全部关注':'仅此主播'))),
        ]));
    if(result!=null && s.mounted) s.refresh(()=>s.fields['noticeRule']=result);
  }
  bool get filteredAreas=>i==84 && areaPlatform!=null && areaLabels.isNotEmpty;
  final SceneState s;
  int get i => s.seq;
  String get l => s.layout;
  List<String> get v => s.options;
  bool get search => i >= 92 && i != 107;
  bool get area => i >= 82 && i <= 91;
  bool get hist => [15, 16, 17, 66, 67, 78].contains(i);
  bool get rail => (s.w >= 800 && i != 79) || i == 80;
  bool get phone => s.w < 690;
  bool get stand => const {
    'empty',
    'home',
    'filter',
    'progress',
    'banner',
    'areas',
    'long',
    'fold',
    'split',
    'rooms',
    'loading',
    'anchors',
    'fallback',
    'jump',
    'bio',
    'history',
    'link',
  }.contains(l);
  Future<void> previewRelatedRotation() async {
    final value=await showRoomRotationOptions(s.context,count:2);
    if(!s.mounted || value==null) return;
    s.send('关联房间轮播 · '+(value.shuffled?'随机顺序':'按列表顺序')+' · '+value.seconds.toString()+' 秒');
    s.open('route.LivePlay');
  }
  void use(String label) {
    if(i==41 && label=='关联房间轮播') { previewRelatedRotation();return; }
    if (i==70 && label=='不再显示' || label == '关闭' ||
        label == '本次不再显示' ||
        label.contains('重试失败') ||
        label == '仅重试失败项') {
      s.send(label);
      s.refresh(() => s.hide = true);
      return;
    }
    if (label == '文字滚动') {
      const values = ['不滚动', '仅主播名', '仅时长'];
      s.refresh(
        () => s.fields['scroll'] =
            values[(values.indexOf(s.fields['scroll'] ?? values.first) + 1) %
                3],
      );
      return;
    }
    if (label == '取消关注分区' || label == '清空') {
      showDialog<bool>(
        context: s.context,
        builder: (c) => AlertDialog(
          title: Text('$label？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const AstraText('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(label),
            ),
          ],
        ),
      ).then((ok) {
        if (ok == true && s.mounted) {
          s.send(label);
          s.refresh(() => s.hidden.addAll(List.generate(v.length, (j) => j)));
        }
      });
      return;
    }
    final to = _routes[label];
    if (to != null) {
      s.open(to);
      return;
    }
    s.send(label);
    if (l == 'choice') s.back();
  }

  void jump(bool up) {
    if (s.scroll.hasClients)
      s.scroll.animateTo(
        up ? 0 : s.scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
  }

  Widget stamp(String value) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xd9081322),
      borderRadius: BorderRadius.circular(7),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: s.text(value, size: 11, color: Colors.white),
    ),
  );
  Widget tile(int j) {
    final bad = i == 75 && j == 0 && !s.reloaded;
    final host = i == 74 && j == 0 ? v.first : _names[j];
    final state = hist
        ? '今天 ${8 + j}:12'
        : !search && s.tab == 1
        ? '回放'
        : !search && s.tab == 2
        ? '未开播'
        : '${_viewers[j]} 人';
    final platform = ['斗鱼', '虎牙', '哔哩哔哩', '抖音'][j % 4];
    return s.touch(
      host,
      bad
          ? () => s.refresh(() => s.reloaded = true)
          : () {
              s.send('打开房间$j');
              s.open('route.LivePlay');
            },
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (bad)
                  ColoredBox(
                    color: s.soft,
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.refresh_rounded, size: 14, color: s.brand),
                          const SizedBox(width: 4),
                          s.text('重新加载', size: 12, color: s.brand),
                        ],
                      ),
                    ),
                  )
                else
                  s.photo(j),
                Positioned(left: 6, top: 5, child: stamp(platform)),
                if(alertPreview && !area && !hist && !search && j==0 && noticeRule=='one')
                  Positioned(right:5,top:5,child:DecoratedBox(
                    decoration:const BoxDecoration(color:Colors.black87,shape:BoxShape.circle),
                    child:Padding(padding:const EdgeInsets.all(4),
                      child:Icon(Icons.notifications_active_outlined,size:16,color:Colors.white,
                        semanticLabel:ClientWords.of(s.context,'单独开播提醒'))))),
                Positioned(right: 6, bottom: 5, child: stamp(state)),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: phone ? 8 : 10,
              vertical: phone ? (s.h >= 835 ? 5 : 8) : 10,
            ),
            child: Row(
              children: [
                s.photo(j, face: true, side: phone ? 26 : 34),
                const SizedBox(width: 7),
                s.labels(
                  host,
                  s.flags['显示已播时长'] == true ? '已播 ${j + 1}小时15分' : _titles[j],
                  phone ? 13 : 15,
                ),
              ],
            ),
          ),
        ],
      ),
      color: s.paper,
    );
  }

  Widget rooms({bool demo = false}) {
    final query = s.fields['筛选记录'] ?? '';
    final items =
        List.generate(
              demo
                  ? 2
                  : stand
                  ? 12
                  : 6,
              (j) => (j + s.tab * 3 + s.offset) % 12,
            )
            .where((j) => ('${_names[j]} ${_titles[j]}').contains(query))
            .map(tile)
            .toList();
    if (items.isEmpty) return s.hint('没有匹配的观看记录');
    if (demo)
      return FractionallySizedBox(
        widthFactor: [.75, .87, 1.0, .73, .87, 1.0][s.selected],
        child: s.grid(items, s.selected < 3 ? 2 : 1),
      );
    if (l == 'fold')
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int side = 0; side < 2; side++) ...[
            if (side == 1) const SizedBox(width: 34),
            Expanded(
              child: s.grid([
                for (final (index, k) in items.indexed)
                  if (index ~/ 2 % 2 == side) k,
              ], 2),
            ),
          ],
        ],
      );
    return LayoutBuilder(
      builder: (_, c) => s.grid(
        items,
        ShelvesPanel.columns(c.maxWidth, phone),
        gap: phone ? 10 : 12,
      ),
    );
  }

  Widget areas() => LayoutBuilder(
    builder: (_, c) => s.grid([
      for (final (j, x) in (filteredAreas?areaLabels:_areas).indexed)
        if (l == 'loading')
          AspectRatio(
            aspectRatio: 1.25,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: s.dim.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  margin: const EdgeInsets.all(10),
                  width: 55,
                  height: 8,
                  color: s.dim.withValues(alpha: .18),
                ),
              ),
            ),
          )
        else
          s.touch(
            x,
            () {
              s.send(x);
              s.open('route.AreaRooms');
            },
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(aspectRatio: 1.6, child: s.photo((j + s.tab) % 12)),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: s.text(x, size: phone ? 12 : 14),
                ),
              ],
            ),
            color: s.paper,
          ),
    ], phone ? 3 : ((c.maxWidth + 12) / 147).floor().clamp(3, 12)),
  );
  List<String>? get _sampleHosts=>(s.data['sampleHosts'] as List?)?.cast<String>();
  String _sampleCaption(int index) {
    final host=_sampleHosts?[index]??_sites.keys.elementAt(index);
    final detail=host=='小红书'?ClientWords.of(s.context,'直播中'):
        ClientWords.of(s.context,'粉丝 {count}',args:{'count':_viewers[index]});
    return host+' · '+detail;
  }

  Widget people() => LayoutBuilder(
    builder: (_, c) => s.grid([
      for (final j in i == 104 ? [7] : List.generate(_sampleHosts?.length??8, (n) => n))
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: s.paper,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  s.photo(j, face: true),
                  const SizedBox(width: 8),
                  s.labels(
                    _names[j],
                    i == 104
                        ? s.note
                        : _sampleCaption(j),
                  ),
                  s.button(
                    s.following.contains(j) ? '已关注' : '关注',
                    () {
                      s.refresh(() {
                        if (!s.following.add(j)) s.following.remove(j);
                      });
                      s.send('关注$j');
                    },
                    primary: !s.following.contains(j),
                    active: s.following.contains(j),
                  ),
                ],
              ),
              if (i == 104) ...[
                s.hint(
                  '每周三和周六直播城市速写和旅行手账，欢迎一起画。${s.expanded ? '本周主题从海边的村落到旧城窗台，一起研究光影和颜色。' : ''}',
                ),
                s.button(
                  s.expanded ? '收起' : '展开简介',
                  () => s.refresh(() => s.expanded = !s.expanded),
                ),
              ],
            ],
          ),
        ),
    ], i == 104 ? 1 : ((c.maxWidth + 12) / 362).floor().clamp(1, 4)),
  );
  Widget nav(int j) {
    final compact = !rail || s.h < 490,
        active =
            (i == 82
                ? 1
                : hist
                ? 4
                : area
                ? 2
                : 0) ==
            j;
    final icon = AstraNavGlyph(active ? _selectedNavIcons[j] : _navIcons[j], size: 20, color: active ? s.brand : s.ink);
    final name = s.text(
      _nav[j],
      size: compact ? 12 : 14,
      color: active ? s.brand : s.ink,
      bold: active,
    );
    return s.touch(
      _nav[j],
      () => s.open(_navRoutes[j]),
      SizedBox(
        height: 50,
        child: compact
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [icon, name],
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    icon,
                    const SizedBox(width: 12),
                    Flexible(child: name),
                  ],
                ),
              ),
      ),
      color: active ? s.soft : null,
      radius: rail ? 12 : 20,
    );
  }

  Widget content() {
    final isBlank = l == 'empty';
    return SingleChildScrollView(
      controller: s.scroll,
      padding: EdgeInsets.all(s.inset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if ((l == 'banner' || l == 'link') && !s.hide)
            Center(
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 900),
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: s.soft,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: LayoutBuilder(
                  builder: (_, c) {
                    final desc = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        s.text(s.heading, bold: true, lines: 2),
                        s.text(s.note, color: s.dim, size: 13, lines: null),
                      ],
                    );
                    final acts = Wrap(
                      children: [for (final x in v) s.button(x, () => use(x))],
                    );
                    return c.maxWidth < 600
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [desc, acts],
                          )
                        : Row(
                            children: [
                              Expanded(child: desc),
                              acts,
                            ],
                          );
                  },
                ),
              ),
            ),
          if (l == 'progress' && !s.hide) ...[
            const LinearProgressIndicator(value: 7 / 12, minHeight: 3),
            s.hint('正在刷新 · 7 / 12'),
          ],
          if (isBlank)
            Padding(
              padding: EdgeInsets.only(top: s.h * .17),
              child: Column(
                children: [
                  Icon(
                    i == 71
                        ? Icons.lock_outline
                        : i == 103
                        ? Icons.language
                        : AstraIcons.search,
                    color: s.brand,
                    size: 32,
                  ),
                  const SizedBox(height: 13),
                  s.text(s.heading, size: 18, bold: true),
                  s.hint(s.note),
                  Wrap(
                    spacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final (j, x) in v.indexed)
                        s.button(x, () => use(x), primary: j == 0),
                    ],
                  ),
                ],
              ),
            )
          else if (l == 'history') ...[
            Row(
              children: [
                s.labels(s.heading, '', 18),
                s.button('清空', () => use('清空')),
              ],
            ),
            for (final (j, x) in v.indexed)
              if (!s.hidden.contains(j))
                Row(
                  children: [
                    s.button(x, () {
                      s.send(x);
                      s.open('ui.search.rooms');
                    }),
                    const Spacer(),
                    s.icon(
                      '删除$x',
                      Icons.close,
                      () => s.refresh(() => s.hidden.add(j)),
                    ),
                  ],
                ),
          ] else if ([98, 100, 104].contains(i)) ...[
            if (i==98 && s.note.isNotEmpty) s.hint(ClientWords.of(s.context,s.note)),
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: i == 104 ? 680 : 1120),
                child: people(),
              ),
            ),
          ] else if (area)
            areas()
          else
            rooms(),
        ],
      ),
    );
  }

  Widget page() {
    final jumpRow = l == 'jump' || i == 90;
    return Row(
      children: [
        if (rail)
          Container(
            height: double.infinity,
            color: s.paper,
            width: s.h < 490 ? 76 : (s.w * .15).clamp(120, 202).toDouble(),
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (s.w >= 900)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 0, 22),
                      child: s.text(
                        'PureLive',
                        size: 23,
                        color: s.brand,
                        bold: true,
                      ),
                    ),
                  for (int j = 0; j < _nav.length; j++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: nav(j),
                    ),
                ],
              ),
            ),
          ),
        Expanded(
          child: Column(
            children: [
              Container(
                color: s.paper,
                padding: EdgeInsets.fromLTRB(
                  s.w < 370 ? 2 : 8,
                  5,
                  s.w < 370 ? 2 : 8,
                  4,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (search) ...[
                      s.icon('返回', Icons.arrow_back, s.back),
                      Expanded(
                        child: s.input(
                          '搜索',
                          i == 95
                              ? ''
                              : i == 101
                              ? 'https://live.bilibili.com/35627'
                              : '户外旅行',
                          prompt: '搜索主播、房间或粘贴链接',
                          bare: true,
                          submit: searchFor,
                        ),
                      ),
                      s.icon(
                        '提交搜索',
                        AstraIcons.search,
                        () => searchFor(s.fields['搜索'] ?? '户外旅行'),
                      ),
                    ] else ...[
                      s.icon(
                        '更多',
                        Icons.menu,
                        () => s.open(
                          hist ? 'ui.home.history-menu' : 'ui.home.actions',
                        ),
                      ),
                      if (hist || area)
                        s.text(
                          hist
                              ? '观看记录'
                              : i == 82
                              ? '热门'
                              : [84, 90, 91].contains(i)
                              ? (filteredAreas?areaPlatform!:'斗鱼')+' · 分区'
                              : '分区',
                          size: 18,
                          bold: true,
                        )
                      else
                        Flexible(child: s.tabs(['已开播', '回放', '未开播'])),
                      s.icon('搜索', AstraIcons.search, () => s.open('route.Search')),
                    ],
                  ],
                ),
              ),
              Container(
                color: s.paper,
                padding: EdgeInsets.fromLTRB(s.inset, 2, s.inset, 8),
                child: search
                    ? Row(
                        children: [
                          Expanded(
                            child: s.tabs(
                              ['直播间', '主播'],
                              current: [98, 100, 104].contains(i) ? 1 : 0,
                              select: (j) => s.open(
                                j == 0
                                    ? 'ui.search.rooms'
                                    : 'ui.search.anchors',
                              ),
                            ),
                          ),
                          s.button(
                            s.data['scope'] as String? ?? '全部平台',
                            () => s.open('ui.search.scope'),
                            active: true,
                          ),
                          s.button('排序', () => s.open('ui.search.sort')),
                        ],
                      )
                    : area
                    ? filteredAreas
                      ? s.button('切换平台',()=>s.open('ui.discover.area-platforms'))
                      : s.tabs(['热门', '游戏', '娱乐', '音乐', '户外', '生活'])
                    : l == 'filter'
                    ? Column(
                        children: [
                          s.input('筛选记录', '', prompt: '输入主播或节目名称'),
                          Row(
                            children: [
                              Expanded(child: s.tabs(v)),
                              s.button('关闭', s.back),
                            ],
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          s.button(
                            hist ? '全部记录' : '全部平台',
                            () => s.open(
                              hist
                                  ? 'ui.home.history-filter'
                                  : 'ui.home.platforms',
                            ),
                            active: true,
                          ),
                          Flexible(
                            fit: FlexFit.tight,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: s.button(
                                hist ? '本地记录' : '户外旅行',
                                () => s.open(
                                  hist
                                      ? 'route.WatchJournal'
                                      : 'ui.home.refresh',
                                ),
                              ),
                            ),
                          ),
                          s.icon(
                            '刷新',
                            AstraIcons.refresh,
                            () => s.refresh(() {
                              s.hide = true;
                              s.offset++;
                            }),
                          ),
                          s.button('排序', () => s.open('ui.home.list-order')),
                        ],
                      ),
              ),
              Expanded(child: content()),
              if (jumpRow)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: s.inset,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (i == 90)
                        s.button(
                          '筛选',
                          () => s.open('ui.discover.area-platforms'),
                        ),
                      s.button(
                        '回到顶部',
                        () => jump(true),
                        active: true,
                        key: const ValueKey('jump-up'),
                      ),
                      if (i == 69) ...[
                        const SizedBox(width: 8),
                        s.button('跳到底部', () => jump(false), active: true),
                      ],
                    ],
                  ),
                ),
              if (!rail && !search)
                Container(
                  key: const ValueKey('home-dock'),
                  margin: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: s.paper,
                    borderRadius: BorderRadius.circular(25),
                    border: Border.all(color: s.dim.withValues(alpha: .15)),
                  ),
                  child: Row(
                    children: [
                      for (int j = 0; j < 4; j++) Expanded(child: nav(j)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  void searchFor(String term) {
    final t = term.trim();
    if (t.isEmpty) return;
    s.fields['搜索'] = t;
    s.send('搜索');
    s.open(
      RegExp('https?://').hasMatch(t) ? 'ui.search.link' : 'ui.search.rooms',
    );
  }

  List<Widget> list() {
    final multi = l == 'export' || l == 'import';
    final items = (l == 'detail' ? [0, 1, 2, 3, 4, 5, 6, 7] : s.order)
        .where((j) => _names[j].contains(s.fields['筛选房间'] ?? ''))
        .toList();
    final allowed = items.where((j) => l != 'import' || j < 4).toSet();
    void change(int j) {
      if (!s.picked.add(j)) s.picked.remove(j);
    }

    void swap(int a, int b) {
      s.refresh(() => s.order.insert(b, s.order.removeAt(a)));
    }

    return [
      if (s.note.isNotEmpty) s.hint(s.note),
      if (multi) ...[
        s.input('筛选房间', '', prompt: '按主播名筛选'),
        Row(
          children: [
            s.button('全选', () => s.refresh(() => s.picked.addAll(allowed))),
            s.button('反选', () => s.refresh(() => allowed.forEach(change))),
            const Spacer(),
            s.text('已选 ${s.picked.length} 间', size: 13, color: s.dim),
          ],
        ),
      ],
      if (l == 'detail')
        Row(
          children: [
            s.labels('已关联直播间 · 8'),
            s.button('编辑标签', () => use('编辑标签')),
          ],
        ),
      for (final (k, j) in items.indexed)
        s.touch(
          _names[j],
          l == 'move'
              ? null
              : !multi
              ? () => s.open('route.LivePlay')
              : allowed.contains(j)
              ? () => s.refresh(() => change(j))
              : () => s.send('处理第${j + 1}行'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
            child: Row(
              children: [
                if (l == 'move')
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: s.text('${k + 1}', color: s.dim),
                  ),
                s.photo(j, face: true),
                const SizedBox(width: 10),
                s.labels(
                  _names[j],
                  allowed.contains(j)
                      ? (i==53?(j==0?'已暂停 · ':j==1?'已启用 · ':'新增 · '):'')+_titles[j]
                      : j == 4
                      ? '重复 · 已关注'
                      : '无效 · 房间号缺失',
                ),
                if (l == 'move') ...[
                  s.icon(
                    '上移',
                    k == 0 ? Icons.remove : Icons.arrow_upward,
                    k == 0 ? null : () => swap(k, k - 1),
                  ),
                  s.icon(
                    '下移',
                    k == items.length - 1 ? Icons.remove : Icons.arrow_downward,
                    k == items.length - 1 ? null : () => swap(k, k + 1),
                  ),
                ] else if (!multi)
                  Icon(Icons.chevron_right, color: s.dim)
                else if (!allowed.contains(j))
                  s.text(j == 4 ? '已跳过' : '修正', color: s.brand, size: 12)
                else
                  Icon(
                    s.picked.contains(j)
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                    color: s.brand,
                  ),
              ],
            ),
          ),
          color: multi && s.picked.contains(j) ? s.soft : null,
        ),
    ];
  }

  Widget build() {
    final bg = page();
    if (stand) return bg;
    if (target == 'ui.home.actions') {
      final desktop = s.w >= 690;
      return Stack(fit: StackFit.expand, children: [
        ExcludeFocus(child: ExcludeSemantics(child: IgnorePointer(child:bg))),
        ModalBarrier(color:const Color(0x73080e20),onDismiss:s.back),
        Align(alignment: desktop ? Alignment.center : Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints:BoxConstraints(maxHeight:s.h*(desktop ? .78 : .84),
              maxWidth:desktop?460:s.w),
            child: ClipRRect(
              borderRadius:desktop ? BorderRadius.circular(16) :
                  const BorderRadius.vertical(top:Radius.circular(22)),
              child:AstraHomeMenu(
                dismiss:s.back, settings:()=>s.open('route.Settings'),
                actions:{
                  for (final command in HomeCommand.values)
                    if(v.contains(command.label)) command:()=>use(command.label),
                },
              ),
            ),
          ),
        ),
      ]);
    }
    final content = <Widget>[];
    String? save = '保存';
    String cancel = '取消';
    bool danger = false, enabled = true;
    if (l=='fallbackOrder') {
      final items=s.sourceSteps;
      void shift(int from,int by)=>s.refresh(()=>items.insert(from+by,items.removeAt(from)));
      void add(String item) {
        if (!items.contains(item)) s.refresh(()=>items.add(item));
      }
      Future<void> choose() async {
        final index=await showDialog<int>(context:s.context,builder:(ctx)=>SimpleDialog(
          title:const AstraText('添加备用来源'),children:[
            for (final e in v.indexed) SimpleDialogOption(
              onPressed:()=>Navigator.pop(ctx,e.$1),child:Text(e.$2)),
          ]));
        if (!s.mounted || index==null) return;
        if (index<2) { add(v[index]);return; }
        if (index==2) { s.open('ui.home.fallback-platform');return; }
        s.open('ui.home.fallback-scope');
      }
      content.addAll([
        s.hint(s.note),
        s.button('添加备用来源',choose,active:true),
        if (items.isEmpty) s.hint('当前没有备用来源，检查完关注后停止换台。'),
        for (final row in items.indexed) Row(children:[
          s.labels((row.$1+1).toString()+' · '+row.$2),
          s.icon('上移 '+row.$2,Icons.arrow_upward,row.$1==0?null:()=>shift(row.$1,-1)),
          s.icon('下移 '+row.$2,Icons.arrow_downward,row.$1+1>=items.length?null:()=>shift(row.$1,1)),
          s.icon('移出 '+row.$2,Icons.close,()=>s.refresh(()=>items.removeAt(row.$1))),
        ]),
        if (items.isNotEmpty) s.button('清空备用来源',()=>s.refresh(items.clear),warn:true),
      ]);
      save='保存检查顺序';
    } else if (i==56) {
      String word(String key)=>ClientWords.of(s.context,key);
      final reverse=s.flags['policyOrder']??false;
      final tag=s.fields['policyTag']??'户外旅行';
      final interval=word('连续打开间隔（秒）');
      final initial=v[3].split('=').last;
      final value=s.fields[interval]??initial;
      final seconds=int.tryParse(value);
      enabled=RegExp(r'^[0-9]+$').hasMatch(value) && seconds!=null && seconds<=3600;
      content.addAll([
        s.hint(word(s.note)),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const AstraText('优先最近添加的计划'),
          value:reverse,onChanged:(on)=>s.refresh(()=>s.flags['policyOrder']=on)),
        s.input(word('优先关键词'),v[1].split('=').skip(1).join('='),prompt:word('不设优先关键词'),limit:100),
        const AstraText('优先标签'),
        Wrap(spacing:6,children:[
          for(final name in ['','户外旅行','音乐']) ChoiceChip(
            label:Text(name.isEmpty?word('不设优先标签'):name),selected:name==tag,
            onSelected:(on)=>s.refresh(()=>s.fields['policyTag']=on?name:'')),
        ]),
        s.input(interval,initial),
        s.hint(word(enabled?'0 至 3600 秒，默认 30 秒':'请输入 0 至 3600 的整数')),
      ]);
    } else if (l == 'confirm') {
      content.add(s.text(s.note, size: 15, color: s.dim, lines: null));
      cancel = v.first;
      save = v.last;
      danger = RegExp('删除|清空|解除|取消关注|取消定时|取消预设').hasMatch(save);
    } else if (l == 'platforms') {
      save = null;
      if (i==60 || i==83) {
        content.add(s.input('查找平台','',prompt:'输入平台名'));
        if (s.note.isNotEmpty) content.add(s.hint(s.note));
      }
      content.add(
        s.grid(
          [
            for (final (j, x) in v.indexed)
              if (x.toLowerCase().contains(
                (s.fields['查找平台'] ?? '').toLowerCase(),
              ))
                s.touch(
                  x,
                  () {
                    s.refresh(() => s.selected = j);
                    s.send(x);
                    if (i == 60) {
                      s.open('ui.home.fallback-area');
                    } else if (i==83) {
                      s.open(switch(x) {
                        '关注分区'=>'route.FavoriteAreas',
                        '平台显示'=>'route.SettingsHotAreas',
                        _=>'ui.discover.area-platform',
                      });
                    } else {
                      s.back();
                    }
                  },
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if ((_sites[x]==null?null:s.widget.marks?.call(_sites[x]!)) case final mark?)
                          AstraSiteMark(mark,size:26)
                        else
                          Icon(
                            x == '平台显示' ? AstraIcons.prefs : Icons.apps,
                            color: s.brand,
                          ),
                        const SizedBox(height: 6),
                        s.text(
                          x,
                          size: 12,
                          color: s.selected == j ? s.brand : s.ink,
                        ),
                      ],
                    ),
                  ),
                  color: s.selected == j ? s.soft : null,
                ),
          ],
          s.w < 370 ? 3 : 4,
          gap: 5,
        ),
      );
    } else if (l == 'calendar') {
      save = '确认';
      content.add(s.calendar());
    } else if (l == 'clock' || l == 'schedule') {
      save = '确认';
      if (l == 'schedule') {
        content.add(s.tabs(s.note.split(' ')));
        if (i == 64) content.add(s.hint('按本地时间执行。同一房间可设置多个时间，完全相同的计划会合并。'));
      } else {
        content.add(s.hint(s.note));
      }
      if (s.tab == 1) {
        content.add(s.input('倒计时（分钟）', v[2]));
        final minutes=int.tryParse(s.fields['倒计时（分钟）'] ?? v[2]) ?? 0;
        enabled = minutes >= 1 && minutes <= 525600;
      } else
        content.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final (j, unit) in ['时', '分'].indexed)
                  Padding(
                    padding: const EdgeInsets.all(5),
                    child: s.button(
                      '${s.fields[unit] ?? v[j]} $unit ▼',
                      () async {
                        final at = await showTimePicker(
                          context: s.context,
                          initialTime: TimeOfDay(
                            hour: int.parse(s.fields['时'] ?? v[0]),
                            minute: int.parse(s.fields['分'] ?? v[1]),
                          ),
                        );
                        if (at != null && s.mounted)
                          s.refresh(() {
                            s.fields['时'] = at.hour.toString().padLeft(2, '0');
                            s.fields['分'] = at.minute.toString().padLeft(
                              2,
                              '0',
                            );
                          });
                      },
                      active: true,
                      size: 21,
                    ),
                  ),
              ],
            ),
          ),
        );
    } else if (['move', 'import', 'export', 'detail'].contains(l)) {
      content.addAll(list());
      if (l == 'detail') save = null;
      if (l == 'export' || l == 'import') {
        save = '${v.last} ${s.picked.length} 间';
        enabled = s.picked.isNotEmpty;
      }
    } else if (l == 'size') {
      content.addAll([
        s.w < 600
            ? s.tabs(
                ['标准', '大卡片'],
                current: s.selected - 2,
                select: (j) => s.refresh(() => s.selected = j + 2),
              )
            : s.tabs(
                v,
                current: s.selected,
                select: (j) => s.refresh(() => s.selected = j),
              ),
        const SizedBox(height: 14),
        rooms(demo: true),
      ]);
    } else {
      if (['menu', 'choice', 'tabs'].contains(l)) save = null;
      if (s.note.isNotEmpty)
        content.add(
          ['areaForm', 'tags', 'tabs'].contains(l)
              ? s.tabs(s.note.split(' '))
              : s.hint(s.note),
        );
      var lines = v;
      if (i == 5 && s.tab != 0)
        lines = s.tab == 1
            ? ['户外旅行=8间', '音乐=6间', '新建分类页']
            : ['晚间刷新=已中断', '新建刷新计划'];
      if (i == 47 && s.tab == 1)
        lines = ['开播插播+', '插播规则', '添加直播间', '按标签预设', '批量操作'];
      if (i == 86) {
        save = s.tab == 1 ? '搜索分区' : '解析预览';
        if (s.tab == 1) lines = ['分区名称=万象棋'];
        if (s.tab == 2) lines = ['房间号或链接=https://live.douyin.com/categorynew/1_1010016', '本地名称='];
      }
      for (final (j, x) in lines.indexed) {
        if(i==36 && j==5) {
          if(alertPreview) content.add(SwitchListTile(
            title:AstraText(x),secondary:const Icon(Icons.notifications_active_outlined),
            subtitle:AstraText(noticeRule=='one'?'已开启':noticeRule=='paused'?'开播提醒已关闭':'目前提醒全部关注'),
            value:noticeRule=='one',onChanged:(_)=>previewAlert()));
        } else {
          content.add(s.line(x, j, action: use));
        }
      }
      if (l == 'order')
        content.addAll([
          s.hint('卡片显示'),
          s.line('显示已播时长-', 8, type: 'menu'),
          s.line(
            '文字滚动>${s.fields['scroll'] ?? '不滚动'}',
            9,
            type: 'menu',
            action: use,
          ),
          s.line('卡片大小>标准', 10, type: 'menu', action: use),
          s.line('批量管理', 11, type: 'menu', action: use),
        ]);
      if (l == 'limit' && s.selected == 4) {
        content.add(s.input('自定义数量', '120'));
        final qty = int.tryParse(s.fields['自定义数量'] ?? '120') ?? 0;
        enabled = qty > 0;
        if (qty > 0 && qty < 24)
          content.add(s.hint('保存将移除最早的 ${24 - qty} 条记录'));
      }
      if (s.fields.entries.any(
        (e) => e.key.contains('名称') && e.value.trim().isEmpty,
      ))
        enabled = false;
    }
    return s.sheet(
      bg,
      content,
      save: save,
      cancel: cancel,
      commit: i == 86 ? () => s.open('ui.discover.custom-follow') : null,
      danger: danger,
      enabled: enabled,
    );
  }
}
