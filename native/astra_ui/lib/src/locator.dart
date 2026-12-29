import 'media_icons.dart';
import 'words.dart';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import 'lookup_index.dart';

/// A destination is a navigation request. Opening it must never toggle a
/// preference, start recording, or execute the command described in its title.
class SettingAddress {
  const SettingAddress({
    required this.id,
    required this.title,
    required this.path,
    required this.category,
    required this.group,
    required this.destination,
    this.site = '',
    this.argument = '',
    this.availability = '通用',
    this.terms = const [],
  });
  final String id,
      title,
      path,
      category,
      group,
      destination,
      site,
      argument,
      availability;
  final List<String> terms;
  String displayTitle(BuildContext context)=>ClientWords.of(context,title,role:id);
  String displayPath(BuildContext context)=>ClientWords.path(context,path);
  factory SettingAddress.fromMap(Map<String, dynamic> m) => SettingAddress(
    id: m['id'],
    title: m['title'],
    path: m['path'],
    category: m['category'],
    group: m['group'],
    destination: m['destination'],
    site: m['site'],
    argument: m['argument'],
    availability: m['availability'],
    terms: [m['section'], ...List<String>.from(m['terms'])],
  );
}

final _catalogue = jsonDecode(settingsDirectoryJson) as Map<String, dynamic>;
final lookupGroups = Map<String, String>.unmodifiable(
  Map<String, String>.from(_catalogue['categories']),
);
final lookupDirectory = List<SettingAddress>.unmodifiable(
  (_catalogue['options'] as List).map((m) => SettingAddress.fromMap(m)),
);

/// Search using AND semantics across the name, navigation path and aliases.
/// Rank exact titles before partial matches and keep stable catalogue order.
List<SettingAddress> locateSettings(
  List<SettingAddress> entries,
  String query, {
  String? preferredId,
  BuildContext? context,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final words = q.split(RegExp(r'\s+'));
  final preferred = <SettingAddress>[],
      exact = <SettingAddress>[],
      partial = <SettingAddress>[],
      secondary = <SettingAddress>[];
  for (final x in entries) {
    final name = x.title.toLowerCase();
    final local=context==null ? name : x.displayTitle(context).toLowerCase();
    if (name == q || local == q) {
      (preferredId == x.id ? preferred : exact).add(x);
      continue;
    }
    if (words.every(name.contains) || words.every(local.contains)) {
      partial.add(x);
      continue;
    }
    final fields = [
      name,local,
      x.path,
      x.group,
      if (context!=null) x.displayPath(context),
      ...x.terms,
    ].map((t) => t.toLowerCase()).toList();
    if (words.every((word) => fields.any((field) => field.contains(word))))
      secondary.add(x);
  }
  return [...preferred, ...exact, ...partial, ...secondary];
}

class SettingsLookup extends StatefulWidget {
  const SettingsLookup({
    super.key,
    required this.entries,
    required this.categories,
    required this.onOpen,
    required this.onCategory,
    required this.onBack,
    this.siteMark,
    this.initialQuery = '',
    this.preferredId,
  });
  final List<SettingAddress> entries;
  final Map<String, String> categories;
  final ValueChanged<SettingAddress> onOpen;
  final ValueChanged<String> onCategory;
  final VoidCallback onBack;
  final String initialQuery;
  final String? preferredId;
  final Widget Function(String)? siteMark;
  @override
  State<SettingsLookup> createState() => _SettingsLookupState();
}

class _SettingsLookupState extends State<SettingsLookup> {
  late final input = TextEditingController(text: widget.initialQuery);
  final fieldFocus = FocusNode(), scroll = ScrollController();
  static const icons = <String, IconData>{
    'appearance': Icons.palette_outlined,
    'navigation': Icons.menu,
    'playback': Icons.movie_outlined,
    'danmaku': AstraIcons.dan,
    'recording': Icons.adjust,
    'accounts': Icons.account_box_outlined,
    'platforms': Icons.apps,
    'iptv': Icons.live_tv,
    'backupSync': Icons.storage,
    'remoteCast': AstraIcons.cast,
    'general': AstraIcons.prefs,
    'about': Icons.info_outline,
  };
  ColorScheme get colors => Theme.of(context).colorScheme;
  @override
  void dispose() {
    input.dispose();
    fieldFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SettingsLookup old) {
    super.didUpdateWidget(old);
    if (widget.initialQuery != old.initialQuery) {
      input.text = widget.initialQuery;
      if (scroll.hasClients) scroll.jumpTo(0);
    }
  }

  void change(String q) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {});
  }

  void clear() {
    input.clear();
    change('');
    fieldFocus.requestFocus();
  }

  void exit() {
    if (input.text.isEmpty)
      widget.onBack();
    else
      clear();
  }

  Widget icon(String key) =>
      Icon(icons[key] ?? AstraIcons.adjust, color: colors.primary, size: 20);
  Widget category(String k, bool selected, bool side) => Material(
    color: selected ? colors.primaryContainer : Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => widget.onCategory(k),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              icon(k),
              const SizedBox(width: 12),
              Expanded(
                child: AstraText(
                  widget.categories[k]!,
                  style: TextStyle(
                    fontSize: 15,
                    color: selected
                        ? colors.onPrimaryContainer
                        : colors.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (!side) const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
      ),
    ),
  );
  Widget label(String name, [int? count]) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 10),
    child: Row(
      children: [
        Expanded(
          child: AstraText(
            name,
            style: TextStyle(
              color: colors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (count != null)
          AstraText(
            '{count} 项',args:{'count':count},
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
          ),
      ],
    ),
  );
  Widget result(SettingAddress x, bool top) {
    final mark = x.site.isNotEmpty ? widget.siteMark?.call(x.site) : null;
    return Material(
      color: top
          ? Color.alphaBlend(
              colors.primary.withValues(alpha: .11),
              colors.surface,
            )
          : colors.surface,
      child: InkWell(
        key: ValueKey('open-' + x.id),
        onTap: () => widget.onOpen(x),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 31,
                child: Center(child: mark ?? icon(x.category)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      x.displayTitle(context),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: top ? FontWeight.w700 : FontWeight.w500,
                        color: top ? colors.primary : colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      x.displayPath(context),
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget group(List<Widget> children) => Material(
    color: colors.surface,
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(15),
    child: Column(
      children: [
        for (final (i, w) in children.indexed) ...[
          if (i > 0) const Divider(height: 1, indent: 12, endIndent: 12),
          w,
        ],
      ],
    ),
  );
  Widget top(List<SettingAddress> hits) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    child: Row(
      children: [
        IconButton(
          tooltip: ClientWords.of(context,'返回'),
          icon: const Icon(Icons.arrow_back),
          onPressed: widget.onBack,
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 790),
            child: TextField(
              controller: input,
              focusNode: fieldFocus,
              onChanged: change,
              maxLines: 1,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) {
                if (hits.isNotEmpty) widget.onOpen(hits.first);
              },
              decoration: InputDecoration(
                hintText: ClientWords.of(context,'搜索设置'),
                filled: true,
                fillColor: colors.surface,
                prefixIcon: const Icon(AstraIcons.search, size: 20),
                suffixIcon: input.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: ClientWords.of(context,'清空搜索'),
                        onPressed: clear,
                        icon: const Icon(Icons.cancel_outlined, size: 19),
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                  borderSide: BorderSide(color: colors.outlineVariant),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final q = input.text, blank = q.trim().isEmpty;
    final hits = locateSettings(
      widget.entries,
      q,
      preferredId: widget.preferredId,
      context:context,
    );
    final first = hits.firstOrNull;
    final near = first != null && hits.length < 4
        ? widget.entries
              .where(
                (x) =>
                    x.category == first.category &&
                    x.group == first.group &&
                    !hits.contains(x),
              )
              .take(4)
        : const <SettingAddress>[];
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): exit},
      child: LayoutBuilder(
        builder: (c, b) {
          final split = b.maxWidth >= 760;
          return Column(
            children: [
              top(hits),
              const Divider(height: 1),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (split)
                      SizedBox(
                        width: (b.maxWidth * .24).clamp(225.0, 278.0),
                        child: ColoredBox(
                          color: colors.surfaceContainer,
                          child: ListView(
                            primary: false,
                            padding: const EdgeInsets.all(10),
                            children: [
                              const Padding(
                                padding: EdgeInsets.all(12),
                                child: AstraText(
                                  '设置',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              for (final k in widget.categories.keys)
                                category(k, first?.category == k, true),
                            ],
                          ),
                        ),
                      ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 816),
                          child: ListView(
                            controller: scroll,
                            padding: EdgeInsets.fromLTRB(
                              split ? 28 : 14,
                              0,
                              split ? 28 : 14,
                              24,
                            ),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            children: [
                              if (blank) ...[
                                label(split ? '常用入口' : '设置分类'),
                                group(
                                  split
                                      ? [
                                          for (final x in widget.entries)
                                            if (const {
                                              'search.accounts',
                                              'search.local_backup_entry',
                                              'search.version_history_entry',
                                              'setting.theme_mode',
                                            }.contains(x.id))
                                              result(x, false),
                                        ]
                                      : [
                                          for (final k
                                              in widget.categories.keys)
                                            category(k, false, false),
                                        ],
                                ),
                              ] else if (first == null) ...[
                                const SizedBox(height: 30),
                                Icon(
                                  AstraIcons.search,
                                  size: 32,
                                  color: colors.primary,
                                ),
                                const SizedBox(height: 12),
                                const Center(child: AstraText('没有找到相关设置')),
                                const SizedBox(height: 8),
                                const Center(child: AstraText('试试“录制 画质”或“小窗 弹幕”。')),
                                Center(
                                  child: TextButton(
                                    onPressed: clear,
                                    child: const AstraText('清空搜索'),
                                  ),
                                ),
                              ] else ...[
                                label('搜索结果', hits.length),
                                group([
                                  for (final x in hits) result(x, x == first),
                                ]),
                                if (near.isNotEmpty) ...[
                                  label('同组设置'),
                                  group([
                                    for (final x in near) result(x, false),
                                  ]),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
