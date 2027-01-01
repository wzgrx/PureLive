part of 'remote_receiver_page.dart';

/// The pairing code of [name]: six boxes over one field (U.11c c3).
class _PairingCodeDialog extends StatefulWidget {
  const new({required this.name, required this.action});

  final String name;

  /// The main button: what the code is for (U.1d: the button says what
  /// happens).
  final String action;

  @override
  State<_PairingCodeDialog> createState() => _PairingCodeDialogState();
}

class _PairingCodeDialogState extends State<_PairingCodeDialog> {
  final _code = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const length = RemoteSyncProtocol.pairingCodeLength;
    return AppDialog(
      title: i18n('remote_sync_pairing_code'),
      message: i18n('remote_sync_pairing_code_for', args: {'name': widget.name}),
      autofocus: false,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          Stack(
            children: [
              // Six boxes up to 44 wide, narrower on a narrow dialog.
              ValueListenableBuilder(
                valueListenable: _code,
                builder: (context, value, _) => Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < length; i++)
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 44),
                            child: Container(
                              height: 52,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: AppRadii.input,
                                border: Border.all(
                                  color: i == value.text.length ? colors.primary : colors.outline,
                                  width: i == value.text.length ? 2 : 1,
                                ),
                              ),
                              child: Text(
                                i < value.text.length ? value.text[i] : '',
                                style: context.textStyles.t20.copyWith(fontWeight: FontWeight.w600).tabular,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // The field takes the typing, the paste and the taps; the
              // boxes show it.
              Positioned.fill(
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    key: const ValueKey('remote-sync-code-field'),
                    controller: _code,
                    focusNode: _focus,
                    autofocus: true,
                    showCursor: false,
                    keyboardType: TextInputType.number,
                    maxLength: length,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(counterText: '', border: InputBorder.none),
                    onSubmitted: (value) => Navigator.of(context).pop(value),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        const DialogCancelButton(),
        DialogActionButton(
          key: const ValueKey('remote-sync-code-ok'),
          label: widget.action,
          onPressed: () => Navigator.of(context).pop(_code.text),
        ),
      ],
    );
  }
}

/// The parts of a sync, one tick box each, all ticked to start with (the
/// whole sync, as before; docs/J-设置和数据/J05-设备同步/J05.1-同步前勾选内容):
/// "全选" above them when there are several; the main button needs one
/// ticked. [locked] keeps every box ticked (a 3.x device takes everything).
/// Closes with the ticked parts, or null.
class _SyncPartsDialog extends StatefulWidget {
  const new({
    required this.title,
    required this.rows,
    required this.confirmLabel,
    required this.confirmKey,
    this.message,
    this.always = const {},
    this.locked = false,
    this.note,
  });

  final String title;
  final String? message;
  final List<_PartRow> rows;
  final Set<SyncPart> always;
  final bool locked;
  final String? note;
  final String confirmLabel;
  final Key confirmKey;

  @override
  State<_SyncPartsDialog> createState() => _SyncPartsDialogState();
}

class _SyncPartsDialogState extends State<_SyncPartsDialog> {
  // D08.1 c4: an opt-in part starts unticked (a locked dialog sends all).
  late final Set<SyncPart> _chosen = {
    for (final row in widget.rows)
      if (widget.locked || !row.part.optIn) row.part,
  };

  bool get _all => _chosen.length == widget.rows.length;

  void _set(SyncPart part, bool on) => setState(() => on ? _chosen.add(part) : _chosen.remove(part));

  bool get _withAlways => widget.rows.every((row) => row.part.optIn || _chosen.contains(row.part));

  void _done() => Navigator.of(context).pop(<SyncPart>{..._chosen, if (_withAlways) ...widget.always});

  @override
  Widget build(BuildContext context) {
    final styles = context.textStyles;
    final colors = Theme.of(context).colorScheme;
    final locked = widget.locked;
    final none = _chosen.isEmpty;
    return AppDialog(
      title: widget.title,
      message: widget.message,
      onEnter: none ? null : _done,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SyncPartsPicker(
            options: [for (final row in widget.rows) (part: row.part, label: row.text)],
            selected: _chosen,
            locked: locked,
            allKey: const ValueKey('remote-sync-part-all'),
            itemKey: (part) => ValueKey('remote-sync-part-${part.name}'),
            onToggle: (part) => _set(part, !_chosen.contains(part)),
            onToggleAll: () => setState(() {
              if (_all) {
                _chosen.clear();
              } else {
                _chosen.addAll([for (final row in widget.rows) row.part]);
              }
            }),
          ),
          if (widget.note case final note?) ...[
            const SizedBox(height: 8),
            Text(
              note,
              key: const ValueKey('remote-sync-parts-note'),
              style: styles.t12.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
      actions: [
        DialogCancelButton(onPressed: () => Navigator.of(context).pop()),
        DialogActionButton(key: widget.confirmKey, label: widget.confirmLabel, onPressed: none ? null : _done),
      ],
    );
  }
}

/// Unified LAN receive/incoming preview dialog (#390) defaulting to non-destructive
/// [RestoreMode.merge] (`合并`) with an explicit `合并 / 覆盖` toggle matching [confirmRestore].
class _SyncPreviewDialog extends StatefulWidget {
  const new({
    required this.settings,
    required this.preview,
    required this.title,
    required this.header,
    required this.confirmLabel,
    required this.confirmKey,
    this.message,
    this.cancelLabel,
    this.cancelKey,
    super.key,
  });

  final Map<String, Object?> settings;
  final RestorePreview preview;
  final String title;
  final String? message;
  final List<Widget> header;
  final String confirmLabel;
  final Key confirmKey;
  final String? cancelLabel;
  final Key? cancelKey;

  @override
  State<_SyncPreviewDialog> createState() => _SyncPreviewDialogState();
}

class _SyncPreviewDialogState extends State<_SyncPreviewDialog> {
  RestoreMode _mode = RestoreMode.merge;
  late final bool _splittable = syncPartsSplittable(widget.settings);
  late final Set<SyncPart> _held = _splittable
      ? syncPartsIn(widget.settings).toSet()
      : {
          SyncPart.settings,
          for (final part in widget.preview.parts) ?SyncPart.of(part.kind),
          if (widget.preview.accounts > 0) SyncPart.accounts,
        };
  late final List<SyncPart> _visibleParts = [
    if (widget.preview.settingsInFile > 0 && _held.contains(SyncPart.settings)) SyncPart.settings,
    for (final part in widget.preview.parts)
      if (SyncPart.of(part.kind) case final sync? when _held.contains(sync)) sync,
    if (_held.contains(SyncPart.accounts)) SyncPart.accounts,
  ];
  late final Set<SyncPart> _chosen = {
    for (final part in _visibleParts)
      if (!_splittable || !part.optIn) part,
  };
  late final Set<SyncPart> _always = _held.difference(_visibleParts.toSet());

  bool get _all => _chosen.length == _visibleParts.length;

  bool get _withAlways => _visibleParts.every((part) => part.optIn || _chosen.contains(part));

  void _set(SyncPart part, bool on) => setState(() => on ? _chosen.add(part) : _chosen.remove(part));

  void _done() => Navigator.of(context).pop((parts: <SyncPart>{..._chosen, if (_withAlways) ..._always}, mode: _mode));

  String _rowText(SyncPart part) {
    final preview = widget.preview;
    if (part == SyncPart.settings) {
      return i18n(
        'remote_sync_preview_settings',
        args: {'count': '${preview.settingsInFile}', 'changed': '${preview.settingsChanged}'},
      );
    }
    if (part == SyncPart.accounts) {
      if (preview.accounts > 0) {
        return i18n('backup_preview_accounts', args: {'count': '${preview.accounts}'});
      }
      return _mode == RestoreMode.replace
          ? i18n('remote_sync_preview_accounts_empty')
          : '${i18n(SyncPart.accounts.labelKey)}（${i18n('backup_preview_same')}）';
    }
    final line = preview.parts.where((item) => SyncPart.of(item.kind) == part).firstOrNull;
    return line == null ? i18n(part.labelKey) : restorePartText(line, _mode);
  }

  @override
  Widget build(BuildContext context) {
    final styles = context.textStyles;
    final colors = Theme.of(context).colorScheme;
    final locked = !_splittable;
    final none = _chosen.isEmpty;
    return AppDialog(
      title: widget.title,
      message: widget.message,
      onEnter: none ? null : _done,
      content: Column(
        key: const ValueKey('remote-sync-preview'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ...widget.header,
          Text(i18n('backup_restore_mode'), style: styles.t13SemiBold),
          const SizedBox(height: 4),
          SegmentedButton<RestoreMode>(
            key: const ValueKey('remote-sync-restore-mode'),
            segments: [
              for (final choice in RestoreMode.values) ButtonSegment(value: choice, label: Text(i18n(choice.labelKey))),
            ],
            selected: {_mode},
            showSelectedIcon: false,
            onSelectionChanged: (selection) => setState(() => _mode = selection.single),
          ),
          const SizedBox(height: 4),
          Text(
            i18n(_mode.descriptionKey),
            key: const ValueKey('remote-sync-restore-mode-desc'),
            style: styles.t12.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Text(i18n('remote_sync_preview_title'), style: styles.t14SemiBold),
          const SizedBox(height: 4),
          SyncPartsPicker(
            options: [for (final part in _visibleParts) (part: part, label: _rowText(part))],
            selected: _chosen,
            locked: locked,
            allKey: const ValueKey('remote-sync-part-all'),
            itemKey: (part) => ValueKey('remote-sync-part-${part.name}'),
            onToggle: (part) => _set(part, !_chosen.contains(part)),
            onToggleAll: () => setState(() {
              if (_all) {
                _chosen.clear();
              } else {
                _chosen.addAll(_visibleParts);
              }
            }),
          ),
          if (!_held.contains(SyncPart.accounts))
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 0, 6),
              child: Text(
                i18n('remote_sync_preview_no_accounts'),
                style: styles.t14.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          if (_mode == RestoreMode.replace) ...[
            const SizedBox(height: 8),
            Text(
              i18n('remote_sync_preview_warning'),
              key: const ValueKey('remote-sync-parts-note'),
              style: styles.t12.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
      actions: [
        DialogCancelButton(
          key: widget.cancelKey,
          label: widget.cancelLabel,
          onPressed: () => Navigator.of(context).pop(),
        ),
        DialogActionButton(key: widget.confirmKey, label: widget.confirmLabel, onPressed: none ? null : _done),
      ],
    );
  }
}
