import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';

/// Multi-select action bar for `FavoritePage` (extracted to keep `favorite_page.dart`
/// concise while offering safe, secondary-menu batch unfollow for Issue #375).
///
/// Destructive batch unfollow lives inside the `more` overflow menu rather than
/// crowding primary tag actions on 360dp narrow screens or risking accidental taps.
class FavoriteSelectionBar extends StatelessWidget {
  /// Creates the selection action bar.
  const new({
    required this.focusNode,
    required this.selectedCount,
    required this.hasTags,
    required this.onCancel,
    required this.onSelectShown,
    required this.onRemoveTags,
    required this.onAddTags,
    required this.onUnfollowSelected,
    super.key,
  });

  /// Focus owner requested when multi-select mode starts.
  final FocusNode focusNode;

  /// Number of currently selected followed rooms.
  final int selectedCount;

  /// Whether at least one custom tag exists for tag removal.
  final bool hasTags;

  /// Exits multi-select mode without changes.
  final VoidCallback onCancel;

  /// Selects or deselects all currently visible rooms.
  final VoidCallback onSelectShown;

  /// Opens bulk tag-removal picker for selected rooms.
  final VoidCallback onRemoveTags;

  /// Opens bulk tag-addition picker for selected rooms.
  final VoidCallback onAddTags;

  /// Prompts destructive confirmation and unfollows selected rooms.
  final VoidCallback onUnfollowSelected;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focusNode,
    child: Padding(
      padding: EdgeInsets.only(bottom: GlassBarInset.of(context) + 8),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cancel = IconButton(
                key: const ValueKey('favorite-select-cancel'),
                tooltip: i18n('cancel'),
                onPressed: onCancel,
                icon: const Icon(AppIcons.close),
              );
              final count = Text(
                i18n('favorite_selected_count', args: {'count': '$selectedCount'}),
                key: const ValueKey('favorite-selected-count'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
              final all = TextButton(
                key: const ValueKey('favorite-select-all'),
                onPressed: onSelectShown,
                child: Text(i18n('favorite_select_shown')),
              );
              final remove = TextButton(
                key: const ValueKey('favorite-bulk-remove-tags'),
                onPressed: selectedCount == 0 || !hasTags ? null : onRemoveTags,
                child: Text(i18n('favorite_bulk_remove_tags')),
              );
              final add = FilledButton(
                key: const ValueKey('favorite-bulk-add-tags'),
                onPressed: selectedCount == 0 ? null : onAddTags,
                child: Text(i18n('favorite_bulk_add_tags')),
              );
              final more = AppMenuButton<String>(
                buttonKey: const ValueKey('favorite-bulk-more'),
                enabled: selectedCount > 0,
                preferAbove: true,
                tooltip: i18n('webdav_more_actions'),
                icon: const Icon(AppIcons.more),
                entries: () => [
                  AppMenuEntry<String>(
                    key: const ValueKey('favorite-bulk-unfollow'),
                    value: 'unfollow',
                    icon: AppIcons.delete,
                    label: i18n('favorite_bulk_unfollow'),
                    danger: true,
                  ),
                ],
                onSelected: (value) {
                  if (value == 'unfollow') onUnfollowSelected();
                },
              );
              if (constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(560)) {
                return Row(
                  children: [
                    cancel,
                    Expanded(child: count),
                    all,
                    remove,
                    const SizedBox(width: 8),
                    add,
                    const SizedBox(width: 4),
                    more,
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      cancel,
                      Expanded(child: count),
                      all,
                      more,
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(child: remove),
                      const SizedBox(width: 8),
                      Expanded(child: add),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
