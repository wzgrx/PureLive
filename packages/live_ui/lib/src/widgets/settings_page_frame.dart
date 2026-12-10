import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/text_styles.dart';
import 'package:live_ui/src/widgets/scrolling.dart';
import 'package:live_ui/src/widgets/settings_row.dart';
import 'package:live_ui/src/widgets/settings_tiles.dart';
import 'package:live_ui/src/widgets/window_layout.dart';
import 'package:material_ui/material_ui.dart';

// The frame of the settings-like pages outside the settings feature
// (recording settings, backup, WebDAV, device sync; docs/A-界面设计/A10-录制界面/A10.2-录制设置,
// U.11a–c): the same app bar and reading column as the settings pages.

/// Builds the header of a shared settings page in its enclosing shell.
typedef SettingsPageHeaderBuilder = PreferredSizeWidget Function(
  BuildContext context, {
  required String title,
  String? subtitle,
  List<Widget> actions,
  PreferredSizeWidget? bottom,
});

/// Lets another shell supply a settings header without replacing the page's
/// content or losing its actions. The regular phone and desktop header stays
/// unchanged when no scope is present.
class SettingsPageHeaderScope extends InheritedWidget {
  /// Supplies [builder] to the shared settings pages below.
  const new({required this.builder, required super.child, super.key});

  /// Builds the enclosing shell's header.
  final SettingsPageHeaderBuilder builder;

  /// The header supplied by the enclosing shell, if any.
  static SettingsPageHeaderScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPageHeaderScope>();

  @override
  bool updateShouldNotify(SettingsPageHeaderScope oldWidget) => builder != oldWidget.builder;
}

/// The app bar of a settings-like page: the title at the platform's place
/// (3.x: the start on Android; [centerTitle] centres it), canonical 18 px
/// semi-bold (`t20.emphasis`), [subtitle] under it when given (the WebDAV
/// server); a compact height when the area is short (a phone held sideways or
/// in split screen, U.6a; [WindowClassScope]).
///
/// Inside a desktop two-pane [SettingsPane], the title and [actions] are bound
/// to the same centered [readableContentMaxWidth] (`820px`) track as
/// [SettingsPageList] so action buttons stay flush with the settings cards
/// rather than stranded across dead right whitespace (Wave 3 ST-012).
PreferredSizeWidget settingsPageAppBar(
  BuildContext context, {
  required String title,
  String? subtitle,
  List<Widget> actions = const [],
  PreferredSizeWidget? bottom,
  bool centerTitle = false,
  Widget? leading,
  VoidCallback? onBack,
}) {
  final custom = SettingsPageHeaderScope.maybeOf(context);
  if (custom != null) {
    return custom.builder(context, title: title, subtitle: subtitle, actions: actions, bottom: bottom);
  }
  final embedded = SettingsPane.of(context);
  final heading = Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.textStyles.t20.emphasis);
  final titleWidget = subtitle == null
      ? heading
      : Column(
          crossAxisAlignment: centerTitle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            heading,
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textStyles.t12.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        );
  final effectiveLeading = leading ?? (onBack == null ? null : BackButton(onPressed: onBack));
  if (embedded) {
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final backWidget = effectiveLeading ?? (canPop ? const BackButton() : null);
    return AppBar(
      automaticallyImplyLeading: false,
      titleSpacing: 0,
      centerTitle: false,
      toolbarHeight: WindowClassScope.toolbarHeightOf(context),
      scrolledUnderElevation: 0,
      bottom: bottom,
      title: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: readableContentMaxWidth),
            child: Row(
              children: [
                if (backWidget != null) ...[backWidget, const SizedBox(width: 4)],
                Expanded(child: titleWidget),
                ...actions,
              ],
            ),
          ),
        ),
      ),
    );
  }
  return AppBar(
    leading: effectiveLeading,
    automaticallyImplyLeading: effectiveLeading == null,
    title: titleWidget,
    centerTitle: centerTitle,
    toolbarHeight: WindowClassScope.toolbarHeightOf(context),
    scrolledUnderElevation: 0,
    bottom: bottom,
    actions: [...actions, if (actions.isNotEmpty) const SizedBox(width: 4)],
  );
}

/// The scrolling body of a settings-like page: [children] (groups) in one
/// column at most [readableContentMaxWidth] (`820px`) wide, centred (Wave 3
/// ST-012).
class SettingsPageList extends StatelessWidget {
  /// Creates the body.
  const new({required this.children, this.controller, this.physics, this.start = false, super.key});

  /// The groups and notes.
  final List<Widget> children;

  /// The scroll position.
  final ScrollController? controller;

  /// The scroll physics (pull to refresh needs an always scrollable one).
  final ScrollPhysics? physics;

  /// Legacy parameter retained for call-site compatibility; desktop panes now
  /// center the [readableContentMaxWidth] track (Wave 3 ST-012).
  final bool start;

  @override
  Widget build(BuildContext context) {
    final embedded = start || SettingsPane.of(context);
    return SingleChildScrollView(
      controller: controller,
      physics: physics ?? const PureLiveScrollPhysics(),
      padding: EdgeInsets.fromLTRB(embedded ? 24 : 16, 0, embedded ? 24 : 16, 32),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: readableContentMaxWidth),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
    );
  }
}

/// Shared collapsible disclosure container for Advanced settings tiers across
/// Settings domains and route-backed settings pages (Wave 3 Basic/Advanced).
///
/// Unmounts collapsed children so keyboard focus, TV D-pad traversal, and
/// semantics stay clean, and respects [MediaQuery.disableAnimationsOf].
class SettingsDisclosureGroup extends StatefulWidget {
  /// Creates a collapsible disclosure container.
  const new({
    required this.collapsedTitle,
    required this.expandedTitle,
    required this.badge,
    required this.children,
    this.subtitle,
    this.icon = AppIcons.settings,
    this.initiallyExpanded = false,
    this.toggleKey,
    super.key,
  });

  /// Header label shown when collapsed.
  final String collapsedTitle;

  /// Header label shown when expanded.
  final String expandedTitle;

  /// Short tier pill label (e.g. "高级").
  final String badge;

  /// Optional explanation shown beneath the toggle label.
  final String? subtitle;

  /// Leading icon for the toggle row.
  final IconData icon;

  /// Whether expanded initially (e.g. when a search reveal or deep-link
  /// targets a control inside this section).
  final bool initiallyExpanded;

  /// Key for the header toggle row.
  final Key? toggleKey;

  /// Groups revealed when expanded.
  final List<Widget> children;

  @override
  State<SettingsDisclosureGroup> createState() => _SettingsDisclosureGroupState();
}

class _SettingsDisclosureGroupState extends State<SettingsDisclosureGroup> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  void didUpdateWidget(covariant SettingsDisclosureGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initiallyExpanded && !_expanded) {
      _expanded = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.md),
        SettingsGroup(
          first: true,
          children: [
            SettingsRow(
              key: widget.toggleKey,
              icon: widget.icon,
              title: _expanded ? widget.expandedTitle : widget.collapsedTitle,
              subtitle: widget.subtitle,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpacing.xs,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(color: tokens.surface2, borderRadius: AppRadii.chip),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
                      child: Text(
                        widget.badge,
                        style: context.textStyles.t12.emphasis.copyWith(color: tokens.inkSecondary),
                      ),
                    ),
                  ),
                  Icon(_expanded ? AppIcons.foldUp : AppIcons.dropDown, size: AppIconSizes.md, color: tokens.inkMuted),
                ],
              ),
              onTap: () => setState(() => _expanded = !_expanded),
            ),
          ],
        ),
        if (reducedMotion)
          if (_expanded)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: widget.children,
            )
          else
            const SizedBox.shrink()
        else
          AnimatedSize(
            duration: AppDurations.normal,
            curve: AppCurves.standard,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: widget.children,
                  )
                : const SizedBox.shrink(),
          ),
      ],
    );
  }
}
