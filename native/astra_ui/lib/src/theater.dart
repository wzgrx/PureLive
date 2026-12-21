import 'media_icons.dart';
import 'live_room.dart' show LocalMessageVisibility, canSubmitLocalMessage;
import 'words.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'scene_panel.dart';
import 'theater_index.dart';

final _catalog = jsonDecode(theaterScenes) as PanelData;

/// Responsive, local component. The host handles navigation and accepts
/// committed values. Use a new target/stage to reset temporary selections.
class TheaterPanel extends StatelessWidget {
  const TheaterPanel({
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
  });
  final String target, stage, profile;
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
    final body = ScenePanel(
      key: ValueKey(key),
      profile: profile,
      data: spec,
      image: image,
      avatar: avatar,
      marks: marks,
      onOpen: onOpen,
      onBack: onBack,
      onAccept: onAccept,
      builder: (s) => _View(s).build(),
    );
    if (spec['seq'] == 74 && Theme.of(context).brightness != Brightness.dark)
      return Theme(data: ThemeData.dark(), child: body);
    return body;
  }
}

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
final _kit = jsonDecode(theaterCatalog) as PanelData;
const _white = Colors.white;
const _dark = Color(0xff10131a);
const _colors = [
  Color(0xff2867c9),
  Color(0xffc24426),
  Color(0xff007d74),
  Color(0xff8152bc),
];
const _scaleNames = ['主题色', '暖色', '冷色', '紫色'];
const _space = SizedBox(width: 8, height: 8);
const _rule = Divider(height: 18);
String _pad(int j) => j.toString().padLeft(2, '0');
String _time(int k) => _pad(k ~/ 60) + ':' + _pad(k % 60);
String _stamp(DateTime d) => d.toIso8601String().split('T').first;
List<String> _list(dynamic list) => (list as List).cast<String>();

class _View {
  _View(this.s);
  final SceneState s;
  int get i => s.seq;
  String get l => s.layout;
  String get t => s.heading;
  String get note => s.note;
  List<String> get v => s.options;
  Map<String, String> get f => s.fields;
  Map<String, bool> get g => s.flags;
  int numAt(String key, [int def = 0]) => int.tryParse(f[key] ?? '') ?? def;
  String _rewindLabel(double fraction) {
    final remaining = ((1 - fraction) * 100).round();
    String two(int n) => n.toString().padLeft(2, '0');
    return '距直播 '+two(remaining ~/ 60)+':'+two(remaining % 60);
  }

  double val(String key, [double def = 0]) =>
      double.tryParse(f[key] ?? '') ?? def;
  void update(String key, Object x, {bool edit = false}) => s.refresh(() {
    f[key] = '$x';
    if (edit) s.edits++;
  });
  void flip(String key) => s.refresh(() => g[key] = g[key] != true);
  bool get wall => i >= 125 && i <= 155;
  bool get wide => s.w >= 740 && s.w > s.h;
  bool get full => g['全屏'] ?? (_kit['full'] as List).contains(i);
  bool get page => (_kit['pages'] as List).contains(i);
  bool get tight => s.h < 500;
  bool get paid => g['醒目留言'] ?? (l == 'paid');
  int get slot => numAt('选中格');
  int get sound => numAt('出声格', i == 153 ? -1 : 0);
  int get cursor => numAt(
    '回放进度',
    i == 165
        ? 1112
        : i == 173
        ? 1458
        : 485,
  );
  double get speed => val('速度倍率', l == 'speed' ? double.parse(note) : 1.5);
  void go(int seq) {
    final pair = _list(_kit['target']['$seq']);
    if (pair.last != 'main')
      s.widget.onAccept?.call('定位场景', {
        'target': pair.first,
        'stage': pair.last,
      });
    s.open(pair.first);
  }

  void accept(String word) {
    s.send(word);
    s.back();
  }

  void init() {
    if (g['_ready'] == true) return;
    g['_ready'] = true;
    if ([133, 134, 135, 136, 137, 138, 142, 144].contains(i)) f['选中格'] = '1';
    s.tab = _kit['tabs']['$i'] ?? 0;
    s.selected = s.data['defaultIndex'] ?? _kit['choice']['$i'] ?? 0;
    if (l == 'roomMany') s.picked.add(1);
    if (i == 53 || i == 54) f['筛选房间'] = note;
    if (i == 169 || i == 170) f['标题或作者'] = '雪山';
    if (l == 'composer') f['弹幕'] = v.first;
    if (l == 'time') f['时间'] = v.first;
    if (l == 'dates') {
      s.month = DateTime(2026, 11, 1);
      f['起始'] = '2026-11-07';
      f['结束'] = '2026-11-21';
    }
    if (l == 'speed') f['速度倍率'] = note;
    if (l == 'edit' || l == 'prefer' || l == 'rotation' || l == 'filter') {
      for (final x in v.where((a) => a.contains('=')))
        f[x.split('=').first] = x.split('=').last;
    }
    if (i == 113) f['已移除'] = '广告';
  }

  bool get ime =>
      (i == 53 || i == 122) &&
      s.widget.profile.isNotEmpty &&
      g['键盘收起'] != true &&
      MediaQuery.viewInsetsOf(s.context).bottom == 0 &&
      s.h > 565;
  void dismissIme() {
    FocusScope.of(s.context).unfocus();
    s.refresh(() => g['键盘收起'] = true);
  }

  Widget keyboard() {
    final name = i == 53 ? '筛选房间' : '弹幕';
    final field = f[name] ?? '';
    final height = math.min(232.0, s.h * .28);
    return ColoredBox(
      color: s.bg,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          child: Column(
            children: [
              SizedBox(
                height: 25,
                child: Center(child: s.text('键盘示意', size: 12, color: s.dim)),
              ),
              for (final letters in const [
                'QWERTYUIOP',
                'ASDFGHJKL',
                'ZXCVBNM',
              ])
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: letters.length == 10
                          ? 0
                          : letters.length == 9
                          ? 12
                          : 30,
                    ),
                    child: Row(
                      children: [
                        for (final k in letters.split(''))
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: s.touch(
                                k,
                                () => update(
                                  name,
                                  field + k.toLowerCase(),
                                  edit: true,
                                ),
                                Center(child: s.text(k)),
                                color: s.paper,
                                radius: 6,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: Row(
                  children: [
                    s.icon('收起键盘', Icons.keyboard_hide_outlined, dismissIme),
                    Expanded(
                      child: s.touch(
                        '空格',
                        () => update(name, field + ' ', edit: true),
                        Center(child: s.text('空格', size: 13)),
                        color: s.paper,
                        radius: 6,
                      ),
                    ),
                    s.icon(
                      '删除',
                      Icons.backspace_outlined,
                      field.isEmpty
                          ? null
                          : () => update(
                              name,
                              field.characters
                                  .take(field.characters.length - 1)
                                  .toString(),
                              edit: true,
                            ),
                    ),
                    s.button(
                      i == 53 ? '完成' : '发送',
                      i == 53
                          ? dismissIme
                          : field.trim().isEmpty
                          ? null
                          : () {
                              sendLocal();
                              dismissIme();
                            },
                      primary: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget build() {
    init();
    final content = screen();
    if (!ime) return content;
    return Column(
      children: [
        Expanded(child: content),
        keyboard(),
      ],
    );
  }

  Widget screen() {
    if (['floating', 'mini', 'window', 'notice'].contains(l)) return floating();
    if (i == 51 && !s.hide)
      return Stack(
        fit: StackFit.expand,
        children: [
          room(),
          Positioned(
            bottom: tight ? 6 : 78,
            right: 10,
            child: Material(
              elevation: 12,
              borderRadius: BorderRadius.circular(18),
              color: s.paper,
              child: SizedBox(
                width: math.min(368, s.w - 20),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      s.text(t, bold: true),
                      s.hint(note),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          s.button(v[1], () => s.refresh(() => s.hide = true)),
                          s.button(v[0], () => s.send(v[0]), primary: true),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    final bg = wall
        ? multi()
        : (i >= 156 && !(i >= 160 && i <= 166) && i != 173)
        ? library()
        : room();
    if (page && i != 46) return bg;
    return sheet(bg);
  }

  Widget photo(int j) => s.photo(j % 12);
  Widget face(int j, [double side = 32]) =>
      s.photo(j % 12, face: true, side: side);
  Widget white(String word, {double size = 14, int? lines = 1}) =>
      s.text(word, color: _white, size: size, bold: true, lines: lines);
  Widget pill(
    Widget child, {
    double pad = 8,
    Color color = const Color(0x99081524),
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: pad, vertical: 5),
      child: child,
    ),
  );
  Widget key(String n, IconData symbol, VoidCallback act) =>
      s.icon(n, symbol, act, color: _white);
  Widget playerButton(
    String name,
    VoidCallback fn, {
    bool border = false,
    String? label,
    Key? key,
  }) => s.touch(
    name,
    fn,
    Container(
      height: 44,
      constraints: border && wide ? const BoxConstraints(maxWidth: 146) : null,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: !border
          ? null
          : BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white54),
              color: const Color(0x80151c2e),
            ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: white(label ?? name, size: 13)),
          if (border) const Icon(Icons.expand_more, color: _white, size: 16),
        ],
      ),
    ),
    key: key,
  );
  Widget header() => ColoredBox(
    color: s.paper,
    child: Padding(
      padding: EdgeInsets.symmetric(
        vertical: tight ? 1 : 7,
        horizontal: s.w < 360 ? 3 : 9,
      ),
      child: Row(
        children: [
          s.icon('返回', Icons.arrow_back, s.back),
          Expanded(
            child: s.touch(
              '直播间详情',
              () => go(9),
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    face(
                      i == 59
                          ? 3
                          : i == 58
                          ? 4
                          : 0,
                      s.w < 360 ? 27 : 32,
                    ),
                    _space,
                    s.labels(
                      i == 58
                          ? _titles[4]
                          : i == 57 || i == 59
                          ? t
                          : _titles.first,
                      i == 58
                          ? '耳朵电台 · 语音'
                          : i == 110 || i == 115
                          ? '山野阿澈 · 哔哩哔哩'
                          : i == 59
                          ? '日落放映社 · 京东'
                          : i == 57
                          ? '山野阿澈 · 斗鱼'
                          : '山野阿澈 · 斗鱼 · 户外旅行',
                      15,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (wide) s.button('直播回放', () => go(167)),
          s.touch(
            s.following.isEmpty ? '关注' : '已关注',
            () => s.refresh(() {
              if (!s.following.add(0)) s.following.remove(0);
            }),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    s.following.isEmpty
                        ? AstraIcons.heart
                        : AstraIcons.heartActive,
                    color: s.brand,
                    size: 17,
                  ),
                  if (s.w >= 360)
                    s.text(
                      s.following.isEmpty ? ' 关注' : ' 已关注',
                      color: s.brand,
                      size: 13,
                    ),
                ],
              ),
            ),
            color: s.soft,
            radius: 24,
          ),
          s.icon('直播间菜单', AstraIcons.roomMenu, () => go(27)),
        ],
      ),
    ),
  );
  Widget room() {
    if (full) return video();
    final sideWidth = (s.w * val('侧栏宽度', .36)).clamp(305.0, 440.0);
    final level = numAt('弹幕栏高度', 2);
    return ColoredBox(
      color: s.paper,
      child: Column(
        children: [
          header(),
          Expanded(
            child: LayoutBuilder(
              builder: (_, c) {
                final collapsed = g['收起侧栏'] == true;
                if (wide)
                  return Row(
                    children: [
                      Expanded(child: video()),
                      if (collapsed)
                        s.icon(
                          '展开弹幕',
                          Icons.chat_bubble_outline,
                          () => flip('收起侧栏'),
                        )
                      else ...[
                        if (i == 67 || i == 52)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragUpdate: (ev) => update(
                              '侧栏宽度',
                              (val('侧栏宽度', .36) - ev.delta.dx / s.w).clamp(
                                .30,
                                .50,
                              ),
                            ),
                            child: SizedBox(
                              width: 14,
                              child: Center(
                                child: Container(
                                  width: 5,
                                  height: 54,
                                  color: s.dim,
                                ),
                              ),
                            ),
                          ),
                        SizedBox(width: sideWidth, child: messages()),
                      ],
                    ],
                  );
                if (i == 8)
                  return Column(
                    children: [
                      Expanded(child: video()),
                      Row(
                        children: [
                          Expanded(
                            child: Slider(
                              value: level.toDouble(),
                              divisions: 3,
                              max: 3,
                              onChanged: (x) => update('弹幕栏高度', x.round()),
                            ),
                          ),
                          s.button('进入全屏', expand),
                        ],
                      ),
                      if (level > 0)
                        SizedBox(
                          height: c.maxHeight * [0.0, .26, .43, .59][level],
                          child: messages(),
                        ),
                    ],
                  );
                return Column(
                  children: [
                    SizedBox(
                      height: math.min(s.w * 9 / 16, c.maxHeight * .48),
                      width: s.w,
                      child: video(),
                    ),
                    Expanded(child: messages()),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void expand() => s.refresh(() => g['全屏'] = !full);
  Widget controls(double width) {
    final paused = g['暂停'] == true;
    final pause = key(
      paused ? '播放' : '暂停',
      paused ? AstraIcons.play : AstraIcons.playActive,
      () => flip('暂停'),
    );
    final expandKey = key(
      full ? '退出全屏' : '全屏',
      full ? AstraIcons.fullActive : AstraIcons.full,
      expand,
    );
    if (i >= 156)
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 32,
            child: Row(
              children: [
                white(_time(cursor), size: 12),
                Expanded(
                  child: Slider(
                    value: cursor.toDouble(),
                    max: 3600,
                    onChanged: (v) => update('回放进度', v.round()),
                  ),
                ),
                white('60:00', size: 12),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              pause,
              key(
                '后退10秒',
                AstraIcons.rewind,
                () => update('回放进度', math.max(cursor - 10, 0)),
              ),
              key(
                '快进10秒',
                AstraIcons.seekAhead,
                () => update('回放进度', math.min(cursor + 10, 3600)),
              ),
              playerButton('$speed×', () => go(162)),
              key('场次', i==164?AstraIcons.episodesActive:AstraIcons.episodes, () => go(164)),
              expandKey,
            ],
          ),
        ],
      );
    final picking=l=='stream' || l=='streams';
    final q = picking && v.isNotEmpty?v[s.selected.clamp(0,v.length-1)]:width < 344
        ? '原画'
        : width < 378
        ? '1080P60'
        : '原画1080P60';
    return Row(
      children: [
        pause,
        key('刷新', i == 13 || i == 60 ? AstraIcons.refreshActive : AstraIcons.refresh, () => s.send('刷新')),
        for (int j = 0; j < 2; j++)
          s.touch(
            j == 0 ? '弹幕开关' : '弹幕设置',
            j == 0 ? () => flip('隐藏弹幕') : () => go(76),
            SizedBox.square(
              dimension: 44,
              child: Center(
                child: Icon(
                  j == 1 ? (l == 'chatPrefs' ? AstraIcons.tuneActive : AstraIcons.tune) :
                      g['隐藏弹幕'] == true ? AstraIcons.dan : AstraIcons.danActive,
                  color: Colors.white, size: 24,
                ),
              ),
            ),
            key: ValueKey('dan-$j'),
          ),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: playerButton(
                picking?q:'原画1080P60',
                () => go(29),
                border: true,
                label: q,
                key: const ValueKey('quality-hit'),
              ),
            ),
          ),
        ),
        expandKey,
      ],
    );
  }

  Widget top() {
    if (i == 16)
      return Row(
        children: [
          playerButton('回看 19:30 · 节目单', () => action('节目单')),
          const Spacer(),
          if (s.w<400) key('返回直播', AstraIcons.liveEdge, () => go(12))
          else playerButton('返回直播', () => go(12)),
        ],
      );
    if (full)
      return Row(
        children: [
          key('退出全屏', Icons.arrow_back, expand),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: l == 'hud'
                  ? pill(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (i != 65) ...[
                            white(v.first, size: 12),
                            const Icon(
                              Icons.battery_full,
                              size: 15,
                              color: _white,
                            ),
                            white(v[1] + ' · ', size: 12),
                          ],
                          Flexible(child: white(v.last, size: 12)),
                        ],
                      ),
                    )
                  : white(i >= 156 ? '雪山之巅 · 回放' : '雪山之巅'),
            ),
          ),
          if (i != 66 && i < 156)
            Stack(
              children: [
                key('醒目留言', Icons.chat_bubble_outline, () {
                  s.refresh(() => g['已读'] = true);
                  go(88);
                }),
                if (i == 118 && g['已读'] != true)
                  Positioned(
                    top: 1,
                    right: 0,
                    child: IgnorePointer(
                      child: CircleAvatar(
                        radius: 9,
                        backgroundColor: const Color(0xffb72242),
                        child: white('3', size: 11),
                      ),
                    ),
                  ),
              ],
            ),
          key('菜单', AstraIcons.roomMenu, () => go(27)),
        ],
      );
    if (i >= 156)
      return Row(
        children: [
          white('直播回放'),
          const Spacer(),
          if (s.w<400) key('返回直播', AstraIcons.liveEdge, () => go(12))
          else playerButton('返回直播', () => go(12)),
        ],
      );
    return Row(
      children: [
        key('切换直播间', AstraIcons.switchRoom, () => go(40)),
        const Spacer(),
        key('仅音频', AstraIcons.listen, () => go(15)),
        key('投屏', AstraIcons.cast, () => action('投屏')),
        key('小窗', AstraIcons.pip, () => go(25)),
      ],
    );
  }

  Future<void> _previewStackMessage(String sender, String text) async {
    final spec = _catalog['ui.chat.message@main'] as PanelData;
    final command = await showModalBottomSheet<String>(
      context: s.context, useSafeArea: true, showDragHandle: true,
      builder: (context) => ListView(shrinkWrap: true, children: [
        ListTile(title: Text(text), subtitle: Text(sender)),
        for (final option in _list(spec['options']))
          ListTile(title: Text(option), onTap: () => Navigator.pop(context, option)),
      ]),
    );
    if (command == null || !s.mounted) return;
    f['选中昵称'] = sender;
    f['选中消息'] = text;
    s.send(command);
  }

  Widget _previewStack(double width,double height) {
    final row = MediaQuery.textScalerOf(s.context).scale(15) * 1.32 + 13;
    final slots = ((height - 130) / row).floor().clamp(0,4).toInt();
    final examples = (_kit['chats'] as List).take(4).skip(4-slots);
    return Align(alignment: Alignment.bottomLeft, child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.min(width*.83,360.0)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final sample in examples)
            Padding(padding: const EdgeInsets.only(top: 4), child: s.touch(
              _list(sample).join(' '),
              () => _previewStackMessage(_list(sample).first, _list(sample).last),
              Padding(padding: const EdgeInsets.symmetric(horizontal:8,vertical:4),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text:_list(sample).first+'：',
                      style:const TextStyle(color:Color(0xffc4d8ff),fontWeight:FontWeight.w600)),
                  TextSpan(text:_list(sample).last),
                ]),style:const TextStyle(fontSize:15,height:1.32,color:Colors.white),
                    maxLines:1,overflow:TextOverflow.ellipsis)),
              radius:8,color:const Color(0x99000000),
            )),
        ],
      ),
    ));
  }

  Widget video() => LayoutBuilder(
    builder: (_, c) {
      final quiet = i == 18 && g['解锁'] != true, audio = i == 15 || i == 58;
      final error = [13, 14, 60, 61, 62].contains(i) && !s.reloaded;
      final vertical = [8, 19, 20, 59, 90, 114].contains(i);
      final idx = i == 59
          ? 3
          : i == 21
          ? 1
          : i == 58
          ? 4
          : 0;
      final pos = math.min(16.0, math.max(6.0, c.maxWidth * .01));
      Widget fly(String msg) => Text(
        msg,
        style: TextStyle(
          color: _white,
          fontSize: c.maxWidth > 700 ? 20 : 15,
          fontWeight: FontWeight.w700,
          shadows: const [
            Shadow(color: Colors.black, blurRadius: 4, offset: Offset(1, 1)),
          ],
        ),
      );
      return ColoredBox(
        color: _dark,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if ((i != 13 && i != 61) || s.reloaded)
              if (vertical || audio) ...[
                Opacity(
                  opacity: .55,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: photo(idx),
                  ),
                ),
                if (vertical)
                  Center(
                    child: AspectRatio(aspectRatio: 9 / 16, child: photo(idx)),
                  ),
              ] else
                Transform.scale(
                  scale: i == 22 && g['复位'] != true ? 1.5 : 1,
                  child: photo(idx),
                ),
            if (quiet)
              Align(
                alignment: const Alignment(.92, 0),
                child: pill(
                  key('解锁', AstraIcons.lockActive, () => flip('解锁')),
                  pad: 2,
                ),
              )
            else ...[
              if (wide || full || i == 8) ...[
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: math.min(116, c.maxHeight * .36),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xaa060918), Color(0x00060918)],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: math.min(132, c.maxHeight * .46),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00030812), Color(0xd9030812)],
                      ),
                    ),
                  ),
                ),
              ] else
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x99060918),
                        Colors.transparent,
                        Colors.transparent,
                        Color(0xd9030812),
                      ],
                      stops: [0, .35, .55, 1],
                    ),
                  ),
                ),
              if (!audio &&
                  !error &&
                  g['隐藏弹幕'] != true &&
                  l != 'portraitChat' &&
                  ![21, 63, 107, 109, 117, 165, 173].contains(i))
                Positioned(
                  top: math.max(54.0, c.maxHeight * .19),
                  right: c.maxWidth * .11,
                  child: fly('今天的光线真美'),
                ),
              if (i == 89) ...[
                Align(
                  alignment: const Alignment(-.75, -.32),
                  child: fly('想去旅行'),
                ),
                Align(
                  alignment: const Alignment(-.3, .52),
                  child: fly('这风景值得等'),
                ),
              ],
              if (!audio && !error)
                Positioned(top: pos, left: pos, right: pos, child: top()),
              if (audio || error || i == 21)
                Center(
                  child: pill(
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (audio || i == 21)
                          face(idx, 48)
                        else
                          Icon(
                            i == 13 || i == 60
                                ? Icons.timelapse
                                : i == 61
                                ? Icons.nights_stay
                                : Icons.wifi_off,
                            color: _white,
                          ),
                        _space,
                        white(i == 60 ? '缓冲中' : t),
                        if (i == 58)
                          playerButton(
                            g['暂停'] == true ? '继续收听' : '暂停收听',
                            () => flip('暂停'),
                          )
                        else if (audio)
                          s.button('恢复视频', () => go(12), primary: true)
                        else if (i == 21) ...[
                          white(note, size: 13),
                          white(v.first),
                        ] else if (i != 13 && i != 60)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              s.button(
                                v[0],
                                () => i == 61
                                    ? go(167)
                                    : s.refresh(() => s.reloaded = true),
                                primary: true,
                              ),
                              playerButton(v[1], () => go(i == 61 ? 40 : 48)),
                            ],
                          ),
                      ],
                    ),
                    pad: 12,
                    color: [14, 21, 60, 62].contains(i)
                        ? const Color(0xc0111a2b)
                        : Colors.transparent,
                  ),
                ),
              if (i == 22 && g['复位'] != true)
                Center(
                  child: SizedBox(
                    width: 156,
                    child: pill(playerButton('1.5× · 还原画面', () => flip('复位'))),
                  ),
                ),
              if (i == 19 || i == 20)
                Positioned(
                  bottom: 70,
                  left: 10,
                  right: 10,
                  child: Center(
                    child: pill(
                      white(i == 19 ? '从中间上滑恢复弹幕栏' : t + ' · 竖屏 · 解码器', size: 13),
                    ),
                  ),
                ),
              if (i == 63)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 74,
                  child: Center(
                    child: pill(
                      SizedBox(
                        width: math.min(380.0, c.maxWidth * .8),
                        child: Row(
                          children: [
                            Expanded(child: knob('增益', onVideo: true)),
                            playerButton('恢复默认', () => update('增益', 0)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (i == 107 || i == 109 || i == 117)
                Align(
                  alignment: const Alignment(-.8, .48),
                  child: GestureDetector(
                    onTap: i==107?null:() => update('连击', numAt('连击', i==109?36:999) + 1),
                    child: pill(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (i == 107)
                            const Icon(
                              Icons.rocket_launch,
                              color: _white,
                              size: 38,
                            )
                          else
                            face(1),
                          _space,
                          if (i == 107)
                            white('小梨 · 送出火箭')
                          else
                            Flexible(child:Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                white(i == 117 ? '想去旅行的小梨' : '小梨'),
                                white('送出小电视', size: 12),
                              ],
                            )),
                          if (i != 107) ...[
                            _space,
                            white(
                              '×' + numAt('连击', i==109?36:999).toString(),
                              size: 18,
                            ),
                          ],
                        ],
                      ),
                      color: const Color(0xc173305c),
                    ),
                  ),
                ),
              if (l == 'portraitChat' && g['隐藏弹幕'] != true)
                Positioned(
                  left: 10, right: 10, top: 60, bottom: 66,
                  child: _previewStack(c.maxWidth,c.maxHeight),
                ),
              if (i == 165 || i == 173)
                Positioned(
                  bottom: 98,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 150,
                        height: 92,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            photo(0),
                            Center(
                              child: pill(
                                white(t + ' ' + _time(cursor), size: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (!error && !audio)
                Positioned(
                  left: pos,
                  right: pos,
                  bottom: pos,
                  child: controls(c.maxWidth - 2 * pos),
                ),
            ],
          ],
        ),
      );
    },
  );

  Widget notice(String words, String button, VoidCallback act) => ColoredBox(
    color: s.soft,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Row(
        children: [
          Expanded(child: s.text(words, lines: 2, size: 13)),
          s.button(button, act),
        ],
      ),
    ),
  );
  void sendLocal() {
    final draft = (f['弹幕'] ?? '').trim();
    if (draft.isEmpty) return;
    s.refresh(() {
      final count = numAt('消息数') + 1;
      f['消息数'] = '$count';
      f['本机$count'] = draft;
      f['弹幕'] = '';
      s.edits++;
    });
    s.send('发送本地弹幕');
  }

  Widget compose() => _LocalDraft(
    key: ValueKey(s.edits), initial: f['弹幕'] ?? '', buildRow: _composeRow,
  );

  Widget _composeRow(TextEditingController draft) => Padding(
    padding: EdgeInsets.symmetric(vertical: tight ? 5 : 10, horizontal: 6),
    child: Row(
      children: [
        s.icon('本地互动', AstraIcons.localTools, () => go(99)),
        Expanded(
          child: s.input(
            '弹幕',
            '',
            bare: true,
            controller: draft, limit: 120,
            label: const LocalMessageVisibility(),
            submit: (_) {
              if (canSubmitLocalMessage(draft.value)) sendLocal();
            },
          ),
        ),
        const SizedBox(width: 6),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: draft,
          builder: (_, value, _) {
            final enable = canSubmitLocalMessage(value);
            return s.touch(
              '发送本地弹幕',
              enable ? sendLocal : null,
              SizedBox.square(
                dimension: 44,
                child: Icon(
                  enable ? AstraIcons.sendActive : AstraIcons.send,
                  size: 23,
                  color: enable ? _white : s.brand,
                ),
              ),
              key: const ValueKey('send-local'),
              color: enable ? const Color(0xff225ec7) : s.soft,
              radius: 24,
            );
          },
        ),
      ],
    ),
  );
  Widget chatLine(String name, String phrase, int j) {
    final gift = phrase.startsWith('送出') || phrase.startsWith('送给 '), local = name == '本机';
    return s.touch(
      '$name $phrase',
      () {
        f['选中昵称'] = name;
        f['选中消息'] = phrase;
        go(86);
      },
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 42),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (local || gift || j % 3 == 0) ...[
                pill(
                  s.text(
                    local
                        ? '本机'
                        : gift
                        ? '礼物'
                        : 'Lv.24',
                    size: 11,
                    color: s.brand,
                  ),
                  pad: 6,
                  color: s.soft,
                ),
                _space,
              ],
              if (i == 116 && j == 0)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      s.text(name, color: s.brand, bold: true),
                      s.text(phrase, lines: null),
                    ],
                  ),
                )
              else
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 14,
                        color: gift ? s.bad : s.ink,
                        height: 1.68,
                      ),
                      children: [
                        TextSpan(
                          text: '$name  ',
                          style: TextStyle(
                            color: s.brand,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(text: phrase),
                        if (i == 123 && j == 0) ...[
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Icon(
                              Icons.sentiment_satisfied_alt,
                              color: s.brand,
                              size: 18,
                            ),
                          ),
                          const TextSpan(text: ' [赞]'),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _paidExample(int filter) {
    final category=numAt('留言类型'),tier=numAt('留言金额');
    final all=i==119?<List<dynamic>>[]:(_kit['paidExamples'] as List).cast<List<dynamic>>();
    final visible=all.where((e){
      final member=e[6]==true,active=e[5]==true;
      if (filter==1 && !active || filter==2 && g['已读']==true || filter==3 && active ||
          category==1 && member || category==2 && !member) return false;
      final amount=e[2] as int;
      final group=e[3]!='元'?4:amount<50?1:amount<100?2:3;
      return tier==0 || !member && tier==group;
    }).toList();
    final active=visible.where((e)=>e[5]==true).length;
    Map<String,int> totals(List<List<dynamic>> rows) {
      final amounts=<String,int>{};
      for (final row in rows) {
        final price=row[2] as int;
        amounts.update(row[3] as String,(n)=>n+price,ifAbsent:()=>price);
      }
      return amounts;
    }
    String money(List<List<dynamic>> rows)=>totals(rows).entries
        .map((e)=>e.value.toString()+' '+e.key).join(' · ');
    final people=<String,List<List<dynamic>>>{};
    for (final row in visible) {
      (people[row.first as String]??=[]).add(row);
    }
    int score(List<List<dynamic>> rows)=>totals(rows).values.reduce((a,b)=>a>b?a:b);
    final top=people.entries.toList()..sort((a,b){
      final diff=score(b.value).compareTo(score(a.value));
      return diff==0?b.value.length.compareTo(a.value.length):diff;
    });
    return [
      s.tabs(['全部状态','当前','未读','本次观看历史'],current:filter,select:(n)=>update('醒目筛选',n)),
      s.tabs(['全部类型','醒目留言','舰长及会员'],current:category,select:(n)=>s.refresh((){
        f['留言类型']=n.toString();
        f['留言金额']='0';
      })),
      if (category!=2) s.tabs(['全部金额','不足 50 元','50 至不足 100 元','100 至不足 500 元','其他单位'],
        current:tier,select:(n)=>update('留言金额',n)),
      Container(margin:const EdgeInsets.symmetric(vertical:10),padding:const EdgeInsets.all(14),
        decoration:BoxDecoration(color:s.soft,borderRadius:BorderRadius.circular(14)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          s.button(g['收起统计']==true?'展开统计':'收起统计',()=>flip('收起统计')),
          s.text('筛选结果 · '+visible.length.toString()+' / '+all.length.toString()+' 条',bold:true),
          s.hint(people.length.toString()+' 位发送者 · '+active.toString()+' 条生效中 · '+
              (visible.length-active).toString()+' 条已结束'),
          if (g['收起统计']!=true && visible.isNotEmpty) ...[
            s.text(money(visible),bold:true),
            s.hint('主要发送者 · 前五名'),
            for (final (k,person) in top.take(5).indexed)
              s.hint((k+1).toString()+'　'+person.key+' · '+person.value.length.toString()+' 条 · '+money(person.value)),
          ],
        ])),
      s.hint('本场保留 '+all.length.toString()+' / 500 条。各单位分列，离开房间清空。'),
      if (visible.isEmpty) s.hint(i==119?note:'暂无符合条件的醒目留言'),
      for (final (j,row) in visible.indexed)
        Container(decoration:BoxDecoration(color:s.soft,borderRadius:BorderRadius.circular(14)),
          margin:const EdgeInsets.only(top:10),padding:const EdgeInsets.all(14),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[face(j),_space,s.labels(row.first as String,row[4] as String),
              s.text(money([row]),bold:true)]),
            _space,s.text(row[1] as String),s.hint(row[5]==true?'生效中':'已结束'),
          ])),
    ];
  }

  Widget messages() {
    final filter = numAt('醒目筛选'), cnt = numAt('消息数');
    return ColoredBox(
      color: s.paper,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.all(tight ? 2 : 7),
            child: Row(
              children: [
                Expanded(
                  child: s.tabs(
                    ['弹幕列表', '醒目留言'],
                    current: paid ? 1 : 0,
                    select: (j) => s.refresh(() {
                      g['醒目留言'] = j == 1;
                      if (j == 1) g['已读'] = true;
                    }),
                  ),
                ),
                if (wide)
                  s.icon('收起侧栏', Icons.close, () => flip('收起侧栏'))
                else
                  s.icon('弹幕设置', AstraIcons.tune, () => go(76)),
              ],
            ),
          ),
          Divider(height: 1, color: s.dim.withValues(alpha: .18)),
          Expanded(
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (paid) ...[
                    ..._paidExample(filter),
                  ] else ...[
                    if (i == 115 && !s.hide)
                      notice(note, '知道了', () => s.refresh(() => s.hide = true)),
                    Center(
                      child: s.hint(
                        i == 13
                            ? '正在连接弹幕服务器'
                            : i == 110 || i == 120 && !s.hide
                            ? '弹幕连接暂时中断'
                            : '弹幕服务器连接正常',
                      ),
                    ),
                    for (int j = cnt; j > 0; j--)
                      chatLine('本机', f['本机$j']!, -j),
                    if (i != 13)
                      for (final (j, x) in (_kit['chats'] as List).indexed)
                        chatLine(
                          i == 116 && j == 0
                              ? '一只爱旅行爱爬山也爱摄影的小梨'
                              : i == 115 && j == 1
                              ? '访客'
                              : x[0],
                          i == 116 && j == 0 ? '山顶风景真好。日落前能看到云海吗？' : x[1],
                          j,
                        ),
                  ],
                ],
              ),
            ),
          ),
          if (i == 120 && !s.hide)
            notice(note, v.first, () {
              s.send(v.first);
              s.refresh(() => s.hide = true);
            }),
          Divider(height: 1, color: s.dim.withValues(alpha: .18)),
          compose(),
        ],
      ),
    );
  }

  Widget floating() {
    String local(String name)=>ClientWords.of(s.context,name);
    final actions = i == 45
        ? v
        : [25, 72].contains(i)
        ? ['恢复', '静音', '弹幕', '画中画', '关闭']
        : ['恢复', '暂停', '静音', '关闭'];
    final icons = {
      '恢复': AstraIcons.full,
      '暂停': g['暂停'] == true ? AstraIcons.play : Icons.pause_rounded,
      '静音': g['静音'] == true ? AstraIcons.sound : AstraIcons.soundActive,
      '弹幕': g['弹幕'] == true ? AstraIcons.dan : AstraIcons.danActive,
      '画中画': AstraIcons.pip,
      '关闭': Icons.close,
      '停止': Icons.stop_rounded,
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        library(),
        Positioned(
          right: 12,
          bottom: 24,
          child: Material(
            elevation: 14,
            clipBehavior: Clip.antiAlias,
            color: _dark,
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              width: math.min(s.w - 24, i == 71 ? 550 : 310),
              height: math.min(
                s.h * .8,
                i == 71
                    ? 310
                    : i == 45
                    ? 129
                    : 190,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (i == 45)
                    Positioned(
                      left: 15,
                      right: 15,
                      top: 16,
                      child: Row(
                        children: [
                          face(0),
                          _space,
                          Expanded(child: white('$t\n'+note.split(' · ').first+' · '+
                              local(g['暂停']==true?'已暂停':'正在播放'),lines:3)),
                        ],
                      ),
                    )
                  else
                    photo(i == 71 ? 1 : 0),
                  if (i == 71 || i == 72 && g['弹幕'] != true)
                    Positioned(
                      top: 24,
                      left: 18,
                      child: pill(
                        white(
                          i == 71 ? t : '小梨  山顶风景真好\n海盐  今天好漂亮',
                          size: 13,
                          lines: 2,
                        ),
                      ),
                    ),
                  Positioned(
                    bottom: 6,
                    left: 6,
                    right: 6,
                    child: pill(
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final x in actions)
                            key(local(x=='暂停' && g[x]==true ? '继续播放' :
                                x=='静音' && g[x]==true ? '取消静音' : x), icons[x]!, () {
                              if (x == '恢复') {
                                go(12);
                              } else if (x == '画中画') {
                                s.open('ui.system.pip');
                              } else if (x == '关闭' || x == '停止') {
                                s.back();
                              } else {
                                flip(x);
                                s.send(x);
                              }
                            }),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget find(String name, String prompt, {List<Widget> tail = const []}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Expanded(child: s.input(name, '', bare: true, prompt: prompt)),
            if ((f[name] ?? '').isNotEmpty)
              s.icon('清空搜索', Icons.close, () => update(name, '', edit: true)),
            ...tail,
          ],
        ),
      );
  Widget library() {
    final media = i >= 174,
        terms = (f['标题或作者'] ?? '').toLowerCase().split(RegExp(r'\s+'))
            .where((word)=>word.isNotEmpty).toList(),
        history = i == 158 && s.tab == 1;
    final sources = media
        ? ['哔哩哔哩', '斗鱼', '虎牙', 'YouTube']
        : [158, 167].contains(i)
        ? v
        : ['主播回放', '分集'];
    final limit = numAt('加载数量', [171, 172].contains(i) && s.w < 600 ? 6 : 8);
    final hits =
        [
              for (int j = 0; j < limit; j++)
                (j + 3 * (s.tab + numAt('分类') + s.offset)) % 12,
            ]
            .where(
              (k) =>
                  (i != 170 || s.hide) &&
                  terms.every((_titles[k]+' '+_names[k]).toLowerCase().contains),
            )
            .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(7),
          child: Row(
            children: [
              s.icon('返回', Icons.arrow_back, s.back),
              s.labels(
                media
                    ? '公开视频'
                    : i == 158
                    ? '斗鱼回放'
                    : '直播回放',
                '',
                18,
              ),
              if (history)
                s.icon('清空记录', Icons.delete_outline, () => go(159))
              else if (media)
                s.icon('换一批', AstraIcons.refresh, () => s.refresh(() => s.offset++))
              else
                s.icon('合集', AstraIcons.rows, () => go(156)),
            ],
          ),
        ),
        Expanded(
          child: NotificationListener<ScrollEndNotification>(
            onNotification: (n) {
              if (n.metrics.axis == Axis.vertical &&
                  n.metrics.extentAfter < 36 &&
                  limit < 12 &&
                  i != 172 &&
                  (i != 171 || s.reloaded)) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (s.mounted) update('加载数量', 12);
                });
              }
              return false;
            },
            child: SingleChildScrollView(
              primary: false,
              padding: EdgeInsets.all(s.inset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  s.tabs(sources),
                  if (media)
                    s.tabs(
                      ['热门', '科技与数码', '美食', '旅行'],
                      current: numAt('分类'),
                      select: (j) => update('分类', j),
                    ),
                  find(
                    '标题或作者',
                    '搜索标题或作者',
                    tail: media
                        ? [
                            s.icon('筛选', Icons.filter_list, () => go(174)),
                            s.icon('排序', Icons.sort, () => go(175)),
                          ]
                        : [
                            s.icon(
                              '日期范围',
                              Icons.calendar_today_outlined,
                              () => go(157),
                            ),
                          ],
                  ),
                  if ([169, 170].contains(i) && !s.hide)
                    Row(
                      children: [
                        s.labels(note),
                        if (i != 170) s.button('重置', reset),
                      ],
                    ),
                  if (hits.isEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 42),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(AstraIcons.search, size: 28, color: s.dim),
                            s.hint('没有匹配的视频'),
                            if (!media) s.button('扩大日期范围', () => go(157)),
                            s.button('重置', reset, active: true),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    s.grid([
                      for (final (j, x) in hits.indexed)
                        s.touch(
                          _titles[x],
                          () {
                            f['选片'] = _titles[x];
                            if (media) {
                              s.send('播放视频');
                            } else {
                              go(166);
                            }
                          },
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AspectRatio(
                                aspectRatio: 16 / 9,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    photo(x),
                                    Positioned(
                                      right: 6,
                                      bottom: 6,
                                      child: pill(
                                        white(
                                          (19 + j).toString() + ':26',
                                          size: 11,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(9),
                                child: Row(
                                  children: [
                                    s.labels(
                                      _titles[x],
                                      _names[x] +
                                          ' · ' +
                                          (media
                                              ? sources[s.tab]
                                              : (s.w < 360 ? '11/' : '11 月 ') +
                                                    (24 - j).toString() +
                                                    '日'),
                                      s.w < 600 ? 13 : 15,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          color: s.paper,
                        ),
                    ], math.max(2, s.w ~/ 220)),
                    if (i == 171 && !s.reloaded)
                      notice(note, '重试', () {
                        s.refresh(() => s.reloaded = true);
                        update('加载数量', 12);
                      })
                    else if (i == 172 || limit == 12)
                      s.hint('已全部加载 · 共 ' + hits.length.toString() + ' 条')
                    else
                      s.button('加载更多', () => update('加载数量', 12)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget thumb(int x) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: SizedBox(width: 82, height: 48, child: photo(x)),
  );
  List<Widget> rooms() {
    final many = l == 'roomMany',
        switcher = wall || [40, 41, 53, 54].contains(i);
    final opts = switcher && !wall
        ? ['关注', '来源', '历史', '回放', '列表']
        : wall
        ? (l == 'multi' || l == 'multiPick' || l == 'swap'
              ? v
              : ['关注', '历史', '来源'])
        : v;
    final start = [4, 6, 137].contains(i)
        ? 5
        : i == 138
        ? 9
        : 0;
    final hits = [for (int j = 0; j < 12; j++) (start + j + 3 * s.tab) % 12]
        .where((k) => (_names[k] + _titles[k]).contains(f['筛选房间'] ?? ''))
        .toList();
    return [
      s.tabs(
        opts,
        select: (j) {
          if (!wall && switcher && j == 3) {
            go(167);
          } else {
            s.refresh(() => s.tab = j);
          }
        },
      ),
      find(
        '筛选房间',
        '搜索主播或直播间',
        tail: [
          if (switcher && !wall)
            s.icon('换台偏好', AstraIcons.prefs, () => go(2)),
        ],
      ),
      if (many)
        Row(
          children: [
            s.button('全选', () => s.refresh(() => s.picked.addAll(hits))),
            s.button(
              '反选',
              () => s.refresh(() {
                for (final x in hits) {
                  if (!s.picked.add(x)) s.picked.remove(x);
                }
              }),
            ),
            const Spacer(),
            s.text('已选 ' + s.picked.length.toString() + ' 间', color: s.dim),
          ],
        ),
      if (hits.isEmpty) s.hint('没有符合条件的直播间'),
      for (final (j, k) in hits.indexed)
        Builder(
          builder: (_) {
            final exists = s.order.take(4).toList().indexOf(k),
                active = many
                    ? s.picked.contains(k)
                    : wall
                    ? exists >= 0
                    : k == 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: s.touch(
                _names[k],
                () {
                  if (many) {
                    s.refresh(() {
                      if (!s.picked.add(k)) s.picked.remove(k);
                    });
                    return;
                  }
                  final pos = l == 'multiPick' ? 1 : slot;
                  if (wall)
                    s.refresh(() {
                      if (exists >= 0) s.order[exists] = s.order[pos];
                      s.order[pos] = k;
                    });
                  f['主播'] = _names[k];
                  s.send(wall ? '为选中格换台' : '选择直播间');
                  if (!page) s.back();
                },
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 7,
                    horizontal: 6,
                  ),
                  child: Row(
                    children: [
                      thumb(k),
                      _space,
                      s.labels(
                        _names[k],
                        wall && exists >= 0
                            ? '第 ' + (exists + 1).toString() + ' 格'
                            : !wall && k == 0
                            ? '正在观看'
                            : (!wall && s.tab == 2
                                      ? _pad(12 - j) + ':25 · '
                                      : '') +
                                  _titles[k],
                      ),
                      if (many)
                        Icon(
                          active
                              ? Icons.check_box
                              : Icons.check_box_outline_blank,
                          size: 21,
                          color: s.brand,
                        ),
                    ],
                  ),
                ),
                color: active ? s.soft : null,
              ),
            );
          },
        ),
    ];
  }

  void swap(int a, int b) => s.refresh(() {
    final x = s.order[a];
    s.order[a] = s.order[b];
    s.order[b] = x;
    if (sound == a) {
      f['出声格'] = '$b';
    } else if (sound == b) {
      f['出声格'] = '$a';
    }
    f['选中格'] = '$a';
  });
  void changeSound(int j) => s.refresh(() {
    f['出声格'] = sound == j ? '-1' : '$j';
    f['选中格'] = '$j';
  });
  Widget cell(int j, bool small) {
    if (l=='restoreWall') {
      return ColoredBox(color:const Color(0xff20242c),child:Center(child:Text(
        ClientWords.of(s.context,'画面 {slot}',args:{'slot':j+1}),
        style:const TextStyle(color:Colors.white70),maxLines:1,overflow:TextOverflow.ellipsis)));
    }
    final k = s.order[j], audible = sound == j;
    return LayoutBuilder(
      builder: (_, c) => Stack(
        fit: StackFit.expand,
        children: [
          s.touch(
            '第' + (j + 1).toString() + '格 ' + _names[k],
            () => update('选中格', j),
            photo(k),
            radius: 0,
          ),
          if (!small)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ColoredBox(
                color: Colors.black45,
                child: Row(
                  children: [
                    if (c.maxWidth > 70)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: GestureDetector(
                            onTap: () => update('选中格', j),
                            child: white(
                              (j + 1).toString() + ' · ' + _names[k],
                              size: 12,
                            ),
                          ),
                        ),
                      ),
                    if (c.maxWidth >= 44)
                      key(
                        (audible ? '静音' : '在此出声') +
                            ' 第' +
                            (j + 1).toString() +
                            '格',
                        audible ? AstraIcons.soundActive : AstraIcons.sound,
                        () => changeSound(j),
                      ),
                  ],
                ),
              ),
            ),
          if (!small && slot == j)
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.fromBorderSide(
                    BorderSide(color: Color(0xff84bdff), width: 3),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget mosaic({bool small = false}) => ColoredBox(
    color: _dark,
    child: LayoutBuilder(
      builder: (_, c) {
        final overlay = l == 'swap' || small;
        final w = c.maxWidth,
            h = c.maxHeight,
            gap = math.min(val('边距', 8), h * .12),
            r = val('圆角', 10),
            aux = val('辅画面大小', 25) / 100;
        if (!overlay)
          return Padding(
            padding: const EdgeInsets.all(5),
            child: Column(
              children: [
                for (int y = 0; y < 2; y++)
                  Expanded(
                    child: Row(
                      children: [
                        for (int x = 0; x < 2; x++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: cell(y * 2 + x, false),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        final mode = l == 'presets' ? s.selected : 0;
        final loc = f['值位置'] ?? '右上角', shape = f['值形状'] ?? '圆角矩形';
        return Stack(
          fit: StackFit.expand,
          children: [
            cell(0, small),
            for (int j = 1; j <= numAt('辅画面数量', 3); j++)
              Positioned(
                top: mode == 1
                    ? h * .70
                    : gap +
                          (loc.contains('下') ? 3 - j : j - 1) *
                              (h * .73 - gap * 2) /
                              2,
                right: mode == 0
                    ? loc.startsWith('左')
                          ? w * (1 - aux) - gap
                          : gap
                    : gap + (j - 1) * w * .31,
                width: shape == '圆形' ? h * .27 : w * aux,
                height: h * .27,
                child: Opacity(
                  opacity: val('辅画面透明度', 88) / 100,
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      border: Border.all(color: _colors[numAt('颜色')], width: 2),
                      borderRadius: BorderRadius.circular(
                        shape == '圆形'
                            ? h
                            : shape == '矩形'
                            ? 0
                            : r,
                      ),
                    ),
                    child: cell(j, small),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
  // Preview identities travel with rooms when two cells trade places.
  Widget roomRecorder({bool dark=false}) {
    final room=s.order[slot],name=_names[room],stamp='recording.$room';
    final active=g[stamp]==true;
    bool current()=>s.mounted && s.order[slot]==room && (g[stamp]==true)==active;
    String local(String text)=>ClientWords.of(s.context,text,role:'recorder');
    final caption=local(active?'停止录制':'开始录制');
    void toggle() {
      if(current()) flip(stamp);
    }
    Future<void> options() async {
      if(!current())return;
      var quality=numAt('quality.$room'),chat=numAt('chat.$room');
      var editing=false;
      final action=await showModalBottomSheet<String>(
        context:s.context,useSafeArea:true,isScrollControlled:true,showDragHandle:true,
        builder:(ctx)=>StatefulBuilder(builder:(ctx,draw){
          Widget choices(List<String> names,int chosen,ValueChanged<int> change)=>Wrap(
            spacing:6,runSpacing:4,children:[
              for(final (j,text) in names.indexed)
                ChoiceChip(label:Text(local(text)),selected:j==chosen,onSelected:(_)=>draw(()=>change(j))),
            ]);
          return SafeArea(top:false,child:SingleChildScrollView(
            padding:const EdgeInsets.fromLTRB(16,0,16,16),
            child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(name,style:Theme.of(ctx).textTheme.titleMedium),
              if(editing)...[
                const SizedBox(height:14),
                Text(local('本房间画质')),
                choices(const ['跟随全局','原画','蓝光8M','蓝光4M','超清','流畅'],quality,(n)=>quality=n),
                const SizedBox(height:12),
                Text(local('本房间弹幕')),
                choices(const ['跟随全局','保存弹幕','不保存弹幕'],chat,(n)=>chat=n),
                OverflowBar(children:[
                  TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(local('取消'))),
                  FilledButton(onPressed:()=>Navigator.pop(ctx,'apply'),child:Text(local('下次录制生效'))),
                ]),
              ] else ...[
                ListTile(title:Text(caption),onTap:()=>Navigator.pop(ctx,'toggle')),
                ListTile(title:Text(local('本房间录制参数')),onTap:()=>draw(()=>editing=true)),
                ListTile(title:Text(local('录制中心')),onTap:()=>Navigator.pop(ctx,'library')),
              ],
            ])));
        }),
      );
      if(!current()) return;
      if(action=='toggle') toggle();
      if(action=='library') s.open('ui.record.filters');
      if(action=='apply') s.refresh((){
        f['quality.$room']='$quality';
        f['chat.$room']='$chat';
      });
    }
    return GestureDetector(onSecondaryTap:options,child:IconButton(
      tooltip:caption+' · '+name,onPressed:toggle,onLongPress:options,
      icon:Icon(active?AstraIcons.recActive:AstraIcons.rec,
          color:active?const Color(0xffff535e):dark?_white:null),
    ));
  }

  Widget multi() {
    if (l=='restoreWall') {
      return Column(children:[
        Expanded(child:mosaic()),
        Row(children:[
          s.icon(ClientWords.of(s.context,'返回'),Icons.arrow_back,s.back),
          Flexible(child:s.button(ClientWords.of(s.context,'选择直播间'),()=>go(136),primary:true)),
        ]),
      ]);
    }
    final hidden = g['收起侧栏'] == true;
    final grid = Column(
      children: [
        Expanded(child: mosaic()),
        if (i == 152)
          ColoredBox(
            color: _dark,
            child: LayoutBuilder(builder:(_,area)=>SingleChildScrollView(
              scrollDirection:Axis.horizontal,primary:false,
              child:ConstrainedBox(constraints:BoxConstraints(minWidth:area.maxWidth),
                child:Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
                  key(ClientWords.of(s.context,g['暂停']==true?'继续播放':v[0]),
                    g['暂停']==true?AstraIcons.play:AstraIcons.playActive,(){flip(v[0]);s.send(v[0]);}),
                  key(ClientWords.of(s.context,v[1]),AstraIcons.refresh,(){flip(v[1]);s.send(v[1]);}),
                  key(ClientWords.of(s.context,v[2]),g[v[2]]==true?AstraIcons.dan:AstraIcons.danActive,(){flip(v[2]);s.send(v[2]);}),
                  key(ClientWords.of(s.context,v[3]),AstraIcons.tune,()=>go(76)),
                  roomRecorder(dark:true),
                  key(ClientWords.of(s.context,v[5]),sound==slot?AstraIcons.soundActive:AstraIcons.sound,()=>changeSound(slot)),
                  key(ClientWords.of(s.context,v[6]),AstraIcons.full,()=>go(55)),
                ])),
            )),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            child: Row(
              children: [
                s.labels(
                  '第 ' +
                      (slot + 1).toString() +
                      ' 格 · ' +
                      _names[s.order[slot]],
                ),
                roomRecorder(),
                s.button(
                  i == 154 ? '交换主辅' : '换台',
                  () => i == 154 ? swap(0, slot == 0 ? 1 : slot) : go(136),
                ),
                s.icon('设置', Icons.more_horiz, () => go(133)),
              ],
            ),
          ),
      ],
    );
    final list = SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rooms(),
      ),
    );
    return ColoredBox(
      color: s.paper,
      child: Column(
        children: [
          Row(
            children: [
              s.icon('返回', Icons.arrow_back, s.back),
              s.labels(
                '多画面',
                sound < 0 ? '全部静音' : '第 ' + (sound + 1).toString() + ' 格出声',
              ),
              s.icon(ClientWords.of(s.context,'显示模式'), AstraIcons.grid, () => go(125)),
              s.icon('多画面弹幕', AstraIcons.dan, () => go(131)),
              s.icon(hidden ? '展开侧栏' : '收起侧栏', Icons.menu, () => flip('收起侧栏')),
            ],
          ),
          if (i == 155 && !s.hide) ConstrainedBox(
            constraints:BoxConstraints(maxHeight:s.h*.38),
            child:SingleChildScrollView(child:OverflowBar(spacing:8,children:[
              s.text(note.split(' · ').map((x)=>ClientWords.of(s.context,x)).join(' · '),lines:null),
              s.button(ClientWords.of(s.context,'留在主屏'),()=>s.refresh(()=>s.hide=true)),
              s.button(ClientWords.of(s.context,'重新选择'),()=>go(129)),
            ])),
          ),
          Expanded(
            child: hidden
                ? grid
                : wide
                ? Row(
                    children: [
                      Expanded(child: grid),
                      SizedBox(
                        width: (s.w * .33).clamp(305.0, 440.0),
                        child: list,
                      ),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(child: grid),
                      Expanded(child: list),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  void reset() => s.refresh(() {
    f['标题或作者'] = '';
    f['速度倍率'] = '1.0';
    f['增益'] = '0';
    f['线路'] = '0';
    s.selected = s.data['defaultIndex'] ?? 0;
    s.hide = true;
    s.edits++;
    for (final name in (_kit['knobs'] as Map).keys) f.remove(name);
  });
  Future<void> confirm(String name) async {
    final ok = await showDialog<bool>(
      context: s.context,
      builder: (ctx) => AlertDialog(
        title: Text('$name？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const AstraText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const AstraText('确认'),
          ),
        ],
      ),
    );
    if (ok == true && s.mounted) accept(name);
  }

  void action(String name) {
    final dest = _kit['go'][name];
    if (wall && name == '切换直播间') {
      go(136);
      return;
    }
    if (name.startsWith('恢复')) {
      reset();
      s.send(name);
      return;
    }
    if (name == '回到顶部') {
      go(79);
      return;
    }
    if (name == '取消标记' || name.contains('移除') || name.contains('关闭本格')) {
      confirm(name);
      return;
    }
    if (dest is int) {
      go(dest);
      return;
    }
    if (dest is String) {
      s.open(dest);
      return;
    }
    if (name == '推荐标签') {
      update('值推荐标签', f['值推荐标签'] == '音乐' ? '户外' : '音乐');
      return;
    }
    if (_kit['cycle'][name] != null) {
      final a = name == '位置' && wall
          ? ['右上角', '右下角', '左下角', '左上角']
          : _list(_kit['cycle'][name]);
      final n = a[(a.indexOf(f['值$name'] ?? a.first) + 1) % a.length];
      update('值$name', n);
      if (name == '辅画面数量') update(name, n);
      return;
    }
    if (name == '跟发到本机') {
      f['弹幕'] = note.split(' · ').last;
      sendLocal();
      return;
    }
    s.send(name);
  }

  Widget section(String txt) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: (l == 'stream' || l == 'streams') && (txt == '画质' || txt == '线路')
        ? Row(mainAxisSize:MainAxisSize.min,children:[
            Icon(txt=='画质' ? AstraIcons.qualityActive : AstraIcons.lineActive,
                size:18,color:s.ink),
            const SizedBox(width:7),
            s.text(txt,bold:true,lines:null),
          ])
        : s.text(txt, bold: true, lines: null),
  );
  Widget knob(String name, {bool onVideo = false}) {
    final a = name == '精细调节'
        ? [speed, .25, 4.0, '×']
        : _kit['knobs'][name] as List;
    final lo = (a[1] as num).toDouble(), hi = (a[2] as num).toDouble();
    final mute = name == '音量' && g['静音'] == true;
    final x = mute ? 0.0 : val(name, (a.first as num).toDouble()).clamp(lo, hi);
    final exact = name == '精细调节';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: s.text(name, color: onVideo ? _white : s.ink)),
            s.text(
              (exact ? x.toString() : x.round().toString()) + a[3].toString(),
              color: onVideo ? _white : s.brand,
            ),
          ],
        ),
        SizedBox(
          height: 36,
          child: Slider(
            min: lo,
            max: hi,
            value: x,
            divisions: exact ? 75 : (hi - lo).round(),
            onChanged: mute
                ? null
                : (y) {
                    if (exact) {
                      setSpeed(y);
                    } else {
                      update(name, y.round());
                    }
                  },
          ),
        ),
      ],
    );
  }

  void setSpeed(double x) =>
      update('速度倍率', double.parse(x.clamp(.25, 4).toStringAsFixed(2)));
  Widget demo({bool still = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: still ? 172 : 132,
        child: Stack(
          fit: StackFit.expand,
          children: [
            photo(0),
            if (!still)
              Center(
                child: Opacity(
                  opacity: val('透明度', 85) / 100,
                  child: Text(
                    '山顶风景真好',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: f['颜色'] == null ? _white : _colors[numAt('颜色')],
                      fontSize: val('字号', 18),
                      shadows: [
                        Shadow(
                          color: Colors.black,
                          blurRadius: val('描边', 2),
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
  Widget palette() => Row(
    children: [
      for (final (j, c) in _colors.indexed)
        Expanded(
          child: s.touch(
            _scaleNames[j],
            () => update('颜色', j),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: c,
                    child: numAt('颜色') == j
                        ? const Icon(Icons.check, color: _white, size: 17)
                        : null,
                  ),
                  s.text(_scaleNames[j], size: 13),
                ],
              ),
            ),
            color: numAt('颜色') == j ? s.soft : null,
          ),
        ),
    ],
  );
  List<Widget> draw(List<String> values) => [
    for (final (j, raw) in values.indexed)
      Builder(
        builder: (_) {
          final name = raw.split('>').first;
          if (_kit['knobs'][name] != null) return knob(name);
          if (name == '文字颜色') return palette();
          final value = f['值$name'];
          return s.line(
            value == null ? raw : '$name>$value',
            j,
            type: 'menu',
            symbol: switch(name) {
              '切换直播间'=>AstraIcons.switchRoom,
              '画面与方向'=>AstraIcons.orientation,
              '当前房间画面识别'=>AstraIcons.frameScan,
              '多屏联动'=>AstraIcons.displays,
              '返回直播'=>AstraIcons.liveEdge,
              _=>null,
            },
            action: action,
          );
        },
      ),
  ];
  List<Widget> group(int seq) =>
      draw((_kit['group']['$seq'] as String).split(' '));
  Widget grid(
    List<String> a, {
    int cols = 3,
    int? current,
    ValueChanged<int>? pick,
    String suffix = '',
    bool cost = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: s.grid(
      [
        for (final (j, x) in a.indexed)
          Builder(
            builder: (_) {
              final selected = (current ?? s.selected) == j;
              return s.touch(
                x + suffix,
                () => pick == null ? s.refresh(() => s.selected = j) : pick(j),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      s.text(
                        x + suffix,
                        color: selected ? s.brand : s.ink,
                        bold: selected,
                        size: 13,
                      ),
                      if (cost)
                        s.text(
                          (int.parse(x) * 10).toString() + ' 本地币',
                          size: 11,
                          color: s.dim,
                        ),
                    ],
                  ),
                ),
                color: selected ? s.soft : s.bg,
              );
            },
          ),
      ],
      cols,
      gap: 5,
      height: cost ? 59 : 46,
    ),
  );
  List<Widget> choice(List<String> a, {bool instant = false, String? key}) => [
    for (final (j, x) in a.indexed)
      Builder(
        builder: (context) {
          final selected = (key == null ? s.selected : numAt(key)) == j;
          final symbol=switch(i) {
            34 when j==0=>selected?AstraIcons.frameScanActive:AstraIcons.frameScan,
            34=>selected?AstraIcons.orientationActive:AstraIcons.orientation,
            129=>selected && j!=0?AstraIcons.displaysActive:AstraIcons.displays,
            _=>null,
          };
          final row = s.touch(
            x,
            i==129 && j==1?null:() {
              if (key == null) {
                s.refresh(() => s.selected = j);
              } else {
                update(key, j);
              }
              if (x == '自定义日期') {
                go(168);
                return;
              }
              if (instant) accept(x);
            },
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                children: [
                  if (symbol!=null) ...[
                    RotatedBox(quarterTurns:i==34 && j==2?1:0,
                      child:Icon(symbol,size:20,color:selected?s.brand:s.ink)),
                    const SizedBox(width:10),
                  ],
                  Expanded(
                    child: s.text(
                      x,
                      color: selected ? s.brand : s.ink,
                      lines: 2,
                    ),
                  ),
                  if (selected) Icon(Icons.check, color: s.brand, size: 18),
                ],
              ),
            ),
            color: selected ? s.soft : null,
          );
          if (i == 38 && j < 6)
            return GestureDetector(
              onLongPress: () => update('比例说明', j),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  row,
                  if (numAt('比例说明', -1) == j) s.hint(_kit['tips'][j]),
                ],
              ),
            );
          return row;
        },
      ),
  ];
  Widget wallPreview() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: AspectRatio(aspectRatio: 2, child: mosaic(small: true)),
    ),
  );
  void changeMinute(int step) {
    final parts = (f['时间'] ?? '').split(':');
    final total =
        ((int.tryParse(parts.first) ?? 0) * 60 +
            (int.tryParse(parts.last) ?? 0) +
            step) %
        1440;
    update('时间', _time(total), edit: true);
  }

  List<Widget> calendar() {
    final m = s.month, start = f['起始']!, end = f['结束']!;
    final n = DateTime(m.year, m.month + 1, 0).day;
    void month(int delta) =>
        s.refresh(() => s.month = DateTime(m.year, m.month + delta, 1));
    return [
      s.hint('$start  至  ' + (end.isEmpty ? '选择结束日' : end)),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          s.icon('上月', Icons.chevron_left, () => month(-1)),
          s.text(
            m.year.toString() + ' 年 ' + m.month.toString() + ' 月',
            bold: true,
          ),
          s.icon('下月', Icons.chevron_right, () => month(1)),
        ],
      ),
      s.grid(
        [
          for (final w in '一二三四五六日'.split(''))
            Center(child: s.text(w, color: s.dim, size: 13)),
          for (int j = 1; j < m.weekday; j++) const SizedBox(),
          for (int j = 1; j <= n; j++)
            Builder(
              builder: (_) {
                final z = _stamp(DateTime(m.year, m.month, j)),
                    edge = z == start || z == end,
                    inside = z.compareTo(start) > 0 && z.compareTo(end) < 0;
                return s.touch(
                  z,
                  () => s.refresh(() {
                    if (end.isNotEmpty) {
                      f['起始'] = z;
                      f['结束'] = '';
                    } else if (z.compareTo(start) < 0) {
                      f['结束'] = start;
                      f['起始'] = z;
                    } else {
                      f['结束'] = z;
                    }
                  }),
                  Center(child: s.text('$j', color: edge ? _white : s.ink)),
                  color: edge
                      ? const Color(0xff235bc6)
                      : inside
                      ? s.soft
                      : null,
                );
              },
            ),
        ],
        7,
        gap: 1,
        height: 44,
      ),
    ];
  }

  /// The design catalogue is shared with the offline Studio renderer.
  /// Buttons update this example only. They never start a real connection.
  Widget connectionPreview(Widget bg) {
    String label(String value)=>ClientWords.of(s.context,value);
    Widget datum(String key,Object? value)=>Padding(
      padding:const EdgeInsets.symmetric(vertical:4),
      child:Wrap(spacing:14,runSpacing:4,alignment:WrapAlignment.spaceBetween,children:[
        s.text(label(key),lines:null,color:s.dim),
        s.text('$value',lines:null,bold:true),
      ]));
    final rows=<Widget>[];
    if(l=='diag') {
      final sample=s.data['sample'] as PanelData;
      final online=g['chatNow']==true,waiting=!online && g['chatSkip']!=true;
      rows.addAll([
        s.text('${sample["platform"]}  #${sample["number"]}',bold:true,lines:null),
        Semantics(liveRegion:true,child:s.text(label(online?'已连接':waiting?'重连中':'弹幕连接已断开'),lines:null)),
        datum(v[0],sample['message']),
        datum(v[1],online?'12:26:30':sample['activity']),
        datum(v[2],'${sample["retries"]} / ${sample["limit"]}'),
        if(waiting)datum(v[3],label('重试')+' · '+sample['pending'].toString()),
        const Divider(),
        datum('收到',sample['arrivals']),datum('进入列表',sample['listed']),
        datum('屏蔽',sample['blocked']),datum('队列溢出',sample['overflow']),
        datum('飞行弹幕限流',sample['trimmed']),
        s.text(label(note),lines:null,color:s.dim),
        Wrap(spacing:8,runSpacing:6,children:[
          s.button(label(v[4]),()=>s.refresh(()=>g['chatNow']=true),primary:true),
          if(waiting)s.button(label(v[5]),()=>s.refresh(()=>g['chatSkip']=true)),
          s.button(label(v[6]),()=>go(111)),
        ]),
      ]);
    } else {
      final enabled=<String>{''};
      for(final row in (s.data['rules'] as List).cast<List>()) {
        final id=row[0] as String,title=label(row[1] as String),initial=row[3];
        if(!enabled.contains(row[2]))continue;
        if(initial is bool) {
          final on=g[id]??initial;
          if(on)enabled.add(id);
          rows.add(SwitchListTile(key:ValueKey(id),title:Text(title),
              subtitle:id=='managed'?Text(label(note)):id=='quiet'?Text(label('安静的直播间也可能触发')):null,
              value:on,onChanged:(x)=>s.refresh(()=>g[id]=x)));
        } else if(id=='clock') {
          rows.add(ListTile(title:Text(title),trailing:Text(f[id]??initial.toString()),onTap:() async {
            final current=(f[id]??initial.toString()).split(':');
            final next=await showTimePicker(context:s.context,
              initialTime:TimeOfDay(hour:int.parse(current.first),minute:int.parse(current.last)));
            if(next!=null && s.mounted)update(id,next.hour.toString().padLeft(2,'0')+':'+next.minute.toString().padLeft(2,'0'));
          }));
        } else {
          final min=row[4] as int,max=row[5] as int;
          final range='$min – $max';
          rows.add(Padding(key:ValueKey(id),padding:const EdgeInsets.all(8),child:TextFormField(
            initialValue:f[id]??initial.toString(),keyboardType:TextInputType.number,
            autovalidateMode:AutovalidateMode.onUserInteraction,
            decoration:InputDecoration(labelText:title,helperText:range,suffixText:id=='limit'?null:'s'),
            validator:(raw) {
              final n=int.tryParse(raw??'',radix:10);
              return n!=null && n>=min && n<=max?null:range;
            },
            onChanged:(raw){
              final n=int.tryParse(raw,radix:10);
              if(n!=null && n>=min && n<=max)f[id]=n.toString();
            },
          )));
        }
      }
      rows.add(s.button(label('完成'),s.back,primary:true));
    }
    return s.sheet(bg,rows,save:null,sheetTitle:label(t),closeLabel:label('关闭'));
  }

  Widget sheet(Widget bg) {
    if(l=='diag' || l=='reconnect')return connectionPreview(bg);
    final content = <Widget>[];
    bool aside = true, enabled = true, danger = false;
    String? save;
    String alt = '取消';
    VoidCallback? cancel, commit;
    Widget? footer;
    if (i == 46) {
      aside = false;
      final position = (val('回看', .6) * 100).round().clamp(0, 100);
      content.addAll([
        Wrap(spacing: 12, runSpacing: 6, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(position < 100 ? AstraIcons.rewindActive : AstraIcons.rewind, size: 20),
            const SizedBox(width: 8),
            Flexible(child: s.text('已缓存 01:40')),
          ]),
          s.text(_rewindLabel(position / 100), bold: true),
        ]),
        Slider(
          value: position / 100,
          divisions: 100,
          semanticFormatterCallback: _rewindLabel,
          onChanged: (x) => update('回看', x),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final seconds in const [10, 30, 60])
            OutlinedButton(
              onPressed: position < seconds ? null :
                () => update('回看', (position - seconds) / 100),
              child: Text('退 $seconds 秒'),
            ),
          s.button('返回直播', () => go(12), primary: true),
        ]),
        s.hint('示例 · 本地已保存 72 MiB / 1 GiB'),
        s.hint('换房、换线或重连后重新缓存。画面随进度回放近期弹幕，列表和醒目留言保持实时。'),
      ]);
    } else if (l=='multiMode' || i==129) {
      String word(String label)=>ClientWords.of(s.context,label);
      aside=false;
      save=word('应用');
      alt=word('取消');
      if (i==129) {
        enabled=s.selected!=1;
        content.addAll(choice([word('结束多屏联动'),word('当前窗口所在屏幕'),...v.skip(2)]));
        content.add(s.hint(word('播放选中画面，声音保留在本窗口')));
      } else {
        const help=['同时显示选台区和画面','操作结束 3 秒后收起控件，轻触画面唤醒','全屏播放，保留工具栏'];
        content.add(grid(v.map(word).toList(),cols:s.w<360?1:3));
        content.add(s.hint(word(help[s.selected.clamp(0,2)])));
      }
      commit=()=>accept('应用');
    } else if (l=='restoreWall') {
      if(g['skipRestore']==true) return bg;
      aside=false;
      save=ClientWords.of(s.context,v[1]);
      alt=ClientWords.of(s.context,v[0]);
      final rooms=s.order.take(4).toList();
      content.add(s.text(ClientWords.of(s.context,note,args:{'count':rooms.length}),lines:null));
      for(final (index,room) in rooms.indexed) {
        content.add(Padding(padding:const EdgeInsets.only(top:8),child:s.text(
          ClientWords.of(s.context,'画面 {slot}',args:{'slot':index+1})+' · '+_names[room],lines:1)));
      }
      cancel=()=>s.refresh(()=>g['skipRestore']=true);
      commit=()=>go(s.w>=920?128:s.w>s.h?127:126);
    } else if (['prompt', 'confirm', 'wipe'].contains(l)) {
      aside = false;
      save = v[1];
      alt = v[0];
      danger = l == 'wipe';
      if (l == 'prompt')
        content.addAll([
          Row(
            children: [face(0), _space, s.labels(_names.first, _titles.first)],
          ),
          _rule,
        ]);
      content.add(s.text(note, lines: null, size: 15));
      if (i == 70) {
        cancel = () => go(31);
        commit = s.back;
      }
    } else if (l == 'rotation') {
      aside = false;
      save = '开始轮播';
      final x = int.tryParse(f['每间播放秒数'] ?? '') ?? 0;
      enabled = x >= 5 && x <= 86400;
      content.addAll([
        grid(v.take(2).toList(), cols: 2),
        s.input('每间播放秒数', '60', limit: 5),
        s.hint('每间可停留 5 至 86400 秒'),
      ]);
    } else if (l == 'prefer') {
      save = '保存';
      content.addAll([
        s.tabs(note.split(' ')),
        s.input(s.tab == 0 ? '关键词' : '推荐关键词', s.tab == 0 ? '户外旅行' : '美食'),
        ...draw(s.tab == 0 ? v.sublist(1) : ['推荐标签>户外', '匹配优先-']),
      ]);
    } else if ([
      'roomPick',
      'roomMany',
      'switchRoom',
      'multiPick',
    ].contains(l)) {
      content.addAll(rooms());
      if (l == 'roomMany') {
        save = '确认 ' + s.picked.length.toString() + ' 间';
        enabled = s.picked.isNotEmpty;
      } else if (l == 'switchRoom' &&
          (![53, 54].contains(i) || (f['筛选房间'] ?? '').isEmpty)) {
        footer = s.button('开始轮播', () => go(1));
      }
    } else if (l == 'detailRoom') {
      final samples=[s.data,if (s.data['roomSamples'] is List)
        ...(s.data['roomSamples'] as List).whereType<Map<String,dynamic>>()];
      final index=numAt('房间示例').clamp(0,samples.length-1).toInt();
      final example=samples[index];
      content.addAll([
        if (samples.length>1) s.tabs([for (final sample in samples) sample['sampleLabel'] as String],
            current:index,select:(n)=>update('房间示例',n)),
        Row(children:[face(0),_space,s.labels(_names.first,example['identity'] as String? ?? '斗鱼 · 房间号 1000')]),
        section(index==0?_titles.first:example['title'] as String),
        if (example['snapshot'] is List) ...[
          s.hint(_list(example['snapshot']).join('   ')),
          if (example['channel'] case final String channel)
            ListTile(title:const AstraText('直播间号'),subtitle:Text(channel)),
          for (final item in example['notices'] as List)
            ExpansionTile(key:ValueKey((index,item[0])),title:Text(item[0] as String),
              expandedCrossAxisAlignment:CrossAxisAlignment.stretch,
              childrenPadding:const EdgeInsets.fromLTRB(16,4,16,14),
              children:[Text(item[1] as String)]),
        ] else s.hint(i == 9 ? v.take(3).join(' · ') : '公告 · 今晚七点继续徒步'),
        ...draw(v.sublist(i == 9 ? 3 : 0)),
      ]);
    } else if (l == 'mode') {
      content.addAll([
        ...choice(v.sublist(0, v.length - 1), instant: true),
        _rule,
        s.line(v.last, 8),
        if (i == 38) s.hint('长按选项查看画面适配说明'),
      ]);
    } else if (['stream', 'streams', 'direct'].contains(l)) {
      final detail = g['线路详情'] ?? [30, 50].contains(i);
      final selected=s.selected.clamp(0,v.length-1);
      final matrix=s.data['byQuality'];
      List<String> offered(int index) {
        if (matrix is List && index<matrix.length && matrix[index] is List) return _list(matrix[index]);
        return l=='direct'?note.split(' '):s.data['renditions'] is List
            ?_list(s.data['renditions']):List<String>.filled(note.split(' ').length,'');
      }
      final formats=offered(selected);
      final hints=s.data['hints'] is List?_list(s.data['hints']):const <String>[];
      final provider=s.data['platformLabel'];
      content.addAll([
        section(provider is String?'$provider · 画质':'画质'),
        grid(v,cols:2,pick:(n)=>s.refresh(() {
          if(matrix is List && selected!=n) {
            String route(String text)=>text.split(' · ').take(2).join(' · ');
            final old=route(formats.elementAtOrNull(numAt('线路'))??'');
            final match=offered(n).indexWhere((v)=>route(v)==old);
            f['线路']=(match<0?0:match).toString();
          }
          s.selected=n;
        })),
        _rule,
        Row(
          children: [
            section('线路'),
            const Spacer(),
            if (l != 'direct')
              SizedBox(
                width: 156,
                child: s.line(detail ? '线路详情+' : '线路详情-', 8),
              ),
          ],
        ),
        for (final (j,format) in formats.indexed)
          s.touch(
            '线路 '+(j+1).toString(),
            ()=>update('线路',j),
            Padding(padding:const EdgeInsets.all(13),child:Row(children:[
              s.labels('线路 '+(j+1).toString(),
                detail && l!='direct'?[v[selected],format,
                  if (selected==0 && j<hints.length && hints[j].isNotEmpty) hints[j],
                ].where((label)=>label.isNotEmpty).join(' · '):''),
            ])),
            color:numAt('线路')==j?s.soft:null,
          ),
      ]);
      save = l == 'direct' ? '复制直链' : '应用';
      alt = '恢复默认';
      cancel = reset;
    } else if (l == 'metrics') {
      content.addAll([
        section(i == 32 ? '解码与输出' : '房间轮播'),
        ...draw(v.take(4).toList()),
        _rule,
        ...draw(v.sublist(4)),
      ]);
      footer = s.button('复制播放信息', () => s.send('复制播放信息'), primary: true);
    } else if (_kit['preset'][l] != null) {
      final range = _kit['preset'][l],
          value = f[note] ?? '',
          num = int.tryParse(value) ?? -1;
      enabled = value.isEmpty || num >= range[0] && num <= range[1];
      save = '确认';
      content.addAll([
        if (i == 35) ...[s.line('定时关闭+', 9), s.hint('剩余 15 分钟')],
        grid(
          v,
          cols: v.length == 8 ? 4 : 3,
          current: value.isEmpty ? s.selected : -1,
          pick: (j) => s.refresh(() {
            s.selected = j;
            f[note] = '';
            s.edits++;
          }),
          suffix: i == 35 ? '' : range[2],
        ),
        s.input(note, '', limit: _kit['keylimits'][note]),
        s.hint(
          '范围 ' +
              range[0].toString() +
              ' ～ ' +
              range[1].toString() +
              ' ' +
              range[2],
        ),
      ]);
    } else if (l == 'volume' || l == 'gain') {
      save = '完成';
      content.addAll([
        s.hint(note),
        knob(l == 'volume' ? '音量' : '增益'),
        ...draw(v.sublist(1)),
      ]);
    } else if (l == 'shot') {
      content.addAll([
        grid(v.sublist(0, 2), cols: 2),
        demo(still: s.selected == 0),
        s.hint(note),
      ]);
      save = '保存图片';
      alt = '分享';
      cancel = () => s.send('分享');
    } else if ([
      'menu',
      'list',
      'rotAction',
      'multiMenu',
    ].contains(l)) {
      content.addAll([if (note.isNotEmpty) s.hint(note), ...draw(v)]);
    } else if (l == 'chatPrefs') {
      final k = s.tab == (_kit['tabs']['$i'] ?? 0) ? i : [79, 82, 84][s.tab];
      content.addAll([
        s.tabs(v),
        if (s.tab == 0 && k != 81) demo(),
        if (s.tab == 1) ...[
          find(
            '新规则',
            '关键词或用户',
            tail: [
              s.button('添加', () {
                final x = (f['新规则'] ?? '').trim();
                if (x.isEmpty || x.length > 40) return;
                update('新增规则', x);
                update('新规则', '', edit: true);
                s.send('添加规则');
              }),
            ],
          ),
          if (f['新增规则'] != null) s.hint(f['新增规则']!),
          if (k == 83) s.hint('已屏蔽 · 广告、推广、互粉'),
        ],
        ...group(k),
      ]);
      save = '完成';
    } else if (l == 'message') {
      content.addAll([
        Row(
          children: [
            face(3),
            _space,
            s.labels(note.split(' · ').first, note.split(' · ').last),
          ],
        ),
        _rule,
        ...draw(v),
        if (i == 121) s.hint('跟发内容仅在本机可见'),
      ]);
    } else if (l == 'edit' || l == 'filter') {
      final name = v.first.split('=').first,
          val = f[name] ?? '',
          limit = _kit['keylimits'][name] ?? 80;
      enabled = l == 'filter' || val.trim().isNotEmpty;
      if (i == 87 && g['正则匹配'] == true) {
        try {
          RegExp(val);
        } on FormatException {
          enabled = false;
        }
      }
      content.addAll([
        s.input(name, val, limit: limit),
        if (i == 87) s.line('正则匹配-', 1),
        if (i == 96) s.hint('小梨 · 斗鱼'),
        if (l == 'filter') s.button('清除筛选', reset),
      ]);
      save = l == 'filter' ? '应用' : note;
      aside = false;
    } else if (l == 'blocks' || l == 'marks') {
      final values = l == 'marks'
          ? ['小梨', '晨风', '布丁']
          : _list(_kit['sets'][v[s.tab]]);
      final hits = values
          .where(
            (x) =>
                g['删除$x'] != true && f['已移除'] != x && x.contains(f['查找'] ?? ''),
          )
          .toList();
      content.addAll([
        if (l != 'marks') s.tabs(v),
        find('查找', '搜索名称或关键词'),
        section('共 ' + hits.length.toString() + ' 项'),
        for (final x in hits)
          Row(
            children: [
              s.labels(x, l == 'marks' ? '斗鱼 · 直播好友' : ''),
              if (l == 'marks')
                s.icon('标记管理', Icons.more_horiz, () => go(97))
              else
                s.icon('删除 $x', Icons.delete_outline, () {
                  g['删除$x'] = true;
                  update('已移除', x);
                }),
            ],
          ),
        if (f['已移除'] != null)
          notice(
            '已移除“' + f['已移除']! + '”',
            '撤销',
            () => s.refresh(() => g.remove('删除' + f.remove('已移除')!)),
          ),
      ]);
    } else if (l == 'time') {
      aside = false;
      save = '确认';
      enabled = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(f['时间'] ?? '');
      content.addAll([
        Row(
          children: [
            s.icon('减一分钟', Icons.remove, () => changeMinute(-1)),
            Expanded(child: s.input('时间', v.first, bare: true)),
            s.icon('加一分钟', Icons.add, () => changeMinute(1)),
          ],
        ),
        s.hint(note),
      ]);
    } else if (l == 'markStyle' || l == 'border') {
      content.addAll([
        if (l == 'border') ...[wallPreview(), grid(v, cols: 2)],
        palette(),
      ]);
      save = '应用';
    } else if (l == 'local') {
      content.addAll([
        s.line('本地昵称>山野阿澈', 9, action: action),
        Row(
          children: [
            s.labels('本地余额', '1,200 本地币'),
            s.button('增加余额', () => go(100)),
          ],
        ),
        _rule,
        s.tabs(v),
        if (s.tab == 0)
          Row(
            children: [
              face(1),
              _space,
              s.labels('棒棒糖', '10 本地币 / 个'),
              s.button('选择数量', () => go(101)),
            ],
          )
        else if (s.tab == 1) ...[
          s.button('调整样式', () => go(105)),
          s.button('常用语', () => go(104)),
        ] else
          s.button('查看互动记录', () => go(103)),
        s.hint('所有互动仅在当前设备可见'),
      ]);
    } else if (l == 'quantity' || l == 'coins') {
      enabled = l == 'coins' || int.parse(v[s.selected]) * 10 <= 1200;
      content.addAll([
        s.hint(note),
        grid(v, cols: l == 'coins' ? 3 : 2, cost: l == 'quantity'),
        if (!enabled) s.hint('本地余额不足'),
      ]);
      save = l == 'quantity' ? '发送礼物' : '增加余额';
    } else if (l == 'localLog') {
      content.addAll([
        s.tabs(v),
        if (s.hide)
          notice('已清空记录', '撤销', () => s.refresh(() => s.hide = false))
        else
          for (final (j, x) in const [
            '弹幕 · 今天的雪山真美',
            '礼物 · 棒棒糖 × 10',
            '其他 · 增加余额 500',
          ].indexed)
            if (s.tab == 0 || s.tab == j + 1)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    s.labels(x, '今天 12:26'),
                    if (j < 2) s.button('重发', () => s.send('重发$x')),
                  ],
                ),
              ),
      ]);
      save = '导出记录';
      alt = '清空';
      cancel = () => s.refresh(() => s.hide = true);
    } else if (l == 'localStyle' || l == 'multiStyle') {
      content.addAll([
        demo(),
        if (note.isNotEmpty) s.hint(note),
        if (l == 'multiStyle') ...[
          ...draw(v),
          knob('透明度'),
        ] else ...[
          if (i == 105) grid(v),
          ...group(i),
        ],
      ]);
      save = '应用';
    } else if (l == 'overlay' || l == 'wallStyle' || l == 'presets') {
      content.addAll([
        wallPreview(),
        if (l == 'overlay') ...[
          s.tabs(v),
          ...group(s.tab == 0 ? 146 : 148),
        ] else if (l == 'wallStyle')
          ...group(148)
        else ...[
          grid(v),
          ...draw(['辅画面数量>3', '选择主画面', '切换直播间']),
        ],
      ]);
      save = '应用';
    } else if (l == 'scope') {
      content.addAll([
        section('显示范围'),
        ...choice(v),
        section('弹幕样式'),
        ...choice(note.split(' '), key: '弹幕样式'),
      ]);
      save = '应用';
    } else if (l == 'speed') {
      content.addAll([
        section('当前速度 · $speed×'),
        grid(
          v,
          cols: 4,
          current: v.indexWhere((x) => double.parse(x) == speed),
          pick: (j) => setSpeed(double.parse(v[j])),
          suffix: '×',
        ),
        _rule,
        knob('精细调节'),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            s.button('−0.05', () => setSpeed(speed - .05)),
            s.text('$speed×', bold: true),
            s.button('+0.05', () => setSpeed(speed + .05)),
          ],
        ),
      ]);
      if (i == 161 || i == 163) {
        final presets = content.removeAt(1);
        content.removeAt(1);
        content.addAll([_rule, presets]);
      }
      save = '应用';
      alt = '恢复 1×';
      cancel = () => setSpeed(1);
    } else if (l == 'episodes') {
      content.addAll([
        s.tabs(v),
        for (int j = 0; j < 8; j++)
          s.touch(
            '第' + (j + 1).toString() + '集',
            () {
              s.selected = j;
              accept('切换场次');
            },
            Padding(
              padding: const EdgeInsets.all(7),
              child: Row(
                children: [
                  thumb(s.tab == 1 ? j : 0),
                  _space,
                  s.labels(
                    s.tab == 1
                        ? _titles[j]
                        : '雪山之巅 · 第' + (j + 1).toString() + '集',
                    j == 0 ? '正在播放' : '19:35',
                  ),
                ],
              ),
            ),
            color: j == 0 ? s.soft : null,
          ),
      ]);
    } else if (l == 'dates') {
      content.addAll(calendar());
      save = '应用';
      enabled = f['结束']!.isNotEmpty;
    } else {
      final instant = ['quality', 'line', 'collection'].contains(l);
      content.addAll([
        if (note.isNotEmpty) s.hint(note),
        if (l == 'datePick')
          grid(
            v,
            pick: (j) {
              if (v[j] == '自定义日期') {
                go(168);
              } else {
                s.refresh(() => s.selected = j);
              }
            },
          )
        else
          ...choice(v, instant: instant),
      ]);
      if (!instant) save = '应用';
    }
    final word = save;
    if (word != null)
      footer = Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Flexible(child: s.button(alt, cancel ?? s.back, warn: alt == '清空')),
          _space,
          Flexible(
            child: s.button(
              word,
              !enabled ? null : commit ?? () => accept(word),
              primary: true,
              warn: danger,
              key: const ValueKey('accept-scene'),
            ),
          ),
        ],
      );
    final dock = s.w < 600 && s.h > s.w, side = aside && wide;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: ExcludeFocus(child: IgnorePointer(child: bg)),
        ),
        ModalBarrier(
          color: const Color(0x73080e20),
          onDismiss: ime ? dismissIme : s.back,
        ),
        Align(
          alignment: dock
              ? Alignment.bottomCenter
              : side
              ? Alignment.centerRight
              : Alignment.center,
          child: Padding(
            padding: EdgeInsets.all(
              dock
                  ? 0
                  : tight
                  ? 6
                  : 12,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    s.h *
                    (dock
                        ? .90
                        : side
                        ? 1.0
                        : .92),
                maxWidth: dock
                    ? s.w
                    : side
                    ? (s.w * .36).clamp(368.0, 490.0)
                    : 458,
              ),
              child: Material(
                color: s.paper,
                clipBehavior: Clip.antiAlias,
                borderRadius: dock
                    ? const BorderRadius.vertical(top: Radius.circular(24))
                    : BorderRadius.circular(22),
                child: Column(
                  mainAxisSize: side ? MainAxisSize.max : MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        18,
                        tight ? 3 : 10,
                        8,
                        tight ? 3 : 7,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: s.text(l=='restoreWall' || l=='multiMode' || i==129?ClientWords.of(s.context,t):t, size: 18, bold: true, lines: 2),
                          ),
                          s.icon(ClientWords.of(s.context,'关闭'), Icons.close, ime ? dismissIme : s.back),
                        ],
                      ),
                    ),
                    Flexible(
                      fit: side ? FlexFit.tight : FlexFit.loose,
                      child: SingleChildScrollView(
                        primary: false,
                        padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: content,
                        ),
                      ),
                    ),
                    if (footer != null) ...[
                      Divider(height: 1, color: s.dim.withValues(alpha: .14)),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          18,
                          tight ? 4 : 11,
                          18,
                          tight
                              ? 4
                              : dock
                              ? 20
                              : 11,
                        ),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: footer,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// Keep composition updates live even when the input method changes the
// composing range without changing any characters.
class _LocalDraft extends StatefulWidget {
  const _LocalDraft({super.key,required this.initial,required this.buildRow});
  final String initial;
  final Widget Function(TextEditingController) buildRow;
  @override
  State<_LocalDraft> createState() => _LocalDraftState();
}

class _LocalDraftState extends State<_LocalDraft> {
  late final controller=TextEditingController(text:widget.initial);
  @override
  Widget build(BuildContext context) => widget.buildRow(controller);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
}
