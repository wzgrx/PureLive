import 'dart:convert';

import 'package:live_store/live_store.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';

// The multi-view's last arrangement in `LiveStore.meta` (M13.12) and its
// copy in a full backup (F.5a item 5).

/// The meta key of the last arrangement: layout, "small cells save data",
/// danmaku, and each cell's room (identity and card fields).
const String multiviewSessionKey = 'multiview.session';

/// The stored arrangement, or null when there is none or it cannot be read.
Future<Map<String, Object?>?> readMultiviewSession(MetaStore meta) async {
  final raw = await meta.get(multiviewSessionKey);
  if (raw == null) return null;
  try {
    return multiviewSessionOf(jsonDecode(raw));
  } on FormatException {
    return null;
  }
}

/// Stores [session] as the last arrangement (a backup's, checked with
/// [multiviewSessionOf] first).
Future<void> writeMultiviewSession(MetaStore meta, Map<String, Object?> session) =>
    meta.set(multiviewSessionKey, jsonEncode(session));

/// [value] as an arrangement: a map whose fields have the stored types (the
/// layout a name, the switches booleans, the rooms a list of maps or empty
/// cells); null when it is not one. Unknown fields are dropped.
Map<String, Object?>? multiviewSessionOf(Object? value, {bool strictOverlay = false}) {
  if (value is! Map) return null;
  final rooms = value['rooms'];
  if (rooms != null && rooms is! List) return null;
  final layout = value['layout'];
  final overlay = MultiviewOverlayConfig.fromJson(value['overlay']);
  if (strictOverlay && value.containsKey('overlay') && overlay == null) {
    throw const FormatException('Invalid multiview overlay configuration');
  }
  final owned = value['ownedCellCount'];
  if (strictOverlay && owned != null && (owned is! int || owned < 1 || owned > 9)) {
    throw const FormatException('Invalid multiview owned cell count');
  }

  return {
    if (layout is String) 'layout': layout,
    if (overlay != null) 'overlay': overlay.toJson(),
    if (overlay != null && owned is int && owned >= 1 && owned <= 9) 'ownedCellCount': owned,
    'smallCellsLowQuality': value['smallCellsLowQuality'] == true,
    'danmaku': value['danmaku'] == true,
    if (value['fillAvailable'] == true) 'fillAvailable': true,
    if (value['danmakuScope'] == 'all') 'danmakuScope': 'all',
    if (value['cellOptions'] case final List<Object?> options)
      'cellOptions': [
        for (final raw in options.take(9))
          if (raw is Map)
            {
              'danmaku': raw['danmaku'] != false,
              if (raw['fit'] case final int fit when fit >= 0 && fit <= 5) 'fit': fit,
            }
          else
            {'danmaku': true},
      ],
    'rooms': [
      for (final room in rooms as List? ?? const [])
        if (room is Map) {for (final MapEntry(:key, :value) in room.entries) '$key': value} else null,
    ],
  };
}
