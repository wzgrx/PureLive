import 'package:flutter/foundation.dart';

/// Five deliberately distinct auxiliary-window anchors.
enum MultiviewOverlayAnchor {
  /// Above the main frame's left edge.
  topLeft,

  /// Above the main frame's right edge.
  topRight,

  /// Below the main frame's left edge.
  bottomLeft,

  /// Below the main frame's right edge.
  bottomRight,

  /// Centered over the main frame.
  center,
}

/// Rectangle-like windows retain 16:9; circles use a square mask.
enum MultiviewOverlayShape {
  /// A rectangular 16:9 frame.
  rectangle,

  /// A 16:9 frame with configurable corner radius.
  rounded,

  /// A circular mask inside a square frame.
  circle,
}

double? _number(Object? value, double min, double max) {
  if (value is! num || !value.isFinite) return null;
  final result = value.toDouble();
  return result >= min && result <= max ? result : null;
}

bool _same<T>(List<T> a, List<T> b) =>
    a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((v) => v);

/// Geometry and local message appearance; never player quality or global settings.
@immutable
final class MultiviewOverlayStyle {
  /// Requested values are retained; the geometry layer performs viewport clamps.
  const new({
    this.scale = .28,
    this.inset = true,
    this.margin = 8,
    this.shape = MultiviewOverlayShape.rounded,
    this.radius = 8,
    this.borderEnabled = false,
    this.borderWidth = 1,
    this.borderArgb,
    this.opacity = 1,
    this.showBadge = true,
    this.compactDanmaku = true,
  });

  /// Fraction of both main-frame width and height used as a bounding box.
  final double scale;

  /// False means exactly flush with the main frame's edge.
  final bool inset;

  /// Logical requested inset, independently clamped for small viewports.
  final double margin;

  /// Media/messaging mask shape.
  final MultiviewOverlayShape shape;

  /// Logical rounded-corner request; circle ignores it.
  final double radius;

  /// Decoration only; focus indication always remains enabled separately.
  final bool borderEnabled;

  /// Logical border thickness.
  final double borderWidth;

  /// Null follows the theme; explicit values are portable ARGB.
  final int? borderArgb;

  /// Auxiliary window opacity (`0.3`–`1.0`); `1.0` avoids extra layer blending.
  final double opacity;

  /// Shows cell index and audio source badges (including circular bottom pills).
  final bool showBadge;

  /// Uses a local look copy so small windows can retain a visible lane.
  final bool compactDanmaku;

  /// Admission of a portable request, independent from one screen's size.
  bool get valid =>
      scale.isFinite &&
      scale >= .10 &&
      scale <= .45 &&
      margin.isFinite &&
      margin >= 0 &&
      margin <= 96 &&
      radius.isFinite &&
      radius >= 0 &&
      radius <= 96 &&
      borderWidth.isFinite &&
      borderWidth >= 0 &&
      borderWidth <= 8 &&
      opacity.isFinite &&
      opacity >= .30 &&
      opacity <= 1.0 &&
      (borderArgb == null || borderArgb! >= 0 && borderArgb! <= 0xffffffff);

  /// Copies a user request without mutating the global display/decoder policy.
  MultiviewOverlayStyle copyWith({
    double? scale,
    bool? inset,
    double? margin,
    MultiviewOverlayShape? shape,
    double? radius,
    bool? borderEnabled,
    double? borderWidth,
    int? borderArgb,
    bool clearBorderArgb = false,
    double? opacity,
    bool? showBadge,
    bool? compactDanmaku,
  }) => MultiviewOverlayStyle(
    scale: scale ?? this.scale,
    inset: inset ?? this.inset,
    margin: margin ?? this.margin,
    shape: shape ?? this.shape,
    radius: radius ?? this.radius,
    borderEnabled: borderEnabled ?? this.borderEnabled,
    borderWidth: borderWidth ?? this.borderWidth,
    borderArgb: clearBorderArgb ? null : borderArgb ?? this.borderArgb,
    opacity: opacity ?? this.opacity,
    showBadge: showBadge ?? this.showBadge,
    compactDanmaku: compactDanmaku ?? this.compactDanmaku,
  );

  /// Fully typed portable representation.
  Map<String, Object?> toJson() => {
    'scale': scale,
    'inset': inset,
    'margin': margin,
    'shape': shape.name,
    'radius': radius,
    'borderEnabled': borderEnabled,
    'borderWidth': borderWidth,
    'borderArgb': borderArgb,
    if (opacity != 1) 'opacity': opacity,
    if (!showBadge) 'showBadge': showBadge,
    'compactDanmaku': compactDanmaku,
  };

  /// Invalid explicit fields never become an implicit wider/more expensive style.
  static MultiviewOverlayStyle? fromJson(Object? raw) {
    if (raw is! Map || raw['inset'] is! bool || raw['borderEnabled'] is! bool || raw['compactDanmaku'] is! bool) {
      return null;
    }
    final scale = _number(raw['scale'], .10, .45);
    final margin = _number(raw['margin'], 0, 96);
    final radius = _number(raw['radius'], 0, 96);
    final width = _number(raw['borderWidth'], 0, 8);
    final opacity = raw.containsKey('opacity') ? _number(raw['opacity'], .30, 1) : 1.0;
    final showBadge = raw.containsKey('showBadge') ? raw['showBadge'] : true;
    final shape = MultiviewOverlayShape.values.asNameMap()[raw['shape']];
    final color = raw['borderArgb'];
    if (scale == null ||
        margin == null ||
        radius == null ||
        width == null ||
        opacity == null ||
        showBadge is! bool ||
        shape == null ||
        color != null && (color is! int || color < 0 || color > 0xffffffff)) {
      return null;
    }
    return MultiviewOverlayStyle(
      scale: scale,
      inset: raw['inset'] as bool,
      margin: margin,
      shape: shape,
      radius: radius,
      borderEnabled: raw['borderEnabled'] as bool,
      borderWidth: width,
      borderArgb: color as int?,
      opacity: opacity,
      showBadge: showBadge,
      compactDanmaku: raw['compactDanmaku'] as bool,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MultiviewOverlayStyle &&
      scale == other.scale &&
      inset == other.inset &&
      margin == other.margin &&
      shape == other.shape &&
      radius == other.radius &&
      borderEnabled == other.borderEnabled &&
      borderWidth == other.borderWidth &&
      borderArgb == other.borderArgb &&
      opacity == other.opacity &&
      showBadge == other.showBadge &&
      compactDanmaku == other.compactDanmaku;
  @override
  int get hashCode => Object.hash(
    scale,
    inset,
    margin,
    shape,
    radius,
    borderEnabled,
    borderWidth,
    borderArgb,
    opacity,
    showBadge,
    compactDanmaku,
  );
}

/// A portable auxiliary role, not a native player or durable runtime cell ID.
@immutable
final class MultiviewOverlaySlot {
  /// A null binding is chosen from available owned cells at presentation time.
  const new({required this.anchor, this.cellIndex, this.enabled = false, this.styleOverride});

  /// Index in the ordinary memento rooms array, omitted by TV style persistence.
  final int? cellIndex;

  /// Independent user visibility; turning it off retains its other values.
  final bool enabled;

  /// Distinct from the other configured auxiliary anchors.
  final MultiviewOverlayAnchor anchor;

  /// Null inherits the shared style.
  final MultiviewOverlayStyle? styleOverride;

  /// Structural validation only; the controller applies its existing cell budget.
  bool get valid => (cellIndex == null || cellIndex! >= 0 && cellIndex! < 9) && (styleOverride?.valid ?? true);

  /// Copies a role without touching room/session state.
  MultiviewOverlaySlot copyWith({
    int? cellIndex,
    bool clearCellIndex = false,
    bool? enabled,
    MultiviewOverlayAnchor? anchor,
    MultiviewOverlayStyle? styleOverride,
    bool clearStyle = false,
  }) => MultiviewOverlaySlot(
    cellIndex: clearCellIndex ? null : cellIndex ?? this.cellIndex,
    enabled: enabled ?? this.enabled,
    anchor: anchor ?? this.anchor,
    styleOverride: clearStyle ? null : styleOverride ?? this.styleOverride,
  );

  /// TV saves appearance only and never restores current-room/focus bindings.
  Map<String, Object?> toJson({bool includeBinding = true}) => {
    if (includeBinding && cellIndex != null) 'cellIndex': cellIndex,
    'enabled': enabled,
    'anchor': anchor.name,
    if (styleOverride != null) 'style': styleOverride!.toJson(),
  };

  /// Rejects wrong types/unknown anchors instead of reassigning a room silently.
  static MultiviewOverlaySlot? fromJson(Object? raw) {
    if (raw is! Map || raw['enabled'] is! bool) return null;
    final index = raw['cellIndex'];
    if (index != null && (index is! int || index < 0 || index >= 9)) return null;
    final anchor = MultiviewOverlayAnchor.values.asNameMap()[raw['anchor']];
    final style = raw.containsKey('style') ? MultiviewOverlayStyle.fromJson(raw['style']) : null;
    if (anchor == null || raw.containsKey('style') && style == null) return null;
    return MultiviewOverlaySlot(
      cellIndex: index as int?,
      enabled: raw['enabled'] as bool,
      anchor: anchor,
      styleOverride: style,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MultiviewOverlaySlot &&
      cellIndex == other.cellIndex &&
      enabled == other.enabled &&
      anchor == other.anchor &&
      styleOverride == other.styleOverride;
  @override
  int get hashCode => Object.hash(cellIndex, enabled, anchor, styleOverride);
}

/// Additive, independently switched presentation. Old grid layout stays intact.
@immutable
final class MultiviewOverlayConfig {
  /// Defaults only one auxiliary on; legacy JSON has enabled=false.
  new({
    this.enabled = false,
    this.mainIndex = 0,
    this.sharedStyle = const MultiviewOverlayStyle(),
    List<MultiviewOverlaySlot>? slots,
    this.presetId = 'singleCorner',
  }) : slots = List.unmodifiable(
         slots ??
             [
               const MultiviewOverlaySlot(cellIndex: 1, enabled: true, anchor: MultiviewOverlayAnchor.topRight),
               const MultiviewOverlaySlot(cellIndex: 2, anchor: MultiviewOverlayAnchor.bottomRight),
               const MultiviewOverlaySlot(cellIndex: 3, anchor: MultiviewOverlayAnchor.topLeft),
               const MultiviewOverlaySlot(cellIndex: 4, anchor: MultiviewOverlayAnchor.bottomLeft),
               const MultiviewOverlaySlot(cellIndex: 5, anchor: MultiviewOverlayAnchor.center),
             ],
       );

  /// Total presentation opt-in, distinct from the legacy grid arrangement.
  final bool enabled;

  /// Portable memento index; runtime uses projection.mainCellId instead.
  final int mainIndex;

  /// Shared style, with optional independent per-slot override.
  final MultiviewOverlayStyle sharedStyle;

  /// At most five bounded, unique roles; disabled roles retain their requests.
  final List<MultiviewOverlaySlot> slots;

  /// Built-in name or custom after manual edits; presets contain no room data.
  final String presetId;

  /// Number requested, before the owner's old software capacity is applied.
  int get requestedAuxCount => slots.where((slot) => slot.enabled).length;

  /// Existing mobile/TV/desktop cap is preserved; this is not a hardware probe.
  static int maxAuxFor(int maxCells) => (maxCells - 1).clamp(0, 5);

  /// Invalid requests cannot fully hide duplicate bindings/anchors.
  bool get valid {
    if (mainIndex < 0 ||
        mainIndex >= 9 ||
        !sharedStyle.valid ||
        slots.isEmpty ||
        slots.length > 5 ||
        slots.any((slot) => !slot.valid) ||
        !{'singleCorner', 'fourCorners', 'fivePoints', 'custom'}.contains(presetId)) {
      return false;
    }
    final indices = [
      for (final slot in slots)
        if (slot.cellIndex != null) slot.cellIndex!,
    ];
    return !indices.contains(mainIndex) &&
        indices.toSet().length == indices.length &&
        slots.map((slot) => slot.anchor).toSet().length == slots.length;
  }

  /// Copies appearance/roles only. The controller owns any resulting park work.
  MultiviewOverlayConfig copyWith({
    bool? enabled,
    int? mainIndex,
    MultiviewOverlayStyle? sharedStyle,
    List<MultiviewOverlaySlot>? slots,
    String? presetId,
  }) => MultiviewOverlayConfig(
    enabled: enabled ?? this.enabled,
    mainIndex: mainIndex ?? this.mainIndex,
    sharedStyle: sharedStyle ?? this.sharedStyle,
    slots: slots ?? this.slots,
    presetId: presetId ?? this.presetId,
  );

  /// The caller uses includeBindings=false for TV's geometry-only metadata key.
  Map<String, Object?> toJson({bool includeBindings = true}) => {
    'v': 1,
    'enabled': enabled,
    if (includeBindings) 'mainIndex': mainIndex,
    'sharedStyle': sharedStyle.toJson(),
    'slots': [for (final slot in slots) slot.toJson(includeBinding: includeBindings)],
    'presetId': presetId,
  };

  /// Presence of malformed new data is surfaced to strict backup import.
  static MultiviewOverlayConfig? fromJson(Object? raw) {
    if (raw is! Map ||
        raw['v'] is! int ||
        raw['v'] != 1 ||
        raw['enabled'] is! bool ||
        raw['slots'] is! List ||
        raw['presetId'] is! String) {
      return null;
    }
    final main = raw.containsKey('mainIndex') ? raw['mainIndex'] : 0;
    final style = MultiviewOverlayStyle.fromJson(raw['sharedStyle']);
    final list = raw['slots'] as List;
    if (main is! int || style == null || list.isEmpty || list.length > 5) return null;
    final slots = <MultiviewOverlaySlot>[];
    for (final value in list) {
      final slot = MultiviewOverlaySlot.fromJson(value);
      if (slot == null) return null;
      slots.add(slot);
    }
    final config = MultiviewOverlayConfig(
      enabled: raw['enabled'] as bool,
      mainIndex: main,
      sharedStyle: style,
      slots: slots,
      presetId: raw['presetId'] as String,
    );
    return config.valid ? config : null;
  }

  @override
  bool operator ==(Object other) =>
      other is MultiviewOverlayConfig &&
      enabled == other.enabled &&
      mainIndex == other.mainIndex &&
      sharedStyle == other.sharedStyle &&
      presetId == other.presetId &&
      _same(slots, other.slots);
  @override
  int get hashCode => Object.hash(enabled, mainIndex, sharedStyle, presetId, Object.hashAll(slots));
}

/// One effective visible auxiliary, with both runtime and builder identities.
final class MultiviewOverlayPlacement {
  /// All values have been bound by the owner; renderers never allocate sessions.
  const new({
    required this.slotIndex,
    required this.cellId,
    required this.cellIndex,
    required this.anchor,
    required this.style,
  });

  /// Position in the configured auxiliary role list.
  final int slotIndex;

  /// Stable runtime identity owned by the existing controller.
  final int cellId;

  /// Current position in the controller's retained cells.
  final int cellIndex;

  /// Effective unique auxiliary anchor.
  final MultiviewOverlayAnchor anchor;

  /// Shared style or the role's explicit override.
  final MultiviewOverlayStyle style;
}

/// Immutable input shared by geometry, wall and ordinary/TV cell builders.
@immutable
final class MultiviewOverlayProjection {
  /// The controller has already applied its old cell capacity and owned bindings.
  new({
    required this.mainCellId,
    required this.mainIndex,
    required List<MultiviewOverlayPlacement> auxiliaries,
    required Set<int> parkedCellIds,
    required this.revision,
  }) : auxiliaries = List<MultiviewOverlayPlacement>.unmodifiable(auxiliaries),
       parkedCellIds = Set<int>.unmodifiable(parkedCellIds);

  /// Stable identity of the visible main cell.
  final int mainCellId;

  /// Current main-cell position for the existing cell builder.
  final int mainIndex;

  /// Effective visible auxiliary roles after software-cap admission.
  final List<MultiviewOverlayPlacement> auxiliaries;

  /// Retained cells that must not continue hidden decoding or audio.
  final Set<int> parkedCellIds;

  /// Invalidates geometry visibility reports when presentation changes.
  final int revision;

  /// Current controller indices passed into the unchanged CellBuilder API.
  List<int> get visibleIndices => [mainIndex, for (final slot in auxiliaries) slot.cellIndex];

  /// Stable IDs used by native visibility/parking, never array positions.
  Set<int> get visibleCellIds => {mainCellId, for (final slot in auxiliaries) slot.cellId};
}
