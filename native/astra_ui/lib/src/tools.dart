import 'words.dart';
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
      builder: (s) => _View(s).build(),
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
  _View(this.s);
  final SceneState s;
  String get l => s.layout;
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
      s.picked.addAll(List.generate(v.length, (n) => n));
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
    if (word == '使用默认目录' && i == 203) {
      set('上级目录', 'Downloads');
      return;
    }
    if (word == '恢复默认' && l == 'type') {
      s.refresh(() {
        s.fields.clear();
        s.edits++;
      });
      return;
    }
    if (l == 'float' && word == '缩放') {
      flip('缩放');
      return;
    }
    if (l == 'float' && ['收起', '展开'].contains(word) ||
        ['停止共享', '停止查看', '恢复查看'].contains(word)) {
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
                            ? s.icon('搜索设置', Icons.search, () => navigate(4))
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
                  ? (int.parse(a) ~/ 1024).toString() + ' GB'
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
              ? '单位 MB。超出上限会优先清理最早完成的录像，正在写入的录像不参与。'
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
    if (l == 'type')
      pre.add(
        card(
          group([
            text(
              '山野阿澈的直播间',
              bold: true,
              size: double.parse(value('标题', i == 8 ? '18' : '22')),
            ),
            text(
              '今天穿过山谷，一起等日落。',
              size: double.parse(value('正文', i == 8 ? '13' : '18')),
            ),
            s.hint('户外旅行 · 18:00'),
          ]),
        ),
      );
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
      const icons = [
        Icons.autorenew,
        Icons.more_horiz,
        Icons.graphic_eq,
        Icons.track_changes,
        Icons.water_drop_outlined,
        Icons.grid_view,
        Icons.blur_circular,
        Icons.show_chart,
      ];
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
                      Icon(icons[j], size: 25, color: s.brand),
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

  Widget forms() {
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

      return pop([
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
          ok = [w, h].every((q) {
            final x = int.tryParse(q) ?? 0;
            return x >= 400 && x <= 16384;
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
          text('宽高范围均为 400 – 16384 px。' + u, color: ok ? s.dim : s.bad),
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
      return pop([tile(file), s.hint(u)], ok: v.last, cancel: v.first);
    if (l == 'releases')
      return pop([
        s.hint(u),
        s.tabs(v),
        if (s.tab == 0) strip('改善热门直播封面加载和跨平台切换。'),
        for (final x in files) tile(x, links: true),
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
          report('下载');
          navigate(58);
        },
      );
    if (l == 'source')
      return pop([
        tile(file),
        s.hint('github.com/wzgrx/PureLive/releases'),
        ...list(v),
      ]);
    final done = i == 103, retry = i == 102;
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
        strip(u, error: retry),
        if (retry) btn(v[0]),
        if (i == 58)
          Align(
            alignment: Alignment.centerRight,
            child: btn(v[0], tap: () => apply(v[0])),
          ),
      ],
      ok: i == 58 ? null : v.last,
      cancel: '关闭',
    );
  }

  Widget command(String x, int k) {
    final a = x.split(RegExp('[=:]')),
        name = a.first,
        enabled = i != 110 || k == v.length - 1;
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
                child: text(name, color: name == '退出应用' ? s.bad : s.ink),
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
            s.icon('搜索', Icons.search, () => s.open('route.Search')),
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

  Widget floating() {
    final w = s.hide
        ? 80.0
        : math.min(
            s.w * .94,
            (s.w * .36).clamp(244.0, 420.0) * (flag('缩放') ? 1.23 : 1.0),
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
                    for (final name in s.hide ? ['展开'] : v)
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
            constraints: const BoxConstraints(maxWidth: 460),
            child: Material(
              elevation: 10,
              color: s.paper,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: group([
                  cap('纯粹直播 · 系统通知示意'),
                  demo(t, u),
                  wrap([for (final name in v) btn(name)]),
                ]),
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

  Widget restore() {
    final merge = l == 'restore', num = s.picked.length;
    return pop(
      [
        s.hint(u),
        if (merge) ...[
          s.tabs(['合并（默认）', '覆盖本机']),
          strip(
            s.tab == 1 ? '替换所选类别，本机独有数据会被移除。' : '合并现有数据，保留本机独有记录。',
            error: s.tab == 1,
          ),
          s.hint('数量按 本机 → 备份 显示'),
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
      ok: _kit['save']['$i'],
      cancel: i == 155 ? '拒绝' : '取消',
      enabled: num > 0,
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
      strip(u, error: i == 149),
      card(
        group([
          for (final (j, x) in v.indexed)
            if (x.contains('=') ||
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

  Widget remote() {
    final dir = s.grid(
      [
        for (final x in ['', '上', '', '左', '确定', '右', '', '下', ''])
          x == ''
              ? const SizedBox()
              : btn(x, active: x == value('按键'), primary: x == '确定'),
      ],
      3,
      height: 64,
    );
    final media = group([
      s.grid([for (final x in v) btn(x, active: x == value('按键'))], 3),
      range('音量', '50'),
    ]);
    return page([
      card(demo(u, t, after: btn('断开连接'))),
      LayoutBuilder(
        builder: (_, c) {
          final pad = SizedBox(width: 224, child: dir);
          return Center(
            child: c.maxWidth > 610
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      pad,
                      const SizedBox(width: 16),
                      SizedBox(
                        width: math.min(460.0, c.maxWidth - 241),
                        child: media,
                      ),
                    ],
                  )
                : Column(children: [pad, media]),
          );
        },
      ),
      if (i == 170)
        card(
          group([
            s.input('链接', ''),
            btn('推送并播放', enabled: canSend('推送并播放')),
            s.input('文字', ''),
            btn('输入到接收端', enabled: canSend('输入到接收端')),
          ]),
        )
      else
        btn('推送链接'),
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
    return s.touch(
      word,
      () => use(word),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Center(
          widthFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 36),
            child: Center(
              widthFactor: 1,
              child: s.text(word, size: 14, color: Colors.white, bold: true),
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
            strip('未匹配节目单，频道仍可正常播放。'),
            btn('匹配节目单'),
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
    const kinds = [1, 2, 3, 4, 5, 1];
    final buf = <Widget>[];
    for (int j = 0; j < 6; j++) {
      if (s.tab != 0 && kinds[j] != s.tab ||
          s.hidden.contains(j) ||
          i == 211 && j == 0)
        continue;
      final state = _items('taskStates')[j],
          cmd = ['停止录制', '取消等待', '播放录像', '进入直播间', '查看原因', ''][j];
      final help = i == 212 && j == 4
          ? '目录不可写'
          : j == 5
          ? '正在写入最后一段'
          : j == 0
          ? '00:04:16 · 1080P'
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
  Widget build() {
    init();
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
        ], behind: i == 201 ? player() : null);
      case 'notice':
        return pop([
          text(u, size: 15),
          Align(
            alignment: Alignment.centerRight,
            child: btn(v.first, primary: true, tap: s.back),
          ),
        ]);
      case 'menu':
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
        return page([
          if (u != '') strip(u),
          card(group([for (final (j, x) in v.indexed) command(x, j)])),
        ], compact: true);
      case 'details':
        return pop([SelectableText(u)], ok: '复制', cancel: '关闭');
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
        return page([
          strip(s.hide ? '已停止查看' : u),
          if (s.hide)
            btn('恢复查看')
          else ...[
            SizedBox(height: s.h * .49, child: photo(0)),
            wrap([for (final x in v) btn(x)]),
          ],
        ]);
      case 'pick':
        return pop(
          [s.hint(u), ...list(v, type: i == 192 ? 'check' : 'choice')],
          ok: _kit['save']['$i'],
          enabled: i != 192 || s.picked.isNotEmpty,
        );
      case 'cast':
        return pop([s.hint(u), ...list(v)]);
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
