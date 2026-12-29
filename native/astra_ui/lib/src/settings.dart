import 'media_icons.dart';
import 'screens/settings_index.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

/// Host supplies supported settings for this device. Do not index by label.
/// Ordinary and mini-player controls can carry the same localized string.
class SettingsEntry {
  const SettingsEntry(
    this.id,
    this.title,
    this.section, {
    this.hint = '',
    this.icon = AstraIcons.prefs,
    this.appearance = false,
    this.keywords = const [],
  });
  final String id, title, section, hint;
  final List<String> keywords;
  final IconData icon;
  final bool appearance;
  bool get category => id.startsWith('category.');
  bool matches(String text) {
    final q = text.trim().toLowerCase();
    return !category &&
        q.isNotEmpty &&
        [title, ...keywords].any(
          (term) =>
              term.toLowerCase().contains(q) ||
              q == '画质' && term.contains('清晰度') ||
              q == '字号' && term.contains('文字大小'),
        );
  }
}

class AstraSettingsPanel extends StatefulWidget {
  const AstraSettingsPanel({
    super.key,
    required this.entries,
    required this.onOpen,
    required this.onBack,
    required this.onTheme,
    required this.onToggle,
    required this.onNumber,
    this.query = '',
    this.theme = ThemeMode.system,
    this.accountLabel = '',
    this.toggles = const {},
    this.numbers = const {},
    this.values = const {},
    this.position = 0,
  });
  final List<SettingsEntry> entries;
  final ValueChanged<String> onOpen;
  final VoidCallback onBack;
  final ValueChanged<ThemeMode> onTheme;
  final void Function(String id, bool value) onToggle;
  final void Function(String id, double value) onNumber;
  final String query, accountLabel;
  final ThemeMode theme;
  final Map<String, bool> toggles;
  final Map<String, double> numbers;
  final Map<String, String> values;

  /// Optional initial scroll fraction for a restored visit or a Studio preview.
  final double position;
  @override
  State<AstraSettingsPanel> createState() => _AstraSettingsPanelState();
}

class _AstraSettingsPanelState extends State<AstraSettingsPanel> {
  late final field = TextEditingController(text: widget.query);
  late String query = widget.query.trim();
  final focus = FocusNode(),
      main = ScrollController(),
      side = ScrollController();
  double saved = 0;
  bool get active => query.isNotEmpty;
  late ThemeMode mode = widget.theme;
  late final toggles = {...widget.toggles};
  late final numbers = {...widget.numbers};
  @override
  void initState() {
    super.initState();
    if (widget.position > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && main.hasClients && !active)
          main.jumpTo(
            main.position.maxScrollExtent * widget.position.clamp(0.0, 1.0),
          );
      });
    }
  }

  @override
  void didUpdateWidget(AstraSettingsPanel old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) {
      field.text = widget.query;
      filter(field.text);
    }
    if (old.theme != widget.theme) mode = widget.theme;
    if (old.toggles != widget.toggles)
      toggles
        ..clear()
        ..addAll(widget.toggles);
    if (old.numbers != widget.numbers)
      numbers
        ..clear()
        ..addAll(widget.numbers);
  }

  @override
  void dispose() {
    field.dispose();
    focus.dispose();
    main.dispose();
    side.dispose();
    super.dispose();
  }

  void filter(String raw) {
    final value = raw.trim();
    if (value == query) return;
    if (!active && main.hasClients) saved = main.offset;
    setState(() => query = value);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && main.hasClients)
        main.jumpTo(
          active ? 0 : saved.clamp(0.0, main.position.maxScrollExtent),
        );
    });
  }

  void clear() {
    field.clear();
    filter('');
    focus.requestFocus();
  }

  void back() {
    if (active) {
      clear();
    } else {
      widget.onBack();
    }
  }

  Widget title(String text) => Text(
    text,
    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
  );
  Widget header(bool horizontal, bool split, int count) {
    final search = TextField(
      controller: field,
      focusNode: focus,
      onChanged: filter,
      textInputAction: TextInputAction.search,
      onSubmitted: (q) => filter(q),
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        isDense: true,
        hintText: '搜索设置',
        prefixIcon: const Icon(AstraIcons.search, size: 19),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
        suffixIcon: active
            ? IconButton(
                tooltip: '清空设置搜索',
                onPressed: clear,
                icon: const Icon(Icons.cancel_outlined, size: 18),
              )
            : null,
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 1, 10, 7),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '返回',
                onPressed: back,
                icon: const Icon(Icons.arrow_back),
              ),
              title('设置'),
              const Spacer(),
              if (horizontal)
                Flexible(flex: 2, child: search)
              else if (!split && active)
                Text('$count 项'),
            ],
          ),
          if (!horizontal) search,
        ],
      ),
    );
  }

  Widget themeChoices() => Wrap(
    spacing: 5,
    children: [
      for (final option in ThemeMode.values)
        ChoiceChip(
          label: Text(switch (option) {
            ThemeMode.system => '跟随系统',
            ThemeMode.light => '浅色',
            ThemeMode.dark => '深色',
          }),
          selected: mode == option,
          onSelected: (_) {
            setState(() => mode = option);
            widget.onTheme(option);
          },
        ),
    ],
  );
  Widget directory(List<SettingsEntry> categories, {required bool rail}) {
    final groups = <String, List<AstraSettingsDestination>>{};
    for (final entry in categories) {
      (groups[entry.section] ??= []).add(AstraSettingsDestination(
        key: ValueKey('entry-' + entry.id),
        title: entry.title,
        icon: entry.icon,
        summary: entry.hint.isEmpty ? const [] : [entry.hint],
        value: entry.id == 'category.accounts'
            ? widget.accountLabel
            : widget.values[entry.id] ?? '',
        selected: !active && entry.id == 'category.appearance',
        onOpen: () => widget.onOpen(entry.id),
      ));
    }
    return AstraSettingsIndex(
      controller: rail ? side : main,
      rail: rail,
      groups: groups,
    );
  }

  Widget entryRow(SettingsEntry x, {bool result = false}) {
    final color = Theme.of(context).colorScheme;
    final option = x.id;
    final showMode = !result && option == 'setting.theme_mode';
    final toggle = !result && toggles.containsKey(option);
    final slider = !result && numbers.containsKey(option);
    final spacing =
        option == 'setting.cross_spacing' || option == 'setting.main_spacing';
    final hint = x.hint;
    final subtitle = Text(hint, style: Theme.of(context).textTheme.bodySmall);
    final label = option == 'category.accounts'
        ? widget.accountLabel
        : widget.values[option] ?? '';
    void flip(bool value) {
      setState(() => toggles[option] = value);
      widget.onToggle(option, value);
    }

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          x.title,
          style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
        ),
        if (hint.isNotEmpty) subtitle,
      ],
    );
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        key: ValueKey('entry-' + option),
        borderRadius: BorderRadius.circular(11),
        onTap: toggle
            ? () => flip(!toggles[option]!)
            : showMode || slider
            ? null
            : () => widget.onOpen(option),
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Icon(x.icon, size: 19, color: color.primary),
                  const SizedBox(width: 9),
                  Expanded(child: text),
                  if (toggle)
                    Switch(value: toggles[option]!, onChanged: flip)
                  else if (slider)
                    Text(
                      numbers[option]!.round().toString() +
                          (spacing ? ' px' : '%'),
                    )
                  else if (!result && label.isNotEmpty)
                    Flexible(
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  else if (!showMode)
                    const Icon(Icons.chevron_right, size: 18),
                ],
              ),
              if (showMode)
                Align(alignment: Alignment.centerRight, child: themeChoices()),
              if (slider)
                Slider(
                  min: spacing ? 0 : 75,
                  max: spacing ? 24 : 150,
                  divisions: spacing ? 24 : 15,
                  value: numbers[option]!.clamp(
                    spacing ? 0.0 : 75.0,
                    spacing ? 24.0 : 150.0,
                  ),
                  onChanged: (v) => setState(() => numbers[option] = v),
                  onChangeEnd: (v) => widget.onNumber(option, v),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget groups(
    List<SettingsEntry> rows, {
    bool result = false,
  }) {
    final by = <String, List<SettingsEntry>>{};
    for (final row in rows) {
      (by[row.section] ??= []).add(row);
    }
    final keys = by.keys.toList();
    if (result && keys.remove('弹幕与屏蔽')) keys.insert(0, '弹幕与屏蔽');
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      controller: main,
      primary: false,
      padding: const EdgeInsets.fromLTRB(13, 4, 13, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Column(
                children: [
                  title('没有找到匹配的设置'),
                  const Text('试试“弹幕”“画质”或“字号”。'),
                  TextButton(
                    onPressed: () {
                      focus.requestFocus();
                      field.selection = TextSelection(
                        baseOffset: 0,
                        extentOffset: field.text.length,
                      );
                    },
                    child: const Text('修改搜索词'),
                  ),
                ],
              ),
            ),
          for (final group in keys) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      group,
                      style: TextStyle(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  if (result)
                    Text(
                      by[group]!.length.toString() + ' 项',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  for (final item in by[group]!) ...[
                    if (item != by[group]!.first)
                      const Divider(height: 1, indent: 12, endIndent: 12),
                    entryRow(item, result: result),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): back},
    child: LayoutBuilder(
      builder: (context, c) {
        final split = c.maxWidth >= 800 && c.maxHeight >= 500;
        final horizontal = !split && c.maxWidth >= 550 && c.maxHeight < 500;
        final categories = widget.entries.where((v) => v.category).toList();
        final rows = widget.entries
            .where(
              (v) => active
                  ? v.matches(query)
                  : split
                  ? v.appearance
                  : v.category,
            )
            .toList();
        final top = header(horizontal, split, rows.length);
        final body = !split && !active
            ? directory(categories, rail: false)
            : groups(rows, result: active);
        if (!split)
          return Column(
            children: [
              top,
              const Divider(height: 1),
              Expanded(child: body),
            ],
          );
        return Row(
          children: [
            SizedBox(
              width: (c.maxWidth * .26).clamp(238.0, 295.0),
              child: Column(
                children: [
                  top,
                  const Divider(height: 1),
                  Expanded(child: directory(categories, rail: true)),
                ],
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Column(
                children: [
                  SizedBox(
                    height: 54,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Expanded(child: title(active ? '搜索设置' : '外观与主题')),
                          if (active) Text(rows.length.toString() + ' 项'),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
