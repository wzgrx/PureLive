import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/widgets/overlay_cell_frame.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/styled_danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/user_marks.dart';
import 'package:pure_live/shared/translate/translated_danmaku_relay.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

/// The same clipped, filtered, marked-user and emoticon renderer on all clients.
/// Each instance subscribes only to its own cell and native playback state.
class MultiviewCellDanmaku extends ConsumerStatefulWidget {
  /// Creates the independent layer; its parent owns clipping to the cell.
  const new({required this.controller, required this.index, this.translateCell = false, super.key});

  /// The playback owner.
  final MultiviewController controller;

  /// Current display position of the stable cell.
  final int index;

  /// Whether this cell is the single active cell receiving real-time danmaku translation (issue #363).
  final bool translateCell;

  @override
  ConsumerState<MultiviewCellDanmaku> createState() => _MultiviewCellDanmakuState();
}

class _MultiviewCellDanmakuState extends ConsumerState<MultiviewCellDanmaku> {
  TranslatedDanmakuRelay? _translatedRelay;
  Stream<LiveMessage>? _boundSource;
  String? _boundRoomKey;
  TranslationHost? _host;

  @override
  void dispose() {
    unawaited(_translatedRelay?.dispose());
    super.dispose();
  }

  Stream<LiveMessage> _messagesFor(Stream<LiveMessage> raw, TranslationHost host, String? roomKey) {
    _host = host;
    final prefs = host.preferences;
    if (!widget.translateCell || !prefs.enabled || prefs.danmakuDisplayMode == TranslationDisplayMode.sourceOnly) {
      return raw;
    }
    if (_translatedRelay == null || _boundSource != raw || _boundRoomKey != roomKey) {
      unawaited(_translatedRelay?.dispose());
      _boundSource = raw;
      _boundRoomKey = roomKey;
      _translatedRelay = TranslatedDanmakuRelay(
        source: raw,
        roomKeyOf: () => _boundRoomKey ?? '',
        preferencesOf: () => _host?.preferences ?? const TranslationPreferences(),
        epochSignatureOf: () {
          final currentHost = _host;
          return '${currentHost?.roomAttachEpoch ?? 0}:${currentHost?.providerConfigEpoch ?? 0}:${_boundRoomKey ?? ''}';
        },
        isEnabled: () => mounted && widget.translateCell,
        resolveTranslation: (msg, {roomKey}) =>
            _host?.resolveDanmakuTranslation(msg, roomKey: roomKey) ?? Future<String?>.syncValue(null),
      );
    }
    return _translatedRelay!.stream;
  }

  @override
  Widget build(BuildContext context) => ListenableSelector<(bool, String?, PlaybackSession?, int, String?)>(
    listenable: widget.controller,
    selector: () {
      if (widget.index >= widget.controller.cells.length) return (false, null, null, -1, null);
      final cell = widget.controller.cells[widget.index];
      return (
        widget.controller.danmakuVisibleIn(widget.index),
        cell.room?.platform,
        cell.session,
        cell.id,
        cell.room?.identityKey,
      );
    },
    builder: (context, value, _) {
      final (enabled, platform, session, id, room) = value;
      if (!enabled || session == null) return const SizedBox.shrink();
      final look = danmakuLookOf(ref);
      final paused = watchSetting(ref, Settings.danmakuPausedBehavior);
      final host = ref.watch(translationHostProvider);
      return LayoutBuilder(
        builder: (context, constraints) {
          final frame = MultiviewOverlayFrameScope.maybeOf(context);
          final effective = frame?.style.compactDanmaku == true
              ? multiviewOverlayDanmakuLook(look, constraints.biggest)
              : look;
          return ListenableBuilder(
            listenable: host,
            builder: (context, _) => DanmakuFrameRateBuilder(
              builder: (context, fps, refreshRate) => EmoteTableBuilder(
                platform: platform,
                builder: (context, emotes) => StreamBuilder<PlaybackState>(
                  stream: session.states,
                  initialData: session.state,
                  builder: (context, snapshot) => StyledDanmakuOverlay(
                    key: ValueKey('cell-danmaku-$id-$room'),
                    messages: _messagesFor(widget.controller.flyingFor(widget.index), host, room),
                    retractions: widget.controller.retractionsFor(widget.index),
                    markedUserColor: watchMarkedVideoUsers(ref, platform ?? '', Theme.of(context).colorScheme),
                    look: effective,
                    maxVisible: watchSetting(ref, Settings.danmakuMaxVisibleCount),
                    fps: fps,
                    refreshRate: refreshRate,
                    emotes: emotes,
                    running: danmakuRunning((snapshot.data ?? session.state).status, paused),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// An instance-local auxiliary look; never writes global typography, area or FPS.
DanmakuLook multiviewOverlayDanmakuLook(DanmakuLook base, Size size) {
  if (size.isEmpty || !size.height.isFinite) return base;
  final font = math.min(base.fontSize, (size.height * .25).clamp(10.0, 18.0));
  final lane = math.min(size.height, math.max(18, math.max(font + 4, font * 1.4)));
  return DanmakuLook(
    fontSize: font,
    fontWeight: base.fontWeight,
    speed: base.speed,
    opacity: base.opacity,
    area: 1,
    topMargin: 0,
    bottomMargin: 0,
    stroke: base.stroke,
    strokeWidth: math.min(base.strokeWidth, font * .12),
    laneHeight: lane.toDouble(),
    fontFamily: base.fontFamily,
    textOnly: base.textOnly,
    scrollEnabled: base.scrollEnabled,
    reverse: base.reverse,
    topEnabled: base.topEnabled,
    bottomEnabled: base.bottomEnabled,
    listEnabled: base.listEnabled,
    fixedSeconds: base.fixedSeconds,
    listRows: base.listRows,
  );
}
