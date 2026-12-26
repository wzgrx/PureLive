import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// The platform list after showing ([show]) or hiding platform [id] in
/// [visible]; null when hiding the last one (3.x kept at least one).
List<String>? toggleHotArea(List<String> visible, String id, {required bool show}) {
  if (show) return visible.contains(id) ? visible : [...visible, id];
  if (!visible.contains(id)) return visible;
  if (visible.length <= 1) return null;
  return [
    for (final value in visible)
      if (value != id) value,
  ];
}

/// [visible] with the platform at [oldIndex] moved to [newIndex] (its
/// index once moved, as [ReorderableListView.onReorderItem] gives it).
List<String> reorderHotAreas(List<String> visible, int oldIndex, int newIndex) {
  if (oldIndex < 0 || oldIndex >= visible.length || newIndex < 0) return visible;
  final result = [...visible];
  final moved = result.removeAt(oldIndex);
  result.insert(newIndex.clamp(0, result.length), moved);
  return result;
}

/// The preferred platform once the list is [visible]: kept when still
/// shown, else the first shown (3.x).
String preferredAfter(List<String> visible, String preferred) =>
    visible.isEmpty || visible.contains(preferred) ? preferred : visible.first;

/// The widest the page's content gets (docs/A-界面设计/A09-浏览界面/A09.6-热门分区、关注的分区 c7).
const double hotAreasMaxWidth = 720;

/// Platforms shown on the popular, areas, follows and search pages, and
/// their order (3.x `lib/modules/hot_areas`, "platform display";
/// docs/A-界面设计/A09-浏览界面/A09.6-热门分区、关注的分区).
///
/// Route: `RoutePath.kSettingsHotAreas`.
///
/// Kept from 3.x (c1): the explanation bar, a row per platform with its
/// logo, name and switch, dragging by the handle (only among the shown
/// platforms), at least one shown, the preferred platform following, the
/// controls under the name on narrow screens or large text. New: the
/// content is at most [hotAreasMaxWidth] wide and centred (c7); the
/// explanation says what the list is for (c8); a six-dot handle, hidden
/// rows keep its place empty (c9); "显示 (n)" and "隐藏 (n)" groups (c10);
/// "restore default" beside the shown group (v4).
class HotAreasPage extends ConsumerWidget {
  /// Creates the page for [route].
  const new({required this.route, super.key});

  /// The path and arguments the page was opened with.
  final RouteArgs route;

  Future<void> _save(WidgetRef ref, List<String> visible) async {
    final settings = ref.read(storeProvider).settings;
    await settings.set(Settings.hotAreasList, visible);
    final preferred = settings.get(Settings.preferPlatform);
    final next = preferredAfter(visible, preferred);
    if (next != preferred) await settings.set(Settings.preferPlatform, next);
  }

  Future<void> _toggle(WidgetRef ref, List<String> visible, String id, bool show) async {
    final next = toggleHotArea(visible, id, show: show);
    if (next == null) {
      AppNavigator.toast(i18n('at_least_one_platform_required'));
      return;
    }
    await _save(ref, next);
  }

  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: i18n('hot_areas_reset'),
      message: i18n('hot_areas_reset_confirm'),
      confirmLabel: i18n('reset'),
      confirmKey: const ValueKey('hot-areas-reset-confirm'),
    );
    if (!confirmed) return;
    await _save(ref, ref.read(sitesProvider).availableIds(Settings.hotAreasList.defaultValue));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sites = ref.read(sitesProvider);
    final visible = sites.availableIds(watchSetting(ref, Settings.hotAreasList));
    final hidden = [
      for (final id in sites.ids)
        if (!visible.contains(id)) id,
    ];
    String name(String id) => platformName(id, fallback: sites.maybeOf(id)?.name);

    Widget row(String id, {required bool shown, int? index, bool divider = false}) {
      final draggable = shown && index != null && visible.length > 1;
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The theme's switch, as every settings row (live_ui); a screen
          // reader names its platform (A05.1).
          Semantics(
            container: true,
            label: name(id),
            child: Switch(
              key: ValueKey('platform-switch-$id'),
              value: shown,
              onChanged: (value) => _toggle(ref, visible, id, value).ignore(),
            ),
          ),
          const SizedBox(width: AppSpacing.xxs),
          // Hidden rows keep the handle's place so the switches line up.
          SizedBox.square(
            dimension: kMinInteractiveDimension,
            child: draggable
                ? Tooltip(
                    message: i18n('hot_areas_drag_handle'),
                    child: ReorderableDragStartListener(
                      key: ValueKey('platform-drag-$id'),
                      index: index,
                      child: Center(child: Icon(AppIcons.dragHandle, size: 20, color: scheme.onSurfaceVariant)),
                    ),
                  )
                : null,
          ),
        ],
      );
      return Material(
        key: ValueKey(id),
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (divider)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 52),
                child: Divider(height: 1, thickness: 1, color: scheme.outlineVariant.withValues(alpha: 0.7)),
              ),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final title = Text(
                  name(id),
                  key: ValueKey('platform-title-$id'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textStyles.t15.copyWith(fontWeight: FontWeight.w400),
                );
                // Keep [Logo] [Title] [Switch] [Handle] on one aligned row across
                // standard phones (320-430px) and 2x text scale; only stack on
                // ultra-narrow split panes where controls cannot coexist with text.
                final stack = constraints.maxWidth < 240 || (constraints.maxWidth < 280 && textScale >= 1.85);
                return ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: kMinInteractiveDimension + 8),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 4, 8),
                    child: stack
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  PlatformLogo(id, size: 24),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(child: title),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Align(alignment: AlignmentDirectional.centerEnd, child: controls),
                            ],
                          )
                        : Row(
                            children: [
                              PlatformLogo(id, size: 24),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(child: title),
                              const SizedBox(width: AppSpacing.xs),
                              controls,
                            ],
                          ),
                  ),
                );
              },
            ),
          ],
        ),
      );
    }

    // The settings card (v6.0 L1 surface + 16px radius + subtle hairline).
    final tokens = LiveColorTokens.of(context);
    BoxDecoration group() => BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: AppRadii.lg,
      border: Border.all(color: tokens.borderSubtle),
    );

    return Scaffold(
      appBar: AppBar(title: Text(i18n('platform_display'))),
      body: ListView(
        physics: const PureLiveScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          Center(
            child: ConstrainedBox(
              key: const ValueKey('hot-areas-content'),
              constraints: const BoxConstraints(maxWidth: hotAreasMaxWidth),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      key: const ValueKey('hot-areas-note'),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(AppIcons.infoLine, size: 18, color: scheme.primary.withValues(alpha: 0.8)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${i18n('hot_areas_note')}\n${i18n('at_least_one_platform_required')}',
                              style: context.textStyles.t13.copyWith(
                                color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.xs,
                        children: [
                          SettingsGroupTitle(
                            i18n('hot_areas_shown_title', args: {'count': '${visible.length}'}),
                            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 0),
                          ),
                          // Aligns flush with the card's trailing edge and wraps
                          // cleanly under extreme text scales (A04.1).
                          TextButton(
                            key: const ValueKey('hot-areas-reset'),
                            onPressed: () => _reset(context, ref).ignore(),
                            child: Text(i18n('hot_areas_reset')),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: group(),
                      child: ReorderableListView.builder(
                        key: const ValueKey('hot-areas-visible'),
                        buildDefaultDragHandles: false,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: visible.length,
                        onReorderItem: (oldIndex, newIndex) =>
                            _save(ref, reorderHotAreas(visible, oldIndex, newIndex)).ignore(),
                        itemBuilder: (context, index) =>
                            row(visible[index], shown: true, index: index, divider: index > 0),
                      ),
                    ),
                    if (hidden.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      SettingsGroupTitle(i18n('hot_areas_hidden_group', args: {'count': '${hidden.length}'})),
                      Container(
                        key: const ValueKey('hot-areas-hidden'),
                        clipBehavior: Clip.antiAlias,
                        decoration: group(),
                        child: Column(
                          children: [
                            for (final (index, id) in hidden.indexed) row(id, shown: false, divider: index > 0),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
