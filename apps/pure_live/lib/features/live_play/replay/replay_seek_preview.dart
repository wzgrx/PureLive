import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/replay/replay_scrub.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/archive/archive_time.dart';

/// The same bounded thumbnail/time card for picture drags and slider previews.
class ReplaySeekPreview extends StatelessWidget {
  /// Missing snapshots and short picture areas keep the target time only.
  const new({required this.preview, this.maxHeight = 128, super.key});

  /// Uncommitted clock and optional actual indexed frame.
  final ReplayScrubPreview preview;

  /// Budget supplied by the picture's local constraints, never screen size.
  final double maxHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = math.min(220, box.maxWidth).toDouble();
      if (width <= 8) return const SizedBox.shrink();
      final clock = vodTime(preview.target);
      final delta = preview.target - preview.origin;
      final change = delta == Duration.zero ? '' : '${delta.isNegative ? '−' : '+'}${vodTime(delta.abs())}';
      final style = context.textStyles.t14.copyWith(color: OnVideoColors.foreground).tabular;
      final text = TextPainter(
        text: TextSpan(text: clock, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final textHeight = text.height;
      text.dispose();
      final frame = preview.frame;
      final imageHeight = frame == null
          ? 0.0
          : math.min((width - 8) * frame.height / frame.width, math.max(0, maxHeight - textHeight - 12).toDouble());
      final inherited = LiveUiScope.of(context);
      return IgnorePointer(
        child: Semantics(
          label: i18n('archive_seek_preview', args: {'position': clock}),
          excludeSemantics: true,
          child: Align(
            child: SizedBox(
              width: width,
              child: DecoratedBox(
                key: const ValueKey('room-replay-seek-preview'),
                decoration: BoxDecoration(color: OnVideoColors.panel, borderRadius: BorderRadius.circular(10)),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (frame != null && imageHeight >= 24)
                        LiveUiScope(
                          config: inherited.copyWith(
                            imageHeaders: (url) =>
                                url == frame.image ? frame.headers : inherited.imageHeaders?.call(url),
                          ),
                          child: LiveNetworkImage(
                            key: ValueKey(frame.image),
                            url: frame.image,
                            placeholder: (_) => const SizedBox.shrink(),
                            error: (_) => const SizedBox.shrink(),
                            imageBuilder: (_, provider) => Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: SizedBox(
                                width: imageHeight * frame.width / frame.height,
                                height: imageHeight,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: StoryboardCell(image: provider, frame: frame),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              clock,
                              key: const ValueKey('archive-preview-clock'),
                              style: style,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (change.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(change, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Paints one offered source rectangle at its real pixel coordinates.
///
/// In particular, a shorter final sheet is never stretched to the nominal full
/// sheet height. A mismatched or unavailable rectangle paints no invented frame.
class StoryboardCell extends StatefulWidget {
  /// The provider remains owned by the existing managed image/cache path.
  const new({required this.image, required this.frame, super.key});

  /// Already managed sprite provider, or an in-memory provider in widget tests.
  final ImageProvider<Object> image;

  /// Offered cell geometry.
  final VodStoryboardFrame frame;

  @override
  State<StoryboardCell> createState() => _StoryboardCellState();
}

class _StoryboardCellState extends State<StoryboardCell> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _info;
  int _epoch = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(StoryboardCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _resolve();
  }

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    if (_stream != null && _listener != null) _stream!.removeListener(_listener!);
    _info?.dispose();
    _info = null;
    final epoch = ++_epoch;
    _stream = stream;
    _listener = ImageStreamListener(
      (info, _) {
        if (!mounted || epoch != _epoch) {
          info.dispose();
          return;
        }
        final old = _info;
        setState(() => _info = info);
        old?.dispose();
      },
      onError: (_, _) {
        if (!mounted || epoch != _epoch) return;
        final old = _info;
        setState(() => _info = null);
        old?.dispose();
      },
    );
    stream.addListener(_listener!);
  }

  @override
  void dispose() {
    _epoch++;
    if (_stream != null && _listener != null) _stream!.removeListener(_listener!);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    key: const ValueKey('archive-storyboard-cell'),
    painter: _SpritePainter(image: _info?.image, frame: widget.frame),
    child: const SizedBox.expand(),
  );
}

class _SpritePainter extends CustomPainter {
  new({required this.image, required this.frame});
  final ui.Image? image;
  final VodStoryboardFrame frame;

  @override
  void paint(Canvas canvas, Size size) {
    final sprite = image;
    if (sprite == null || size.isEmpty) return;
    final source = Rect.fromLTWH(
      (frame.column * frame.width).toDouble(),
      (frame.row * frame.height).toDouble(),
      frame.width.toDouble(),
      frame.height.toDouble(),
    );
    if (source.right > sprite.width || source.bottom > sprite.height) return;
    canvas.drawImageRect(sprite, source, Offset.zero & size, Paint()..filterQuality = FilterQuality.none);
  }

  @override
  bool shouldRepaint(_SpritePainter old) =>
      old.image != image ||
      old.frame.column != frame.column ||
      old.frame.row != frame.row ||
      old.frame.width != frame.width ||
      old.frame.height != frame.height;
}
