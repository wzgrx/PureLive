part of 'multiview_page.dart';

extension _MultiviewPageLayouts on _MultiviewPageState {
  Widget _normal(BuildContext context) {
    final landscape = _arrangement == _Arrangement.landscape;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: landscape ? 0 : null,
        title: landscape
            ? Row(
                children: [
                  Text(i18n('multiview_title')),
                  const SizedBox(width: 16),
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          LayoutSegments(controller: _controller, onChanged: _setLayout),
                          const SizedBox(width: 8 - toolbarToggleInset),
                          ToolbarToggles(
                            controller: _controller,
                            onDanmakuSettings: _toggleDanmakuSettings,
                            onOverlaySettings: () => unawaited(_showOverlayControls()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : Text(i18n('multiview_title')),
        actions: [
          _chromeOptions(),
          if (!_mobile)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onSecondaryTap: () => unawaited(_chooseProjection()),
              child: ToolbarToggle(
                key: const ValueKey('multiview-projection'),
                tooltip: i18n('projection_title'),
                on: _projectionDisplay != null,
                onPressed: () => unawaited(_toggleProjection()),
                child: const Icon(AppIcons.newWindow, size: 22),
              ),
            ),
          ToolbarToggle(
            key: const ValueKey('multiview-mix-audio'),
            tooltip: i18n('multiview_mix_audio'),
            on: _controller.mixAudio,
            onPressed: () => unawaited(_controller.setMixAudio(enabled: !_controller.mixAudio)),
            child: const Icon(AppIcons.mixAudio, size: 22),
          ),
          IconButton(
            key: const ValueKey('multiview-immersive'),
            tooltip: '${i18n('multiview_immersive')}${_mobile ? '' : ' (I)'}',
            icon: const Icon(AppIcons.immersive),
            onPressed: () => unawaited(_setMode(_DisplayMode.immersive)),
          ),
          IconButton(
            key: const ValueKey('multiview-fullscreen'),
            tooltip: '${i18n('multiview_fullscreen')}${_mobile ? '' : ' (F / F11)'}',
            icon: const Icon(AppIcons.gridFullscreen),
            onPressed: () => unawaited(_setMode(_DisplayMode.fullscreen)),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) => switch (_arrangement) {
            _Arrangement.portrait => _portraitBody(box),
            _Arrangement.landscape => _landscapeBody(box),
            _Arrangement.wide => _wideBody(),
          },
        ),
      ),
    );
  }

  /// The layouts and the switches on a row of their own (portrait, wide).
  /// The switches' 48-point targets fill the row's height and reach into
  /// the padding beside them: the circles stay where they were.
  Widget _toolbar({required bool icons}) => Padding(
    key: const ValueKey('multiview-toolbar'),
    padding: EdgeInsets.fromLTRB(icons ? 16 : 12, 4, (icons ? 16 : 8) - toolbarToggleInset, 4),
    child: Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: LayoutSegments(
                  controller: _controller,
                  icons: icons,
                  // Narrow phones and 1+3's fourth switch: narrower segments
                  // before smaller words.
                  dense: !icons && box.maxWidth < LayoutSegments.width,
                  onChanged: _setLayout,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8 - toolbarToggleInset),
        ToolbarToggles(
          controller: _controller,
          onDanmakuSettings: _toggleDanmakuSettings,
          onOverlaySettings: () => unawaited(_showOverlayControls()),
        ),
      ],
    ),
  );

  /// c2: the 16:9 cells above, as tall as the width wants (at most half the
  /// page), the selected cell's controls and the picker below.
  Widget _portraitBody(BoxConstraints box) {
    final natural = WallGeometry.of(
      _controller.overlayConfig.enabled ? MultiviewLayout.single : _controller.layout,
      width: box.maxWidth,
    ).size.height;
    final height = math.min(natural, box.maxHeight * 0.5);
    return Column(
      children: [
        _toolbar(icons: false),
        if (_controller.savedRooms.isNotEmpty) _restoreBar(),
        SizedBox(height: height, child: _wall()),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: _controlsAndPicker()),
              if (_overlay == _Overlay.danmaku)
                Positioned.fill(
                  child: _danmakuPanel(
                    dragToClose: true,
                    radius: const BorderRadius.vertical(top: Radius.circular(16)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// c3: a landscape phone: the cells as tall as the page, the rest of the
  /// width for the column (the controls, or the picker while picking).
  Widget _landscapeBody(BoxConstraints box) {
    final restore = _controller.savedRooms.isNotEmpty;
    var wallWidth = box.maxWidth;
    if (!_folded) {
      final geometry = WallGeometry.of(
        _controller.overlayConfig.enabled ? MultiviewLayout.single : _controller.layout,
        fillAvailable: _controller.fillAvailable,
        width: box.maxWidth - _minColumnWidth,
        height: box.maxHeight - (restore ? 52 : 0),
      );
      final column = (box.maxWidth - geometry.contentWidth - 6).clamp(_minColumnWidth, _columnWidth);
      wallWidth = box.maxWidth - column;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: wallWidth,
          child: Column(
            children: [
              if (restore) _restoreBar(),
              Expanded(child: _wallWithHandle()),
            ],
          ),
        ),
        if (!_folded) Expanded(child: _column(wide: false)),
      ],
    );
  }

  /// c3: tablets and desktops alike: the toolbar, the cells, and a 360-point
  /// column with the controls above the picker.
  Widget _wideBody() => Column(
    children: [
      _toolbar(icons: true),
      if (_controller.savedRooms.isNotEmpty) _restoreBar(),
      Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _wallWithHandle(gap: 4)),
            if (!_folded) SizedBox(width: _columnWidth, child: _column(wide: true)),
          ],
        ),
      ),
    ],
  );

  Widget _wall({double gap = 3, Rect? avoid}) => MultiviewLevelGestures(
    controller: _controller,
    selectedIndex: _selectedIndex,
    enabled: _mobile && MediaQuery.orientationOf(context) == Orientation.landscape && _overlay == _Overlay.none,
    child: MultiviewWall(
      fillAvailable: _controller.fillAvailable,
      overlayProjection: _controller.overlayProjection,
      visibilityToken: _controller.presentationRevision,
      overlayMainFooter: _controller.overlayProjection != null && _mode != _DisplayMode.normal && _barVisible
          ? _mainControlBar(_controller.overlayProjection!.mainIndex)
          : null,
      layout: _controller.layout,
      count: _controller.cells.length,
      focused: _controller.focusedIndex,
      gap: gap,
      padding: gap,
      avoid: avoid,
      onAddCell: _controller.canAddCell ? _controller.addCell : null,
      onOffscreen: _setOffscreen,
      cellBuilder: _cell,
    ),
  );

  /// The wall with the column's fold handle on its right edge (22).
  Widget _wallWithHandle({double gap = 3}) => Stack(
    children: [
      Positioned.fill(child: _wall(gap: gap)),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: _FoldHandle(folded: _folded, onTap: () => _mutate(() => _folded = !_folded)),
      ),
    ],
  );

  /// Immersive (the status bar stays) and fullscreen (no system bars): the
  /// cells alone on black, the exit and mute buttons in the top-left corner
  /// (c12), and a panel on the right (landscape) or at the bottom (portrait)
  /// for a long-pressed cell, the picker or the danmaku settings (c13).
  bool get _bareChromeVisible {
    if (_barVisible) return true;
    if (_controller.layout != MultiviewLayout.focus && !_controller.overlayConfig.enabled) {
      return !_autoHideControls || !_controller.cells.any((cell) => cell.playing);
    }
    final index = _controller.overlayProjection?.mainIndex ?? _controller.focusedIndex;
    final cells = _controller.cells;
    // Empty, failed and opening main cells keep an immediate exit route.
    return index < 0 || index >= cells.length || !cells[index].playing;
  }

  Widget _bare(BuildContext context, Size size) {
    final fullscreen = _mode == _DisplayMode.fullscreen;
    final padding = MediaQuery.paddingOf(context);
    final cells = _controller.cells;
    final room = cells.isEmpty ? null : cells[_selectedIndex].room;
    final canRecord = room != null && (ref.watch(recordingProvider)?.available ?? false);
    final corner = watchSetting(ref, Settings.multiviewControlsCorner);
    final right = corner.endsWith('Right');
    final bottom = corner.startsWith('bottom');
    const button = kMinInteractiveDimension;
    final width = button * (canRecord ? 5 : 4) + 8 * (canRecord ? 4 : 3);
    final left = right ? math.max(padding.left + 12, size.width - padding.right - 12 - width) : padding.left + 12;
    final top = bottom ? math.max(padding.top + 12, size.height - padding.bottom - 12 - button) : padding.top + 12;
    final exit = Rect.fromLTWH(left, top, button, button);
    final mute = exit.shift(const Offset(button + 8, 0));
    final mix = mute.shift(const Offset(button + 8, 0));
    final edit = mix.shift(const Offset(button + 8, 0));
    final record = edit.shift(const Offset(button + 8, 0));
    final controls = exit.expandToInclude(canRecord ? record : edit);
    final wall = fullscreen
        ? MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            removeLeft: true,
            removeRight: true,
            child: _wall(avoid: controls),
          )
        : SafeArea(child: _wall(avoid: controls.shift(Offset(-padding.left, -padding.top))));
    return Theme(
      data: LiveTheme.forcedDarkOverlay(context),
      child: Scaffold(
        backgroundColor: OnVideoColors.ground,
        body: Listener(
          onPointerDown: (event) => _onChromePointer(event.pointer, down: true),
          onPointerUp: (event) => _onChromePointer(event.pointer, down: false),
          onPointerCancel: (event) => _onChromePointer(event.pointer, down: false),
          child: MouseRegion(
            onHover: (event) {
              _keyboardChromeFocus = false;
              _pointerOverChrome = _bareChromeVisible && controls.contains(event.localPosition);
              if (!_barVisible) {
                _setChromeVisible(true);
              } else {
                _armChromeTimer();
              }
            },
            onExit: (_) {
              _pointerOverChrome = false;
              _armChromeTimer();
            },
            child: Stack(
              children: [
                Positioned.fill(child: wall),
                if (_bareChromeVisible) ...[
                  Positioned.fromRect(
                    rect: exit,
                    child: _ExitButton(
                      key: ValueKey(fullscreen ? 'multiview-fullscreen-exit' : 'multiview-immersive-exit'),
                      icon: fullscreen ? AppIcons.gridExitFullscreen : AppIcons.exitImmersive,
                      tooltip: i18n(fullscreen ? 'multiview_fullscreen_exit' : 'multiview_immersive_exit'),
                      onTap: () => unawaited(_setMode(_DisplayMode.normal)),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: mute,
                    child: Semantics(
                      button: true,
                      toggled: _controller.allMuted,
                      child: _ExitButton(
                        key: const ValueKey('multiview-bare-mute-all'),
                        icon: _controller.allMuted ? AppIcons.mutedAll : AppIcons.muteAll,
                        tooltip: i18n(_controller.allMuted ? 'multiview_unmute_all' : 'multiview_mute_all'),
                        onTap: _controller.toggleMuteAll,
                      ),
                    ),
                  ),
                  Positioned.fromRect(
                    rect: mix,
                    child: Semantics(
                      button: true,
                      toggled: _controller.mixAudio,
                      child: _ExitButton(
                        key: const ValueKey('multiview-bare-mix-audio'),
                        icon: AppIcons.mixAudio,
                        tooltip: i18n('multiview_mix_audio'),
                        onTap: () => unawaited(_controller.setMixAudio(enabled: !_controller.mixAudio)),
                      ),
                    ),
                  ),
                ],
                if (_bareChromeVisible) ...[
                  Positioned.fromRect(
                    rect: edit,
                    child: _ExitButton(
                      key: const ValueKey('multiview-bare-cell-controls'),
                      icon: AppIcons.settingsVideo,
                      tooltip: i18n('multiview_cell_options'),
                      onTap: () => _mutate(() => _overlay = _Overlay.cell),
                    ),
                  ),
                  if (canRecord)
                    Positioned.fromRect(
                      rect: record,
                      child: RecordButton(
                        key: const ValueKey('multiview-bare-record'),
                        room: room,
                        latest: () {
                          final current = _controller.cells;
                          final selected = _selectedIndex;
                          return selected >= 0 && selected < current.length ? current[selected].room ?? room : room;
                        },
                        onVideo: true,
                        enabled: !room.isRecord,
                      ),
                    ),
                ],
                if (_overlay != _Overlay.none) _overlayPanel(size),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cell(int index, {required bool large, required double nameInset}) {
    final cells = _controller.cells;
    final cell = cells[index];
    final focusLayout = _controller.layout == MultiviewLayout.focus || _controller.overlayConfig.enabled;
    final bar = large && focusLayout && _mode != _DisplayMode.normal && _barVisible;
    return MultiviewCellView(
      key: _cellKeys.putIfAbsent(cell.id, () => GlobalKey(debugLabel: 'multiview_cell_${cell.id}')),
      cell: cell,
      mirrored: watchSetting(ref, Settings.videoMirror),
      position: index + 1,
      audible: _controller.isCellAudible(index),
      mixAudio: _controller.mixAudio,
      pickTarget: _pickerVisible && index == _targetIndex && cell.assignable,
      saver: !_controller.overlayConfig.enabled && focusLayout && _controller.smallCellsLowQuality && !large,
      showVideo: !_exiting,
      // N01.2 c4 (D-035): "屏幕常亮" as in the room (3.x's cells always kept
      // the screen on).
      keepScreenOn: watchSetting(ref, Settings.enableScreenKeepOn),
      nameInset: nameInset,
      showCornerMarks: !large || _mode == _DisplayMode.normal || _bareChromeVisible,
      onTap: () => _onCellTap(index),
      onLongPress: cell.stage == CellStage.empty ? null : () => _onCellLongPress(index),
      onRetry: () => unawaited(_controller.retry(index)),
      onPlayCarousel: () => unawaited(_controller.playCarousel(index)),
      danmaku: MultiviewCellDanmaku(controller: _controller, index: index),
      fit: videoFits[_controller.fitIndexFor(index)],
      footer: bar && !_controller.overlayConfig.enabled ? _mainControlBar(index) : null,
    );
  }

  Widget _mainControlBar(int index) {
    final cells = _controller.cells;
    if (index < 0 || index >= cells.length) return const SizedBox.shrink();
    final cell = cells[index];
    return MouseRegion(
      onEnter: (_) {
        _pointerOverFocusControls = true;
        _armChromeTimer();
      },
      onExit: (_) {
        _pointerOverFocusControls = false;
        _armChromeTimer();
      },
      child: FocusControlBar(
        controller: _controller,
        index: index,
        fullscreen: _mode == _DisplayMode.fullscreen,
        onMenu: _onChromeMenu,
        onDanmakuSettings: () => _mutate(() => _overlay = _Overlay.danmaku),
        onVolume: () => _mutate(() {
          _selectedId = cell.id;
          _overlay = _Overlay.cell;
        }),
        onFullscreen: () =>
            unawaited(_setMode(_mode == _DisplayMode.fullscreen ? _DisplayMode.normal : _DisplayMode.fullscreen)),
      ),
    );
  }
}

/// The handle on the column's edge that folds it away and back (22, as
/// U.2d's chat column). It answers taps 48 wide (A04.1, docs/specs/UI.md
/// §5.4): the clear part reaches over the wall's edge, the tab and its
/// ripple stay 22.
class _FoldHandle extends StatelessWidget {
  const new({required this.folded, required this.onTap});

  final bool folded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: i18n(folded ? 'multiview_unfold_column' : 'multiview_fold_column'),
      child: Semantics(
        button: true,
        onTap: onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onTap,
          child: SizedBox(
            width: kMinInteractiveDimension,
            height: 56,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ExcludeSemantics(
                child: Material(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: const BorderRadiusDirectional.horizontal(start: Radius.circular(8))
                      .resolve(Directionality.of(context)),
                  child: InkWell(
                    key: const ValueKey('multiview-fold'),
                    onTap: onTap,
                    child: SizedBox(
                      width: 22,
                      height: 56,
                      child: Icon(
                        folded ? AppIcons.unfoldLeft : AppIcons.foldRight,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The round button that leaves the immersive and fullscreen modes: the same
/// place and look in both (c12).
class _ExitButton extends StatelessWidget {
  const new({required this.icon, required this.tooltip, required this.onTap, super.key});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: OnVideoColors.scrim,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: kMinInteractiveDimension,
          child: Icon(icon, size: 22, color: OnVideoColors.foreground),
        ),
      ),
    ),
  );
}
