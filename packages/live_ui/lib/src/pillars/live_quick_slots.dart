import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/pillars/live_island_host.dart';
import 'package:live_ui/src/pillars/live_motion_bar.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

export 'package:live_ui/src/pillars/live_quick_slots_editor.dart';

/// Identifiers for the 7 customizable live-room quick toolbar actions.
enum LiveQuickSlotId {
  /// Floating mini-window / picture-in-picture (`小窗`).
  pip('pip'),

  /// Local stream recording (`录制`).
  record('record'),

  /// Live caption & real-time translation (`实时翻译`).
  translate('translate'),

  /// Video frame screenshot capture (`截图`).
  capture('capture'),

  /// Audio-only background listening (`仅音频`).
  audioOnly('audioOnly'),

  /// Auto-stop sleep countdown timer (`定时关闭`).
  sleepTimer('sleepTimer'),

  /// Cast / DLNA / LAN projection (`投屏`).
  cast('cast'),

  /// Direct live-room VPN / proxy switcher (`代理/VPN`).
  proxy('proxy');

  new(this.id);

  /// Stable storage identifier.
  final String id;

  /// Parses [raw] into a [LiveQuickSlotId], or `null` if unknown.
  static LiveQuickSlotId? tryParse(String raw) {
    for (final value in values) {
      if (value.id == raw) return value;
    }
    return null;
  }
}

/// Static display metadata for one live-room quick slot.
@immutable
final class LiveQuickSlotSpec {
  /// Creates a slot descriptor.
  const new({
    required this.id,
    required this.labelZh,
    required this.labelEn,
    required this.icon,
    this.defaultEnabled = false,
  });

  /// Slot identifier.
  final LiveQuickSlotId id;

  /// Simplified Chinese label.
  final String labelZh;

  /// English label.
  final String labelEn;

  /// Leading Remix icon.
  final IconData icon;

  /// Whether enabled in the default 5-slot live room bar.
  final bool defaultEnabled;

  /// Localized display label.
  String label({required bool chinese}) => chinese ? labelZh : labelEn;
}

/// Canonical catalog for PureLive's customizable 4–5 slot live-room quick bar.
abstract final class LiveQuickSlotCatalog {
  /// Minimum recommended enabled slots.
  static const int minActiveSlots = 4;

  /// Maximum visible slots shown simultaneously in the quick bar.
  static const int maxActiveSlots = 5;

  /// All 7 supported live-room quick slots in default order.
  static const List<LiveQuickSlotSpec> all = [
    LiveQuickSlotSpec(
      id: LiveQuickSlotId.pip,
      labelZh: '小窗',
      labelEn: 'Mini',
      icon: AppIcons.floatWindow,
      defaultEnabled: true,
    ),
    LiveQuickSlotSpec(
      id: LiveQuickSlotId.record,
      labelZh: '录制',
      labelEn: 'Record',
      icon: AppIcons.homeRecord,
      defaultEnabled: true,
    ),
    LiveQuickSlotSpec(
      id: LiveQuickSlotId.translate,
      labelZh: '实时翻译',
      labelEn: 'Translate',
      icon: Remix.translate_2,
      defaultEnabled: true,
    ),
    LiveQuickSlotSpec(
      id: LiveQuickSlotId.capture,
      labelZh: '截图',
      labelEn: 'Capture',
      icon: Remix.camera_line,
      defaultEnabled: true,
    ),
    LiveQuickSlotSpec(
      id: LiveQuickSlotId.audioOnly,
      labelZh: '仅音频',
      labelEn: 'Audio',
      icon: AppIcons.audioOnly,
      defaultEnabled: true,
    ),
    LiveQuickSlotSpec(id: LiveQuickSlotId.sleepTimer, labelZh: '定时关闭', labelEn: 'Timer', icon: AppIcons.sleepTimer),
    LiveQuickSlotSpec(id: LiveQuickSlotId.cast, labelZh: '投屏', labelEn: 'Cast', icon: AppIcons.cast),
    LiveQuickSlotSpec(id: LiveQuickSlotId.proxy, labelZh: '代理/VPN', labelEn: 'VPN', icon: AppIcons.settingsAppProxy),
  ];

  /// Default ordered slot IDs as strings.
  static const List<String> defaultOrderIds = [
    'pip',
    'record',
    'translate',
    'capture',
    'audioOnly',
    'sleepTimer',
    'cast',
    'proxy',
  ];

  /// Default enabled slot IDs (5 active slots) as strings.
  static const List<String> defaultEnabledIds = ['pip', 'record', 'translate', 'capture', 'audioOnly'];

  /// Looks up the [LiveQuickSlotSpec] for [id].
  static LiveQuickSlotSpec specOf(LiveQuickSlotId id) => all.firstWhere((s) => s.id == id);

  /// Default normalized configuration state.
  static LiveQuickSlotState get defaults =>
      LiveQuickSlotState.decode(orderIds: defaultOrderIds, enabledIds: defaultEnabledIds);
}

/// Immutable user configuration of ordered and enabled live-room quick slots.
@immutable
final class LiveQuickSlotState {
  /// Creates a normalized slot state.
  const new({required this.ordered, required this.enabled});

  /// Restores state from persisted string ID lists, repairing missing/duplicate IDs.
  factory decode({required List<String> orderIds, required List<String> enabledIds}) {
    final seen = <LiveQuickSlotId>{};
    final ordered = <LiveQuickSlotId>[];
    for (final raw in orderIds) {
      final parsed = LiveQuickSlotId.tryParse(raw);
      if (parsed != null && seen.add(parsed)) ordered.add(parsed);
    }
    for (final spec in LiveQuickSlotCatalog.all) {
      if (seen.add(spec.id)) ordered.add(spec.id);
    }
    final enabledSet = <LiveQuickSlotId>{};
    for (final raw in enabledIds) {
      final parsed = LiveQuickSlotId.tryParse(raw);
      if (parsed != null && enabledSet.length < LiveQuickSlotCatalog.maxActiveSlots) enabledSet.add(parsed);
    }
    if (enabledSet.isEmpty) enabledSet.addAll(ordered.take(LiveQuickSlotCatalog.maxActiveSlots));
    return LiveQuickSlotState(ordered: List.unmodifiable(ordered), enabled: Set.unmodifiable(enabledSet));
  }

  /// All 7 slots in user-defined priority order.
  final List<LiveQuickSlotId> ordered;

  /// Set of enabled slot IDs (`1..5` active slots).
  final Set<LiveQuickSlotId> enabled;

  /// Visible enabled slots in [ordered] sequence, capped at [LiveQuickSlotCatalog.maxActiveSlots].
  List<LiveQuickSlotId> get visibleSlots => [
    for (final id in ordered)
      if (enabled.contains(id)) id,
  ].take(LiveQuickSlotCatalog.maxActiveSlots).toList(growable: false);

  /// Serialized order string list for persistence.
  List<String> get orderIds => [for (final id in ordered) id.id];

  /// Serialized enabled string list for persistence.
  List<String> get enabledIds => [
    for (final id in ordered)
      if (enabled.contains(id)) id.id,
  ];

  /// Moves [id] one position earlier in [ordered].
  LiveQuickSlotState moveUp(LiveQuickSlotId id) {
    final idx = ordered.indexOf(id);
    if (idx <= 0) return this;
    final next = List<LiveQuickSlotId>.from(ordered)
      ..removeAt(idx)
      ..insert(idx - 1, id);
    return LiveQuickSlotState(ordered: List.unmodifiable(next), enabled: enabled);
  }

  /// Moves [id] one position later in [ordered].
  LiveQuickSlotState moveDown(LiveQuickSlotId id) {
    final idx = ordered.indexOf(id);
    if (idx < 0 || idx >= ordered.length - 1) return this;
    final next = List<LiveQuickSlotId>.from(ordered)
      ..removeAt(idx)
      ..insert(idx + 1, id);
    return LiveQuickSlotState(ordered: List.unmodifiable(next), enabled: enabled);
  }

  /// Toggles [id] on/off while preserving `1..maxActiveSlots` active bounds.
  LiveQuickSlotState toggle(LiveQuickSlotId id) {
    final next = Set<LiveQuickSlotId>.from(enabled);
    if (next.contains(id)) {
      if (next.length <= 1) return this;
      next.remove(id);
    } else {
      if (next.length >= LiveQuickSlotCatalog.maxActiveSlots) return this;
      next.add(id);
    }
    return LiveQuickSlotState(ordered: ordered, enabled: Set.unmodifiable(next));
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LiveQuickSlotState ||
        ordered.length != other.ordered.length ||
        enabled.length != other.enabled.length) {
      return false;
    }
    for (var i = 0; i < ordered.length; i++) {
      if (ordered[i] != other.ordered[i]) return false;
    }
    return enabled.containsAll(other.enabled);
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(ordered), Object.hashAllUnordered(enabled));
}

/// Compact 4–5 slot customizable live-room quick toolbar.
class LiveQuickSlotBar extends StatelessWidget {
  /// Renders active slots from [state] with tap callbacks and optional customize button.
  const new({
    required this.state,
    required this.onSlotTap,
    this.activeSlots = const {},
    this.onCustomize,
    this.chinese = true,
    super.key,
  });

  /// User's ordered and enabled quick-slot state.
  final LiveQuickSlotState state;

  /// Invoked when a quick slot is tapped.
  final ValueChanged<LiveQuickSlotId> onSlotTap;

  /// Slots currently active (e.g., recording or audio-only enabled).
  final Set<LiveQuickSlotId> activeSlots;

  /// Optional trigger opening the quick-slot reorder sub-tray or sheet.
  final VoidCallback? onCustomize;

  /// Uses Chinese labels when true, English labels when false.
  final bool chinese;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    return DecoratedBox(
      key: const ValueKey('live_quick_slot_bar'),
      decoration: BoxDecoration(
        color: tokens.surface2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            for (final id in state.visibleSlots) ...[
              Expanded(
                child: _QuickSlotPill(
                  spec: LiveQuickSlotCatalog.specOf(id),
                  active: activeSlots.contains(id),
                  chinese: chinese,
                  onTap: () {
                    LiveHaptics.tick(context);
                    onSlotTap(id);
                  },
                ),
              ),
              const SizedBox(width: 4),
            ],
            if (onCustomize != null)
              LiveTactilePressable(
                key: const ValueKey('live_quick_slot_customize'),
                onTap: onCustomize,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: tokens.borderSubtle),
                  ),
                  alignment: Alignment.center,
                  child: Icon(AppIcons.settings, size: 16, color: tokens.inkSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _QuickSlotPill extends StatelessWidget {
  const new({required this.spec, required this.active, required this.chinese, required this.onTap});

  final LiveQuickSlotSpec spec;
  final bool active;
  final bool chinese;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final fg = active ? tokens.brand : tokens.ink;
    return LiveTactilePressable(
      key: ValueKey('live_quick_slot_${spec.id.id}'),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: active ? tokens.brandSoft : tokens.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? tokens.brand.withValues(alpha: 0.45) : tokens.borderSubtle),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(spec.icon, size: 17, color: fg),
            const SizedBox(height: 3),
            Text(
              spec.label(chinese: chinese),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}
