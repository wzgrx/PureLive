import 'zone_engine_64.dart';
import 'web_bridge_stub.dart'
    if (dart.library.js_interop) 'web_bridge_web.dart' as impl;

/// Creates a platform-appropriate persistent store for zone layouts:
/// - On Flutter Web: real `window.localStorage` (survives browser reloads).
/// - On native tests/hosts: falls back to [defaultZoneStore64].
ZonePersistenceStore64 createPlatformZoneStore64() =>
    impl.createPlatformZoneStore64Impl();

/// Registers a callback for Studio <-> Flutter production runtime layout sync messages.
/// Returns a dispose callback.
void Function() registerStudioLayoutBridge64({
  required String? Function(String surfaceId) onExportRequested,
  required ZoneMoveResult64 Function(String surfaceId, String jsonStr)
      onImportRequested,
  required ZoneMoveResult64 Function(String surfaceId) onResetRequested,
}) =>
    impl.registerStudioLayoutBridge64Impl(
      onExportRequested: onExportRequested,
      onImportRequested: onImportRequested,
      onResetRequested: onResetRequested,
    );

/// Notifies the parent Studio host that a controller's committed layout changed.
void notifyStudioLayoutUpdated64(String surfaceId, String jsonStr) =>
    impl.notifyStudioLayoutUpdated64Impl(surfaceId, jsonStr);
