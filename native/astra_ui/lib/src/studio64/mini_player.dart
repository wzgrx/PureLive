part of 'framework.dart';

extension _MiniFeed on _Frame {
  Widget miniFeed(BuildContext ctx, Widget feed, {bool board = false}) =>
      LayoutBuilder(builder: (context, bounds) {
        for (final entry in _pipFlags.entries) {
          final key = 'setting.pip_${entry.key}';
          final enabled = values[entry.value] ?? readSetting64(key, true);
          values[entry.value] = enabled;
          if (enabled != readSetting64(key, true)) writeSetting64(key, enabled);
        }
        dan = _pipDan;
        final state = _pipState;
        final audio = state == 'audio', docked = state == 'docked';
        final ratio = switch (_pipAspect) {
          '9:16' => 9 / 16,
          '1:1' => 1.0,
          _ => 16 / 9,
        };
        // The feed already excludes the header, filters and navigation.
        // On short landscapes keep the strip beside the player instead.
        final w = bounds.maxWidth, h = bounds.maxHeight;
        final side = h < 400 && w >= 600;
        final top = side ? 12.0 : 50.0;
        final bottom = board && !b.wide && !side ? 80.0 : 12.0;
        final available = h - top - bottom;
        if (available < 64 || w < 176) {
          return Stack(children: [
            Positioned.fill(child: feed),
            Align(
              alignment: Alignment.bottomRight,
              child: IconButton.filled(
                tooltip: '返回直播间',
                onPressed: _pipReturn,
                icon: const Icon(AstraIcons.full),
              ),
            ),
          ]);
        }
        final maxWidth = math.min(
          math.min(560.0, w - (side ? 224 : 24)),
          available * ratio,
        );
        final minWidth = math.min(maxWidth, 188.0);
        final preferred = board
            ? (w * .62).clamp(248.0, 394.0)
            : b.wide ? 360.0 : b.width * .56;
        final rawWidth = (values['pipWidth'] as num?)?.toDouble() ??
            (readSetting64('setting.pip_width_scale') as num?)?.toDouble();
        final double? normalizedWidth = rawWidth == null
            ? null
            : rawWidth > 1.0
            ? ((rawWidth - 188.0) / 372.0).clamp(0.0, 1.0)
            : rawWidth.clamp(0.0, 1.0);
        if (rawWidth != null && rawWidth > 1.0 && normalizedWidth != null) {
          values['pipWidth'] = normalizedWidth;
          writeSetting64('setting.pip_width_scale', normalizedWidth);
        }
        final videoWidth = normalizedWidth != null
            ? minWidth + normalizedWidth * (maxWidth - minWidth)
            : preferred.clamp(minWidth, maxWidth);
        final width = docked ? 46.0 : audio ? math.min(264.0, w - 24) : videoWidth;
        final height = docked ? math.min(112.0, available) : audio ? 62.0 : width / ratio;
        final right = w - width - 12;
        final low = math.max(top, h - height - bottom);
        final leftHand = (values['corner'] ?? (widget.hand ? 1 : 0)) == 1;
        final wanted = values['float'] as Offset? ??
            Offset(leftHand ? 12 : right, low);
        final left = wanted.dx + (docked ? videoWidth : width) / 2 < w / 2;
        final pos = Offset(
          docked ? (left ? 0 : w - width) : wanted.dx.clamp(12.0, right),
          wanted.dy.clamp(top, low),
        );
        void resize(double delta) => update(() {
          final next = (width + delta).clamp(minWidth, maxWidth);
          if (maxWidth == minWidth) return;
          // The appearance drawer's slider only accepts normalized values.
          final scale = (next - minWidth) / (maxWidth - minWidth);
          values['pipWidth'] = scale;
          writeSetting64('setting.pip_width_scale', scale);
          values['float'] = Offset(
            math.min(pos.dx, w - next - 12),
            math.min(pos.dy, h - next / ratio - bottom),
          );
        });

        final opacity = (readSetting64('setting.pip_opacity', 1.0) as num).toDouble();
        final stripWidth = side
            ? math.min(300.0, math.max(pos.dx, w - pos.dx - width) - 22)
            : math.min(w - 24, 970.0);
        final stripRight = side && pos.dx < w - pos.dx - width;
        return Stack(fit: StackFit.expand, children: [
          if (side)
            feed
          else
            Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(width: stripWidth, height: 36, child: _pipStrip()),
                ),
              ),
              Expanded(child: feed),
            ]),
          if (side)
            Positioned(
              left: stripRight ? w - stripWidth - 12 : 12,
              top: h - 48,
              width: stripWidth,
              height: 36,
              child: _pipStrip(),
            ),
          Positioned(
            left: pos.dx, top: pos.dy, width: width, height: height,
            child: Opacity(
              opacity: (opacity > 1 ? opacity / 100 : opacity).clamp(.45, 1.0),
              child: Material(
                key: const ValueKey('feed-pip'),
                color: docked ? Colors.transparent : Colors.black,
                elevation: docked ? 0 : 8,
                shadowColor: const Color(0x70060910),
                shape: SurfaceScale64.squircle(audio ? 31 : 16,
                  side: const BorderSide(color: Colors.white24, width: .8)),
                clipBehavior: Clip.antiAlias,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) => update(() {
                    values['float'] = Offset(
                      docked ? wanted.dx : (pos.dx + d.delta.dx).clamp(12.0, right),
                      (pos.dy + d.delta.dy).clamp(top, low),
                    );
                  }),
                  onPanEnd: board && !docked && values['snap'] != false
                      ? (_) => update(() {
                          final end = values['float'] as Offset? ?? pos;
                          values['float'] = Offset(
                            end.dx + width / 2 < w / 2 ? 12 : right, end.dy);
                        })
                      : null,
                  onTap: switch (state) {
                    'clean' || 'docked' || 'paused' => _pipRestore,
                    'normal' => _pipReturn,
                    _ => null,
                  },
                  child: _pipScene(
                    state, left, width, height,
                    _pipResize(ratio, resize, () => resize(preferred - width)),
                  ),
                ),
              ),
            ),
          ),
        ]);
      });

  Widget _pipResize(double ratio, ValueChanged<double> resize, VoidCallback reset) =>
      Semantics(
        label: '调整小窗大小',
        onIncrease: () => resize(24),
        onDecrease: () => resize(-24),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeDownRight,
          child: GestureDetector(
            key: const ValueKey('feed-pip-resize'),
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => resize(d.delta.dx.abs() >= d.delta.dy.abs()
                ? d.delta.dx : d.delta.dy * ratio),
            onDoubleTap: reset,
            child: const SizedBox.square(
              dimension: 44,
              child: Icon(Icons.south_east_rounded, size: 18, color: Colors.white),
            ),
          ),
        ),
      );

  Widget _pipControls(double width, double height, Widget resize) {
    final mode = _pipMode;
    final comments = _pipDan;
    final compact = height < 150 || width < 240;
    final row = compact ? 32.0 : 44.0;
    return Stack(children: [
      const Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Colors.black87, Colors.transparent, Colors.black87],
              stops: [0, .46, 1],
            ),
          ),
        ),
      ),
      Positioned(
        left: 0, right: 0, top: 0, height: row,
        child: Row(children: [
          _pipButton(AstraIcons.full, '返回直播间', _pipReturn),
          Icon(Icons.circle, size: 7, color: tokens64.liveDot),
          const SizedBox(width: 5),
          Expanded(child: txt(_stories[currentRoom ?? 0].$3,
              color: Colors.white, bold: true, size: compact ? 11 : 13)),
          if (mode != 'inApp')
            Tooltip(
              message: mode == 'systemPip' ? '系统 PiP' : '置顶',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: ShapeDecoration(
                  color: const Color(0x88000000),
                  shape: SurfaceScale64.squircle(6),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(mode == 'systemPip'
                      ? Icons.picture_in_picture_alt_rounded : Icons.push_pin_rounded,
                      size: 13, color: Colors.white),
                  if (!compact) ...[
                    const SizedBox(width: 3),
                    txt(mode == 'systemPip' ? 'PiP' : '置顶', size: 10, bold: true, color: Colors.white),
                  ],
                ]),
              ),
            ),
          _pipButton(Icons.close_rounded, '关闭小窗', _pipClose),
        ]),
      ),
      Positioned(
        left: 0, right: 0, bottom: 0, height: row,
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _pipMute(),
          _pipButton(Icons.pause_rounded, '暂停', () => _pipSelect('paused')),
          _pipButton(comments ? AstraIcons.danActive : AstraIcons.dan,
              comments ? '关闭小窗弹幕' : '开启小窗弹幕', () {
            _pipToggle('danmaku', !comments);
            if (_isLiveMini) fire('dan');
          }),
          if (mode != 'systemPip') resize,
        ]),
      ),
    ]);
  }
}
