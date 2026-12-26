import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/web_dav/web_dav_client.dart';
import 'package:pure_live/i18n/i18n.dart';

/// Checks a server before it is saved; throws [WebDavFailure].
typedef WebDavCheck = Future<void> Function(WebDavConfig config);

/// Built-in WebDAV provider presets (`坚果云 / Nextcloud / OwnCloud / 自定义`).
enum WebDavPreset {
  /// Jianguoyun personal WebDAV.
  jianguoyun('https://dav.jianguoyun.com/dav/'),

  /// Nextcloud WebDAV endpoint template.
  nextcloud('https://your-server/remote.php/dav/files/username/'),

  /// OwnCloud WebDAV endpoint template.
  owncloud('https://your-server/remote.php/webdav/'),

  /// Custom user-entered endpoint.
  custom('');

  new(this.defaultAddress);

  /// Template WebDAV URL filled when selected.
  final String defaultAddress;

  /// Display label for the preset chip and default server name.
  String get label => switch (this) {
    WebDavPreset.jianguoyun => i18n('webdav_preset_jianguoyun'),
    WebDavPreset.nextcloud => 'Nextcloud',
    WebDavPreset.owncloud => 'OwnCloud',
    WebDavPreset.custom => i18n('webdav_preset_custom'),
  };
}

/// The message for [failure].
String webDavFailureText(Object failure) => switch (failure) {
  WebDavFailure(problem: WebDavProblem.auth) => i18n('webdav_error_auth'),
  WebDavFailure(problem: WebDavProblem.notFound) => i18n('webdav_error_not_found'),
  WebDavFailure(problem: WebDavProblem.network) => i18n('webdav_error_network'),
  WebDavFailure(:final status) => i18n('webdav_error_server', args: {'status': '${status ?? '-'}'}),
  _ => i18n('webdav_load_failed'),
};

/// Adds a server ([existing] null) or edits [existing]; returns the entered
/// server, or null when cancelled. [taken] are the names in use; [check]
/// tests the connection.
Future<WebDavConfig?> showWebDavConfigDialog(
  BuildContext context, {
  required Set<String> taken,
  required WebDavCheck check,
  WebDavConfig? existing,
  WebDavPreset? initialPreset,
}) => showAppDialog<WebDavConfig>(
  context: context,
  builder: (_) => _WebDavConfigDialog(existing: existing, taken: taken, check: check, initialPreset: initialPreset),
);

class _WebDavConfigDialog extends StatefulWidget {
  const new({required this.existing, required this.taken, required this.check, this.initialPreset});

  final WebDavConfig? existing;
  final Set<String> taken;
  final WebDavCheck check;
  final WebDavPreset? initialPreset;

  @override
  State<_WebDavConfigDialog> createState() => _WebDavConfigDialogState();
}

enum _CheckState { idle, running, ok, failed }

class _WebDavConfigDialogState extends State<_WebDavConfigDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _address = TextEditingController(text: widget.existing?.address);
  late final _user = TextEditingController(text: widget.existing?.username);
  late final _password = TextEditingController(text: widget.existing?.password);
  WebDavPreset? _preset;
  bool _showPassword = false;
  _CheckState _check = _CheckState.idle;
  String _checkText = '';

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    if (!_editing && widget.initialPreset != null) {
      _applyPreset(widget.initialPreset!, notify: false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  void _applyPreset(WebDavPreset preset, {bool notify = true}) {
    final presetNames = {for (final p in WebDavPreset.values) p.label};
    final currentName = _name.text.trim();
    if (preset != WebDavPreset.custom && (currentName.isEmpty || presetNames.contains(currentName))) {
      _name.text = preset.label;
    }
    if (preset == WebDavPreset.custom) {
      if (WebDavPreset.values.any((p) => p != WebDavPreset.custom && _address.text.trim() == p.defaultAddress)) {
        _address.clear();
      }
    } else {
      _address.text = preset.defaultAddress;
    }
    if (notify) {
      setState(() {
        _preset = preset;
        _check = _CheckState.idle;
        _checkText = '';
      });
    } else {
      _preset = preset;
    }
  }

  WebDavConfig get _entered => WebDavConfig(
    name: _name.text.trim(),
    address: _address.text.trim(),
    username: _user.text.trim(),
    password: _password.text,
  );

  void _setCheck(_CheckState state, String text) => setState(() {
    _check = state;
    _checkText = text;
  });

  Future<void> _test() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    _setCheck(_CheckState.running, i18n('webdav_checking'));
    try {
      await widget.check(_entered);
      if (mounted) _setCheck(_CheckState.ok, i18n('webdav_check_ok'));
    } on Object catch (error) {
      if (mounted) _setCheck(_CheckState.failed, webDavFailureText(error));
    }
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Navigator.pop(context, _entered);
  }

  InputDecoration _decoration(String label, IconData icon, {Widget? suffix}) =>
      dialogFieldDecoration(context, label: label, suffixIcon: suffix).copyWith(prefixIcon: Icon(icon, size: 20));

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = _editing
        ? i18n('webdav_edit_config', args: {'name': widget.existing!.name})
        : i18n('webdav_add_new_config');
    final checkColor = switch (_check) {
      _CheckState.ok => LiveSemanticColors.success(Theme.of(context).brightness),
      _CheckState.failed => colors.error,
      _ => colors.onSurfaceVariant,
    };
    return AppDialog(
      title: title,
      icon: _editing ? AppIcons.webDavEditConfig : AppIcons.webDavAddConfig,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_editing) ...[
              Text(
                i18n('webdav_preset_label'),
                style: context.textStyles.t12.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                key: const ValueKey('webdav-presets'),
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final preset in WebDavPreset.values)
                    AppChip(
                      key: ValueKey('webdav-preset-${preset.name}'),
                      label: preset.label,
                      selected: _preset == preset,
                      onSelected: () => _applyPreset(preset),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ] else
              const SizedBox(height: AppSpacing.xs),
            TextFormField(
              key: const ValueKey('webdav-name'),
              controller: _name,
              enabled: !_editing,
              decoration: _decoration(i18n('webdav_config_name'), AppIcons.webDavName),
              validator: (value) {
                final name = value?.trim() ?? '';
                if (name.isEmpty) return i18n('webdav_config_name_empty');
                if (!_editing && widget.taken.contains(name)) return i18n('webdav_config_name_exists');
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const ValueKey('webdav-address'),
              controller: _address,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: _decoration(
                i18n('webdav_address'),
                AppIcons.webDavAddress,
              ).copyWith(hintText: 'https://dav.jianguoyun.com/dav/'),
              validator: (value) {
                if (value == null || value.trim().isEmpty) return i18n('webdav_address_empty');
                return WebDavConfig.isValidAddress(value) ? null : i18n('webdav_address_invalid');
              },
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const ValueKey('webdav-user'),
              controller: _user,
              autocorrect: false,
              decoration: _decoration(i18n('webdav_username'), AppIcons.userName),
              validator: (value) => value == null || value.trim().isEmpty ? i18n('webdav_username_empty') : null,
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              key: const ValueKey('webdav-password'),
              controller: _password,
              obscureText: !_showPassword,
              autocorrect: false,
              enableSuggestions: false,
              decoration: _decoration(
                i18n('webdav_password'),
                AppIcons.password,
                suffix: IconButton(
                  tooltip: i18n(_showPassword ? 'webdav_hide_password' : 'webdav_show_password'),
                  icon: Icon(_showPassword ? AppIcons.hidePassword : AppIcons.showPassword),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                ),
              ),
              validator: (value) => value == null || value.isEmpty ? i18n('webdav_password_empty') : null,
            ),
            if (_check != _CheckState.idle)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Row(
                  key: const ValueKey('webdav-check-result'),
                  children: [
                    if (_check == _CheckState.running)
                      const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    else
                      Icon(
                        _check == _CheckState.ok ? AppIcons.checkPassed : AppIcons.syncFailed,
                        size: 18,
                        color: checkColor,
                      ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(_checkText, style: context.textStyles.t13.copyWith(color: checkColor)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      leading: TextButton(
        key: const ValueKey('webdav-test'),
        onPressed: _check == _CheckState.running ? null : _test,
        child: Text(i18n('webdav_check')),
      ),
      actions: [
        DialogCancelButton(label: i18n('webdav_cancel')),
        DialogActionButton(
          key: const ValueKey('webdav-save'),
          label: i18n(_editing ? 'webdav_update' : 'webdav_add'),
          onPressed: _save,
        ),
      ],
    );
  }
}
