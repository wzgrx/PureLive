/// Checks the shared room-card JSON without making storage depend on Flutter.
///
/// Old and unknown keys are retained. Damaged known fields are omitted during
/// migration so the appearance's preset supplies their defaults. Backup imports
/// reject them before the restore transaction starts.
Map<String, Object?> sanitizeRoomCardConfig(Map<String, Object?> json, {bool strict = false}) {
  final result = Map<String, Object?>.of(json);
  void check(String key, bool valid) {
    if (!json.containsKey(key) || valid) return;
    if (strict) throw FormatException('Invalid room card field: $key');
    result.remove(key);
  }

  for (final key in const [
    'showAvatar',
    'showAnchorName',
    'showPlatformBadge',
    'automaticPlatformBadge',
    'showAudience',
    'showReplayBadge',
    'showPlatform',
    'showSubtitle',
    'showRecordBadge',
    'showAsListTile',
  ]) {
    check(key, json[key] == null || json[key] is bool);
  }
  check('showLiveDuration', json['showLiveDuration'] is bool);
  check('textScrollTarget', const {'none', 'anchorName', 'duration'}.contains(json['textScrollTarget']));
  final layout = json['layout'];
  check(
    'layout',
    layout == null ||
        layout is String && const {'cover', 'compact', 'list', 'listtile'}.contains(layout.trim().toLowerCase()),
  );
  for (final key in const ['cornerRadius', 'cardBorderRadius']) {
    final value = json[key];
    check(key, value == null || value is num && value.toDouble().isFinite);
  }
  return Map<String, Object?>.unmodifiable(result);
}
