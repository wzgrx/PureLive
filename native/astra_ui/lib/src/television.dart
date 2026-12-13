import 'words.dart';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'television_index.dart';

typedef _Map = Map<String, dynamic>;
final _atlas = jsonDecode(tvAtlasData) as _Map;
const _fg = Color(0xfff3f6ff),
    _hint = Color(0xffb8c3d8),
    _active = Color(0xffb5ceff);
const _icons = {
  'heart_3': Icons.favorite_outline,
  'fire': Icons.local_fire_department_outlined,
  'apps_2': Icons.category_outlined,
  'pushpin_2': Icons.push_pin_outlined,
  'link': Icons.link,
  'search': Icons.search,
  'history': Icons.history,
  'film': Icons.live_tv,
  'layout_grid': Icons.grid_view_outlined,
  'settings_3': Icons.settings_outlined,
  'edit': Icons.edit_outlined,
  'price_tag_3': Icons.label_outline,
  'check': Icons.check,
  'star': Icons.star_outline,
  'shapes': Icons.category_outlined,
};
Rect _bounds(_Map n) {
  final b = (n['b'] as List).cast<num>();
  return Rect.fromLTWH(
    b[0].toDouble(),
    b[1].toDouble(),
    b[2].toDouble(),
    b[3].toDouble(),
  );
}

/// Isolated drafts. Hosts persist accepted values or open a destination.
class TelevisionHub extends StatefulWidget {
  const TelevisionHub({
    super.key,
    required this.target,
    required this.stage,
    required this.profile,
    required this.onBack,
    required this.onOpen,
    this.image,
    this.avatar,
    this.onChanged,
    this.onFocus,
    this.restore,
    this.room,
    this.code,
    this.video,
  });
  final String target, stage, profile;
  final ImageProvider Function(int)? image, avatar;
  final Widget? code, video;
  final ValueChanged<String> onOpen;
  final void Function(String, Object?)? onChanged;
  final ValueChanged<int>? onFocus;
  final int? restore;
  final int? room;
  final VoidCallback onBack;
  @override
  State<TelevisionHub> createState() => _TelevisionHubState();
}

class _TelevisionHubState extends State<TelevisionHub> {
  final focus = FocusNode(debugLabel: 'PureLive TV');
  late _Map page;
  late List<_Map> nodes, buttons;
  late int index;
  int? moving;
  bool paused = false;
  String get type => page['type'];
  int get seq => page['num'];
  bool get orderable => type == 'order' || type == 'platform';
  bool get sortable => orderable && buttons[index]['action'] != '保存顺序';
  void reset() {
    page = _atlas['pages'][widget.target + '@' + widget.stage];
    final scene = page[widget.profile == 'tvwide' ? 'wide' : 'normal'];
    nodes = [for (final n in scene['nodes']) _Map.of(n)];
    if (widget.room != null &&
        (widget.target == 'tv.route.LivePlay' ||
            widget.target == 'ui.tv.controls')) {
      final i = widget.room!;
      final info = _atlas['rooms'][i];
      for (final n in nodes) {
        if (n['k'] == 'img') n['pic'] = i;
        if (n['t'] == '山野阿澈 · 雪山之上') n['t'] = info[1];
        if (n['t'] is String && n['t'].startsWith('山野阿澈　·'))
          n['t'] = info[2] + '　·　斗鱼　　' + info[3] + '人正在观看';
      }
    }
    buttons = nodes.where((n) => n.containsKey('action')).toList();
    index =
        widget.restore != null &&
            widget.restore! >= 0 &&
            widget.restore! < buttons.length
        ? widget.restore!
        : scene['initial'];
    moving = null;
    paused = false;
  }

  @override
  void initState() {
    super.initState();
    reset();
  }

  @override
  void didUpdateWidget(covariant TelevisionHub old) {
    super.didUpdateWidget(old);
    if (widget.target != old.target ||
        widget.stage != old.stage ||
        widget.profile != old.profile)
      reset();
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void select(int i) {
    setState(() => index = i);
    widget.onFocus?.call(i);
  }

  void move(bool vert, int direction) {
    if (buttons.isEmpty) {
      widget.onOpen(vert ? (direction > 0 ? '下一房间' : '上一房间') : '房间列表');
      return;
    }
    if (moving != null) {
      if (!vert) return;
      final next = index + direction;
      if (next < 0 ||
          next >= buttons.length ||
          buttons[next]['action'] == '保存顺序' ||
          (seq == 81 && next < 4))
        return;
      setState(() {
        for (final key in ['icon', 't', 'hint', 'value', 'action']) {
          final old = buttons[index][key];
          buttons[index][key] = buttons[next][key];
          buttons[next][key] = old;
        }
      });
      select(next);
      return;
    }
    final p = _bounds(buttons[index]).center;
    double best = double.infinity;
    int? next;
    for (int j = 0; j < buttons.length; j++) {
      final v = _bounds(buttons[j]).center - p;
      final d = (vert ? v.dy : v.dx) * direction;
      final c = (vert ? v.dx : v.dy).abs();
      if (d <= 1) continue;
      final score = d + c * 2.5 + (c > d ? 100 : 0);
      if (score < best) {
        best = score;
        next = j;
      }
    }
    if (next != null) {
      select(next);
    } else if (seq == 1 && vert && index < 10) {
      select((index + direction + 10) % 10);
    } else if (seq == 1 && !vert && direction > 0 && index < 10) {
      select(10);
    } else if (widget.target == 'tv.route.LivePlay' && widget.stage != 'lock') {
      widget.onOpen(vert ? (direction == 1 ? '下一房间' : '上一房间') : '房间列表');
    }
  }

  void back() {
    if (moving != null) {
      final origin = moving!;
      while (index != origin) {
        final before = index;
        move(true, index < origin ? 1 : -1);
        if (index == before) break;
      }
      setState(() => moving = null);
      return;
    }
    if (seq == 1 && index >= 10) {
      select(0);
      return;
    }
    widget.onBack();
  }

  void change(_Map b, String field, dynamic v) {
    setState(() => b[field] = v);
    widget.onChanged?.call(b['action'], v);
  }

  bool valid(String k, String u) {
    final n = int.tryParse(u);
    if (k == '播放秒数') return n != null && n >= 5 && n <= 86400;
    if (k == '分钟数') return n != null && n >= 1 && n <= 525600;
    if (k == '位置秒数') return n != null && n >= 0 && n <= 100;
    if (['保留数量', '倒计时秒数', '间隔分钟'].contains(k)) return n != null && n > 0;
    if (k == '每天时间' || k == '时分')
      return RegExp(r'^(?:[01][0-9]|2[0-3]):?[0-5][0-9]$').hasMatch(u);
    if (k == '本地日期')
      return DateTime.tryParse(u)?.toIso8601String().split('T').first == u;
    if (k == '标签名称') return u.characters.length <= 15 && u.isNotEmpty;
    if (k == '视频地址' || k == '直播间链接') {
      final uri = Uri.tryParse(u);
      return uri != null &&
          ['https', 'http'].contains(uri.scheme) &&
          uri.host.isNotEmpty;
    }
    return u.isNotEmpty;
  }

  Future<void> edit(_Map n) async {
    final String key = n['action'], initial = n['value'];
    final placeholder = RegExp('^(输入|填写|主播、|粘贴)').hasMatch(initial);
    var value = placeholder ? '' : initial;
    final form = GlobalKey<FormState>();
    final next = await showDialog<String>(
      context: context,
      builder: (c) {
        void save() {
          if (form.currentState!.validate()) Navigator.pop(c, value.trim());
        }

        return AlertDialog(
          title: Text(key),
          content: SizedBox(
            width: 512,
            child: Form(
              key: form,
              child: TextFormField(
                autofocus: true,
                initialValue: value,
                decoration: InputDecoration(
                  hintText: placeholder ? initial : null,
                ),
                maxLength: key == '标签名称' ? 15 : 2048,
                validator: (t) =>
                    valid(key, t?.trim() ?? '') ? null : '请核对内容和允许范围',
                onChanged: (v) => value = v,
                onFieldSubmitted: (_) => save(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const AstraText('取消'),
            ),
            FilledButton(onPressed: save, child: const AstraText('确定')),
          ],
        );
      },
    );
    if (!mounted) return;
    focus.requestFocus();
    if (next != null) change(n, 'value', next);
  }

  void adjust(_Map n, int sign) {
    final String v = n['value'];
    final m = RegExp(r'^(-?\d+(?:\.\d+)?)(%|dB)?$').firstMatch(v);
    if (m == null) return;
    final unit = m.group(2) ?? '',
        scale = (m[1]!.contains('.')
            ? 0.5
            : unit == '%'
            ? 5
            : 1);
    final value = (num.parse(m[1]!) + sign * scale).clamp(
      unit == 'dB' ? -12 : 0,
      unit == 'dB'
          ? 12
          : unit == '%'
          ? 100
          : 240,
    );
    change(n, 'value', value.toString() + unit);
  }

  void invokeCurrent() {
    if (buttons.isEmpty) {
      widget.onOpen('显示控制栏');
      return;
    }
    final b = buttons[index];
    final String a = b['action'];
    final v = b['value'];
    if (seq == 263 && a == '切换声音') {
      setState(() {
        for (final cell in buttons.take(2)) {
          final title = cell['t'] as String;
          cell['t'] = title.endsWith(' · 有声')
              ? title.replaceFirst(' · 有声', '')
              : title + ' · 有声';
        }
      });
      widget.onChanged?.call(
        'sound',
        buttons.first['t'].endsWith('有声') ? 0 : 1,
      );
      return;
    }
    if (['取消', '保留', '继续观看', '关闭', '返回', '知道了', '稍后', '结束分享'].contains(a)) {
      back();
      return;
    }
    if (type == 'form' && v != null) {
      edit(b);
      return;
    }
    if (a == '暂停' || a == '播放') {
      setState(() {
        paused = !paused;
        b['t'] = paused ? '播放' : '暂停';
      });
      widget.onChanged?.call('paused', paused);
      return;
    }
    if (moving != null) {
      setState(() => moving = null);
      widget.onChanged?.call('order', buttons.map((b) => b['t']).toList());
      return;
    }
    if (type == 'order' && sortable) {
      setState(() => moving = index);
      return;
    }
    if (type == 'platform' && (v == '已显示' || v == '已隐藏')) {
      change(b, 'value', v == '已显示' ? '已隐藏' : '已显示');
      return;
    }
    if (v == '开' || v == '关') {
      if (a == '包含礼物' &&
          buttons.any((n) => n['action'] == '同时录制弹幕' && n['value'] == '关')) {
        select(buttons.indexWhere((n) => n['action'] == '同时录制弹幕'));
        return;
      }
      change(b, 'value', v == '开' ? '关' : '开');
      return;
    }
    if (v == '已选' || v == '未选') {
      change(b, 'value', v == '已选' ? '未选' : '已选');
      return;
    }
    if (type == 'check' && (a == '清空选择' || a == '全部平台')) {
      setState(() {
        for (final item in buttons) {
          if (item['value'] != null) item['value'] = a == '清空选择' ? '未选' : '已选';
        }
      });
      widget.onChanged?.call(
        'selected',
        buttons
            .where((i) => i['value'] == '已选')
            .map((i) => i['action'])
            .toList(),
      );
      return;
    }
    if (a.startsWith('select:') || a == '全选' || a == '反选') {
      setState(() {
        for (final item in buttons.where(
          (i) => i['action'].toString().startsWith('select:'),
        )) {
          if (type == 'one') {
            item['selected'] = identical(item, b);
          } else if (a == '全选' || a == '反选' || identical(item, b)) {
            item['selected'] = a == '全选' || item['selected'] != true;
          }
          item['value'] = item['selected'] == true ? '✓' : '○';
        }
        final total = buttons.where((r) => r['value'] == '✓').length;
        for (final label in nodes.where(
          (n) => n['t']?.startsWith('已选择 ') == true,
        )) {
          label['t'] = '已选择 $total 项　　 确定键选择　　 返回键关闭';
        }
      });
      widget.onChanged?.call(
        'selection',
        buttons
            .where((r) => r['value'] == '✓')
            .map((r) => r['action'])
            .toList(),
      );
      if (type == 'one') widget.onOpen(a);
      return;
    }
    if (type == 'choice' || type == 'matrix' || type == 'colors') {
      setState(() {
        for (final e in buttons) {
          e['selected'] = identical(e, b);
          if (type == 'choice') e['value'] = e['selected'] ? '✓' : '';
        }
      });
      widget.onChanged?.call(widget.target, a);
    }
    if (type == 'form' && !['手机输入', '批量选择', '清空备注'].contains(a)) {
      for (final f in buttons.where((x) => x['icon'] == 'edit')) {
        if (!valid(f['action'], f['value']) ||
            RegExp('^(输入|填写|主播、|粘贴)').hasMatch(f['value'])) {
          select(buttons.indexOf(f));
          edit(f);
          return;
        }
      }
    }
    widget.onOpen(a);
  }

  KeyEventResult handle(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent)
      return [
            LogicalKeyboardKey.goBack,
            LogicalKeyboardKey.escape,
            LogicalKeyboardKey.browserBack,
          ].contains(event.logicalKey)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    final k = event.logicalKey;
    const horizontal = [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
    ];
    const vertical = [LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowDown];
    if (horizontal.contains(k) || vertical.contains(k)) {
      final sign = k == horizontal.last || k == vertical.last ? 1 : -1;
      if (buttons.isNotEmpty &&
          horizontal.contains(k) &&
          buttons[index]['icon'] != 'edit' &&
          RegExp(r'^-?\d+(\.\d+)?(%|dB)?$')
              .hasMatch(buttons[index]['value'] ?? '')) {
        adjust(buttons[index], sign);
      } else {
        move(vertical.contains(k), sign);
      }
      return KeyEventResult.handled;
    }
    if ([
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.goBack,
      LogicalKeyboardKey.browserBack,
    ].contains(k)) {
      back();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.contextMenu &&
        sortable &&
        (seq != 81 || index >= 4)) {
      setState(() => moving = index);
      return KeyEventResult.handled;
    }
    if ([
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.numpadEnter,
    ].contains(k)) {
      if (event is KeyDownEvent) invokeCurrent();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Color swatch(String hex) =>
      Color(int.parse('ff' + hex.substring(1), radix: 16));
  Widget label(
    String t, {
    double size = 20,
    Color color = _fg,
    bool bold = false,
    int lines = 1,
    TextAlign? align,
  }) => Text(
    t,
    maxLines: lines,
    textAlign: align,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: color,
      fontSize: size,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      height: 1.34,
    ),
  );
  Widget pict(int i, {bool face = false}) {
    final img = face ? widget.avatar : widget.image;
    return img == null
        ? const ColoredBox(color: Color(0xff203044))
        : Image(image: img(i), fit: BoxFit.cover);
  }

  Widget render(_Map n, bool hot) {
    final String k = n['k'],
        t = n['t'] ?? '',
        sub = n['hint'] ?? '',
        val = n['value'] ?? '',
        tone = n['tone'] ?? '';
    final selected = n['selected'] == true;
    final double size = (n['sz'] as num?)?.toDouble() ?? 21;
    final int p = n['pic'] ?? 0;
    final color = hot
        ? _fg
        : switch (tone) {
            'sub' || 'tip' => _hint,
            'accent' => _active,
            'danger' => const Color(0xffffadae),
            _ => _fg,
          };
    switch (k) {
      case 'text':
        return Align(
          alignment: switch (tone) {
            'tip' || 'center' => Alignment.center,
            'right' => Alignment.centerRight,
            _ => Alignment.centerLeft,
          },
          child: label(
            t,
            size: size,
            color: color,
            bold: size >= 27,
            lines: 6,
            align: tone == 'tip' || tone == 'center' ? TextAlign.center : null,
          ),
        );
      case 'veil':
        return const ColoredBox(color: Color(0xbf040811));
      case 'shade':
        return const CustomPaint(painter: _TvScrim());
      case 'panel':
      case 'slab':
        return DecoratedBox(
          decoration: BoxDecoration(
            color: k == 'panel'
                ? const Color(0xff171c27)
                : const Color(0xff202836),
            borderRadius: BorderRadius.circular(21),
          ),
        );
      case 'img':
        return widget.video != null && _bounds(n).width == 1280
            ? widget.video!
            : pict(p);
      case 'qr':
        return widget.code ??
            CustomPaint(
              painter: _PreviewCode((_atlas['qr'] as List).cast<String>()),
            );
      case 'progress':
        return Row(
          children: [
            label(t),
            const SizedBox(width: 15),
            const Expanded(
              child: LinearProgressIndicator(
                value: .27,
                color: _active,
                backgroundColor: Colors.white38,
              ),
            ),
            const SizedBox(width: 15),
            label(val, color: _active),
          ],
        );
    }
    final tile = k == 'tile' || k == 'painting';
    final icon = _icons[n['icon']];
    final base = hot
        ? const Color(0xff2a487a)
        : selected
        ? const Color(0xff253e66)
        : const Color(0xff1c222f);
    Widget stamp(String s) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(7),
        color: const Color(0xdc080e19),
      ),
      child: label(s, size: 16),
    );
    final body = tile
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    pict(p),
                    if (val.isNotEmpty)
                      Positioned(right: 10, bottom: 9, child: stamp(val)),
                    if (k == 'painting' && t.isNotEmpty)
                      Positioned(left: 12, bottom: 11, child: stamp(t)),
                  ],
                ),
              ),
              if (k == 'tile')
                SizedBox(
                  height: 77,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        label(t, bold: true),
                        if (seq == 254 &&
                            p == 0 &&
                            hot &&
                            !MediaQuery.disableAnimationsOf(context))
                          ClipRect(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: const Duration(seconds: 8),
                              curve: const Interval(.13, .94),
                              builder: (_, value, child) => SizedBox(
                                height: 24,
                                width: double.infinity,
                                child: OverflowBox(
                                  alignment: Alignment(value * 2 - 1, 0),
                                  maxWidth: double.infinity,
                                  child: child,
                                ),
                              ),
                              child: Text(
                                sub,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.visible,
                                style: const TextStyle(
                                  fontSize: 17,
                                  color: _hint,
                                  height: 1.34,
                                ),
                              ),
                            ),
                          )
                        else
                          label(sub, color: _hint, size: 17),
                      ],
                    ),
                  ),
                ),
            ],
          )
        : Padding(
            padding: EdgeInsets.symmetric(
              horizontal: k == 'chip'
                  ? 7
                  : k == 'color'
                  ? 12
                  : 20,
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 22, color: color),
                  const SizedBox(width: 15),
                ],
                if (k == 'color') ...[
                  Container(
                    width: 49,
                    height: 44,
                    decoration: BoxDecoration(
                      color: swatch(tone),
                      borderRadius: BorderRadius.circular(9),
                      gradient: val.isEmpty
                          ? null
                          : LinearGradient(colors: [swatch(tone), swatch(val)]),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                if (n.containsKey('pic')) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(k == 'person' ? 24 : 9),
                    child: SizedBox(
                      width: k == 'person' ? 48 : 60,
                      height: 46,
                      child: pict(p, face: k == 'person'),
                    ),
                  ),
                  const SizedBox(width: 15),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: k == 'chip'
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.start,
                    children: [
                      label(t, color: color, size: size, bold: hot),
                      if (sub.isNotEmpty)
                        label(sub, color: hot ? _fg : _hint, size: 17),
                    ],
                  ),
                ),
                if (k == 'color' && selected)
                  const Icon(Icons.check, color: _fg),
                if (val.isNotEmpty && k != 'color') ...[
                  const SizedBox(width: 15),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: _bounds(n).width * .64,
                    ),
                    child: label(
                      val,
                      color: hot
                          ? _fg
                          : ['开', '✓', '已选'].contains(val)
                          ? const Color(0xff98edcf)
                          : _active,
                      size: 18,
                    ),
                  ),
                ],
              ],
            ),
          );
    void activateIndex() {
      focus.requestFocus();
      select(n['index']);
      invokeCurrent();
    }

    return Semantics(
      button: true,
      selected: selected,
      focused: hot,
      label: sub.isEmpty ? t : t + ' ' + sub,
      onTap: activateIndex,
      child: GestureDetector(
        key: ValueKey('tv-' + n['index'].toString()),
        onTap: activateIndex,
        onLongPress: orderable
            ? () {
                select(n['index']);
                if (sortable && (seq != 81 || index >= 4))
                  setState(() => moving = index);
              }
            : null,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: base,
            borderRadius: BorderRadius.circular(13),
          ),
          foregroundDecoration: hot
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    width: 3,
                    color: moving != null ? const Color(0xffffda78) : _fg,
                  ),
                )
              : null,
          child: body,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: Focus(
        focusNode: focus,
        autofocus: true,
        onKeyEvent: handle,
        child: ColoredBox(
          color: const Color(0xff0d1017),
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1280,
                height: 720,
                child: Stack(
                  children: [
                    for (final n in nodes)
                      Positioned.fromRect(
                        rect: _bounds(n),
                        child: render(n, n['index'] == index),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Draw the two bands independently so the picture stays clear in the middle
// even on a software-rendered desktop surface.
class _TvScrim extends CustomPainter {
  const _TvScrim();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = false;
    final rows = size.height.ceil();
    for (int row = 0; row < rows; row++) {
      final t = row / rows;
      if (t > .26 && t < .50) continue;
      final opacity = t <= .26
          ? 170 * (1 - t / .26)
          : 235 * ((t - .50) / .4).clamp(0, 1);
      paint.color = Color.fromARGB(opacity.round(), 3, 6, 16);
      canvas.drawRect(Rect.fromLTWH(0, row.toDouble(), size.width, 1), paint);
    }
  }

  @override
  bool shouldRepaint(_TvScrim old) => false;
}

class _PreviewCode extends CustomPainter {
  const _PreviewCode(this.rows);
  final List<String> rows;
  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / (rows.length + 8);
    final brush = Paint()
      ..color = Colors.white
      ..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, brush);
    brush.color = Colors.black;
    for (final (y, row) in rows.indexed) {
      for (int x = 0; x < row.length; x++) {
        if (row[x] == '1')
          canvas.drawRect(
            Rect.fromLTWH((x + 4) * unit, (y + 4) * unit, unit, unit),
            brush,
          );
      }
    }
  }

  @override
  bool shouldRepaint(_PreviewCode old) => old.rows != rows;
}

/// Optional in-memory navigation for previews. No system, account or media
/// side effects. Back restores the last focused control of each scene.
class TelevisionWalkthrough extends StatefulWidget {
  const TelevisionWalkthrough({
    super.key,
    required this.target,
    required this.profile,
    this.stage = 'main',
    this.image,
    this.avatar,
    this.onExit,
    this.onEvent,
  });
  final String target, profile, stage;
  final ImageProvider Function(int)? image, avatar;
  final VoidCallback? onExit;
  final ValueChanged<String>? onEvent;
  @override
  State<TelevisionWalkthrough> createState() => _TelevisionWalkthroughState();
}

class _TelevisionWalkthroughState extends State<TelevisionWalkthrough> {
  late String page = widget.target + '@' + widget.stage;
  final trail = <(String, int?)>[];
  int? index, room;
  bool busy = false;
  void back() {
    if (busy) return;
    busy = true;
    Future<void>.delayed(const Duration(milliseconds: 185), () {
      busy = false;
    });
    if (page == 'tv.route.LivePlay@main' || page == 'ui.tv.controls@main') {
      setState(() {
        page = 'tv.route.LivePlay@clean';
        index = null;
      });
      return;
    }
    if (trail.isEmpty) {
      if (widget.onExit != null) {
        widget.onExit!();
        return;
      }
      if (page != 'ui.tv.exit@main') openPage('ui.tv.exit@main');
      return;
    }
    setState(() {
      final previous = trail.removeLast();
      page = previous.$1;
      index = previous.$2;
    });
    widget.onEvent?.call(page);
  }

  void openPage(String next) {
    if (next == page || next.isEmpty) return;
    setState(() {
      trail.add((page, index));
      index = null;
      page = next;
    });
    widget.onEvent?.call(page);
  }

  void action(String name) {
    if (name.startsWith('room:')) room = int.tryParse(name.split(':').last);
    if (name == '显示控制栏') {
      setState(() {
        page = 'tv.route.LivePlay@main';
        index = null;
      });
      return;
    }
    final num = _atlas['pages'][page]['num'];
    final String stem = name.split(':').first;
    final routes = _atlas['routes'] as _Map;
    final String? route = routes[num.toString() + '|' + stem] ?? routes[stem];
    if (route != null && route.isNotEmpty) {
      openPage(route);
      return;
    }
    if (name == '退出全屏') {
      back();
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(name + ' · 仅在本次预览中操作'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TelevisionHub(
    key: ValueKey(page),
    target: page.split('@').first,
    stage: page.split('@').last,
    profile: widget.profile,
    restore: index,
    room: room,
    onFocus: (v) => index = v,
    image: widget.image,
    avatar: widget.avatar,
    onOpen: action,
    onBack: back,
  );
}
