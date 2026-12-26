import 'dart:async';

import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/pillars/live_island_host.dart';
import 'package:live_ui/src/pillars/live_motion_bar.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// In-place 2-stage confirmation capsule eliminating modal-over-modal confirms.
///
/// First tap arms `[confirmLabel] [取消]` in place and auto-resets after 3.4 s.
class LiveInlineConfirmButton extends StatefulWidget {
  /// Creates an in-place two-stage confirmation control.
  const new({
    required this.label,
    required this.confirmLabel,
    required this.onConfirmed,
    this.cancelLabel = '取消',
    this.icon = AppIcons.delete,
    this.compact = true,
    this.danger = true,
    super.key,
  });

  /// Initial idle button label.
  final String label;

  /// Armed confirmation label shown on second tap.
  final String confirmLabel;

  /// Label for disarming the confirmation state.
  final String cancelLabel;

  /// Executed when the user confirms the second tap.
  final VoidCallback onConfirmed;

  /// Leading icon shown in idle state.
  final IconData icon;

  /// Compact padding mode.
  final bool compact;

  /// Uses destructive error styling when true; brand accent when false.
  final bool danger;

  @override
  State<LiveInlineConfirmButton> createState() => _LiveInlineConfirmButtonState();
}

class _LiveInlineConfirmButtonState extends State<LiveInlineConfirmButton> {
  bool _armed = false;
  Timer? _resetTimer;

  void _arm() {
    LiveHaptics.boundary(context);
    _resetTimer?.cancel();
    setState(() => _armed = true);
    _resetTimer = Timer(const Duration(milliseconds: 3400), () {
      if (mounted) setState(() => _armed = false);
    });
  }

  void _disarm() {
    _resetTimer?.cancel();
    _resetTimer = null;
    if (mounted) setState(() => _armed = false);
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final fg = widget.danger ? tokens.error : tokens.brand;
    final bg = widget.danger ? tokens.errorContainer : tokens.brandSoft;
    final vPad = widget.compact ? 6.0 : 8.5;
    if (!_armed) {
      return LiveTactilePressable(
        key: const ValueKey('live_inline_confirm_arm'),
        onTap: _arm,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10.5 : 14, vertical: vPad),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(widget.compact ? 8 : 10)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: widget.compact ? 14 : 15.5, color: fg),
              const SizedBox(width: 5),
              Text(
                widget.label,
                style: TextStyle(fontSize: widget.compact ? 12 : 13, fontWeight: FontWeight.w600, color: fg),
              ),
            ],
          ),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LiveTactilePressable(
          key: const ValueKey('live_inline_confirm_commit'),
          onTap: () {
            _resetTimer?.cancel();
            setState(() => _armed = false);
            LiveHaptics.snap(context);
            widget.onConfirmed();
          },
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 13, vertical: vPad),
            decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(widget.compact ? 8 : 10)),
            child: Text(
              widget.confirmLabel,
              style: TextStyle(fontSize: widget.compact ? 12 : 13, fontWeight: FontWeight.w700, color: Colors.white),
            ),
          ),
        ),
        const SizedBox(width: 6),
        LiveTactilePressable(
          key: const ValueKey('live_inline_confirm_cancel'),
          onTap: _disarm,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 9 : 11, vertical: vPad),
            decoration: BoxDecoration(
              color: tokens.surface2,
              borderRadius: BorderRadius.circular(widget.compact ? 8 : 10),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Text(
              widget.cancelLabel,
              style: TextStyle(
                fontSize: widget.compact ? 11.8 : 12.8,
                fontWeight: FontWeight.w600,
                color: tokens.inkSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
