import 'dart:async';

import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';

/// The live cache interval; no duration or seek controls are invented.
final class RoomLiveRewindBar extends StatefulWidget {
  /// Creates an optional bar tied to one playback session.
  const new({required this.session, required this.onInteract, super.key});

  /// The live playback session.
  final PlaybackSession session;

  /// Keeps the playback controls visible while the user interacts.
  final VoidCallback onInteract;

  @override
  State<RoomLiveRewindBar> createState() => _RoomLiveRewindBarState();
}

class _RoomLiveRewindBarState extends State<RoomLiveRewindBar> {
  ({LiveRewindRange range, Duration position})? _window;
  LiveRewindRange? _dragRange;
  double? _slider;
  Timer? _timer;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_read()));
  }

  Future<void> _read() async {
    if (_reading || _dragRange != null) return;
    _reading = true;
    final source = widget.session;
    try {
      final window = await source.liveRewindWindow();
      if (mounted && identical(source, widget.session)) setState(() => _window = window);
    } finally {
      _reading = false;
    }
  }

  @override
  void didUpdateWidget(covariant RoomLiveRewindBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      _window = null;
      _dragRange = null;
      _slider = null;
      unawaited(_read());
    }
  }

  String _duration(Duration value) {
    final seconds = value.inSeconds.abs();
    final minutes = seconds ~/ 60;
    return '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  String _storageHint() {
    final storage = widget.session.liveRewindStorage;
    return switch (storage?.rewindStorageMode ?? RewindStorageMode.memory) {
      RewindStorageMode.disk => i18n(
        'live_rewind_storage_disk',
        args: {
          'used': '${storage!.rewindStorageBytes ~/ (1024 * 1024)}',
          'limit': '${storage.rewindStorageLimitBytes ~/ (1024 * 1024)}',
        },
      ),
      RewindStorageMode.limited => i18n('live_rewind_storage_limited'),
      RewindStorageMode.unavailable => i18n('live_rewind_storage_unavailable'),
      RewindStorageMode.memory => i18n('live_rewind_storage_memory'),
    };
  }

  Future<void> _seek(Duration position) async {
    widget.onInteract();
    await widget.session.seekLiveCache(position);
    if (mounted) await _read();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final window = _window;
    if (window == null) return const SizedBox.shrink();
    final range = _dragRange ?? window.range;
    final span = (range.end - range.start).inMilliseconds;
    final value = _slider ?? ((window.position - range.start).inMilliseconds / span).clamp(0, 1).toDouble();
    return LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        void returnLive() => unawaited(_seek(window.range.end - const Duration(milliseconds: 200)));
        return DecoratedBox(
          key: const ValueKey('room-live-rewind-bar'),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [OnVideoColors.ground.withValues(alpha: 0), OnVideoColors.ground.withValues(alpha: 0.78)],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: SizedBox(
              height: 36,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
                    child: Tooltip(
                      message:
                          '${i18n('live_rewind_title')} · ${_duration(range.end - range.start)}\n${_storageHint()}',
                      child: Text(
                        '-${_duration(range.end - window.position)}',
                        semanticsLabel: i18n(
                          'live_rewind_offset',
                          args: {'time': _duration(range.end - window.position)},
                        ),
                        style: theme.textTheme.labelSmall?.emphasis.tabular.copyWith(color: OnVideoColors.foreground),
                      ),
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        activeTrackColor: scheme.primary,
                        inactiveTrackColor: OnVideoColors.borderStrong,
                        thumbColor: OnVideoColors.foreground,
                        overlayColor: scheme.primary.withValues(alpha: 0.2),
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                          elevation: 0,
                          pressedElevation: 0,
                        ),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                      ),
                      child: Slider(
                        padding: EdgeInsets.zero,
                        value: value,
                        onChangeStart: (_) {
                          widget.onInteract();
                          setState(() => _dragRange = window.range);
                        },
                        onChanged: (next) {
                          widget.onInteract();
                          setState(() => _slider = next);
                        },
                        onChangeEnd: (next) {
                          final selected = _dragRange ?? window.range;
                          final ms = (selected.end - selected.start).inMilliseconds;
                          setState(() {
                            _slider = null;
                            _dragRange = null;
                          });
                          unawaited(_seek(selected.start + Duration(milliseconds: (next * ms).round())));
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  if (constraints.maxWidth < 460)
                    IconButton(
                      key: const ValueKey('room-live-rewind-return'),
                      onPressed: returnLive,
                      tooltip: i18n('live_rewind_to_live'),
                      color: LiveSemanticColors.live,
                      icon: const Icon(AppIcons.liveNow, size: 18),
                    )
                  else
                    Material(
                      color: LiveSemanticColors.live.withValues(alpha: 0.22),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppRadii.pill,
                        side: BorderSide(color: LiveSemanticColors.live.withValues(alpha: 0.55)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('room-live-rewind-return'),
                        onTap: returnLive,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(color: LiveSemanticColors.live, shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                i18n('live_rewind_to_live'),
                                style: theme.textTheme.labelSmall?.emphasis.copyWith(color: OnVideoColors.foreground),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
