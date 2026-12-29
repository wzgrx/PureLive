import 'dart:convert';

import 'atlas.dart';

/// Serializes active Studio 6.4 Design OS tokens, interaction profile, layout
/// deltas, and extension pack metadata into a clean `apps/client` config JSON.
String encodeClientConfigJson64({
  required String boardKey,
  required String brightness,
  required String tone,
  required bool oled,
  required bool highContrast,
  required String accentHex,
  required double fontScale,
  required String materiality,
  required String motionProfile,
  required String density,
  required bool leftHandArc,
  required String scope,
  required Object? zonesPlan,
  required String? roomSlot,
  required Object? roomPlan,
  required Atlas64 atlas,
  required String packFilter,
  required FeaturePack64? activePack,
}) {
  return const JsonEncoder.withIndent('  ').convert({
    'format': 'purelive-client-config/6.4',
    'board': boardKey,
    'tokens': {
      'brightness': brightness,
      'tone': tone,
      'oled': oled,
      'highContrast': highContrast,
      'accent': accentHex,
      'fontScale': fontScale,
    },
    'interaction': {
      'materiality': materiality,
      'motionProfile': motionProfile,
      'density': density,
      'leftHandArc': leftHandArc,
    },
    'layout': {
      'scope': scope,
      'zones': zonesPlan,
      if (roomSlot != null) 'roomSlot': roomSlot,
      if (roomSlot != null) 'roomPlan': roomPlan,
    },
    'extensions': {
      'baseBoards': atlas.baseBoardCount,
      'extensionBoards': atlas.extensionBoardCount,
      'totalBoards': atlas.boards.length,
      'packFilter': packFilter,
      if (activePack != null)
        'activePack': {
          'id': activePack.id,
          'label': activePack.label,
          'source': activePack.source,
        },
    },
  });
}
