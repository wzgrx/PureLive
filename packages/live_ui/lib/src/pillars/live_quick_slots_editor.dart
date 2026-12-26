import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/pillars/live_island_host.dart';
import 'package:live_ui/src/pillars/live_quick_slots.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Interactive editor allowing users to reorder (up/down) and toggle the 7
/// live-room quick slots while enforcing the 4–5 visible slot budget.
class LiveQuickSlotEditor extends StatelessWidget {
  /// Creates a slot reorder and toggle editor bound to [state].
  const new({required this.state, required this.onChanged, this.chinese = true, super.key});

  /// Current configuration state.
  final LiveQuickSlotState state;

  /// Callback emitting the updated [LiveQuickSlotState].
  final ValueChanged<LiveQuickSlotState> onChanged;

  /// Uses Chinese labels when true, English labels when false.
  final bool chinese;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final count = state.enabled.length;
    return Column(
      key: const ValueKey('live_quick_slot_editor'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                chinese
                    ? '已启用 $count/${LiveQuickSlotCatalog.maxActiveSlots} 槽（建议 4–5 个）'
                    : 'Active $count/${LiveQuickSlotCatalog.maxActiveSlots} slots (4–5 recommended)',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tokens.inkSecondary),
              ),
            ),
            TextButton(
              key: const ValueKey('live_quick_slot_reset'),
              onPressed: () {
                LiveHaptics.snap(context);
                onChanged(LiveQuickSlotCatalog.defaults);
              },
              child: Text(chinese ? '恢复默认' : 'Reset'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < state.ordered.length; i++) _buildSlotRow(context, tokens, state.ordered[i], i),
      ],
    );
  }

  Widget _buildSlotRow(BuildContext context, LiveColorTokens tokens, LiveQuickSlotId id, int index) {
    final spec = LiveQuickSlotCatalog.specOf(id);
    final isOn = state.enabled.contains(id);
    final canEnableMore = isOn || state.enabled.length < LiveQuickSlotCatalog.maxActiveSlots;
    return Container(
      key: ValueKey('quick_slot_row_${id.id}'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: isOn ? tokens.surface : tokens.surface2,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: isOn ? tokens.borderStrong : tokens.borderSubtle),
      ),
      child: Row(
        children: [
          Icon(spec.icon, size: 18, color: isOn ? tokens.brand : tokens.inkMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              spec.label(chinese: chinese),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: isOn ? FontWeight.w600 : FontWeight.w500,
                color: isOn ? tokens.ink : tokens.inkSecondary,
              ),
            ),
          ),
          IconButton(
            key: ValueKey('quick_slot_up_${id.id}'),
            tooltip: chinese ? '上移' : 'Move up',
            visualDensity: VisualDensity.compact,
            onPressed: index > 0
                ? () {
                    LiveHaptics.tick(context);
                    onChanged(state.moveUp(id));
                  }
                : null,
            icon: const Icon(AppIcons.foldUp, size: 18),
          ),
          IconButton(
            key: ValueKey('quick_slot_down_${id.id}'),
            tooltip: chinese ? '下移' : 'Move down',
            visualDensity: VisualDensity.compact,
            onPressed: index < state.ordered.length - 1
                ? () {
                    LiveHaptics.tick(context);
                    onChanged(state.moveDown(id));
                  }
                : null,
            icon: const Icon(AppIcons.dropDown, size: 18),
          ),
          Switch(
            key: ValueKey('quick_slot_toggle_${id.id}'),
            value: isOn,
            onChanged: canEnableMore
                ? (_) {
                    LiveHaptics.snap(context);
                    onChanged(state.toggle(id));
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
