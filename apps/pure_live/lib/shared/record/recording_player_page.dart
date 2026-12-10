import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';

/// The endings of the files the recorder writes (and that mpv plays).
const Set<String> recordingExtensions = {'.mp4', '.flv', '.ts', '.mkv', '.m4a', '.aac', '.mp3'};

/// The recordings of [path]'s room, oldest first (V01.8 选集). The recorder
/// writes `<platform>/<streamer>/<date>/<time>/<file>`, so the room is the
/// folder above the date and time folders; everything under it is listed
/// (at most [limit] files), and a folder of another layout lists itself.
List<String> recordingsBeside(String path, {int limit = 500}) {
  var room = Directory(p.dirname(path));
  final dated = RegExp(r'^\d{4}-\d{2}-\d{2}$|^\d{2}-\d{2}-\d{2}$');
  for (var i = 0; i < 2 && dated.hasMatch(p.basename(room.path)); i++) {
    room = room.parent;
  }
  final files = <String>[];
  try {
    for (final entity in room.listSync(recursive: true)) {
      if (entity is File && recordingExtensions.contains(p.extension(entity.path).toLowerCase())) {
        files.add(entity.path);
        if (files.length >= limit) break;
      }
    }
  } on FileSystemException {
    // Unreadable: only the file itself.
  }
  if (!files.contains(path)) files.add(path);
  // The date and time folders sort as they were recorded.
  files.sort((a, b) => p.relative(a, from: room.path).compareTo(p.relative(b, from: room.path)));
  return files;
}

/// What the engine opens for the recording at [path]: a `file://` URL
/// (mpv decodes it), so folder names in any script survive.
String recordingUrl(String path) => Uri.file(path).toString();

/// The meta key of where [path] was left (V01.8).
String recordingPositionKey(String path) => 'recording.position.${path.hashCode.toUnsigned(32)}';

/// Where a recording [duration] long that was left at [saved] starts again:
/// from the start when it was barely begun or nearly done.
Duration resumePosition(Duration saved, Duration duration) {
  if (saved < const Duration(seconds: 5)) return Duration.zero;
  if (duration > Duration.zero && saved > duration - const Duration(seconds: 5)) return Duration.zero;
  return saved;
}

/// The speeds offered (V01.8 倍速).
const List<double> recordingSpeeds = [0.5, 0.75, 1, 1.25, 1.5, 2, 3];

/// How long the recording HUD stays visible before auto-hiding (RM-110).
const Duration recordingHudAutoHide = Duration(seconds: 4);

/// Plays a recording in the app (V01.8, upgraded in v6.0 RM-110):
/// auto-hiding translucent HUD overlay (4 s idle), fullscreen toggle,
/// Forced-Dark speed picker, unified 4 px timeline track, and room segment
/// switching.
class RecordingPlayerPage extends ConsumerStatefulWidget {
  /// Creates the page for [files], showing [index].
  const new({required this.files, required this.index, super.key});

  /// The recordings, in order.
  final List<String> files;

  /// The one to play first.
  final int index;

  @override
  ConsumerState<RecordingPlayerPage> createState() => _RecordingPlayerPageState();
}

class _RecordingPlayerPageState extends ConsumerState<RecordingPlayerPage> {
  late final PlaybackSession _session = ref.read(playbackSessionFactoryProvider)();
  late int _index = widget.index;
  double _speed = 1;
  Duration? _dragging;
  bool _hudVisible = true;
  bool _fullscreen = false;
  Timer? _hideTimer;
  Timer? _saveTimer;
  StreamSubscription<PlaybackState>? _states;
  PlaybackState _state = const PlaybackState();

  MetaStore get _meta => ref.read(storeProvider).meta;

  String get _path => widget.files[_index];

  @override
  void initState() {
    super.initState();
    _states = _session.states.listen((state) {
      if (mounted) setState(() => _state = state);
    });
    unawaited(_open());
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_save()));
    _armAutoHide();
  }

  void _armAutoHide() {
    _hideTimer?.cancel();
    if (!_hudVisible || _dragging != null) return;
    _hideTimer = Timer(recordingHudAutoHide, () {
      if (mounted && _dragging == null) setState(() => _hudVisible = false);
    });
  }

  void _touchHud() {
    if (!_hudVisible) {
      setState(() => _hudVisible = true);
    }
    _armAutoHide();
  }

  void _toggleHud() {
    setState(() => _hudVisible = !_hudVisible);
    if (_hudVisible) {
      _armAutoHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  Future<void> _toggleFullscreen() async {
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    _touchHud();
    try {
      await SystemChrome.setEnabledSystemUIMode(next ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    } on Object {
      // Non-mobile platforms or headless tests ignore system UI mode calls.
    }
  }

  Future<void> _open() async {
    final saved = int.tryParse(await _meta.get(recordingPositionKey(_path)) ?? '') ?? 0;
    if (!mounted) return;
    final start = saved > 5000 ? Duration(milliseconds: saved) : null;
    await _session.open(
      PlaybackRequest(
        site: 'recording',
        // A file URL: a bare path with Chinese folder names would reach mpv
        // percent-encoded and not be found.
        plan: PlaybackPlan.of(
          LivePlayUrlResolution.lines([LivePlayLine(recordingUrl(_path))]),
          onDemand: true,
          start: start,
        ),
      ),
    );
    if (_speed != 1) await _session.setRate(_speed);
  }

  Future<void> _save() async {
    final state = _session.state;
    if (state.duration <= Duration.zero) return;
    final at = resumePosition(state.position, state.duration);
    await _meta.set(recordingPositionKey(_path), '${at.inMilliseconds}');
  }

  Future<void> _go(int index) async {
    if (index < 0 || index >= widget.files.length || index == _index) return;
    _touchHud();
    await _save();
    setState(() => _index = index);
    await _open();
  }

  Future<void> _pickSpeed() async {
    _hideTimer?.cancel();
    // RM-110: Forced-Dark speed picker so light theme never flashes white over
    // black recorded video.
    final picked = await showAppOptionDialog<double>(
      context: context,
      title: i18n('recording_speed'),
      forcedDark: true,
      options: [for (final speed in recordingSpeeds) AppDialogOption(value: speed, label: '${_speedText(speed)}×')],
      selected: _speed,
    );
    if (!mounted) return;
    _armAutoHide();
    if (picked == null) return;
    setState(() => _speed = picked);
    await _session.setRate(picked);
  }

  static String _speedText(double speed) => speed == speed.roundToDouble() ? '${speed.round()}' : '$speed';

  @override
  void dispose() {
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    if (_fullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge).catchError((Object _) {}));
    }
    unawaited(_save().whenComplete(_session.dispose));
    unawaited(_states?.cancel());
    super.dispose();
  }

  static String _time(Duration value) {
    String two(int n) => n.toString().padLeft(2, '0');
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60);
    return hours > 0 ? '$hours:${two(minutes)}:${two(seconds)}' : '${two(minutes)}:${two(seconds)}';
  }

  @override
  Widget build(BuildContext context) {
    final darkTheme = LiveTheme.forcedDarkOverlay(context);
    final duration = _state.duration;
    final position = _dragging ?? _state.position;
    final playing = _state.status == PlaybackStatus.playing || _state.status == PlaybackStatus.buffering;
    final max = duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1.0;
    final still = MediaQuery.disableAnimationsOf(context);
    final timeStyle = darkTheme.textTheme.labelMedium?.emphasis.tabular.copyWith(color: OnVideoColors.foreground);
    return Theme(
      data: darkTheme,
      child: Scaffold(
        key: const ValueKey('recording-player'),
        backgroundColor: OnVideoColors.ground,
        body: MouseRegion(
          onHover: (_) => _touchHud(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                key: const ValueKey('recording-video-surface'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleHud,
                onDoubleTap: () {
                  _touchHud();
                  unawaited(_session.togglePlayPause());
                },
                child: LiveVideoView(session: _session, mirrored: watchSetting(ref, Settings.videoMirror)),
              ),
              if (_state.status == PlaybackStatus.error)
                Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: OnVideoColors.scrim,
                      borderRadius: AppRadii.md,
                      border: Border.all(color: OnVideoColors.borderSubtle),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                      child: Text(
                        i18n('record_panel_play_failed'),
                        style: darkTheme.textTheme.bodyMedium?.copyWith(color: OnVideoColors.foreground),
                      ),
                    ),
                  ),
                ),
              // Top auto-hiding bar with translucent dark gradient veil.
              Positioned(
                left: 0,
                top: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !_hudVisible,
                  child: AnimatedOpacity(
                    key: const ValueKey('recording-top-hud'),
                    opacity: _hudVisible ? 1 : 0,
                    duration: still ? Duration.zero : const Duration(milliseconds: 200),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            OnVideoColors.ground.withValues(alpha: 0.72),
                            OnVideoColors.ground.withValues(alpha: 0),
                          ],
                        ),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: SizedBox(
                          height: 52,
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                                color: OnVideoColors.foreground,
                                onPressed: () => Navigator.of(context).maybePop(),
                                icon: const Icon(AppIcons.back),
                              ),
                              Expanded(
                                child: Text(
                                  p.basename(_path),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: darkTheme.textTheme.titleMedium?.emphasis.copyWith(
                                    color: OnVideoColors.foreground,
                                  ),
                                ),
                              ),
                              if (widget.files.length > 1)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
                                  child: Text(
                                    '${_index + 1} / ${widget.files.length}',
                                    key: const ValueKey('recording-count'),
                                    style: darkTheme.textTheme.labelMedium?.tabular.copyWith(
                                      color: OnVideoColors.secondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Bottom auto-hiding timeline + controls bar.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_hudVisible,
                  child: AnimatedOpacity(
                    key: const ValueKey('recording-bottom-hud'),
                    opacity: _hudVisible ? 1 : 0,
                    duration: still ? Duration.zero : const Duration(milliseconds: 200),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            OnVideoColors.ground.withValues(alpha: 0.80),
                            OnVideoColors.ground.withValues(alpha: 0),
                          ],
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            AppSpacing.md,
                            AppSpacing.md,
                            AppSpacing.xs,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Text(_time(position), style: timeStyle),
                                  const SizedBox(width: AppSpacing.xs),
                                  Expanded(
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 4,
                                        activeTrackColor: darkTheme.colorScheme.primary,
                                        inactiveTrackColor: OnVideoColors.borderStrong,
                                        thumbColor: OnVideoColors.foreground,
                                        overlayColor: darkTheme.colorScheme.primary.withValues(alpha: 0.2),
                                        thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 6,
                                          elevation: 0,
                                          pressedElevation: 0,
                                        ),
                                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                                      ),
                                      child: Slider(
                                        key: const ValueKey('recording-seek'),
                                        padding: EdgeInsets.zero,
                                        value: position.inMilliseconds.clamp(0, max).toDouble(),
                                        max: max,
                                        onChangeStart: (_) => _hideTimer?.cancel(),
                                        onChanged: duration > Duration.zero
                                            ? (value) =>
                                                  setState(() => _dragging = Duration(milliseconds: value.round()))
                                            : null,
                                        onChangeEnd: (value) {
                                          setState(() => _dragging = null);
                                          _armAutoHide();
                                          unawaited(_session.seek(Duration(milliseconds: value.round())));
                                        },
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Text(_time(duration), style: timeStyle),
                                ],
                              ),
                              Row(
                                children: [
                                  IconButton(
                                    key: const ValueKey('recording-previous'),
                                    tooltip: i18n('recording_previous'),
                                    color: OnVideoColors.foreground,
                                    onPressed: _index > 0 ? () => unawaited(_go(_index - 1)) : null,
                                    icon: const Icon(AppIcons.recordingPrevious),
                                  ),
                                  IconButton(
                                    key: const ValueKey('recording-play'),
                                    tooltip: i18n(playing ? 'media_pause' : 'media_play'),
                                    color: OnVideoColors.foreground,
                                    iconSize: 32,
                                    onPressed: () {
                                      _touchHud();
                                      unawaited(_session.togglePlayPause());
                                    },
                                    icon: Icon(playing ? AppIcons.pause : AppIcons.play),
                                  ),
                                  IconButton(
                                    key: const ValueKey('recording-next'),
                                    tooltip: i18n('recording_next'),
                                    color: OnVideoColors.foreground,
                                    onPressed: _index < widget.files.length - 1
                                        ? () => unawaited(_go(_index + 1))
                                        : null,
                                    icon: const Icon(AppIcons.recordingNext),
                                  ),
                                  const Spacer(),
                                  Material(
                                    color: OnVideoColors.surfaceChip,
                                    shape: const RoundedRectangleBorder(
                                      borderRadius: AppRadii.chip,
                                      side: BorderSide(color: OnVideoColors.borderSubtle),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      key: const ValueKey('recording-speed'),
                                      onTap: () => unawaited(_pickSpeed()),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        child: Text(
                                          '${_speedText(_speed)}×',
                                          style: darkTheme.textTheme.labelLarge?.emphasis.tabular.copyWith(
                                            color: OnVideoColors.foreground,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  IconButton(
                                    key: const ValueKey('recording-fullscreen'),
                                    tooltip: i18n(_fullscreen ? 'exit_fullscreen' : 'live_play_fullscreen'),
                                    color: OnVideoColors.foreground,
                                    onPressed: () => unawaited(_toggleFullscreen()),
                                    icon: Icon(_fullscreen ? AppIcons.exitFullscreen : AppIcons.fullscreen),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
