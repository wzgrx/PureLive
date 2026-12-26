import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:pure_live/app/services.dart';

/// Independent device-local preference keys for PureLive's 13-Pillar features.
///
/// Kept outside `packages/live_store`'s canonical `Settings.all` registry so
/// existing backup/store schema tests stay untouched while full SQLite
/// persistence and reactive Riverpod watching work out of the box.
abstract final class PillarPreferences {
  /// Three-tier browse list density (`gallery` / `balanced` / `compactTable`).
  static const StringSetting browseDensity = StringSetting(
    'pillarBrowseDensity',
    section: 'app',
    defaultValue: 'balanced',
    allowed: {'gallery', 'balanced', 'compactTable'},
    scope: SettingScope.local,
  );

  /// User-defined order of the 7 live-room quick toolbar slots.
  static const StringListSetting quickSlotOrder = StringListSetting(
    'pillarQuickSlotOrder',
    section: 'app',
    defaultValue: LiveQuickSlotCatalog.defaultOrderIds,
    scope: SettingScope.local,
  );

  /// User-enabled live-room quick toolbar slots (`4–5` active recommended).
  static const StringListSetting quickSlotEnabled = StringListSetting(
    'pillarQuickSlotEnabled',
    section: 'app',
    defaultValue: LiveQuickSlotCatalog.defaultEnabledIds,
    scope: SettingScope.local,
  );
}

/// Reads the persisted [LiveBrowseDensity] synchronously from [settings].
LiveBrowseDensity browseDensityOf(SettingsStore settings) =>
    LiveBrowseDensity.fromId(settings.get(PillarPreferences.browseDensity));

/// Watches the persisted [LiveBrowseDensity] reactively via Riverpod.
LiveBrowseDensity watchBrowseDensity(WidgetRef ref) =>
    LiveBrowseDensity.fromId(watchSetting(ref, PillarPreferences.browseDensity));

/// Persists [density] into [settings].
Future<void> saveBrowseDensity(SettingsStore settings, LiveBrowseDensity density) =>
    settings.set(PillarPreferences.browseDensity, density.id);

/// Reads the persisted [LiveQuickSlotState] synchronously from [settings].
LiveQuickSlotState quickSlotStateOf(SettingsStore settings) => LiveQuickSlotState.decode(
  orderIds: settings.get(PillarPreferences.quickSlotOrder),
  enabledIds: settings.get(PillarPreferences.quickSlotEnabled),
);

/// Watches the persisted [LiveQuickSlotState] reactively via Riverpod.
LiveQuickSlotState watchQuickSlotState(WidgetRef ref) => LiveQuickSlotState.decode(
  orderIds: watchSetting(ref, PillarPreferences.quickSlotOrder),
  enabledIds: watchSetting(ref, PillarPreferences.quickSlotEnabled),
);

/// Persists [state] into [settings] in a single store transaction.
Future<void> saveQuickSlotState(SettingsStore settings, LiveQuickSlotState state) => settings.setAll({
  PillarPreferences.quickSlotOrder: state.orderIds,
  PillarPreferences.quickSlotEnabled: state.enabledIds,
});

/// Silent touch-down prewarm coordinator invoked by [LivePointerPrewarm] on
/// room cards (`onPointerDown`) to stage room entry hints without network storms.
final class LiveRoomPrewarmHub {
  new _();

  /// Shared app-wide room prewarm hub.
  static final LiveRoomPrewarmHub instance = LiveRoomPrewarmHub._();

  /// Observable identity key of the most recently prewarmed room.
  final ValueNotifier<String?> lastPrewarmedKey = ValueNotifier<String?>(null);

  final List<String> _recentKeys = [];

  /// Read-only list of recently prewarmed room identity keys (newest last).
  List<String> get recentKeys => List.unmodifiable(_recentKeys);

  /// Records a silent touch-down prewarm intent for [room].
  void prewarm(LiveRoom room) {
    final key = room.identityKey;
    if (key.isEmpty) return;
    lastPrewarmedKey.value = key;
    _recentKeys
      ..remove(key)
      ..add(key);
    while (_recentKeys.length > 24) {
      _recentKeys.removeAt(0);
    }
  }

  /// Clears recorded prewarm entries (primarily for tests).
  @visibleForTesting
  void reset() {
    _recentKeys.clear();
    lastPrewarmedKey.value = null;
  }
}
