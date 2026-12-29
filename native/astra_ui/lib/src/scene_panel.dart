import 'package:material_ui/material_ui.dart';

import 'dart:math' as math;

/// Shared local UI state for Studio panels. Hosts receive named intents and
/// edited values. Nothing writes credentials, settings or room records.
typedef PanelData = Map<String, dynamic>;
typedef PanelIntent = void Function(String name, Map<String, Object> value);

class ScenePanel extends StatefulWidget {
  const ScenePanel({
    super.key,
    required this.data,
    required this.onBack,
    required this.onOpen,
    required this.builder,
    this.onAccept,
    this.avatar,
    this.image,
    this.profile = '',
    this.marks,
  });
  final PanelData data;
  final Widget Function(SceneState state) builder;
  final String profile;
  final VoidCallback onBack;
  final ValueChanged<String> onOpen;
  final PanelIntent? onAccept;
  final ImageProvider Function(int)? avatar, image;
  final ImageProvider? Function(String)? marks;
  @override
  State<ScenePanel> createState() => SceneState();
}

class SceneState extends State<ScenePanel> {
  PanelData get data => widget.data;
  int get seq => data['seq'];
  String get layout => data['layout'];
  String get heading => data['title'];
  String get note => data['note'] ?? '';
  List<String> get options => (data['options'] as List).cast<String>();
  late int selected = layout == 'limit' || layout == 'size' ? 2 : 0;
  int tab = 0, offset = 0;
  double level = 0.5;
  bool expanded = false, hide = false, reloaded = false;
  late final Set<int> picked = heading == '搜索范围' && layout == 'check'
      ? {for (int j = 0; j < options.length; j++) j}
      : heading=='修改开播插播目标'?{0,1}:{0};
  late final sourceSteps=List<String>.from(data['steps'] as List? ?? const []);
  final Set<int> following = {0}, hidden = {};
  final List<int> order = [0, 1, 2, 3, 4, 5];
  final Map<String, bool> flags = {};
  final Map<String, String> fields = {};
  final scroll = ScrollController();
  int edits = 0;
  DateTime date = DateTime(2026, 12, 15);
  DateTime month = DateTime(2026, 12, 1);
  late double w, h;
  Color get ink => dark ? const Color(0xfff2f4f8) : const Color(0xff11141c);
  Color get dim => dark ? const Color(0xffbdc8db) : const Color(0xff505e73);
  Color get bg => dark ? const Color(0xff0f1116) : const Color(0xfff4f6fa);
  Color get paper => dark ? const Color(0xff171a22) : Colors.white;
  Color get soft => dark ? const Color(0xff203457) : const Color(0xffe2ecff);
  Color get brand => dark ? const Color(0xff93baff) : const Color(0xff235bc6);
  Color get bad => dark ? const Color(0xffff9aa3) : const Color(0xffb02139);
  bool get dark => Theme.of(context).brightness == Brightness.dark;
  double get inset => (w * .02).clamp(12.0, 22.0);
  void refresh(VoidCallback fn) => setState(fn);
  void back() => widget.onBack();
  void open(String id) => widget.onOpen(id);
  void send(String cmd) {
    widget.onAccept?.call(cmd, {
      'title': heading,
      'fields': Map.of(fields),
      'flags': Map.of(flags),
      'selection': selected,
      'tab': tab,
      'picked': picked.toList(),
      'order': List.of(order),
      if (layout=='fallbackOrder') 'sources':List.of(sourceSteps),
      'date': date.toIso8601String(),
      'level': level,
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      w = limits.maxWidth;
      h = limits.maxHeight;
      return Material(
        color: bg,
        child: DefaultTextStyle(
          style: TextStyle(
            fontSize: 14,
            color: ink,
            height: 1.42,
            fontWeight: FontWeight.w500,
          ),
          child: widget.builder(this),
        ),
      );
    },
  );
  Widget text(
    String value, {
    double size = 14,
    Color? color,
    int? lines = 1,
    bool bold = false,
    TextAlign? align,
  }) => Text(
    value,
    textAlign: align,
    maxLines: lines,
    overflow: lines == null ? TextOverflow.visible : TextOverflow.ellipsis,
    style: TextStyle(
      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
      fontSize: size,
      color: color ?? ink,
      height: 1.44,
    ),
  );
  Widget labels(String title, [String subtitle = '', double size = 14]) =>
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            text(title, bold: true, size: size),
            if (subtitle.isNotEmpty) text(subtitle, size: 12, color: dim),
          ],
        ),
      );
  Widget touch(
    String name,
    VoidCallback? fn,
    Widget child, {
    Color? color,
    double radius = 12,
    Key? key,
  }) => Semantics(
    label: name,
    button: true,
    enabled: fn != null,
    child: Material(
      key: key,
      color: color ?? Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: fn, child: child),
    ),
  );
  Widget icon(String name, IconData ico, VoidCallback? fn, {Color? color}) =>
      touch(
        name,
        fn,
        SizedBox.square(
          dimension: 44,
          child: Icon(
            ico,
            size: 21,
            color: fn == null ? dim.withValues(alpha: .28) : color ?? ink,
          ),
        ),
      );
  Widget button(
    String title,
    VoidCallback? fn, {
    bool active = false,
    bool primary = false,
    bool warn = false,
    double? size,
    Key? key,
  }) => touch(
    title,
    fn,
    ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: w < 370 ? 7 : 11),
        child: Center(
          widthFactor: 1,
          child: text(
            title,
            size: size ?? (w < 370 ? 13 : 14),
            color: fn == null
                ? dim
                : primary
                ? Colors.white
                : warn
                ? bad
                : brand,
            bold: active || primary,
          ),
        ),
      ),
    ),
    color: fn == null
        ? bg
        : primary
        ? (warn ? const Color(0xffb32239) : const Color(0xff245ac3))
        : active
        ? soft
        : null,
    key: key,
  );
  Widget photo(int index, {bool face = false, double side = 32}) {
    final provider = (face ? widget.avatar : widget.image)?.call(index);
    final content = provider == null
        ? ColoredBox(
            color: soft,
            child: Icon(
              face ? Icons.person : Icons.image_outlined,
              color: brand,
              size: 18,
            ),
          )
        : Image(
            image: provider,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: false,
          );
    return face
        ? ClipOval(
            child: SizedBox.square(dimension: side, child: content),
          )
        : content;
  }

  Widget hint(String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: text(value, size: 13, color: dim, lines: null),
  );
  Widget input(
    String title,
    String value, {
    String? prompt,
    Widget? label,
    bool bare = false,
    int? limit,
    bool secret = false,
    TextEditingController? controller,
    ValueChanged<String>? submit,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: bare ? 0 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!bare)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: text(title, color: dim, size: 13),
            ),
          TextFormField(
            key: ValueKey('edit-$title-$edits'),
            controller: controller,
            initialValue: controller == null ? fields[title] ?? value : null,
            obscureText: secret,
            onChanged: (v) => refresh(() => fields[title] = v),
            onFieldSubmitted: submit,
            maxLength: limit,
            minLines: 1,
            maxLines: title == '备注内容' ? 4 : 1,
            style: TextStyle(fontSize: 14, color: ink),
            decoration: InputDecoration(
              counterText: controller == null ? null : '',
              label: label,
              hintText: prompt ?? (label == null ? '请输入$title' : null),
              hintStyle: TextStyle(color: dim),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 13,
                vertical: 14,
              ),
              filled: true,
              fillColor: dark
                  ? const Color(0xff202432)
                  : const Color(0xffe9eef7),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(bare ? 22 : 12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget tabs(List<String> words, {int? current, ValueChanged<int>? select}) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (j, v) in words.indexed)
              button(
                v,
                () => select != null ? select(j) : refresh(() => tab = j),
                active: (current ?? tab) == j,
              ),
          ],
        ),
      );
  Widget sheet(
    Widget background,
    List<Widget> content, {
    String? save = '保存',
    String cancel = '取消',
    String? sheetTitle,
    String closeLabel = '关闭',
    bool danger = false,
    VoidCallback? commit,
    bool enabled = true,
    double maxWidth = 458,
  }) {
    final dock = w < 600 && h > w;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: ExcludeFocus(child: IgnorePointer(child: background)),
        ),
        ModalBarrier(color: const Color(0x73080e20), onDismiss: back),
        Align(
          alignment: dock ? Alignment.bottomCenter : Alignment.center,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: h * (dock ? 0.90 : 0.92),
              maxWidth: dock ? w : math.min(w - 32, maxWidth),
            ),
            child: Material(
              clipBehavior: Clip.antiAlias,
              borderRadius: dock
                  ? const BorderRadius.vertical(top: Radius.circular(24))
                  : BorderRadius.circular(23),
              color: paper,
              child: Padding(
                padding: EdgeInsets.only(bottom: dock ? 10 : 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 8, 7),
                      child: Row(
                        children: [
                          Expanded(
                            child: text(
                              sheetTitle ?? heading,
                              size: 18,
                              bold: true,
                              lines: 3,
                            ),
                          ),
                          icon(closeLabel, Icons.close, back),
                        ],
                      ),
                    ),
                    Flexible(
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
                    if (save != null) ...[
                      Divider(height: 1, color: dim.withValues(alpha: .15)),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 11,
                          horizontal: 17,
                        ),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            spacing: 10,
                            alignment: WrapAlignment.end,
                            children: [
                              button(cancel, back),
                              button(
                                save,
                                !enabled
                                    ? null
                                    : commit ??
                                          () {
                                            send(save);
                                            back();
                                          },
                                primary: true,
                                warn: danger,
                                key: const ValueKey('accept-scene'),
                              ),
                            ],
                          ),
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

  Widget line(
    String raw,
    int j, {
    String? type,
    ValueChanged<String>? action,
    Set<int>? selection,
    IconData? symbol,
  }) {
    final kind = type ?? layout,
        parts = raw.split(RegExp('[=>:]')),
        name = parts.first.replaceFirst(RegExp(r'[+-]$'), '');
    final value = parts.skip(1).join(':');
    final warn = RegExp('^(删除|清空|取消关注|解除关联|移除|清除)').hasMatch(name);
    final flag = raw.endsWith('+') || raw.endsWith('-'),
        on = flags[name] ?? raw.endsWith('+');
    final one = ['choice', 'limit', 'order'].contains(kind);
    final multi =
        ['check', 'tags'].contains(kind) && !['新建标签', '清空选择'].contains(name);
    final list = selection ?? picked,
        chosen = one ? selected == j : multi && list.contains(j);
    if (['form', 'areaForm'].contains(kind) && raw.contains('='))
      return input(
        name,
        value,
        limit: name == '备注内容'
            ? 2048
            : name == '备注描述'
            ? 40
            : name.startsWith('标签名')
            ? 15
            : null,
        secret: RegExp('密码|令牌|密钥').hasMatch(name),
      );
    final read = raw.contains(':') && !raw.contains('>') && !raw.contains('=');
    void activate() {
      if (flag) {
        refresh(() => flags[name] = !on);
        return;
      }
      if (multi) {
        refresh(() {
          if (heading == '搜索范围' && j == 0) {
            if (list.length == options.length) {
              list.clear();
            } else {
              list.addAll(List.generate(options.length, (k) => k));
            }
          } else {
            if (!list.add(j)) list.remove(j);
            if (heading == '搜索范围') {
              list.remove(0);
              if (list.length == options.length - 1) list.add(0);
            }
          }
        });
        return;
      }
      if (one) refresh(() => selected = j);
      if (name == '清空选择') {
        refresh(list.clear);
        return;
      }
      if (name == '清空备注') {
        refresh(() {
          fields['备注内容'] = '';
          edits++;
        });
        return;
      }
      if (!one || kind == 'choice') {
        if (action != null) {
          action(name);
        } else {
          send(name);
        }
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: touch(
        name,
        read ? null : activate,
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                if (symbol!=null) ...[
                  Icon(symbol,color:ink,size:20),
                  const SizedBox(width:10),
                ],
                if (multi) ...[
                  Icon(
                    chosen ? Icons.check_box : Icons.check_box_outline_blank,
                    color: chosen ? brand : dim,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  flex: 5,
                  child: text(
                    name,
                    color: warn
                        ? bad
                        : chosen
                        ? brand
                        : ink,
                    lines: 3,
                    bold: chosen,
                  ),
                ),
                if (value.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: text(
                      value,
                      align: TextAlign.right,
                      color: dim,
                      size: 13,
                      lines: 2,
                    ),
                  ),
                ],
                if (flag)
                  IgnorePointer(
                    child: Switch(
                      value: on,
                      onChanged: (_) {},
                      activeTrackColor: brand,
                    ),
                  )
                else if (one && chosen)
                  Icon(Icons.check, size: 19, color: brand)
                else if (!one && !multi && !warn && !read)
                  Icon(Icons.chevron_right, size: 19, color: dim),
              ],
            ),
          ),
        ),
        color: chosen ? soft : null,
      ),
    );
  }

  Widget grid(
    List<Widget> cells,
    int count, {
    double gap = 10,
    double? height,
  }) => LayoutBuilder(
    builder: (_, c) {
      final width = (c.maxWidth - (count - 1) * gap) / count;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final cell in cells)
            SizedBox(width: width - .01, height: height, child: cell),
        ],
      );
    },
  );
  Widget calendar() {
    final start = month.weekday - 1,
        n = DateTime(month.year, month.month + 1, 0).day;
    void change(int d) => refresh(() {
      month = DateTime(month.year, month.month + d);
      date = DateTime(month.year, month.month, 1);
    });
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            icon('上月', Icons.chevron_left, () => change(-1)),
            text('${month.year} 年 ${month.month} 月', bold: true),
            icon('下月', Icons.chevron_right, () => change(1)),
          ],
        ),
        grid(
          [
            for (final x in '一二三四五六日'.split(''))
              Center(child: text(x, color: dim, size: 13)),
            for (int j = 0; j < start; j++) const SizedBox(),
            for (int d = 1; d <= n; d++)
              touch(
                '选择$d日',
                () =>
                    refresh(() => date = DateTime(month.year, month.month, d)),
                Center(
                  child: text('$d', color: date.day == d ? Colors.white : ink),
                ),
                color: date.day == d
                    ? const Color(0xff245ac3)
                    : DateUtils.isSameDay(
                        DateTime(month.year, month.month, d),
                        DateTime.now(),
                      )
                    ? soft
                    : null,
              ),
          ],
          7,
          gap: 1,
          height: 43,
        ),
      ],
    );
  }
}
