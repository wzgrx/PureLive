part of 'multiview_page.dart';

extension _MultiviewPagePanels on _MultiviewPageState {
  Future<void> _chooseProjectionDisplay() async {
    final displays = <DesktopDisplayGeometry>[];
    try {
      displays.addAll(ref.read(projectionDisplaysProvider)());
    } on Object {
      AppNavigator.toast(i18n('projection_failed'));
      return;
    }
    final selection = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(i18n('projection_title')),
        children: [
          Padding(padding: const EdgeInsets.all(16), child: Text(i18n('projection_hint'))),
          SimpleDialogOption(onPressed: () => Navigator.pop(context, 'off'), child: Text(i18n('projection_off'))),
          SimpleDialogOption(
            key: const ValueKey('projection-current'),
            onPressed: () => Navigator.pop(context, ''),
            child: Text(i18n('projection_current')),
          ),
          for (var i = 0; i < displays.length; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, displays[i].persistenceKey),
              child: Text(i18n('projection_display', args: {'index': '${i + 1}', 'name': displays[i].name})),
            ),
        ],
      ),
    );
    if (!mounted || selection == null) return;
    if (selection != 'off') {
      await ref.read(storeProvider).settings.set(Settings.multiviewProjectionDisplay, selection);
    }
    if (mounted) await _applyProjection(selection);
  }

  Future<void> _showOverlayControls() async {
    _onChromeMenu(true);
    try {
      await showMultiviewOverlayControls(
        context,
        _controller,
        onPick: (index) async {
          if (!mounted || index < 0 || index >= _controller.cells.length) return;
          _mutate(() {
            _selectedId = _controller.cells[index].id;
            _overlay = _Overlay.picker;
          });
          _openPicker(index);
        },
      );
    } finally {
      _onChromeMenu(false);
    }
  }

  Widget _chromeOptions() {
    final hide = watchSetting(ref, Settings.multiviewAutoHideControls);
    final corner = watchSetting(ref, Settings.multiviewControlsCorner);
    return PopupMenuButton<String>(
      key: const ValueKey('multiview-chrome-options'),
      tooltip: i18n('multiview_chrome_options'),
      icon: const Icon(AppIcons.settingsVideo),
      onSelected: (value) async {
        final settings = ref.read(storeProvider).settings;
        if (value == 'autoHide') {
          await settings.set(Settings.multiviewAutoHideControls, !hide);
        } else {
          await settings.set(Settings.multiviewControlsCorner, value);
        }
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          key: const ValueKey('multiview-chrome-auto-hide'),
          value: 'autoHide',
          checked: hide,
          child: Text(i18n('multiview_chrome_auto_hide'), maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        const PopupMenuDivider(),
        for (final value in const ['topLeft', 'topRight', 'bottomLeft', 'bottomRight'])
          CheckedPopupMenuItem(
            key: ValueKey('multiview-chrome-$value'),
            value: value,
            checked: corner == value,
            child: Text(i18n('multiview_chrome_$value')),
          ),
      ],
    );
  }

  /// The right column: the danmaku settings while open; else the controls
  /// and the picker (wide), or one of them (a landscape phone).
  Widget _column({required bool wide}) {
    final scheme = Theme.of(context).colorScheme;
    final Widget child;
    if (_overlay == _Overlay.danmaku) {
      child = _danmakuPanel();
    } else if (wide) {
      child = _controlsAndPicker(compact: true);
    } else if (_columnPicker || !_hasSelection) {
      child = RoomPicker(
        keyPrefix: 'multiview',
        shownIn: _shownIn,
        onPicked: _pick,
        header: _pickerHeader(onClose: _hasSelection ? () => _mutate(() => _columnPicker = false) : null),
      );
    } else {
      child = SingleChildScrollView(child: _controls(compact: true));
    }
    return DecoratedBox(
      key: const ValueKey('multiview-column'),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: BorderDirectional(start: BorderSide(color: scheme.outlineVariant)),
      ),
      child: child,
    );
  }

  Widget _controlsAndPicker({bool compact = false, bool scrollControls = false}) => LayoutBuilder(
    builder: (context, constraints) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hasSelection) ...[
          if (scrollControls)
            // Leave room for direct selection in short windows or large
            // text. Both regions retain their own scrolling controls.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
              child: SingleChildScrollView(child: _controls(compact: compact)),
            )
          else
            _controls(compact: compact),
          const Divider(height: 1),
        ],
        Expanded(
          child: RoomPicker(keyPrefix: 'multiview', shownIn: _shownIn, onPicked: _pick, header: _pickerHeader()),
        ),
      ],
    ),
  );

  Widget _controls({required bool compact}) {
    final cells = _controller.cells;
    final index = _selectedIndex;
    if (index < 0 || index >= cells.length) return const SizedBox.shrink();
    return MultiviewCellControls(
      key: ValueKey('multiview-controls-${cells[index].id}'),
      controller: _controller,
      index: index,
      compact: compact,
      onChangeRoom: () => _openPicker(index),
      onEnterRoom: (room) => unawaited(_openLiveRoom(room)),
    );
  }

  (String, String?) _pickerTitle() {
    final cells = _controller.cells;
    final target = _targetIndex.clamp(0, cells.length - 1);
    final room = cells[target].room;
    if (cells[target].stage == CellStage.empty || room == null) {
      return (i18n('multiview_pick_title', args: {'index': '${target + 1}'}), i18n('multiview_pick_hint'));
    }
    return (
      i18n('multiview_replace_title', args: {'index': '${target + 1}'}),
      i18n('multiview_replace_hint', args: {'name': room.displayNick(platformName(room.platform))}),
    );
  }

  Widget _pickerHeader({VoidCallback? onClose}) {
    final (title, hint) = _pickerTitle();
    return PickerHeader(title: title, hint: onClose == null ? hint : null, onClose: onClose);
  }

  Widget _danmakuPanel({bool dragToClose = false, BorderRadiusGeometry? radius, bool onVideoOverlay = false}) =>
      RoomSidePanel(
        key: const ValueKey('multiview-danmaku-panel'),
        title: i18n('danmaku_settings'),
        subtitle: i18n('multiview_danmaku_panel_hint'),
        dragToClose: dragToClose,
        borderRadius: radius,
        onVideoOverlay: onVideoOverlay,
        onClose: _closeOverlay,
        child: const DanmakuSettingsContent(),
      );

  Widget _restoreBar() {
    final count = _controller.savedRooms.whereType<LiveRoom>().length;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Material(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 4, 0),
          child: Row(
            children: [
              Icon(AppIcons.restoreLast, size: 18, color: scheme.onSecondaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  i18n('multiview_restore_hint', args: {'count': '$count'}),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSecondaryContainer),
                ),
              ),
              TextButton(onPressed: _controller.dismissSaved, child: Text(i18n('multiview_restore_dismiss'))),
              TextButton(
                key: const ValueKey('multiview-restore'),
                onPressed: () => unawaited(_controller.restoreLast()),
                child: Text(i18n('multiview_restore')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _overlayPanel(Size size) {
    final side = size.width > size.height;
    final radius = _panelRadius(side: side);
    void close() => _closeOverlay();
    final panel = switch (_overlay) {
      _Overlay.danmaku => _danmakuPanel(dragToClose: !side, radius: radius, onVideoOverlay: true),
      _Overlay.cell => RoomSidePanel(
        key: const ValueKey('multiview-cell-panel'),
        title: i18n('multiview_cell_number', args: {'index': '${_selectedIndex + 1}'}),
        dragToClose: !side,
        borderRadius: radius,
        onVideoOverlay: true,
        onClose: close,
        child: _cellPickerVisible
            ? _controlsAndPicker(compact: true, scrollControls: true)
            : SingleChildScrollView(child: _controls(compact: true)),
      ),
      _Overlay.picker || _Overlay.none => RoomSidePanel(
        key: const ValueKey('multiview-picker-panel'),
        title: _pickerTitle().$1,
        dragToClose: !side,
        borderRadius: radius,
        onVideoOverlay: true,
        onClose: close,
        child: RoomPicker(keyPrefix: 'multiview', shownIn: _shownIn, onPicked: _pick),
      ),
    };
    final scrim = GestureDetector(
      key: const ValueKey('multiview-panel-dismiss'),
      behavior: HitTestBehavior.opaque,
      onTap: close,
      child: Semantics(
        button: true,
        label: i18n('close'),
        child: const ColoredBox(color: AppScrims.modal),
      ),
    );
    if (side) {
      final width = math.min(_columnWidth, size.width / 2);
      return Positioned.fill(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(left: 0, top: 0, bottom: 0, right: width, child: scrim),
            Positioned(top: 0, bottom: 0, right: 0, width: width, child: panel),
          ],
        ),
      );
    }
    final height = _overlay == _Overlay.cell && !_cellPickerVisible
        ? math.min<double>(320, size.height * 0.6)
        : size.height * 0.55;
    return Positioned.fill(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(left: 0, top: 0, right: 0, bottom: height, child: scrim),
          Positioned(left: 0, right: 0, bottom: 0, height: height, child: panel),
        ],
      ),
    );
  }
}

BorderRadiusGeometry _panelRadius({required bool side}) => side ? AppRadii.panelSideDirectional : AppRadii.panelTop;
