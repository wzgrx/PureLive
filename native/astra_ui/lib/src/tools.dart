import 'media_icons.dart';
import 'activity.dart';
import 'visual_elements.dart';
import 'words.dart';
import 'remote_pad.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'scene_panel.dart';
import 'tools_index.dart';

final _catalog = jsonDecode(toolsScenes) as PanelData;

/// Responsive, local component. The host handles navigation and accepts
/// committed values. Use a new target/stage to reset temporary selections.
class ToolsPanel extends StatelessWidget {
  const ToolsPanel({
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
    this.reaction,
    this.roomOpen=false,
  });
  final bool roomOpen;
  final String target, stage, profile;
  final VoidCallback onBack;
  final ValueChanged<String> onOpen;
  final PanelIntent? onAccept;
  final ImageProvider Function(int)? image, avatar;
  final ImageProvider? Function(String)? marks,reaction;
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
      builder: (s) => _View(s,reaction,roomOpen).build(),
    );
  }
}

final _kit = jsonDecode(toolsCatalog) as PanelData;
List<String> _items(String key) => (_kit[key] as List).cast<String>();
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
const _directory = [
  '外观与主题',
  '导航与布局',
  '播放与录制',
  '弹幕与屏蔽',
  '平台账号',
  '平台与刷新',
  '备份与同步',
  '遥控与投屏',
  '通用与网络',
  '关于与更新',
];
String _name(String x) =>
    x.split(RegExp('[=>:]')).first.replaceFirst(RegExp(r'[+-]$'), '');
final _danger = RegExp('删除|清空|清除|覆盖|退出|替换|恢复默认|重置');
final _private = RegExp('密码|登录信息|LTP0|dy_did');

class _View {
  _View(this.s,this.reaction,this.roomOpen);
  final bool roomOpen;
  final ImageProvider? Function(String)? reaction;
  final SceneState s;
  String get l => s.layout;
  String local(String source)=>ClientWords.of(s.context,source);
  int get i => s.seq;
  String get t => s.heading;
  String get u => s.note;
  List<String> get v => s.options;
  bool get phone => s.w < 750;
  void init() {
    if (s.edits != 0) return;
    s.edits++;
    s.selected = _kit['chosen']['$i'] ?? 0;
    s.tab = _kit['tabs']['$i'] ?? 0;
    s.picked.clear();
    if (['restore', 'parts'].contains(l))
      s.picked.addAll(List.generate(v.length, (n) => n).where((k)=>!v[k].startsWith('本地互动记录=')));
    if (i == 178)
      s.fields['文件路径'] = switch (s.widget.profile) {
        'windows' || 'miniwin' => r'C:\Users\Demo\Downloads\家庭电视.m3u',
        'mac' => '/Users/demo/Downloads/家庭电视.m3u',
        'linux' => '/home/demo/Downloads/家庭电视.m3u',
        'ios' || 'ipad' => 'Documents/家庭电视.m3u',
        _ => '/storage/emulated/0/Download/家庭电视.m3u',
      };
    if (l == 'presets') s.fields['数量选项'] = v.join(' ');
    if (l == 'float') s.level = .94;
  }

  String value(String name, [String initial = '']) => s.fields[name] ?? initial;
  bool flag(String name, [bool initial = false]) => s.flags[name] ?? initial;
  void set(String name, String a) => s.refresh(() {
    s.fields[name] = a;
    s.edits++;
  });
  void flip(String key) => s.refresh(() => s.flags[key] = !flag(key));
  void navigate(int k) => s.open(_kit['target']['$k']);
  void report(String word) {
    if (l == 'login' || l == 'server') {
      s.fields.removeWhere((key, _) => _private.hasMatch(key));
      s.refresh(() => s.edits++);
    }
    s.send(word);
  }

  void result(String text) {
    ScaffoldMessenger.maybeOf(s.context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  bool get pinOk => RegExp(r'^[0-9]{6}$').hasMatch(value('配对码'));
  void apply(String word) {
    if (l == 'restore' && s.tab == 1) {
      navigate(119);
      return;
    }
    if (l == 'pair' && !pinOk) {
      result('请填写六位数字');
      return;
    }
    report(word);
    s.back();
  }

  void use(String word) {
    if (i==55 && v.contains(word)) {navigate(58);return;}
    if (i==60 && v.contains(word)) {
      if (word==v.first) {navigate(55);} else {result('离线预览保留原剪贴板，不调用浏览器。');}
      return;
    }
    if (i==118) {
      if (s.selected==0) s.refresh(()=>s.flags.remove('本次包含网络电视'));
      return;
    }
    if (i==133 && word=='上传资料备份') {
      s.refresh((){
        s.flags['uploadReview']=true;
        s.flags.remove('本次包含网络电视');
      });
      return;
    }
    if (l == 'choice') {
      apply(word);
      return;
    }
    if (['关闭', '取消'].contains(word) || word == '收起' && l != 'float') {
      s.back();
      return;
    }
    if (word == '清空') {
      set(i == 186 ? 'User-Agent' : '登录信息', '');
      return;
    }
    if (word == '使用说明' || word == '预览操作菜单') {
      s.refresh(() => s.expanded = !s.expanded);
      return;
    }
    if (word == '恢复默认' && l == 'type') {
      s.refresh(() {
        s.fields.clear();
        s.edits++;
      });
      return;
    }
    if (l == 'float' && word == '返回') {
      s.open('route.LivePlay');
      return;
    }
    if (l == 'float' && ['收起', '展开'].contains(word)) {
      s.refresh(() {
        if (!s.hide) {
          s.fields['浮窗X'] = s.level.toString();
          s.level = s.level < .5 ? 0 : 1;
        } else if (i!=84) {
          s.level = double.tryParse(value('浮窗X')) ?? .94;
        }
        s.hide = !s.hide;
      });
      report(word);
      return;
    }
    if (['停止共享', '停止查看', '恢复查看'].contains(word)) {
      s.refresh(() => s.hide = !s.hide);
      report(word);
      return;
    }
    if (word == '选择图片') s.refresh(() => s.offset = (s.offset + 1) % 2);
    if (['暂停', '播放', '继续播放'].contains(word)) {
      flip('播放暂停');
      report(word);
      return;
    }
    if (word == '有声' || word == '静音') {
      flip('静音');
      report(word);
      return;
    }
    if (word == '上一段' || word == '下一段') {
      s.refresh(
        () => s.offset = (s.offset + (word == '上一段' ? -1 : 1)).clamp(-1, 1),
      );
      report(word);
      return;
    }
    if (word == '撤销配对') s.refresh(() => s.reloaded = true);
    if (word == '连接' && !pinOk) {
      result('请填写六位数字');
      return;
    }
    if (word == '文字滚动') {
      const modes = ['不滚动', '仅主播名', '仅时长'];
      set(word, modes[(modes.indexOf(value(word, '不滚动')) + 1) % modes.length]);
      return;
    }
    if (l == 'tasks' && word == '取消等待') {
      s.refresh(() => s.hidden.add(1));
      report(word);
      return;
    }
    if (l == 'remote') s.refresh(() => s.fields['按键'] = word);
    if (word == '保存我的方案') {
      set('个人方案', s.selected.toString());
      return;
    }
    if (word == '应用我的方案' && value('个人方案') != '') {
      s.refresh(() => s.selected = int.parse(value('个人方案')));
      return;
    }
    if (word == '重置' && l == 'templates') {
      s.refresh(() => s.selected = 0);
      return;
    }
    if (l=='tray' && word=='录制中心') {
      s.open('route.RecordPage');
      return;
    }
    if (l == 'mac' || l == 'tray') {
      report(word);
      return;
    }
    if (word == '下载' && l == 'releases') {
      navigate(57);
      return;
    }
    final route = _kit['go']['$i$word'] ?? _kit['go'][word];
    if (route != null) {
      s.open(route as String);
      return;
    }
    report(word);
  }

  Widget text(String a, {double size = 14, bool bold = false, Color? color}) =>
      s.text(a, size: size, bold: bold, color: color, lines: null);
  Widget lead(String x) => text(x, size: 18, bold: true);
  Widget card(Widget child, {Color? bg, double pad = 12}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: EdgeInsets.all(pad),
    decoration: BoxDecoration(
      color: bg ?? s.paper,
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: s.dim.withValues(alpha: .13)),
    ),
    child: child,
  );
  Widget group(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: children,
  );
  Widget wrap(List<Widget> children, {bool end = false}) => Wrap(
    spacing: 6,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    alignment: end ? WrapAlignment.end : WrapAlignment.start,
    children: children,
  );
  Widget btn(
    String x, {
    VoidCallback? tap,
    bool active = false,
    bool primary = false,
    bool danger = false,
    bool enabled = true,
  }) => s.button(
    x,
    enabled ? (tap ?? () => use(x)) : null,
    active: active,
    primary: primary,
    warn: danger,
  );
  Widget strip(String label, {bool error = false}) => card(
    Row(
      children: [
        if (error) ...[
          Icon(Icons.error_outline, color: s.bad),
          const SizedBox(width: 8),
        ],
        Expanded(child: text(label)),
      ],
    ),
    bg: error ? s.bad.withValues(alpha: .09) : s.soft,
  );
  Widget cap(String h) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 9),
    child: text(h, bold: true, color: s.brand),
  );
  Widget mark(String site, [double size = 28]) {
    final img = s.widget.marks?.call(_kit['marks'][site] ?? 'app');
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * .24),
        child: img == null ? Icon(Icons.tv, color: s.brand) : Image(image: img),
      ),
    );
  }

  Widget thumb(int n) => ClipRRect(
    borderRadius: BorderRadius.circular(9),
    child: SizedBox(
      width: phone ? 52 : 68,
      height: phone ? 39 : 46,
      child: s.photo(n),
    ),
  );
  Widget demo(String x, String y, {Widget? after, int index = 0}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      children: [
        thumb(index),
        const SizedBox(width: 9),
        s.labels(x, y),
        if (after != null) after,
      ],
    ),
  );
  Widget option(String x, int j, {String type = 'menu'}) {
    final name = _name(x);
    if (name == '文字滚动') x = '文字滚动>' + value(name, '不滚动');
    if (x.contains('=') && type == 'edit') {
      final initial = x.substring(x.indexOf('=') + 1);
      if (name == '频道文本' || name == 'User-Agent')
        return TextFormField(
          key: ValueKey(s.edits),
          initialValue: value(name, initial),
          decoration: InputDecoration(labelText: name, filled: true),
          minLines: 3,
          maxLines: 8,
          maxLength: name == 'User-Agent' ? 500 : 12000,
          onChanged: (a) => s.refresh(() => s.fields[name] = a),
        );
      return s.input(
        name,
        initial,
        secret: _private.hasMatch(name),
        limit: name == '配对码' ? 6 : null,
      );
    }
    return s.line(x, j, type: type, action: use);
  }

  List<Widget> list(List<String> options, {String type = 'menu'}) => [
    for (final (j, x) in options.indexed) option(x, j, type: type),
  ];
  Widget section(String heading, List<String> options) =>
      group([cap(heading), card(group(list(options)), pad: 6)]);
  Widget page(
    List<Widget> body, {
    String? heading,
    bool dir = false,
    bool search = false,
    bool compact = false,
    bool center = false,
  }) {
    final selected = i == 36 || i == 49
        ? 3
        : i == 29 || i == 30
        ? 2
        : i == 43
        ? 8
        : 0;
    final contents = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: compact ? 540 : 1100),
      child: group(body),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dir && s.w > 790)
          Container(
            width: 224,
            color: s.paper,
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              primary: false,
              child: group([
                cap('设置'),
                for (final (j, x) in _directory.indexed)
                  s.touch(
                    x,
                    () => use(x),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 13,
                      ),
                      child: text(
                        x,
                        color: j == selected ? s.brand : s.ink,
                        bold: j == selected,
                      ),
                    ),
                    color: j == selected ? s.soft : null,
                  ),
              ]),
            ),
          ),
        Expanded(
          child: Column(
            children: [
              ColoredBox(
                color: s.paper,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        s.icon('返回', Icons.arrow_back, s.back),
                        Expanded(
                          child: s.text(
                            heading ?? t,
                            bold: true,
                            size: 18,
                            align: TextAlign.center,
                          ),
                        ),
                        search
                            ? s.icon('搜索设置', AstraIcons.search, () => navigate(4))
                            : const SizedBox.square(dimension: 44),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Align(
                  alignment: center ? Alignment.center : Alignment.topCenter,
                  child: SingleChildScrollView(
                    controller: s.scroll,
                    padding: EdgeInsets.all(s.inset),
                    child: contents,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget grid(List<Widget> items, {int max = 4, double min = 265}) =>
      LayoutBuilder(
        builder: (_, c) =>
            s.grid(items, (c.maxWidth / min).floor().clamp(1, max)),
      );
  Widget surface(String h, List<String> a) =>
      page([card(group(list(a)))], heading: h);
  Widget backdrop() {
    if (i >= 175 && i <= 192)
      return surface('网络电视', [
        '家庭电视>12个频道',
        '节目单>家庭电视',
        '同步间隔>24小时',
        '导入播放列表',
        '管理来源',
      ]);
    if (i >= 193)
      return i >= 202
          ? surface('录制设置', [
              '录制目录>默认',
              '容量限制-',
              '默认录制画质>原画',
              '录制读写超时>15秒',
              '输入缓冲队列>1024',
            ])
          : surface('录制中心', ['山野阿澈>录制中', '小北的厨房>等待开播', '林间的风>已保存', '开播检测+']);
    if (i >= 151 || i == 86 || i == 108)
      return surface('设备同步', ['接收遥控-', '查找局域网设备', '扫码连接', '手动输入地址', '屏幕共享']);
    if (i >= 139)
      return surface('平台账号', ['哔哩哔哩>已登录', '斗鱼>未登录', '抖音>未登录', '小红书>未登录']);
    if (i == 113 || i == 114)
      return surface('本地观看记录', [
        '记录本地观看信息+',
        '今天>3条',
        '山野阿澈>18:00',
        '记录详情',
        '导出记录',
      ]);
    if (i == 120 || i == 121)
      return surface('日志管理', ['写入本地文件-', '记录等级>信息', '打开日志目录', '清除运行日志']);
    if (i >= 115)
      return surface(i > 123 ? 'WebDAV' : '备份与恢复', [
        '创建备份',
        '从文件恢复',
        'WebDAV同步',
        '设备同步',
        '最近一次备份>12月3日',
      ]);
    if (i >= 55)
      return surface('关于与更新', ['检查更新', '版本历史', '项目主页', '开源软件许可', '日志管理']);
    return page(
      [
        section('外观与主题', ['主题颜色>海蓝', '应用字体>跟随系统', '卡片显示', '加载动画']),
        section('播放和弹幕', ['播放与录制', '弹幕与屏蔽', '录制设置']),
      ],
      heading: '外观与设置',
      dir: true,
    );
  }

  Widget pop(
    List<Widget> items, {
    String? ok,
    String cancel = '取消',
    bool enabled = true,
    Widget? behind,
    VoidCallback? commit,
  }) {
    return s.sheet(
      behind ?? backdrop(),
      items,
      save: ok,
      cancel: cancel,
      danger: _danger.hasMatch(ok ?? ''),
      enabled: enabled,
      commit: commit ?? () => apply(ok!),
    );
  }

  Widget pills(
    List<String> labels, {
    int? selected,
    ValueChanged<int>? choose,
  }) => wrap([
    for (final (j, x) in labels.indexed)
      btn(
        x,
        active: (selected ?? s.selected) == j,
        tap: () => choose == null ? s.refresh(() => s.selected = j) : choose(j),
      ),
  ]);
  Widget range(String key, String def) {
    final bounds = _kit['sizes'][key] as List,
        lo = (bounds[0] as int).toDouble(),
        hi = (bounds[1] as int).toDouble();
    final cur = double.parse(value(key, def)).clamp(lo, hi);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: group([
        Row(
          children: [
            s.labels(key),
            text(cur.round().toString() + ' ' + bounds[2], color: s.brand),
          ],
        ),
        Slider(
          value: cur,
          min: lo,
          max: hi,
          divisions: (hi - lo).round(),
          onChanged: (z) =>
              s.refresh(() => s.fields[key] = z.round().toString()),
        ),
      ]),
    );
  }

  Widget gallery([int n = 12]) {
    return LayoutBuilder(
      builder: (_, c) => s.grid([
        for (int j = 0; j < n; j++)
          s.touch(
            _names[j],
            () => s.open('route.LivePlay'),
            group([
              AspectRatio(aspectRatio: 16 / 9, child: s.photo(j)),
              Padding(
                padding: const EdgeInsets.all(9),
                child: Row(
                  children: [
                    s.photo(j, face: true, side: phone ? 24 : 32),
                    const SizedBox(width: 8),
                    s.labels(
                      i == 13 && j == 0 ? '山野阿澈的雪山徒步电台' : _names[j],
                      i == 13 && flag('显示已播时长') ? '已播 2小时15分' : _titles[j],
                      phone ? 13 : 14,
                    ),
                  ],
                ),
              ),
            ]),
            color: s.paper,
          ),
      ], n == 2 ? 2 : (c.maxWidth / 220).floor().clamp(2, 4)),
    );
  }

  Widget preview(int j, List<Widget> overlay) => Container(
    height: (s.h * .27).clamp(148, 270),
    margin: const EdgeInsets.only(bottom: 14),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(fit: StackFit.expand, children: [s.photo(j), ...overlay]),
    ),
  );
  Widget overlay(String txt, {double size = 15, double opacity = 1}) =>
      Positioned(
        left: 14,
        top: 12,
        right: l == 'hud' || l == 'guide' ? null : 14,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xa1080d1f),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: text(
              txt,
              color: Colors.white.withValues(alpha: opacity),
              size: size,
            ),
          ),
        ),
      );

  Widget colors() {
    final input = value('颜色码', u),
        valid = RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(input);
    Color color(String x) => Color(0xff000000 | int.parse(x, radix: 16));
    final selected = color((valid ? input : '#295FBE').substring(1));
    final palette = _items('colors')
        .map(color)
        .map(
          (c) => s.tab < 2
              ? c
              : Color.lerp(
                  c,
                  s.tab == 2 ? Colors.white : Colors.black,
                  s.tab == 2 ? 0.5 : .34,
                )!,
        )
        .toList();
    Widget dot(Color c, {bool tone = false}) {
      final value =
          '#' + c.toARGB32().toRadixString(16).substring(2).toUpperCase();
      return s.touch(
        value,
        () => set('颜色码', value),
        Center(
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(tone ? 6 : 25),
            ),
            child: selected == c
                ? const Icon(Icons.check, color: Colors.white, size: 18)
                : null,
          ),
        ),
      );
    }

    return pop(
      [
        s.tabs(v),
        s.grid(
          (s.tab == 1 ? palette.reversed : palette).map((x) => dot(x)).toList(),
          5,
          gap: 4,
          height: 44,
        ),
        cap('相近色阶'),
        s.grid(
          [
            for (int j = -4; j <= 4; j++)
              dot(
                Color.lerp(
                  selected,
                  j < 0 ? Colors.white : Colors.black,
                  j.abs() * .19,
                )!,
                tone: true,
              ),
          ],
          9,
          gap: 4,
          height: 44,
        ),
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: selected.withValues(
                  alpha: double.parse(value('不透明度', '100')) / 100,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: i == 12
                  ? const Icon(Icons.autorenew, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(child: s.input('颜色码', u)),
          ],
        ),
        if (i == 12) range('不透明度', '100'),
        if (!valid) text('请输入 # 加六位颜色码', color: s.bad),
      ],
      ok: '保存',
      enabled: valid,
    );
  }

  Widget numeric() {
    final units = u.split(' '),
        key = '自定义数值',
        x = value(key, units.first),
        n = int.tryParse(x) ?? -1,
        lo = int.parse(units[2]),
        hi = int.parse(units.last);
    final valid =
        RegExp('^[0-9]+' + r'$').hasMatch(x) && n >= lo && (hi == 0 || n <= hi);
    final bounds = hi == 0 ? '$lo 以上' : '$lo – $hi';
    return pop(
      [
        wrap([
          for (final a in v)
            btn(
              i == 204
                  ? (int.parse(a) ~/ 1024).toString() + ' GiB'
                  : a + ' ' + units[1],
              active: a == x,
              tap: () => set(key, a),
            ),
        ]),
        s.input(key, units.first),
        text(
          !valid
              ? '请输入 $bounds 的整数'
              : i == 204
              ? '单位 MiB。开启自动清理后，超出上限会优先清理最早完成的录像，正在写入的录像不参与。'
              : '范围 $bounds ' + units[1],
          color: valid ? s.dim : s.bad,
          size: 13,
        ),
      ],
      ok: '保存',
      enabled: valid,
    );
  }

  Widget find() {
    final name = i == 23
            ? '过滤路径'
            : i == 95
            ? '搜索依赖'
            : l == 'fonts'
            ? '搜索字体'
            : l == 'sites'
            ? '搜索平台'
            : '查找设置',
        q = l == 'fonts' ? '' : u;
    final a = value(name, q).trim().toLowerCase();
    final children = <Widget>[];
    for (final (j, x) in v.indexed) {
      if (!x.toLowerCase().contains(a) && i != 16 && !(i == 4 && a == '画质'))
        continue;
      if (l == 'sites' || l == 'audience') {
        final sub = l != 'audience'
            ? ''
            : ['斗鱼', '虎牙', '网易CC', 'YY'].contains(x)
            ? '热度指标'
            : x == '哔哩哔哩'
            ? '人气 / 在线'
            : '平台返回值';
        children.add(
          s.touch(
            x,
            l == 'audience'
                ? null
                : () {
                    s.selected = j;
                    apply(x);
                  },
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  mark(x),
                  const SizedBox(width: 12),
                  s.labels(x),
                  text(sub, color: s.dim),
                  if (l == 'sites' && s.selected == j)
                    Icon(Icons.check, color: s.brand),
                ],
              ),
            ),
            color: l == 'sites' && s.selected == j ? s.soft : null,
          ),
        );
      } else if (l == 'fonts') {
        children.add(
          s.touch(
            x,
            () {
              s.refresh(() => s.selected = j);
              report(x);
            },
            Padding(
              padding: const EdgeInsets.all(11),
              child: Row(
                children: [
                  s.labels(
                    x,
                    j == 0
                        ? '内置'
                        : j == 1
                        ? '已导入'
                        : '可下载',
                  ),
                  text(
                    s.selected == j
                        ? '当前'
                        : j > 1
                        ? '下载'
                        : '更多',
                    color: s.brand,
                  ),
                ],
              ),
            ),
            color: s.selected == j ? s.soft : null,
          ),
        );
      } else {
        children.add(option(x, j));
      }
    }
    final body = [
      if (i == 95)
        Row(
          children: [
            mark('纯粹直播', 42),
            const SizedBox(width: 10),
            s.labels('纯粹直播', '由 Flutter 构建'),
          ],
        ),
      if (l == 'audience') s.hint(u) else s.input(name, q),
      ...children,
      if (children.isEmpty) ...[
        strip('没有匹配项，请更换关键词。'),
        btn('清空搜索', tap: () => set(name, '')),
      ],
      if (l == 'fonts') wrap([btn('导入本地字体'), btn('字体样式')]),
    ];
    if (l == 'sites') return pop(body);
    return page([
      if (l == 'fonts') i == 28 ? preview(2, [overlay(u)]) : card(lead(u)),
      card(group(body)),
    ], dir: i <= 28);
  }

  Widget appearance() {
    Widget scale(String x, int n) =>
        x.contains('=') ? range(_name(x), x.split('=').last) : option(x, n);
    final controls = <Widget>[], pre = <Widget>[];
    if (l == 'type') {
      double sampleSize(String key) => double.parse(value(
        key,
        v.firstWhere((item) => item.startsWith('$key=')).split('=').last,
      ));
      pre.add(
        card(
          group([
            text('山野阿澈的直播间', bold: true, size: sampleSize('大标题')),
            text('户外旅行', size: sampleSize('标题')),
            text('山谷里的日落', size: sampleSize('大正文')),
            text('今天穿过山谷，一起等日落。', size: sampleSize('正文')),
            text('直播时间 · 18:00', size: sampleSize('辅助文字')),
          ]),
        ),
      );
    }
    if (l == 'cards') pre.add(gallery(2));
    if (l == 'wall')
      pre.add(
        preview(s.offset == 0 ? 2 : 0, [
          ColoredBox(
            color: Colors.black.withValues(
              alpha: double.parse(value('遮罩强度', i == 18 ? '70' : '65')) * .008,
            ),
          ),
          overlay('关注　热门　分区　录制'),
        ]),
      );
    if (l == 'pip' || l == 'templates') {
      pre.add(
        preview(0, [
          if (flag('小窗显示弹幕', true))
            overlay(
              '山顶风景真好！\n一起去看雪山' +
                  (l == 'templates' && s.selected == 2 ? '\n晚霞太漂亮了' : ''),
              size: double.parse(value('字号', '15')),
              opacity: double.parse(value('不透明度', '90')) / 100,
            ),
        ]),
      );
      if (l == 'templates')
        controls.addAll([
          pills(v.take(3).toList()),
          wrap([for (final x in v.skip(3)) btn(x)]),
        ]);
    }
    if (l == 'hud')
      pre.add(
        preview(2, [
          overlay(
            (flag('显示时钟', true) ? '12:28　' : '') +
                '▣ 86%　1080P60' +
                (flag('显示网速') ? '　1.3 MB/s' : ''),
            size: 12,
          ),
        ]),
      );
    if (l == 'contrast') {
      final ink = s.selected == 0 ? Colors.black : Colors.white;
      controls.addAll([
        pills(v),
        option(u, 0),
        card(
          group([
            text('山野阿澈', size: 18, bold: true, color: ink),
            text(
              '户外旅行 · 正在直播',
              color: ink.withValues(alpha: flag('使用高对比度', true) ? 1 : .75),
            ),
          ]),
          bg: [Colors.white, const Color(0xff171d2c), Colors.black][s.selected],
        ),
        gallery(2),
      ]);
    }
    if (l == 'loaders') {
      controls.addAll([
        s.grid(
          [
            for (final (j, x) in v.indexed)
              s.touch(
                x,
                () => s.refresh(() => s.selected = j),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AstraActivity(style:AstraActivityStyle.labels.keys.elementAt(j),size:30,color:s.brand),
                      const SizedBox(height: 6),
                      s.text(x, size: 13),
                    ],
                  ),
                ),
                color: s.selected == j ? s.soft : s.bg,
              ),
          ],
          phone ? 2 : 4,
          height: 84,
        ),
        wrap([btn('加载颜色'), btn('恢复默认')]),
      ]);
    }
    if (l == 'motion') pre.add(strip(u));
    if (controls.isEmpty)
      controls.addAll([for (final (j, x) in v.indexed) scale(x, j)]);
    if (l == 'motion' && s.expanded) controls.addAll(list(['进入直播间', '添加关注']));
    return page([...pre, card(group(controls))], dir: true);
  }

  Widget recordingDirectory() {
    final profile=s.widget.profile;
    final ios=profile.startsWith('ios') || profile=='ipad';
    final desktop=const {'windows','miniwin','mac','linux'}.contains(profile);
    final android=!ios && !desktop;
    final volumes=android && flag('volumes');
    final root=switch(profile) {
      'windows'||'miniwin'=>r'C:\Users\Demo\Videos\PureLive',
      'mac'=>'/Users/demo/Movies/PureLive',
      'linux'=>'/home/demo/Videos/PureLive',
      _=>ios?'Application Support/recordings':'Movies/PureLive',
    };
    void change(String path) {
      s.refresh((){
        s.fields['folder']=path;
        s.flags['volumes']=false;
      });
      result(local('新录制将保存在所选目录。原文件保留，自动清理已关闭。'));
    }
    Widget choice(String title,VoidCallback run,{String? detail})=>s.touch(
      detail==null?title:title+' · '+detail,run,
      Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:14),child:group([
        s.text(title,lines:null,bold:true),
        if(detail!=null)s.text(detail,lines:null,color:s.dim,size:13),
      ])));
    return s.sheet(backdrop(),[
      if (volumes) ...[
        for(final (n,device) in ['设备存储','可移动存储'].indexed)
          choice(ClientWords.of(s.context,'{device} · 应用专属目录 {index}',
            args:{'device':local(device),'index':n+1}),
            ()=>change((n==0?'/storage/emulated/0':'/storage/DEMO')+'/Android/data/PureLive/files/Movies'),
            detail:local('卸载应用时会删除')),
        choice(local('选择共享存储中的文件夹…'),()=>navigate(81)),
        btn(local('取消'),tap:()=>flip('volumes')),
      ] else ...[
        s.text(value('folder',root),lines:null,bold:true),
        s.text(local(u)+' '+local(android?'应用专属目录会随卸载删除，请提前导出。共享目录只使用所选位置下的录制库。':'可从已保存文件中导出。'),color:s.dim,lines:null),
        if(!ios) ...[
          choice(local(android?v[0]:'选择上级文件夹'),(){
            if(android) {flip('volumes');} else {change(root+'/Demo');}
          }),
          choice(local(v[1]),()=>change(root)),
        ],
        choice(local(v[2]),()=>result(local('已复制录制目录'))),
        btn(local('取消'),tap:s.back),
      ]
    ],sheetTitle:local(volumes?'选择录制位置':t),closeLabel:local('关闭'),save:null);
  }

  Widget forms() {
    if (i==203) return recordingDirectory();
    final key = '数量选项', sizes = value(key).split(' ');
    if (l == 'presets') {
      void add() {
        final input = value('每页数量'), n = int.tryParse(input) ?? 0;
        if (n < 1 || n > 100 || sizes.contains('$n')) {
          result('输入 1 至 100 之间未使用的数字');
          return;
        }
        set(key, [...sizes, '$n'].join(' '));
      }

      const scopes = ['关注','热门','分区','观看历史'];
      const modes = ['自动','关闭分页','跟随通用数量','固定页数','固定每页数量'];
      final on = value('列表分页','开') == '开';
      final target = value('列表范围','关注');
      final selected = value(target+'方式','自动');
      return pop([
        wrap([btn('启用列表分页',active:on,tap:()=>set('列表分页',on?'关':'开'))]),
        if (on) ...[
          wrap([for (final scope in scopes)
            btn(scope,active:target==scope,tap:()=>set('列表范围',scope))]),
          wrap([for (final option in modes)
            btn(option,active:selected==option,tap:()=>set(target+'方式',option))]),
          if (selected == '固定页数' || selected == '固定每页数量')
            s.input(target+selected,selected=='固定页数'?'3':'20'),
          s.hint('固定页数按筛选结果均分。热门和分区按已加载内容分页，可继续加载。'),
        ],
        s.hint(u),
        wrap([
          for (final a in sizes)
            btn(
              '$a  ×',
              active: true,
              enabled: sizes.length > 1,
              tap: () => set(key, (sizes..remove(a)).join(' ')),
            ),
        ]),
        Row(
          children: [
            Expanded(child: s.input('每页数量', '')),
            btn('添加', tap: add),
          ],
        ),
      ], ok: '保存');
    }
    if (l == 'chips') {
      final p = s.picked;
      return pop([
        s.hint(u),
        wrap([
          for (final (j, x) in v.indexed)
            btn(
              x,
              active: j == 0
                  ? p.isEmpty
                  : j == 1
                  ? p.length == 2 && p.containsAll([2, 4])
                  : p.contains(j),
              tap: () => s.refresh(() {
                if (j == 0) {
                  p.clear();
                } else if (j == 1) {
                  p
                    ..clear()
                    ..addAll([2, 4]);
                } else if (!p.add(j)) {
                  p.remove(j);
                }
              }),
            ),
        ]),
      ], ok: '保存');
    }
    if (l == 'window') {
      final w = value('宽度', '1280'),
          h = value('高度', '720'),
          ok = [w, h].indexed.every((item) {
            final x = int.tryParse(item.$2) ?? 0;
            return x >= (item.$1==0?440:320) && x <= 16384;
          });
      return pop(
        [
          wrap([
            for (final a in v)
              btn(
                a,
                active: w + '×' + h == a,
                tap: () {
                  set('宽度', a.split('×').first);
                  set('高度', a.split('×').last);
                },
              ),
          ]),
          s.grid([s.input('宽度', '1280'), s.input('高度', '720')], 2),
          text('宽度 440 – 16384，高度 320 – 16384。' + u, color: ok ? s.dim : s.bad),
        ],
        ok: '应用',
        enabled: ok,
      );
    }
    if (l == 'proxy') {
      final on = flag('使用应用代理'), port = int.tryParse(value('端口', '7897')) ?? 0;
      final valid =
          port > 0 &&
          port <= 65535 &&
          value('地址', '127.0.0.1').trim().isNotEmpty;
      return page([
        card(
          group([
            option(v.first, 0),
            IgnorePointer(
              ignoring: !on,
              child: Opacity(
                opacity: on ? 1 : .6,
                child: group([
                  option(v[1], 1, type: 'edit'),
                  option(v[2], 2, type: 'edit'),
                  btn('测试连接', enabled: on && valid),
                ]),
              ),
            ),
            text(u, color: valid ? s.dim : s.bad),
          ]),
        ),
      ], dir: true);
    }
    if (l == 'form' || l == 'install' || l == 'server') {
      final initial = {
        for (final x in v.where((x) => x.contains('=')))
          _name(x): x.substring(x.indexOf('=') + 1),
      };
      final required = initial.keys.where(
        (k) => !k.contains('可选') && k != 'User-Agent',
      );
      bool valid = required.every(
        (a) => value(a, initial[a]!).trim().isNotEmpty,
      );
      if (i == 180 &&
          !RegExp(r'^https?://[^/\s]+')
              .hasMatch(value('订阅地址', initial['订阅地址']!)))
        valid = false;
      return pop(
        [
          if (l == 'server') ...[
            if (i == 138) strip('验证失败，请核对地址和应用密码后重试。', error: true),
            pills(
              u.split(' '),
              selected: s.tab,
              choose: (n) => s.refresh(() => s.tab = n),
            ),
          ] else if (u.isNotEmpty)
            s.hint(u),
          for (final (j, x) in v.indexed)
            if (i != 122 || s.w < 800 || j != 1) option(x, j, type: 'edit'),
          if (i == 180 && !valid) text('地址需要使用 HTTP 或 HTTPS。', color: s.bad),
        ],
        ok: _kit['save']['$i'] ?? '保存',
        enabled: valid,
      );
    }
    throw StateError(l);
  }

  Widget package() {
    final files = (_kit['files'] as List).cast<Map>();
    final profile = s.widget.profile;
    final suffix = switch (profile) {
      'windows' || 'miniwin' => 'setup.exe',
      'mac' => '.dmg',
      'linux' => '.tar.gz',
      'ios' || 'ipad' || 'iosland' => 'unsigned.ipa',
      _ => 'arm64-v8a-release.apk',
    };
    final file = files.firstWhere((x) => x['name'].endsWith(suffix));
    Widget tile(Map file, {bool links = false}) => card(
      group([
        text(file['name']),
        wrap([
          text(file['size'].toString().toUpperCase(), size: 13, color: s.dim),
          if (links) ...[
            btn('复制链接'),
            btn(
              '下载',
              tap: () {
                s.fields['附件'] = file['name'];
                navigate(57);
              },
            ),
          ],
        ]),
      ]),
      bg: s.bg,
    );
    if (l == 'package')
      return pop([tile(file),s.hint(local(u))],ok:local(v.last),cancel:local(v.first),commit:()=>navigate(58));
    if (l == 'releases')
      return pop([
        s.hint(u),
        s.tabs(v),
        if (s.tab == 0) strip('改善热门直播封面加载和跨平台切换。'),
        if(s.tab==1) for (final x in files) tile(x, links: true),
      ]);
    if (l == 'upgrade')
      return pop(
        [
          s.hint(u),
          strip('改善热门直播封面加载与多个平台间切换。'),
          option(v.first, 0),
          btn(v[1]),
        ],
        ok: v.last,
        cancel: v[2],
        commit: () {
          navigate(60);
        },
      );
    if (l == 'source')
      return pop([
        tile(file),
        s.hint('github.com/wzgrx/PureLive/releases'),
        ...list(v),
      ]);
    final done = i == 103 || flag('packageComplete'), retry = i == 102;
    final size = double.parse(file['size'].toString().replaceAll('mb', ''));
    return pop(
      [
        tile(file),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            text((size * (done ? 1 : .59)).toStringAsFixed(2) + ' MB'),
            text(done ? '100%' : '59%'),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: LinearProgressIndicator(value: done ? 1 : .59),
        ),
        strip(done?local('校验通过'):flag('packagePaused')?'下载已暂停，可继续下载':u,error:retry),
        if (retry) btn(v[0],tap:()=>result('预览不会打开浏览器。')),
        if (i == 58 && !done) wrap([
          btn(local(flag('packagePaused')?'继续下载':'暂停下载'),tap:()=>flip('packagePaused')),
          if(!flag('packagePaused'))btn('模拟完成',tap:()=>flip('packageComplete')),
        ]),
      ],
      ok: done?'打开文件':retry?local(v.last):null,
      commit:()=>retry?navigate(58):result('本地预览不调用系统安装器。'),
      cancel: local('关闭'),
    );
  }

  Widget command(String x, int k) {
    final a = x.split(RegExp('[=:]')),
        name = a.first,
        enabled = i != 110 || k == v.length - 1;
    if (i==91) {
      const routes=['route.Search','ui.search.link','route.Settings','route.Favorite',
        'route.Popular','route.Areas','route.RecordPage','route.History'];
      final caption=ClientWords.of(s.context,name,role:'menu');
      return s.touch(caption+' · '+a.last,(){
        if(k<routes.length) {s.open(routes[k]);return;}
        if(k==8) {s.back();return;}
        if(roomOpen) s.open('route.LivePlay');
      },Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:12),
        child:Row(children:[
          Expanded(child:s.text(caption,lines:null)),const SizedBox(width:16),
          s.text(a.last,size:13,color:s.dim),
        ])));
    }
    if (i==111) {
      final caption=k<2?name:local(name);
      final detail=a.length>1?local(a.last):'';
      return s.touch(detail.isEmpty?caption:caption+' · '+detail,(){
        if(k<2) s.send(name);
        s.open(k<2?'route.LivePlay':k==2?'route.Search':'ui.record.filters');
      },Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:10),child:group([
        s.text(caption,lines:null,bold:true),
        if(detail.isNotEmpty)s.text(detail,lines:null,color:s.dim,size:13),
      ])));
    }
    return s.touch(
      name,
      enabled ? () => use(name) : null,
      Opacity(
        opacity: enabled ? 1 : .53,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: text(name, color: name == '退出应用' || name == '退出 PureLive' ? s.bad : s.ink),
              ),
              if (a.length > 1) text(a.last, size: 13, color: s.dim),
            ],
          ),
        ),
      ),
    );
  }

  Widget bar() {
    final mac = l == 'mac' || i == 64;
    const names = ['关闭', '最小化', '缩放'];
    final dots = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int k = 0; k < 3; k++)
          s.touch(
            names[k],
            () => report(names[k]),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 7),
              child: CircleAvatar(
                radius: 7,
                backgroundColor: [Colors.red, Colors.amber, Colors.green][k],
              ),
            ),
          ),
      ],
    );
    return Container(
      color: s.paper,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: mac
          ? Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [dots, lead('纯粹直播'), const SizedBox(width: 84)],
            )
          : Row(
              children: [
                s.labels(l == 'desktop' ? t : '纯粹直播'),
                for (final x in ['置顶', '最小化', '最大化', '关闭'])
                  btn(
                    x,
                    tap: () {
                      if (x == '置顶') flip('置顶');
                      report(x);
                    },
                    active: flag(x),
                  ),
              ],
            ),
    );
  }

  Widget feed({bool desktop = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (l == 'mac')
        ColoredBox(
          color: s.paper,
          child: wrap([
            for (final (k, x) in _items('tabsMac').indexed)
              btn(x, active: t == x, tap: () => navigate(67 + k)),
          ]),
        ),
      if (desktop) bar(),
      Container(
        color: s.paper,
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            Expanded(child: s.tabs(['关注', '热门', '分区'])),
            s.icon('搜索', AstraIcons.search, () => s.open('route.Search')),
          ],
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.all(s.inset),
          child: group([if (i == 112) strip(u), gallery()]),
        ),
      ),
    ],
  );
  Widget desktop() {
    final x = i == 65 || i == 111
        ? null
        : l == 'mac'
        ? math.max(2.0, _items('tabsMac').indexOf(t) * 59.0)
        : 2.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        feed(desktop: l != 'launch'),
        if (l != 'desktop')
          Positioned(
            left: x,
            right: x == null ? 16 : null,
            top: i == 65
                ? null
                : i == 111
                ? 12
                : 46,
            bottom: i == 65 ? 20 : null,
            width: 235,
            child: Material(
              elevation: 9,
              shadowColor: Colors.black54,
              borderRadius: BorderRadius.circular(16),
              color: s.paper,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: s.h - 75),
                child: SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.all(8),
                  child: group([
                    if (u.isNotEmpty) s.hint(u),
                    for (final (j, x) in v.indexed) command(x, j),
                  ]),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // The Android overlay preview shares the scene state with the simulated
  // transport controls. No platform channel or device placement is used.
  Widget _overlaySample() {
    final limit=math.max(1.0,math.min(s.w-16,(s.h-16)*16/9));
    final minimum=math.min(160.0,limit);
    final unit=(math.min(s.w,s.h)*.56).clamp(220.0,360.0).toDouble();
    double normalized(double n)=>n.clamp(0.0,1.0).toDouble();
    double width(double v)=>v.clamp(minimum,math.min(limit,unit*4)).toDouble();
    double startWidth=unit;
    Offset start=Offset.zero,origin=Offset.zero;
    bool scaled=false;
    return StatefulBuilder(builder:(context,update){
      final w=s.hide?math.min(56.0,s.w):width(unit*(double.tryParse(value('浮窗比例'))??1.0));
      final h=s.hide?math.min(60.0,s.h):w*9/16;
      final x=s.level*(s.w-w);
      final y=(double.tryParse(value('浮窗Y'))??.86)*(s.h-h);
      final left=s.level<.5;
      void position(double dx,double dy,double span) {
        s.level=normalized(dx/math.max(1.0,s.w-span));
        s.fields['浮窗Y']=normalized(dy/math.max(1.0,s.h-(s.hide?h:span*9/16))).toString();
        if (!s.hide) s.fields['浮窗比例']=(span/unit).toString();
      }
      void snap()=>update(()=>s.level=s.level<.5?0.0:1.0);
      void step() {
        final n=w>=math.min(limit,unit*4)-1?minimum:width(w*1.25);
        update(()=>position(left?0:s.w-n,y,n));
      }
      return Stack(fit:StackFit.expand,children:[
        feed(),
        Positioned(left:x,top:y,width:w,height:h,child:Material(
          color:const Color(0xff101621),clipBehavior:Clip.antiAlias,
          borderRadius:BorderRadius.circular(14),elevation:8,
          child:s.hide?GestureDetector(
            onVerticalDragUpdate:(d)=>update(()=>position(x,y+d.delta.dy,w)),
            child:playerButton('展开'),
          ):GestureDetector(
            behavior:HitTestBehavior.opaque,
            onScaleStart:(d){
              startWidth=w;
              origin=Offset(x,y);
              start=d.focalPoint;
              scaled=false;
            },
            onScaleUpdate:(d){
              if (!d.scale.isFinite) return;
              scaled=scaled || d.pointerCount>1;
              final n=width(startWidth*d.scale);
              final point=origin+(d.focalPoint-start)+Offset((startWidth-n)/2,(startWidth-n)*9/32);
              update(()=>position(point.dx,point.dy,n));
            },
            onScaleEnd:(d){
              final velocity=d.velocity.pixelsPerSecond.dx;
              final end=x+w/2+velocity*.18;
              if (!scaled && velocity.abs()>740 && (end<0 || end>s.w)) {
                s.refresh(() {s.level=end<0?0.0:1.0;s.hide=true;});
              } else {snap();}
            },
            child:Stack(fit:StackFit.expand,children:[
              s.photo(0),
              if (!flag('播放暂停') && flag('小窗显示弹幕',true))
                Positioned(top:8,left:38,right:38,child:IgnorePointer(child:FittedBox(
                  fit:BoxFit.scaleDown,child:Row(mainAxisSize:MainAxisSize.min,children:[
                    const Text('风景真好 ',maxLines:1,style:TextStyle(color:Colors.white,fontSize:12,
                      fontWeight:FontWeight.w500,shadows:[Shadow(color:Colors.black,blurRadius:3,offset:Offset(0,1))])),
                    StudioReaction(reaction,'like','[赞]'),StudioReaction(reaction,'playful','[调皮]'),
                  ])))),
              Positioned(top:0,left:left?null:0,right:left?0:null,
                child:Semantics(label:local('小窗大小'),button:true,onTap:step,
                  child:GestureDetector(onTap:step,onPanUpdate:(d){
                    final across=left?d.delta.dx:-d.delta.dx,down=d.delta.dy*16/9;
                    final n=width(w+(across.abs()>down.abs()?across:down));
                    update(()=>position(left?x:x+w-n,y,n));
                  },onPanEnd:(_)=>snap(),
                  child:Container(width:36,height:36,alignment:Alignment.center,
                    decoration:const BoxDecoration(shape:BoxShape.circle,color:Colors.black54),
                    child:Transform.flip(flipX:!left,child:const Icon(Icons.open_in_full_rounded,size:21,color:Colors.white)))))),
              Positioned(bottom:0,left:0,right:0,child:ColoredBox(
                color:const Color(0xc4151922),
                child:Row(children:[for(final label in v) Expanded(child:playerButton(label))]))),
            ]),
          ),
        )),
      ]);
    });
  }

  Widget floating() {
    if (i==84) return _overlaySample();
    final profile = s.widget.profile;
    final apple = profile.startsWith('ios') || profile == 'ipad' || profile == 'mac';
    final controls = s.hide ? ['展开'] : v.where((x) => !(i == 83 && apple && x == '静音'));
    final w = s.hide
        ? 52.0
        : math.min(
            s.w * .94,
            (s.w * .36).clamp(244.0, 420.0).toDouble(),
          );
    final h = s.hide ? 46.0 : w * 9 / 16 + 46;
    final y = double.tryParse(value('浮窗Y')) ?? 0.86;
    return Stack(
      fit: StackFit.expand,
      children: [
        feed(),
        Positioned(
          width: w,
          height: h,
          left: s.level * (s.w - w),
          top: y * (s.h - h),
          child: Material(
            color: const Color(0xff101621),
            clipBehavior: Clip.antiAlias,
            elevation: 12,
            borderRadius: BorderRadius.circular(16),
            child: Column(
              children: [
                if (!s.hide)
                  Expanded(
                    child: GestureDetector(
                      onPanUpdate: (details) => s.refresh(() {
                        s.level = (s.level + details.delta.dx / (s.w - w))
                            .clamp(0, 1);
                        s.fields['浮窗Y'] =
                            ((double.tryParse(value('浮窗Y')) ?? y) +
                                    details.delta.dy / (s.h - h))
                                .clamp(0, 1)
                                .toString();
                      }),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          s.photo(0),
                          Positioned(
                            left: 10,
                            top: 10,
                            child: ColoredBox(
                              color: Colors.black54,
                              child: text(' 山野阿澈 ', color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Row(
                  children: [
                    for (final name in controls)
                      Expanded(child: playerButton(name)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget recordingStatus() {
    final steps=[t,'正在准备录制','正在重新连接','正在保存录制','正在转封装'];
    final phase=i==209?(int.tryParse(value('recordPhase'))??0).clamp(0,steps.length-1):0;
    final saving=phase>=3;
    final heading=ClientWords.of(s.context,steps[phase],args:const {'count':2});
    void preview(int index)=>s.refresh(()=>s.fields['recordPhase']=index.toString());
    final summary=Semantics(liveRegion:true,child:s.text(heading,bold:true,size:16,lines:null));
    return group([
      Row(children:[
        Expanded(child:cap('PureLive')),
        if(i==209 && phase==0) text('00:04:16',color:s.dim),
      ]),
      if(i==209) Tooltip(message:local('切换预览状态'),child:InkWell(
        onTap:()=>preview((phase+1)%steps.length),child:summary))
      else summary,
      s.text(local(u),lines:null,color:s.dim),
      wrap([
        if(i==172)btn(local(v.first),danger:true,tap:()=>use(v.first))
        else btn(local(v.first),tap:()=>s.open(saving?'detail.recFinish':'ui.record.filters')),
        if(i==209 && !saving)btn(local(v.last),danger:true,tap:()=>preview(3)),
      ]),
    ]);
  }

  Widget notice() => Stack(
    fit: StackFit.expand,
    children: [
      feed(),
      Positioned(
        left: s.w * .025,
        right: s.w * .025,
        top: 10,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth:460,maxHeight:math.max(1.0,s.h-20)),
            child: Material(
              elevation: 10,
              color: s.paper,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: SingleChildScrollView(primary:false,
                  child:recordingStatus()),
              ),
            ),
          ),
        ),
      ),
    ],
  );
  Widget files() {
    final folder = value('当前目录', u);
    final valid = i == 100
        ? value('文件名', '关注列表.json').trim().isNotEmpty
        : i == 101 || value('选中文件').isNotEmpty;
    return pop(
      [
        Row(
          children: [
            s.labels(folder),
            btn(
              '上一级',
              tap: () {
                set(
                  '当前目录',
                  folder.contains('/')
                      ? folder.substring(0, folder.lastIndexOf('/'))
                      : '本地存储',
                );
                set('选中文件', '');
              },
            ),
          ],
        ),
        if (i == 100) s.input('文件名', '关注列表.json'),
        for (final x in v)
          s.touch(
            x,
            () {
              if (x.endsWith('.json')) {
                set(i == 100 ? '文件名' : '选中文件', x);
              } else {
                set('当前目录', folder + '/' + x);
                set('选中文件', '');
              }
            },
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    x.endsWith('.json')
                        ? Icons.insert_drive_file_outlined
                        : Icons.folder_outlined,
                    color: s.brand,
                  ),
                  const SizedBox(width: 8),
                  s.labels(x),
                  if (x == value('选中文件')) Icon(Icons.check, color: s.brand),
                ],
              ),
            ),
            color: x == value('选中文件') ? s.soft : null,
          ),
      ],
      ok: _kit['save']['$i'],
      enabled: valid,
    );
  }

  Widget focus() {
    final icon = l == 'success'
        ? Icons.check_circle_outline
        : l == 'web'
        ? Icons.language
        : l == 'scan'
        ? Icons.camera_alt_outlined
        : Icons.error_outline;
    final heading = l == 'scan'
        ? '等待相机权限'
        : l == 'web'
        ? '网页暂未加载'
        : l == 'weblogin'
        ? '请在平台页面登录'
        : t;
    return page(
      [
        Column(
          children: [
            if (i == 141)
              mark('哔哩哔哩', 56)
            else if (l == 'scan')
              Container(
                height: 200,
                width: 200,
                decoration: BoxDecoration(
                  color: s.paper,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon, size: 46, color: s.brand),
              )
            else if (l=='failure')
              AstraStateMark(AstraIcons.loadError,size:56,color:s.brand)
            else
              Icon(icon, size: 38, color: s.brand),
            const SizedBox(height: 18),
            lead(heading),
            s.hint(u),
            if (i == 141) strip('离线预览 · 此处不会打开真实登录页。'),
            wrap([for (final (j, x) in v.indexed) btn(x, primary: j == 0)]),
          ],
        ),
      ],
      heading: i == 75 ? '纯粹直播' : t,
      compact: true,
      center: true,
    );
  }

  Widget journal() {
    final stopped = !flag('记录本地观看信息', i == 136);
    return page([
      card(
        group([
          option(v.first, 0),
          wrap([btn(v[1]), btn(v[2], danger: true)]),
        ]),
      ),
      s.tabs(['今天', '本周', '本月', '全部']),
      s.tabs(
        ['全部类型', '开始观看', '停止观看'],
        current: s.offset,
        select: (n) => s.refresh(() => s.offset = n),
      ),
      if (stopped) strip('新记录已暂停，已有记录可查看和导出。'),
      if (i == 136 && s.tab == 0)
        card(
          group([
            Center(child: lead(u)),
            btn('查看本周', tap: () => s.refresh(() => s.tab = 1)),
          ]),
        )
      else
        card(
          group([
            demo('山野阿澈', s.offset == 2 ? '18:50 · 停止观看' : '18:00 · 开始观看'),
            demo(
              '小北的厨房',
              s.offset == 1 ? '17:15 · 开始观看' : '17:43 · 停止观看',
              index: 1,
            ),
          ]),
        ),
    ]);
  }

  List<Widget> tvAttachment({bool remote=false})=>[
    option('本次包含网络电视-',710),
    s.hint('频道、收藏、节目源和匹配关系可能含私人地址。'+
        (remote?'请确认 HTTPS 云盘可信。':'文件未加密，请妥善保管。')),
  ];

  Widget restore() {
    final merge = l == 'restore', num = s.picked.length;
    if (i==134 && flag('onlyTv')) {
      if (flag('replaceTv')) return pop([
        cap('替换全部自建列表？'),
        strip('将本机 3 个自建列表替换为备份的 2 个列表。列表专属节目单将移除，保留内置列表、收藏和历史。',error:true),
        btn('返回',tap:()=>flip('replaceTv')),
      ],ok:'确认替换');
      return pop([
        cap('仅恢复网络电视'),
        s.hint('2 个列表，36 个频道，收藏 5 个，匹配 12 条。1 个节目源需手动刷新。'),
        strip('默认合并，保留本机列表。完整备份可另行替换自建列表。'),
        btn('替换自建列表',danger:true,tap:()=>flip('replaceTv')),
        btn('返回恢复范围',tap:()=>flip('onlyTv')),
      ],ok:'合并并保留本机资料');
    }
    return pop(
      [
        if (i!=134 || s.picked.contains(0))
          s.hint(i==134 && s.tab==1?'平台关注将从 24 间变为 32 间，其中 3 间本机独有的关注将移除。':u),
        if (merge) ...[
          s.tabs(['合并（默认）', '替换所选']),
          strip(
            s.tab == 1 ? '本机独有的选中记录将被移除，下一步再次确认。' : '保留本机资料，重复项目可单独对照。',
            error: s.tab == 1,
          ),
          if (i==134 && s.tab==1 && s.picked.contains(4))
            s.hint('仍在本机使用的 2 个标签会保留名称和说明。'),
          if (i==134 && s.tab==0) ...[
            btn('模拟再次导入',active:flag('repeatImport'),tap:()=>flip('repeatImport')),
            if (flag('repeatImport')) s.hint('这份备份曾导入过。再次合并会补齐缺项，保留本机已有修改。'),
          ],
          s.hint('数量按 本机 → 备份 显示'),
          if (i==134) ...[
            option('恢复 8 条搜索记录-',713),
            option('搜索范围-',721),
            s.hint('搜索时排除 2 个平台。'),
            option('恢复手机、平板与电脑布局-',714),
            s.hint('旧布局有 3 个房间，打开多画面时再确认播放。'),
            option('恢复电视多画面布局-',718),
            s.hint('只补齐尚未设置的布局。跳过缺失标签，恢复后手动启动轮播。'),
            option('导入网络电视-',712),
            s.hint('2 个列表，36 个频道，收藏 5 个，匹配 12 条。1 个节目源需手动刷新。'),
            s.hint('仅合并新增内容，保留本机已有列表。订阅默认暂停。'),
            if (s.tab==0) btn('仅恢复网络电视',tap:()=>s.refresh((){
              s.flags['onlyTv']=true;
              s.flags['导入网络电视']=true;
            })),
          ],
          if (i==134 && s.tab==0 && s.picked.contains(5)) ...[
            strip('山野阿澈 · 备注不同\n本机 · 周六户外直播\n备份 · 周末雪山直播'),
            btn(flag('noteChoice')?'已选备份备注':'使用备份备注',
                active:flag('noteChoice'),tap:()=>flip('noteChoice')),
          ],
          if (i==134 && s.tab==0 && s.picked.contains(6)) ...[
            strip('关联组交叉 · 合并后 4 间\n保留本机 3 间的顺序，追加小北的厨房。'),
            btn(flag('linkChoice')?'已选合并关联组':'合并这些关联组',
                active:flag('linkChoice'),tap:()=>flip('linkChoice')),
          ],
        ],
        Row(
          children: [
            s.labels('已选 $num 项'),
            btn(
              num == v.length ? '取消全选' : '全选',
              tap: () => s.refresh(() {
                s.picked.clear();
                if (num != v.length)
                  s.picked.addAll(List.generate(v.length, (k) => k));
              }),
            ),
          ],
        ),
        ...list(v, type: 'check'),
      ],
      ok: merge && s.tab==1 ? '继续替换' : _kit['save']['$i'],
      cancel: i == 155 ? '拒绝' : '取消',
      enabled: num>0 || i==134 && s.tab==0 &&
          (flag('导入网络电视') || flag('恢复 8 条搜索记录') || flag('搜索范围') ||
              flag('恢复手机、平板与电脑布局') || flag('恢复电视多画面布局')),
    );
  }

  bool canSend(String x) => switch (x) {
    '推送并播放' => value(i == 170 ? '链接' : '直播间链接或口令').trim().isNotEmpty,
    '输入到接收端' => value('文字').trim().isNotEmpty,
    _ => true,
  };
  Widget editor() {
    final auth = l == 'login',
        name = i == 140 || i == 144
            ? '斗鱼'
            : i == 142
            ? '小红书'
            : '抖音';
    return page([
      if (auth)
        card(
          Row(
            children: [
              mark(name),
              const SizedBox(width: 10),
              s.labels(name, i == 149 ? '已过期' : '未登录'),
            ],
          ),
        ),
      strip(i==144?local(u):u, error: i == 149),
      card(
        group([
          for (final (j, x) in v.indexed)
            if(i==144 && j==3)
              SwitchListTile(title:Text(local('定时刷新播放地址')),value:flag('dyRefresh'),
                  onChanged:(_)=>flip('dyRefresh'))
            else if (x.contains('=') ||
                x.endsWith('+') ||
                x.endsWith('-') ||
                x.contains('>'))
              option(x, j, type: 'edit')
            else if ((i == 173 || i == 159) && x.contains('扫') && s.w > 799)
              const SizedBox()
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: btn(
                  x,
                  primary:
                      x != '高级续期设置' &&
                      RegExp(r'发送|连接$|保存|续期|推送|输入到接收端|接收配置').hasMatch(x),
                  enabled: x == '连接'
                      ? pinOk
                      : x == '发送到电视'
                      ? value('关键词').trim().isNotEmpty
                      : canSend(x),
                  tap: () {
                    if (i == 166) {
                      navigate(167);
                    } else if (i == 169) {
                      navigate(170);
                    } else if (i == 173) {
                      navigate(x == '接收配置' ? 154 : 153);
                    } else {
                      use(x);
                    }
                  },
                ),
              ),
        ]),
      ),
      if (s.expanded) s.hint('本页只预览输入和校验状态，不读取剪贴板或保存凭据。'),
    ], compact: auth || l == 'browser' || l == 'manual');
  }

  Widget qr() {
    final old = i == 147 && !s.reloaded, wait = i == 148 && !s.reloaded;
    void reset() => s.refresh(() => s.reloaded = true);
    return page([
      Column(
        children: [
          mark('哔哩哔哩', 54),
          const SizedBox(height: 15),
          lead(s.reloaded ? '等待扫码' : u),
          const SizedBox(height: 16),
          SizedBox.square(
            dimension: 200,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (wait)
                  Icon(Icons.phone_android, color: s.brand, size: 50)
                else
                  Opacity(
                    opacity: old ? 0.12 : 1,
                    child: CustomPaint(painter: _SampleCode()),
                  ),
                if (old)
                  Center(
                    child: SizedBox(
                      height: 46,
                      child: btn(v.first, primary: true, tap: reset),
                    ),
                  ),
              ],
            ),
          ),
          s.hint('示意码 · 仅供离线预览'),
          wrap([
            if (!old) btn(v.first, primary: true, tap: reset),
            btn(v.last),
          ]),
        ],
      ),
    ], compact: true);
  }

  // Preview only. Real browser media never enters the Studio session.
  Widget mirrorPreview() {
    const live = 'mirror.live', first = 'mirror.copy1', second = 'mirror.copy2';
    final recording = flag(live);
    void remember(String kind) {
      s.fields.remove(second);
      if (s.fields[first] != null) s.fields[second] = s.fields[first]!;
      s.fields[first] = kind;
      if (kind == '录像') s.flags[live] = false;
    }
    void stop() => s.refresh(() {
      if (recording) remember('录像');
      s.hide = true;
      s.expanded = false;
    });
    return page([
      strip(s.hide ? '已停止接收' : u),
      if (s.hide)
        btn('查看共享画面', tap: () => s.refresh(() => s.hide = false))
      else ...[
        SizedBox(height: s.h * (s.expanded ? .74 : .36), child: photo(0)),
        wrap([
          btn(s.expanded ? '退出全屏' : v[4],
              tap: () => s.refresh(() => s.expanded = !s.expanded)),
          btn(v.first, tap: stop, danger: true),
        ]),
        card(group([
          lead('保存到此设备'),
          if (recording)
            _PreviewElapsed(onLimit: () {
              if (s.mounted && flag(live)) s.refresh(() => remember('录像'));
            }),
          wrap([
            btn(v[1], tap: () => s.refresh(() => remember('截图'))),
            btn(recording ? v[3] : v[2], danger: recording, tap: () => s.refresh(() {
              if (recording) {
                remember('录像');
              } else {
                s.flags[live] = true;
              }
            })),
          ]),
          s.hint('仅保存共享画面，不含声音。录像满 10 分钟或约 128 MiB 时自动结束。'),
        ])),
      ],
      if (s.fields.containsKey(first)) card(group([
        lead('本机镜像文件'),
        wrap([
          for (final key in [first, second])
            if (s.fields.containsKey(key))
              btn('下载' + s.fields[key]!, tap: () => result('仅为预览，不创建文件')),
          btn(v[5], tap: () => s.refresh(() {
            s.fields.remove(first);
            s.fields.remove(second);
          })),
        ]),
        s.hint('只保留最近两份下载链接。'),
      ])),
    ]);
  }

  Widget castPreview() {
    List<String> choices(int k) {
      final items=v[k].split('>').last.split('|');
      return [items.first,items.length>1?items[1]:k==0?'高清':'线路 2'];
    }
    final level=flag('castLevel')?1:0,route=flag('castRoute')?1:0;
    final chosen=local(choices(0)[level])+' · '+local(choices(1)[route]);
    final device=value('castDevice'),pending=value('castPending');
    if (pending.isNotEmpty) {
      final replace=device==pending;
      return pop([
        text(pending),s.hint(chosen),
        s.hint(local(replace?'停止设备当前播放并替换？':'设备将直接读取可能含临时参数的媒体链接。请仅投屏到可信设备。')),
        wrap([
          btn(local('取消'),tap:()=>set('castPending','')),
          btn(local(replace?'替换':'投屏'),primary:true,tap:()=>s.refresh((){
            s.fields['castDevice']=pending;
            s.fields['castPending']='';
            s.fields['castLabel']=chosen;
            s.fields['castNotice']='请求已发送，请查看接收设备';
            s.flags['castPaused']=false;
          })),
        ],end:true),
      ]);
    }
    void control(int j)=>s.refresh((){
      if (j==3) {
        s.fields.remove('castDevice');
        s.fields['castNotice']='已停止';
      } else {
        if (j<2) s.flags['castPaused']=j==1;
        s.fields['castNotice']=j==2?(flag('castPaused')?'已暂停':'正在播放'):'请求已发送，请查看接收设备';
      }
    });
    return pop([
      s.hint(local(u)),
      pills(choices(0).map(local).toList(),selected:level,choose:(n)=>s.refresh(()=>s.flags['castLevel']=n==1)),
      pills(choices(1).map(local).toList(),selected:route,choose:(n)=>s.refresh(()=>s.flags['castRoute']=n==1)),
      if (device.isNotEmpty) card(group([
        text(device),s.hint(value('castLabel')),
        wrap([for (final (j,key) in const ['播放','暂停','查询状态','停止投屏'].indexed)
          btn(local(key),tap:()=>control(j))]),
      ])),
      if (value('castNotice').isNotEmpty) strip(local(value('castNotice'))),
      for (final name in v.skip(2).take(2)) btn(name,tap:()=>set('castPending',name)),
      btn(local(v[4]),tap:()=>result('仅刷新示例设备，不搜索局域网。')),
    ]);
  }

  Widget remote() {
    final replay=flag('回放示例'),music=flag('音乐示例');
    const lengths=[263,252,228,196,248,231];
    final song=(int.tryParse(value('示例歌曲'))??0).clamp(0,lengths.length-1).toInt();
    final length=music?lengths[song]:2700;
    final keyTime=music?'歌曲秒数':'回放秒数';
    final picker=value('接收端面板');
    final part=(int.tryParse(value('当前集'))??1).clamp(0,3).toInt();
    final seconds=(int.tryParse(value(keyTime))??(music?73:1112)).clamp(0,length).toInt();
    final selected=int.tryParse(value('面板选项'))??0;
    const speeds=['0.5','1','1.5','2','3','4'];
    void press(String key) {
      s.refresh((){
        if (key=='sampleLive' || key=='sampleReplay' || key=='sampleMusic') {
          s.flags['音乐示例']=key=='sampleMusic';
          s.flags['回放示例']=key=='sampleReplay';
          s.flags['暂停']=false;
          s.fields.remove('接收端面板');
          return;
        }
        if (picker.isNotEmpty) {
          if (key=='back' || key=='ok' || picker=='queue' && key=='left') {
            if (key=='ok' && picker=='queue') {
              s.fields['示例歌曲']=selected.toString();
              s.fields[keyTime]='0';
              s.flags['暂停']=false;
            }
            if (key=='ok' && picker=='episodes' && part!=selected) {
              s.fields['当前集']=selected.toString();
              s.fields['回放秒数']='0';
              s.flags['暂停']=false;
            }
            if (key=='ok' && picker=='speed') s.fields['倍速']=speeds[selected];
            if (key=='ok' && picker=='stations') s.fields['示例频道']=selected.toString();
            s.fields.remove('接收端面板');
          } else {
            final step=const {'left':-5,'right':5,'up':-1,'down':1}[key]??0;
            final max=picker=='queue'?lengths.length-1:picker=='episodes'?3:picker=='speed'?speeds.length-1:10;
            s.fields['面板选项']=(selected+step).clamp(0,max).toString();
          }
          return;
        }
        final action=switch(key) {
          'left'=>replay || music?'seekBack':'stations',
          'right'=>replay || music?'seekForward':'next',
          'menu' when music=>'queue',
          'ok' when music=>flag('暂停')?'play':'pause',
          'up' when replay=>'episodes',
          _=>key,
        };
        if (const {'episodes','stations','speed','queue'}.contains(action)) {
          s.fields['接收端面板']=action;
          final start=action=='queue'?song:action=='episodes'?part:action=='speed'?speeds.indexOf(value('倍速','1')):
              int.tryParse(value('示例频道'))??0;
          s.fields['面板选项']=math.max(0,start).toString();
        } else if (action=='seekBack' || action=='seekForward') {
          s.fields[keyTime]=(seconds+(action=='seekBack'?-10:10)).clamp(0,length).toString();
        } else if (action=='next' || action=='previous') {
          final delta=action=='next'?1:-1;
          if(music) {
            if(delta>0 || seconds<=5) s.fields['示例歌曲']=((song+delta)%lengths.length).toString();
            s.fields[keyTime]='0';
            s.flags['暂停']=false;
          } else if(replay) {
            s.fields['当前集']=(part+delta).clamp(0,3).toString();
            s.fields['回放秒数']='0';
            s.flags['暂停']=false;
          } else {
            s.fields['示例频道']=(((int.tryParse(value('示例频道'))??0)+delta)%11).toString();
          }
        } else if (action=='pause' || action=='play') {
          s.flags['暂停']=action=='pause';
        } else if (action=='mute') {
          if(value('音量','50')!='0') s.fields['原音量']=value('音量','50');
          s.fields['音量']=value('音量')=='0'?value('原音量','50'):'0';
        }
      });
      report(key);
    }
    final title=switch(picker) {
      'queue'=>'播放队列 · '+(selected+1).toString()+' / 6',
      'episodes'=>'分集 · 第 '+(selected+1).toString()+' 集',
      'speed'=>'播放速度 · '+speeds[selected]+'×',
      'stations'=>'房间列表 · '+(selected+1).toString(),
      _=>music?'正在播放 · '+(song+1).toString()+' / 6':
          replay?'第 '+(part+1).toString()+' 集 · '+value('倍速','1')+'×':u,
    };
    return page([
      card(demo(title,t,after:btn('断开连接'))),
      wrap([btn('直播',active:!replay && !music,tap:()=>press('sampleLive')),
            btn('回放',active:replay,tap:()=>press('sampleReplay')),
            btn('音乐',active:music,tap:()=>press('sampleMusic'))]),
      AstraRemotePad(kind:picker.isNotEmpty?'panel':music?'music':replay?'replay':'live',
        paused:flag('暂停'),lengthMs:length*1000,positionMs:seconds*1000,send:press,
        playbackKey:music?'song-'+song.toString():part.toString(),
        seek:(v)=>set(keyTime,(v*length).round().toString()),commands:{
          'up','down','left',if (picker!='queue') 'right','ok','back',
          if (picker.isEmpty && music) ...{
            'play','pause','home','previous','next','menu','seekBack','seekForward','seekTo',
          } else if(picker.isEmpty)...{
            'play','pause','refresh','home','fullscreen','mute','danmaku',
            if (!replay || part>0) 'previous',
            if (!replay || part<3) 'next',
            if (replay) ...{'seekBack','speed','seekForward','episodes','seekTo'} else 'stations',
          },
        }),
      if(picker.isEmpty)...[
        if (!music) range('音量','50'),
        if(i==170)
          card(group([
            s.input('链接',''),
            btn('推送并播放',enabled:canSend('推送并播放')),
            s.input('文字',''),
            btn('输入到接收端',enabled:canSend('输入到接收端')),
          ]))
        else btn('推送链接'),
      ],
    ]);
  }

  Widget channels() {
    final q = value('搜索频道').trim();
    final cells = <Widget>[];
    for (final (j, name) in _items('channels').indexed) {
      if (!name.contains(q) || s.tab != 0 && j % 4 != s.tab - 1) continue;
      final on = s.following.contains(j);
      cells.add(
        s.touch(
          name,
          () => navigate(187),
          card(
            demo(
              name,
              '19:00 · ' + _items('programs')[j],
              index: j,
              after: s.icon(
                on ? '取消收藏' : '收藏',
                on ? Icons.star : Icons.star_border,
                () => s.refresh(() {
                  if (!s.following.add(j)) s.following.remove(j);
                }),
                color: s.brand,
              ),
            ),
          ),
        ),
      );
    }
    return page([
      if (i == 191) ...[strip(u, error: true), btn('重试')],
      Row(
        children: [
          s.labels('家庭电视'),
          btn('导入', tap: () => navigate(177)),
        ],
      ),
      s.input('搜索频道', ''),
      s.tabs(v),
      if (cells.isEmpty) ...[
        strip('没有匹配的频道。'),
        btn('清空搜索', tap: () => set('搜索频道', '')),
      ] else
        grid(cells, max: 3, min: 330),
    ]);
  }

  Widget playerButton(String x) {
    final word = x == '暂停' && flag('播放暂停')
        ? '播放'
        : x == '静音' && flag('静音')
        ? '有声'
        : x;
    final icon = l != 'float' ? null : switch (word) {
      '返回'=>AstraIcons.full, '暂停'=>Icons.pause_rounded, '播放'=>AstraIcons.play,
      '收起'=>i==84 && s.level<.5?Icons.chevron_left:Icons.chevron_right,
      '展开'=>i==84 && s.level<.5?Icons.chevron_right:Icons.chevron_left, '关闭'=>Icons.close,
      '静音'=>Icons.volume_up_rounded, '有声'=>Icons.volume_off_rounded, _=>null,
    };
    return s.touch(
      word == '有声' ? '取消静音' : word,
      () => use(word),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Center(
          widthFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 36),
            child: Center(
              widthFactor: 1,
              child: icon == null ? s.text(word, size: 14, color: Colors.white, bold: true)
                  : Icon(icon, size: 21, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }

  Widget photo(int n) {
    final source = s.widget.image?.call(n);
    return ColoredBox(
      color: const Color(0xff090d13),
      child: source == null
          ? const Center(child: Icon(Icons.play_circle, color: Colors.white))
          : Image(image: source, fit: BoxFit.contain),
    );
  }

  Widget player() {
    final file = i == 200 || i == 201;
    final actions = file
        ? ['上一段', '暂停', '下一段', '1×', '全屏']
        : i == 194
        ? ['暂停', '弹幕', '画质', '全屏']
        : v;
    final edge = math.max(s.w * .04, 14.0);
    final head = file ? '旅行记录_0' + (s.offset + 2).toString() + '.mp4' : t;
    return Stack(
      fit: StackFit.expand,
      children: [
        photo(file ? 3 : 0),
        SafeArea(
          child: Column(
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: edge, vertical: 10),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black87, Colors.transparent],
                  ),
                ),
                child: Row(
                  children: [
                    s.icon('返回', Icons.arrow_back, s.back, color: Colors.white),
                    Expanded(
                      child: s.text(head, color: Colors.white, bold: true),
                    ),
                    if (i == 193)
                      btn(
                        u,
                        primary: true,
                        danger: true,
                        tap: () => navigate(194),
                      ),
                  ],
                ),
              ),
              const Spacer(),
              if (i == 104)
                Center(
                  child: ColoredBox(
                    color: Colors.black54,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: text(
                        flag('播放暂停') ? '正在播放' : u,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              Container(
                padding: EdgeInsets.fromLTRB(
                  edge,
                  14,
                  edge,
                  math.max(s.h * .03, 18),
                ),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black87],
                  ),
                ),
                child: group([
                  if (file)
                    Row(
                      children: [
                        text('08:16', color: Colors.white),
                        Expanded(
                          child: Slider(
                            value: s.level == .5 ? 0.26 : s.level,
                            onChanged: (n) => s.refresh(() => s.level = n),
                          ),
                        ),
                        text('32:00', color: Colors.white),
                      ],
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final x in actions) Flexible(child: playerButton(x)),
                    ],
                  ),
                ]),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget guide() {
    final playing = i == 189 && !s.hide;
    final panel = ColoredBox(
      color: s.paper,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: group([
          Row(
            children: [
              s.labels('节目单', '', 18),
              s.icon('关闭', Icons.close, s.back),
            ],
          ),
          s.tabs(v),
          if (playing)
            card(
              Row(
                children: [
                  s.labels('正在回看', '17:00 · 山间小镇'),
                  btn(
                    '返回直播',
                    primary: true,
                    tap: () {
                      s.refresh(() => s.hide = true);
                      report('返回直播');
                    },
                  ),
                ],
              ),
              bg: s.soft,
            ),
          if (i == 190) ...[
            strip(flag('pausedGuide')?'节目源已恢复，同步已暂停。点击更新节目单获取节目。':'暂未匹配此频道，可手动选择对应电视台。'),
            wrap([
              btn('手动匹配',tap:()=>flip('manualGuide')),
              btn('更新节目单',primary:true,tap:()=>navigate(187)),
            ]),
            if (flag('manualGuide'))
              for (final name in ['自动匹配','旅行频道 · 线路一','旅行频道 · 线路二'])
                btn(name,tap:()=>navigate(187)),
            btn(flag('pausedGuide')?'查看未匹配状态':'查看已恢复状态',tap:()=>flip('pausedGuide')),
          ] else
            for (final (j, x) in _items('epg').indexed) program(j, x),
        ]),
      ),
    );
    final screen = Stack(
      fit: StackFit.expand,
      children: [photo(0), overlay(t, size: 12)],
    );
    return phone
        ? Column(
            children: [
              Expanded(flex: 35, child: screen),
              Expanded(flex: 65, child: panel),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: screen),
              SizedBox(width: 350, child: panel),
            ],
          );
  }

  Widget program(int j, String x) {
    final now = s.tab == 1 && j == 4, past = s.tab == 0 || s.tab == 1 && j < 4;
    return s.touch(
      x,
      past ? () => navigate(189) : null,
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 10),
        child: Row(
          children: [
            text((j + 15).toString() + ':00', color: s.dim),
            const SizedBox(width: 10),
            s.labels(x),
            text(
              now
                  ? '直播中'
                  : past
                  ? '回看'
                  : '未开始',
              size: 13,
              color: now
                  ? s.bad
                  : past
                  ? s.brand
                  : s.dim,
            ),
          ],
        ),
      ),
      color: now ? s.soft : null,
    );
  }

  Widget tasks() {
    final states = _items('taskStates');
    final buf = <Widget>[];
    for (int j = 0; j < 6; j++) {
      if (s.tab != 0 && states[j] != v[s.tab] ||
          s.hidden.contains(j) ||
          i == 211 && j == 0)
        continue;
      final state = states[j],
          cmd = ['停止录制', '取消等待', '播放录像', '进入直播间', '查看原因', ''][j];
      final help = i == 212 && j == 4
          ? '目录不可写'
          : j == 5
          ? '正在写入最后一段'
          : j == 0
          ? '00:04:16 · 1080P · '+ClientWords.of(s.context,'录制音轨 · {track}',args:const {'track':'English'})
          : j == 1
          ? '开播后开始录制'
          : _items('programs')[j];
      buf.add(
        card(
          group([
            demo(
              _items('taskNames')[j],
              help,
              after: text(state, color: j == 4 ? s.bad : s.brand),
              index: j,
            ),
            wrap([
              if (i == 212 && j == 4) ...[btn('改变目录'), btn('重试')],
              if (cmd != '') btn(cmd),
              if (j != 5) btn('更多操作'),
            ], end: true),
          ]),
        ),
      );
    }
    return page([
      if (u != '' && !(i == 196 && s.reloaded))
        strip(u, error: i == 196 || i >= 212),
      if (i == 196 && !s.reloaded)
        Align(
          alignment: Alignment.centerLeft,
          child: btn(
            '打开开播检测',
            primary: true,
            tap: () {
              s.refresh(() => s.reloaded = true);
              report('打开开播检测');
            },
          ),
        ),
      if (i == 213) wrap([btn('录制上限'), btn('清空录像', danger: true)]),
      s.tabs(v),
      if (buf.isEmpty) strip('该状态暂无任务。') else grid(buf, max: 3, min: 345),
    ], heading: '录制中心');
  }

  Widget accounts() => page([
    cap(u),
    card(
      group([
        for (final (j, x) in v.take(2).indexed)
          if (!s.hidden.contains(j))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  s.photo(j, face: true),
                  const SizedBox(width: 8),
                  s.labels(x, s.selected == j ? '当前账号' : '已保存'),
                  if (s.selected == j)
                    Icon(Icons.check, color: s.brand)
                  else ...[
                    btn('切换', tap: () => s.refresh(() => s.selected = j)),
                    btn(
                      '移除',
                      danger: true,
                      tap: () async {
                        final ok = await showDialog<bool>(
                          context: s.context,
                          builder: (ctx) => AlertDialog(
                            title: Text('移除$x？'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const AstraText('取消'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const AstraText('移除'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true && s.mounted)
                          s.refresh(() => s.hidden.add(j));
                      },
                    ),
                  ],
                ],
              ),
            ),
      ]),
    ),
    card(group(list(v.skip(2).toList()))),
  ]);
  Widget sourceActions() {
    void choose(int index) {
      switch (index) {
        case 0:
        case 2:
          navigate(175);
        case 1:
          navigate(184);
        case 3:
          s.refresh(() => s.flags['feedSynced'] = true);
          result('仅更新示例状态，未访问网络。');
        case 4:
          flip('feedAuto');
        case 5:
          result('预览保留原剪贴板内容。');
        case 6:
          navigate(183);
      }
    }
    return s.sheet(backdrop(),[
      s.text([local(u), local('频道')+' 12', if(flag('feedSynced'))local('已同步')].join(' · '),
          lines:null, color:s.dim),
      for(final (j, name) in v.indexed)
        if(j == 4)
          SwitchListTile(title:Text(local(name)),value:flag('feedAuto'),onChanged:(_) => choose(j))
        else
          ListTile(title:Text(local(name),style:j==6?TextStyle(
            color:Theme.of(s.context).colorScheme.error):null),onTap:() => choose(j)),
    ],sheetTitle:t,closeLabel:local('关闭'),save:null);
  }

  Widget build() {
    init();
    if(i==176) return sourceActions();
    switch (l) {
      case 'settings':
        if (i == 2 || i == 3)
          return page([
            if (i == 2) section('界面与播放', v.sublist(0, 5)),
            section('平台与个人数据', v.sublist(i == 2 ? 5 : 0, i == 2 ? 9 : 4)),
            section('设备与应用', v.sublist(i == 2 ? 9 : 4)),
          ], search: true);
        return page(
          [if (u != '') strip(u), card(group(list(v)))],
          dir: i == 1 || i == 30,
          search: true,
        );
      case 'confirm':
      case 'permit':
        if(i==81) return s.sheet(backdrop(),[
          for(final p in u.split('\n\n'))s.text(local(p),size:15,color:s.dim,lines:null),
        ],sheetTitle:local(t),closeLabel:local('关闭'),save:local(v.last),
          cancel:local(v.first),commit:()=>navigate(90));
        return pop(
          [
            text(u, size: 15, color: s.dim),
            if (l == 'permit') s.hint(_kit['permissions']),
          ],
          ok: v.last,
          cancel: v.first,
        );
      case 'choice':
        return pop([
          if (u != '') s.hint(u),
          ...list(v, type: 'choice'),
          if (i==118 && s.selected==1) ...tvAttachment(),
        ], ok:i==118?'保存备份':null,behind: i == 201 ? player() : null);
      case 'notice':
        return pop([
          text(u, size: 15),
          Align(
            alignment: Alignment.centerRight,
            child: btn(v.first, primary: true, tap: s.back),
          ),
        ]);
      case 'menu':
        if (i==133 && flag('uploadReview')) {
          return pop([
            s.hint('个人云盘 · HTTPS'),
            SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('包含可迁移设置'),
                value:flag('包含可迁移设置',true),onChanged:(value)=>s.refresh((){
                  s.flags['包含可迁移设置']=value;
                  if (!value) s.flags.remove('本次包含网络电视');
                })),
            if (flag('包含可迁移设置',true)) ...tvAttachment(remote:true),
            s.hint('自动备份始终排除网络电视地址。'),
          ],ok:'上传压缩备份');
        }
        return pop([if (u != '') s.hint(u), ...list(v)]);
      case 'colors':
        return colors();
      case 'number':
        return numeric();
      case 'find':
      case 'sites':
      case 'fonts':
      case 'audience':
        return find();
      case 'type':
      case 'wall':
      case 'pip':
      case 'hud':
      case 'cards':
      case 'templates':
      case 'contrast':
      case 'loaders':
      case 'motion':
        return appearance();
      case 'form':
      case 'install':
      case 'presets':
      case 'chips':
      case 'window':
      case 'proxy':
      case 'server':
        return forms();
      case 'package':
      case 'progress':
      case 'source':
      case 'releases':
      case 'upgrade':
        return package();
      case 'quit':
        return pop([
          s.hint(u),
          option(v.first, 0),
          wrap([
            btn('取消'),
            btn(v[1]),
            btn(v[2], primary: true, danger: true),
          ], end: true),
        ]);
      case 'desktop':
      case 'mac':
      case 'tray':
      case 'launch':
        return desktop();
      case 'float':
        return floating();
      case 'roomlink':
        return pop(
          [
            demo(
              i == 92 ? '小北的厨房' : '山野阿澈',
              i == 92 ? '深夜窑炉' : '雪山之巅',
              index: i == 92 ? 1 : 0,
            ),
            s.hint(u),
          ],
          ok: v.last,
          cancel: v.first,
        );
      case 'failure':
      case 'success':
      case 'web':
      case 'weblogin':
      case 'scan':
        return focus();
      case 'system':
        return page([
          Center(child: mark(t, 52)),
          Center(child: lead('纯粹直播')),
          card(group([option(v.first, 0), s.hint(u)])),
          s.hint(_kit['permissions']),
        ], compact: true);
      case 'shortcuts':
        if (i==91) {
          return page([
            for(final (first,end) in [(0,3),(3,8),(8,9),if(roomOpen)(9,10)])
              if(first<v.length) card(group([
                for(var j=first;j<end && j<v.length;j++) command(v[j],j),
              ])),
          ],compact:true);
        }
        return page([
          if (u != '') strip(u),
          card(group([for (final (j, x) in v.indexed) command(x, j)])),
        ], compact: true);
      case 'details':
        return pop([SelectableText(u)], ok: v.last, cancel: v.first);
      case 'share':
        return pop([
          demo(u, 'https://live.bilibili.com/35627'),
          wrap([for (final x in v) btn(x)]),
          s.hint('分享目的地由系统提供。'),
        ]);
      case 'files':
        return files();
      case 'lock':
        return Stack(
          fit: StackFit.expand,
          children: [
            s.photo(5),
            const ColoredBox(color: Colors.black54),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    text(
                      '12:28',
                      size: (s.h * .10).clamp(36, 80),
                      color: Colors.white,
                      bold: true,
                    ),
                    const SizedBox(height: 26),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 390),
                      child: card(
                        group([
                          demo(t, u, after: btn(flag('播放暂停') ? '播放' : '暂停')),
                          btn(v.last),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      case 'journal':
        return journal();
      case 'restore':
      case 'parts':
        return restore();
      case 'editor':
      case 'login':
      case 'browser':
      case 'manual':
        return editor();
      case 'help':
        return page([
          strip(u),
          cap(v[0]),
          card(text('请确认服务端支持 WebDAV 并已为此应用授权。')),
          cap(v[1]),
          card(text('填写服务地址、用户名和应用密码。请勿填入主账号的登录密码。')),
          cap(v[2]),
          card(
            group([
              s.hint('先测试连接，再创建备份。若连接失败，请核对服务器地址与读写权限。'),
              ...list(v.sublist(3)),
            ]),
          ),
        ]);
      case 'diagram':
        return page([
          Row(
            children: [
              for (final (j, x) in v.indexed) ...[
                if (j != 0) Icon(Icons.arrow_forward, size: 18, color: s.brand),
                Expanded(
                  child: card(
                    group([
                      Icon(
                        [
                          Icons.phone_android,
                          Icons.language,
                          Icons.computer,
                        ][j],
                        size: s.expanded ? 56 : 32,
                        color: s.brand,
                      ),
                      Center(child: text(x, bold: true, size: 13)),
                    ]),
                    pad: 8,
                  ),
                ),
              ],
            ],
          ),
          s.hint(u),
          btn(
            s.expanded ? '还原' : '放大',
            tap: () => s.refresh(() => s.expanded = !s.expanded),
          ),
        ]);
      case 'accounts':
        return accounts();
      case 'qr':
        return qr();
      case 'pair':
        return pop(
          [
            s.hint(u),
            s.input('配对码', '', limit: 6, prompt: '6 位数字'),
            if (!pinOk && value('配对码') != '') strip('需要 6 位数字', error: true),
          ],
          ok: '连接',
          enabled: pinOk,
        );
      case 'receiver':
        return page([
          strip(u),
          card(
            group([
              option(v.first, 0),
              if (flag('开启接收')) ...[
                lead('示例配对码　123 456'),
                s.hint(s.reloaded ? '已配对 0 台' : '已配对 1 台'),
                wrap([btn(v[1]), btn(v[2])]),
              ] else
                s.hint('接收已关闭，其他设备暂时无法连接。'),
            ]),
          ),
        ]);
      case 'remote':
        return remote();
      case 'mirror':
        return mirrorPreview();
      case 'pick':
        return pop(
          [s.hint(u), ...list(v, type: i == 192 ? 'check' : 'choice')],
          ok: _kit['save']['$i'],
          enabled: i != 192 || s.picked.isNotEmpty,
        );
      case 'cast':
        return castPreview();
      case 'notification':
        return notice();
      case 'channels':
        return channels();
      case 'player':
        return player();
      case 'recording':
        return pop([
          demo(t, u),
          ...list(v.take(2).toList()),
          btn('收起', tap: s.back),
        ], behind: player());
      case 'sharing':
        return i == 172
            ? (s.hide ? feed() : notice())
            : Column(
                children: [
                  if (s.hide)
                    strip('共享已停止')
                  else
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        children: [
                          s.labels(t, u),
                          btn('停止共享', primary: true, danger: true),
                        ],
                      ),
                    ),
                  Expanded(child: photo(0)),
                ],
              );
      case 'guide':
        return guide();
      case 'tasks':
        return tasks();
      case 'read':
        return page([
          card(group([SelectableText(u.split(' / ').join('\n')), btn('复制全文')])),
        ]);
      default:
        throw StateError(l);
    }
  }
}

class _PreviewElapsed extends StatefulWidget {
  const _PreviewElapsed({required this.onLimit});
  final VoidCallback onLimit;
  @override
  State<_PreviewElapsed> createState() => _PreviewElapsedState();
}

class _PreviewElapsedState extends State<_PreviewElapsed> {
  late final Timer timer;
  final watch = Stopwatch()..start();
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (watch.elapsed.inMinutes >= 10) {
        timer.cancel();
        widget.onLimit();
      } else {
        setState(() {});
      }
    });
  }
  @override
  void dispose() {
    timer.cancel();
    watch.stop();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final n = watch.elapsed.inSeconds;
    return Text((n ~/ 60).toString().padLeft(2,'0') + ':' + (n % 60).toString().padLeft(2,'0'));
  }
}

class _SampleCode extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rows = _items('qr'),
        a = size.width / (rows.length + 8),
        ink = Paint()
          ..color = Colors.black
          ..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    for (final (j, row) in rows.indexed) {
      for (int k = 0; k < row.length; k++) {
        if (row[k] == '1')
          canvas.drawRect(Rect.fromLTWH((k + 4) * a, (j + 4) * a, a, a), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_SampleCode old) => false;
}
