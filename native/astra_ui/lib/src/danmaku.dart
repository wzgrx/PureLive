import 'visual_elements.dart';
import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';

typedef PreferenceUpdate = void Function(String name, Object value);

/// The host owns persistence. A linked screen can request the current page,
/// a logical group, or a later section without using a fixed pixel offset.
class _Columns extends StatefulWidget {
  const _Columns({
    required this.title,
    required this.onBack,
    required this.left,
    required this.right,
    this.reveal,
  });
  final String title;
  final VoidCallback onBack;
  final Widget left, right;
  final GlobalKey? reveal;
  @override
  State<_Columns> createState() => _ColumnsState();
}

class _ColumnsState extends State<_Columns> {
  @override
  void initState() {
    super.initState();
    if (widget.reveal != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final c = widget.reveal?.currentContext;
        if (c != null) Scrollable.ensureVisible(c, alignment: 0);
      });
  }

  @override
  Widget build(BuildContext c) => Column(
    children: [
      _bar(widget.title, widget.onBack),
      Expanded(
        child: LayoutBuilder(
          builder: (context, b) {
            final wide =
                b.maxWidth >= 730 &&
                MediaQuery.textScalerOf(context).scale(14) < 19;
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 1040 : 720),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    wide ? 18 : 12,
                    6,
                    wide ? 18 : 12,
                    8,
                  ),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 4,
                              child: SingleChildScrollView(child: widget.left),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              flex: 6,
                              child: SingleChildScrollView(child: widget.right),
                            ),
                          ],
                        )
                      : SingleChildScrollView(
                          child: Column(children: [widget.left, widget.right]),
                        ),
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}

Widget _bar(String title, VoidCallback back, [Widget? end]) => Row(
  children: [
    IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: back,
      tooltip: '返回',
    ),
    Expanded(
      child: Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
    ),
    ?end,
  ],
);
Widget _title(String label) => Builder(
  builder: (c) => Padding(
    padding: const EdgeInsets.fromLTRB(3, 12, 3, 7),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        label,
        style: TextStyle(
          color: Theme.of(c).colorScheme.primary,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    ),
  ),
);
Widget _group(List<Widget> items) => Builder(
  builder: (c) => Material(
    color: Theme.of(c).colorScheme.surfaceContainerLow,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final e in items.indexed) ...[
          if (e.$1 > 0) const Divider(height: 1, indent: 12, endIndent: 12),
          e.$2,
        ],
      ],
    ),
  ),
);
Widget _link(
  String name,
  VoidCallback onTap, {
  String? info,
  IconData? icon,
}) => InkWell(
  onTap: onTap,
  child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    constraints: const BoxConstraints(minHeight: 48),
    child: Row(
      children: [
        if (icon != null) ...[Icon(icon, size: 19), const SizedBox(width: 9)],
        Expanded(child: Text(name, style: const TextStyle(fontSize: 14))),
        if (info != null) Text(info),
        const SizedBox(width: 5),
        const Icon(Icons.chevron_right, size: 18),
      ],
    ),
  ),
);
Widget _toggle(
  String text,
  bool value,
  ValueChanged<bool> on, {
  String? hint,
}) => SwitchListTile(
  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
  dense: true,
  title: Text(text, style: const TextStyle(fontSize: 14)),
  subtitle: hint == null ? null : Text(hint),
  value: value,
  onChanged: on,
);
Widget _range(
  String text,
  num v,
  num lo,
  num hi,
  num step,
  String unit,
  ValueChanged<double> on, {
  String? label,
}) {
  final str = label ?? ('${v.toStringAsFixed(step < 1 ? 1 : 0)}$unit');
  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 7, 12, 0),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
            Text(str, style: const TextStyle(fontSize: 13)),
          ],
        ),
        Semantics(
          label: text,
          child: Slider(
            key: ValueKey(text),
            min: lo.toDouble(),
            max: hi.toDouble(),
            value: v.toDouble().clamp(lo.toDouble(), hi.toDouble()),
            divisions: ((hi - lo) / step).round(),
            label: str,
            semanticFormatterCallback: (_) => str,
            onChanged: on,
          ),
        ),
      ],
    ),
  );
}

class ShieldEditor extends StatefulWidget {
  const ShieldEditor({
    super.key,
    required this.onBack,
    required this.onUpdate,
    required this.onManage,
    this.initial = const {},
    this.keywords = const [],
    this.marked = 0,
    this.blocked = 0,
    this.revealLevels = false,
  });
  final VoidCallback onBack;
  final PreferenceUpdate onUpdate;
  final ValueChanged<String> onManage;
  final List<String> keywords;
  final int marked, blocked;
  final bool revealLevels;
  final Map<String, Object> initial;
  @override
  State<ShieldEditor> createState() => _ShieldState();
}

class _ShieldState extends State<ShieldEditor> {
  late final v = <String, Object>{...widget.initial};
  late final words = [...widget.keywords];
  final marker = GlobalKey();
  final field = TextEditingController();
  String? error;
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void set(String k, Object value) {
    setState(() => v[k] = value);
    widget.onUpdate(k, value);
  }

  void add() {
    final text = field.text.trim();
    String? issue;
    if (text.isEmpty) {
      issue = '请输入关键词';
    } else if (words.contains(text)) {
      issue = '已添加这个词';
    } else if (text.startsWith('/') && text.endsWith('/') && text.length >= 2) {
      if (text.length == 2) {
        issue = '表达式内容为空';
      } else {
        try {
          RegExp(text.substring(1, text.length - 1), caseSensitive: false);
        } on FormatException {
          issue = '表达式格式错误';
        }
      }
    }
    setState(() => error = issue);
    if (issue != null) return;
    field.clear();
    words.add(text);
    widget.onUpdate('keywords', List<String>.unmodifiable(words));
  }

  Future<void> manage() async {
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, paint) => AlertDialog(
          title: const Text('关键词'),
          content: SizedBox(
            width: 400,
            child: words.isEmpty
                ? const Text('还没有屏蔽词')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final word in words)
                        ListTile(
                          title: Text(word),
                          trailing: IconButton(
                            tooltip: '移除 $word',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () {
                              if (!mounted) return;
                              setState(() => words.remove(word));
                              paint(() {});
                              widget.onUpdate(
                                'keywords',
                                List<String>.unmodifiable(words),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const AstraText('关闭'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    Widget toggle(String k, String title, {String? hint}) =>
        _toggle(title, v[k] == true, (x) => set(k, x), hint: hint);
    Widget amount(
      String k,
      String title,
      int def,
      int lo,
      int hi,
      String unit, {
      int step = 1,
    }) => _range(
      title,
      v[k] as int? ?? def,
      lo,
      hi,
      step,
      unit,
      (x) => set(k, x.round()),
    );
    Widget level(String k, String title) {
      final n = v[k] as int? ?? 0;
      return Padding(
        padding: const EdgeInsets.only(left: 12),
        child: Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 14))),
            IconButton(
              tooltip: '降低$title',
              onPressed: n > 0 ? () => set(k, n - 1) : null,
              icon: const Icon(Icons.remove, size: 17),
            ),
            Text('$n'),
            IconButton(
              tooltip: '提高$title',
              onPressed: n < 999 ? () => set(k, n + 1) : null,
              icon: const Icon(Icons.add, size: 17),
            ),
          ],
        ),
      );
    }

    return _Columns(
      title: '弹幕屏蔽',
      onBack: widget.onBack,
      reveal: widget.revealLevels ? marker : null,
      left: Column(
        children: [
          _group([
            _link(
              '标记用户',
              () => widget.onManage('marked'),
              info: '${widget.marked}',
              icon: Icons.star_outline,
            ),
            _link(
              '关键词',
              manage,
              info: '${words.length}',
              icon: Icons.filter_list,
            ),
            _link(
              '屏蔽用户',
              () => widget.onManage('blocked'),
              info: '${widget.blocked}',
              icon: Icons.block,
            ),
          ]),
          _title('添加屏蔽词'),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: field,
                  maxLength: 40,
                  onSubmitted: (_) => add(),
                  decoration: InputDecoration(
                    hintText: '输入关键词',
                    errorText: error,
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: add, child: const AstraText('添加')),
            ],
          ),
          const Text(
            '对所有直播间生效。以 / 包围的内容按正则表达式匹配。',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
      right: Column(
        children: [
          _title('弹幕属性'),
          _group([
            toggle('color', '只显示彩色弹幕'),
            KeyedSubtree(key: marker, child: level('user', '最低用户等级')),
            level('fans', '最低粉丝牌等级'),
          ]),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('0 表示不限。平台未提供等级时保留弹幕。', style: TextStyle(fontSize: 12)),
          ),
          _title('按内容屏蔽'),
          _group([
            toggle('emoji', '屏蔽纯表情弹幕'),
            toggle('long', '屏蔽超长弹幕', hint: '超过 ${v['length'] ?? 30} 字时屏蔽'),
            if (v['long'] == true) amount('length', '长度上限', 30, 10, 100, ' 字'),
          ]),
          _title('平台过滤'),
          _group([toggle('bot', '过滤斗鱼疑似自动消息')]),
          _title('相似弹幕'),
          _group([
            toggle('similar', '过滤相似弹幕'),
            if (v['similar'] == true) ...[
              amount('threshold', '相似度阈值', 85, 50, 100, '%'),
              amount('cache', '缓存时长', 3, 1, 60, ' 秒'),
              amount('max', '缓存条数', 100, 20, 1000, ' 条', step: 10),
            ],
          ]),
        ],
      ),
    );
  }
}

class DanmakuPreferences extends StatefulWidget {
  const DanmakuPreferences({
    super.key,
    required this.onBack,
    required this.onUpdate,
    required this.onOpen,
    this.initial = const {},
    this.section = 0,
  });
  final Map<String, Object> initial;
  final ValueChanged<Map<String, Object>> onUpdate;
  final ValueChanged<String> onOpen;
  final int section;
  final VoidCallback onBack;
  @override
  State<DanmakuPreferences> createState() => _DmState();
}

class _DmState extends State<DanmakuPreferences> {
  static const presets = {
    '清爽': [20, 92, 118, 16, 1.5],
    '舒适': [35, 90, 105, 17, 1.5],
    '密集': [55, 88, 138, 15, 1.2],
    '默认': [100, 100, 120, 16, 1.5],
  };
  static const fields = ['area', 'opacity', 'speed', 'size', 'border'];
  late final v = <String, Object>{
    'enabled': true,
    'onVideo': true,
    'stroke': true,
    'style': '紧凑',
    'gifts': true,
    'textSize': 11,
    'auto': true,
    'fps': 60,
    'scroll': true,
    'top': true,
    'bottom': true,
    ...Map.fromIterables(fields, presets['默认']!),
    ...widget.initial,
  };
  late bool advanced = widget.section != 0;
  final chat = GlobalKey(), more = GlobalKey();
  Map<String, Object>? get saved => v['saved'] as Map<String, Object>?;
  void change(Map<String, Object> data) {
    setState(() => v.addAll(data));
    widget.onUpdate(Map.unmodifiable(v));
  }

  @override
  Widget build(BuildContext c) {
    final hidden = v['enabled'] != true
        ? '弹幕已关闭'
        : v['onVideo'] != true
        ? '画面弹幕已关闭'
        : v['area'] == 0
        ? '显示范围为零'
        : v['opacity'] == 0
        ? '不透明度为零'
        : '';
    String numText(String k) => (v[k] as num).toStringAsFixed(0);
    final ceiling=v['auto']==true?60:(v['fps'] as num).clamp(30,240);
    String sample(int hz) {
      final steps=(hz/ceiling-.02).ceil().clamp(1,32);
      return hz.toString()+' Hz → '+(hz/steps).round().toString()+' fps';
    }
    Widget toggle(String k, String title) =>
        _toggle(title, v[k] == true, (value) => change({k: value}));
    Widget track(
      String k,
      String title,
      num min,
      num max,
      String unit, {
      double step = 1,
    }) => _range(
      title,
      v[k] as num,
      min,
      max,
      step,
      unit,
      (x) => change({k: x}),
      label: k == 'textSize' && v[k] == 11 ? '跟随系统' : null,
    );
    Widget preset(String name, List<num> data) {
      final values = <String, Object>{
        ...Map.fromIterables(fields, data),
        'stroke': true,
      };
      return ChoiceChip(
        label: Text(name, style: const TextStyle(fontSize: 13)),
        showCheckmark: false,
        selected: values.entries.every((e) => v[e.key] == e.value),
        onSelected: (_) => change(values),
      );
    }

    final preview = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xff101722),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hidden.isEmpty) ...[
            Opacity(
              opacity: (v['opacity'] as num) / 100,
              child: Text(
                '今晚的月色真好',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xffffdc88),
                  fontSize: (v['size'] as num).toDouble(),
                  shadows: v['stroke'] == true
                      ? [Shadow(blurRadius: (v['border'] as num).toDouble())]
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            hidden.isEmpty
                ? '顶部 ${numText('area')}% · ${numText('speed')} px/s · ${v['size']} px'
                : hidden,
            style: const TextStyle(color: Color(0xffd4dfee), fontSize: 12),
          ),
        ],
      ),
    );
    return _Columns(
      title: '弹幕设置',
      onBack: widget.onBack,
      reveal: widget.section == 2
          ? more
          : widget.section == 1
          ? chat
          : null,
      left: Column(
        children: [
          preview,
          const SizedBox(height: 7),
          _group([toggle('enabled', '显示弹幕'), toggle('onVideo', '在画面上显示')]),
          _title('外观预设'),
          Wrap(
            spacing: 4,
            children: [for (final e in presets.entries) preset(e.key, e.value)],
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () => change({
                  'saved': {
                    for (final k in [...fields, 'stroke', 'auto', 'fps']) k: v[k]!,
                  },
                }),
                child: const Text('保存我的预设'),
              ),
              TextButton(
                onPressed: saved == null ? null : () => change(saved!),
                child: const Text('应用我的预设'),
              ),
            ],
          ),
        ],
      ),
      right: Column(
        children: [
          _title('画面样式'),
          _group([
            track('area', '顶部显示范围', 0, 100, '%'),
            track('opacity', '不透明度', 0, 100, '%'),
            track('speed', '滚动速度', 20, 400, ' px/s'),
            track('size', '画面字号', 10, 60, ' px', step: .5),
            toggle('stroke', '文字描边'),
            toggle('collapse', '合并重复弹幕'),
          ]),
          _title('弹幕列表'),
          KeyedSubtree(
            key: chat,
            child: _group([
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const Expanded(child: Text('列表样式')),
                    Flexible(
                      flex: 2,
                      child: Wrap(
                        spacing: 4,
                        children: [
                          for (final x in ['紧凑', '卡片'])
                            ChoiceChip(
                              label: Text(x),
                              showCheckmark: false,
                              selected: v['style'] == x,
                              onSelected: (_) => change({'style': x}),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              track('textSize', '列表字号', 11, 22, ' px'),
              toggle('gifts', '显示礼物消息'),
            ]),
          ),
          _title('字体与其他设置'),
          _group([
            for (final e in const {
              '弹幕字体': 'ui.settings.danmaku-fonts',
              '弹幕屏蔽': 'route.SettingsDanmuShield',
              '小窗弹幕': 'setting.pip_danmaku',
              '本地互动': 'route.LocalInteraction',
            }.entries)
              _link(e.key, () => widget.onOpen(e.value)),
          ]),
          const SizedBox(height: 12),
          KeyedSubtree(
            key: more,
            child: _group([
              _link(
                '高级设置',
                () => setState(() => advanced = !advanced),
                info: advanced ? '收起' : '展开',
              ),
              if (advanced) ...[
                _toggle(ClientWords.of(c,'弹幕帧率跟随界面刷新率'),v['auto']==true,
                    (value)=>change({'auto':value}),hint:sample(90)+' · '+sample(144)),
                if (v['auto']!=true) track('fps',ClientWords.of(c,'弹幕帧率'),30,240,' fps',step:15),
                toggle('scroll', '滚动弹幕'),
                if (v['scroll'] == true) toggle('reverse', '反向滚动'),
                toggle('top', '顶部固定弹幕'),
                toggle('bottom', '底部固定弹幕'),
              ],
            ]),
          ),
        ],
      ),
    );
  }
}

typedef PlatformOption = ({String id, String name, ImageProvider? icon});

class PlatformOrderPanel extends StatefulWidget {
  const PlatformOrderPanel({
    super.key,
    required this.sites,
    required this.visible,
    required this.preferred,
    required this.onBack,
    required this.onUpdate,
    this.section = 0,
  }) : assert(sites.length > 0);
  final List<PlatformOption> sites;
  final List<String> visible;
  final String preferred;
  final void Function(List<String> ordered, String preferred) onUpdate;
  final VoidCallback onBack;
  final int section;
  @override
  State<PlatformOrderPanel> createState() => _OrderState();
}

class _OrderState extends State<PlatformOrderPanel> {
  late final options = {for (final x in widget.sites) x.id: x};
  late final order = widget.visible.where(options.containsKey).toSet().toList();
  late String preferred = widget.preferred;
  final query = TextEditingController();
  final focusRow = GlobalKey();
  late final scroll = ScrollController(
    initialScrollOffset: switch (widget.section) {
      2 => 100 + 28 * 56,
      1 => 100 + 9 * 56,
      _ => 0,
    },
  );
  bool search = false;
  @override
  void initState() {
    super.initState();
    if (order.isEmpty) order.add(options.keys.first);
    if (widget.section > 0)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = focusRow.currentContext;
        if (mounted && c != null) Scrollable.ensureVisible(c, alignment: 0);
      });
    if (!order.contains(preferred)) preferred = order.first;
  }

  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  void save() {
    if (!order.contains(preferred)) preferred = order.first;
    setState(() {});
    widget.onUpdate(List.unmodifiable(order), preferred);
  }

  void toggle(String id) {
    if (order.contains(id) && order.length == 1) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: AstraText('至少保留一个平台')));
      return;
    }
    if (!order.remove(id)) order.add(id);
    save();
  }

  void move(int from, int to) {
    if (from == to || to < 0 || to >= order.length) return;
    order.insert(to, order.removeAt(from));
    save();
  }

  Future<void> reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const AstraText('恢复默认？'),
        content: const Text('将重新显示可用平台并恢复默认顺序。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const AstraText('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const AstraText('恢复默认'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    order
      ..clear()
      ..addAll(options.keys);
    save();
  }

  @override
  Widget build(BuildContext c) {
    final q = query.text.trim().toLowerCase();
    bool matches(String id) =>
        id.toLowerCase().contains(q) ||
        options[id]!.name.toLowerCase().contains(q);
    final shown = order.where(matches).toList(),
        hidden = options.keys
            .where((k) => !order.contains(k) && matches(k))
            .toList();
    final scale = MediaQuery.textScalerOf(c).scale(14) / 14,
        wide = MediaQuery.sizeOf(c).width > 600;
    Widget row(String id, int? index) {
      final o = options[id]!,
          handle = index != null && q.isEmpty && order.length > 1;
      final grip = handle
          ? ReorderableDragStartListener(
              index: index,
              child: Semantics(
                label: '调整${o.name}顺序',
                onIncrease: index < order.length - 1
                    ? () => move(index, index + 1)
                    : null,
                onDecrease: index > 0 ? () => move(index, index - 1) : null,
                child: const SizedBox.square(
                  dimension: 44,
                  child: Icon(Icons.drag_indicator, size: 19),
                ),
              ),
            )
          : const SizedBox(width: 44);
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            key: ValueKey('show-$id'),
            value: index != null,
            onChanged: (_) => toggle(id),
          ),
          grip,
        ],
      );
      final text = Row(
        children: [
          if (o.icon != null)
            AstraSiteMark(o.icon!, size: 26)
          else
            const Icon(Icons.live_tv, size: 26),
          const SizedBox(width: 9),
          Expanded(child: Text(o.name, style: const TextStyle(fontSize: 14))),
          if (id == preferred)
            AstraText(
              '首选',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(c).colorScheme.primary,
              ),
            ),
        ],
      );
      return Material(
        key: ValueKey('service-$id'),
        color: Theme.of(c).colorScheme.surfaceContainerLow,
        child: Container(
          key: widget.section > 0 && index == (widget.section == 2 ? 28 : 9)
              ? focusRow
              : null,
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: .5,
                color: Theme.of(c).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: scale > 1.35 && !wide
              ? Column(
                  children: [
                    text,
                    Align(alignment: Alignment.centerRight, child: controls),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: text),
                    controls,
                  ],
                ),
        ),
      );
    }

    return Column(
      children: [
        _bar(
          '平台显示与排序',
          widget.onBack,
          IconButton(
            tooltip: search ? '结束搜索' : '搜索平台',
            onPressed: () {
              if (scroll.hasClients) scroll.jumpTo(0);
              setState(() {
                search = !search;
                query.clear();
              });
            },
            icon: Icon(search ? Icons.close : AstraIcons.search),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 748),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: CustomScrollView(
                  controller: scroll,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (search)
                            TextField(
                              controller: query,
                              autofocus: true,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                hintText: '输入平台名称',
                                prefixIcon: const Icon(AstraIcons.search),
                                suffixIcon: IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () => setState(query.clear),
                                ),
                              ),
                            ),
                          Container(
                            decoration: BoxDecoration(
                              color: Theme.of(c)
                                  .colorScheme
                                  .surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.all(12),
                            child: const Text(
                              '拖动右侧手柄调整顺序。更改会影响热门、分区、关注和搜索，至少保留一个平台。',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                          if (shown.isNotEmpty)
                            Row(
                              children: [
                                Expanded(child: Text('显示（${shown.length}）')),
                                if (q.isEmpty)
                                  TextButton(
                                    onPressed: reset,
                                    child: const AstraText('恢复默认'),
                                  ),
                              ],
                            ),
                          if (shown.isEmpty && hidden.isEmpty)
                            TextButton(
                              onPressed: () => setState(query.clear),
                              child: const Text('未找到平台 · 清空搜索'),
                            ),
                        ],
                      ),
                    ),
                    SliverReorderableList(
                      itemCount: shown.length,
                      itemBuilder: (_, i) => row(shown[i], i),
                      onReorderItem: move,
                    ),
                    if (hidden.isNotEmpty) ...[
                      SliverToBoxAdapter(child: _title('隐藏（${hidden.length}）')),
                      SliverList.builder(
                        itemCount: hidden.length,
                        itemBuilder: (_, i) => row(hidden[i], null),
                      ),
                    ],
                    const SliverToBoxAdapter(child: SizedBox(height: 22)),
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
