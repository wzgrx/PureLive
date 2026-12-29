import 'zone_engine_64.dart';

ZonePersistenceStore64 createPlatformZoneStore64Impl() => defaultZoneStore64;

void Function() registerStudioLayoutBridge64Impl({
  required String? Function(String surfaceId) onExportRequested,
  required ZoneMoveResult64 Function(String surfaceId, String jsonStr)
      onImportRequested,
  required ZoneMoveResult64 Function(String surfaceId) onResetRequested,
}) {
  return () {};
}

void notifyStudioLayoutUpdated64Impl(String surfaceId, String jsonStr) {}
