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
    final selection = await showAppOptionDialog<String>(
      context: context,
      key: const ValueKey('multiview-projection-dialog'),
      icon: AppIcons.deviceComputer,
      title: i18n('projection_title'),
      message: i18n('projection_hint'),
      selected: _projectionDisplay ?? 'off',
      options: [
        AppDialogOption(
          value: 'off',
          label: i18n('projection_off'),
          leading: const Icon(AppIcons.close, size: AppIconSizes.md),
        ),
        AppDialogOption(
          key: const ValueKey('projection-current'),
          value: '',
          label: i18n('projection_current'),
          leading: const Icon(AppIcons.deviceComputer, size: AppIconSizes.md),
        ),
        for (var i = 0; i < displays.length; i++)
          AppDialogOption(
            value: displays[i].persistenceKey,
            label: i18n('projection_display', args: {'index': '${i + 1}', 'name': displays[i].name}),
            leading: const Icon(AppIcons.castDevice, size: AppIconSizes.md),
          ),
      ],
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
    return AppMenuButton<String>(
      buttonKey: const ValueKey('multiview-chrome-options'),
      tooltip: i18n('multiview_chrome_options'),
      title: i18n('multiview_chrome_options'),
      icon: const Icon(AppIcons.moreVertical),
      selected: corner,
      onSelected: (value) async {
        final settings = ref.read(storeProvider).settings;
        if (value == 'autoHide') {
          await settings.set(Settings.multiviewAutoHideControls, !hide);
        } else {
          await settings.set(Settings.multiviewControlsCorner, value);
        }
      },
      entries: () => [
        AppMenuEntry<String>(
          key: const ValueKey('multiview-chrome-auto-hide'),
          value: 'autoHide',
          label: i18n('multiview_chrome_auto_hide'),
          switchValue: hide,
        ),
        for (final (index, value) in const ['topLeft', 'topRight', 'bottomLeft', 'bottomRight'].indexed)
          AppMenuEntry<String>(
            key: ValueKey('multiview-chrome-$value'),
            value: value,
            label: i18n('multiview_chrome_$value'),
            divider: index == 0,
          ),
      ],
    );
  }

  Widget _multiviewRoomPicker({Widget? header}) => RoomPicker(
    keyPrefix: 'multiview',
    shownIn: _shownIn,
    onPicked: _pick,
    header: header,
    inputBuilder: (context, query, changed) =>
        _MultiviewSearchInput(key: const ValueKey('multiview-picker-search-host'), query: query, onChanged: changed),
    sourcesBuilder: (context, current, sources, select) => Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        for (final source in sources)
          AppChip(
            key: ValueKey('multiview-picker-${source.name}'),
            label: i18n(switch (source) {
              PickerSource.follows => 'favorites_title',
              PickerSource.history => 'history',
              PickerSource.source => 'room_picker_source',
            }),
            selected: current == source,
            onSelected: () => select(source),
          ),
      ],
    ),
  );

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
      child = _multiviewRoomPicker(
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
        Expanded(child: _multiviewRoomPicker(header: _pickerHeader())),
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
    return _MultiviewPickerHeader(title: title, hint: onClose == null ? hint : null, onClose: onClose);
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
        child: const DanmakuSettingsContent(showChatListSettings: false, showPipSettings: false),
      );

  Widget _restoreBar() {
    final count = _controller.savedRooms.whereType<LiveRoom>().length;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Material(
        color: scheme.secondaryContainer,
        borderRadius: AppRadii.md,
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
        child: _multiviewRoomPicker(),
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

/// Responsive MultiView picker header (RM-148): stacks title and hint cleanly
/// on narrow columns (`< 300 px`) so neither truncates prematurely.
class _MultiviewPickerHeader extends StatelessWidget {
  const new({required this.title, required this.hint, this.onClose});

  final String title;
  final String? hint;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 300 && hint != null;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, onClose == null ? 10 : 4, onClose == null ? 16 : 4, 6),
          child: narrow
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            key: const ValueKey('multiview-picker-title'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.emphasis.copyWith(color: tokens.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            hint!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
                          ),
                        ],
                      ),
                    ),
                    if (onClose case final close?)
                      IconButton(
                        key: const ValueKey('multiview-picker-close'),
                        tooltip: i18n('close'),
                        onPressed: close,
                        icon: const Icon(AppIcons.close, size: 22),
                      ),
                  ],
                )
              : Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        key: const ValueKey('multiview-picker-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.emphasis.copyWith(color: tokens.ink),
                      ),
                    ),
                    if (hint case final text?) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (onClose case final close?)
                      IconButton(
                        key: const ValueKey('multiview-picker-close'),
                        tooltip: i18n('close'),
                        onPressed: close,
                        icon: const Icon(AppIcons.close, size: 22),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

/// MultiView search field with unified `12 px` radius and `✕` clear button
/// (RM-148), keeping one stable [TextEditingController] across IME resizes.
class _MultiviewSearchInput extends StatefulWidget {
  const new({required this.query, required this.onChanged, super.key});

  final String query;
  final ValueChanged<String> onChanged;

  @override
  State<_MultiviewSearchInput> createState() => _MultiviewSearchInputState();
}

class _MultiviewSearchInputState extends State<_MultiviewSearchInput> {
  late final TextEditingController _controller = TextEditingController(text: widget.query);

  @override
  void didUpdateWidget(_MultiviewSearchInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.query,
        selection: TextSelection.collapsed(offset: widget.query.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final hasText = widget.query.isNotEmpty;
    return TextField(
      key: const ValueKey('multiview-picker-search'),
      controller: _controller,
      onChanged: widget.onChanged,
      style: theme.textTheme.bodyMedium?.copyWith(fontSize: theme.textTheme.bodyLarge?.fontSize, color: tokens.ink),
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: Icon(AppIcons.search, size: 20, color: tokens.inkSecondary),
        suffixIcon: hasText
            ? IconButton(
                key: const ValueKey('multiview-picker-clear'),
                tooltip: i18n('clear'),
                onPressed: () {
                  _controller.clear();
                  widget.onChanged('');
                },
                icon: Icon(AppIcons.clearQuery, size: 18, color: tokens.inkSecondary),
              )
            : null,
        hintText: i18n('room_picker_filter_hint'),
        filled: true,
        fillColor: tokens.surface2,
        border: OutlineInputBorder(
          borderRadius: AppRadii.input,
          borderSide: BorderSide(color: tokens.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.input,
          borderSide: BorderSide(color: tokens.borderSubtle),
        ),
      ),
    );
  }
}
