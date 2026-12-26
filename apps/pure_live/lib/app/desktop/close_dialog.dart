import 'dart:async';
import 'dart:developer';

import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';

/// The two answers of the close dialog, as [Settings.exitChoose] stores
/// them (3.x `ExitSettingsController`).
enum CloseAction {
  /// Hide to the tray; minimize to the taskbar where there is no tray.
  minimize('minimize'),

  /// Leave the app.
  exit('exit');

  new(this.stored);

  /// The stored value.
  final String stored;

  /// The action of a stored value ([exit] for anything else, as 3.x).
  static CloseAction parse(String value) => value == minimize.stored ? minimize : exit;
}

/// The close dialog's answer: what to do, and whether to stop asking.
typedef CloseChoice = ({CloseAction action, bool remember});

/// Asks for a [CloseChoice]; null when the dialog was dismissed.
typedef CloseAsk = Future<CloseChoice?> Function({
  required bool tray,
  required int recording,
  required bool askRemember,
  required bool remember,
});

/// What closing a window does (3.x `Utils.showExitDialog`, `handleWindowClose`
/// and the tray's exit; docs/A-界面设计/A16-桌面界面/A16.1-桌面窗口 c7–c10):
///
/// - the main window's ✕ and Alt+F4 ([close]) do the remembered action when
///   "不再询问" is on, else ask; quitting while recording always asks (c9);
/// - an extra window's ✕ closes it, asking only while it records (c10);
/// - the tray's "退出应用" ([exitFromTray]) quits, asking while recording.
///
/// The answer is stored as 3.x did ([Settings.exitChoose],
/// [Settings.dontAskExit]) and put back when the window refused it.
final class WindowCloser {
  /// Creates the closer over the window's actions.
  new({
    required this.settings,
    required this.primary,
    required this.hasTray,
    required this.recordings,
    required this.ask,
    required this.hide,
    required this.minimize,
    required this.exit,
    required this.show,
    required this.failed,
    this.hideOnClose = false,
  });

  /// The settings with the remembered answer.
  final SettingsStore settings;

  /// Whether this is the main window.
  final bool primary;

  /// Whether the tray icon is there (minimize hides the window to it).
  final bool Function() hasTray;

  /// How many rooms this window records now.
  final int Function() recordings;

  /// Shows the close dialog.
  final CloseAsk ask;

  /// Hides the window (to the tray).
  final Future<void> Function() hide;

  /// Minimizes the window to the taskbar.
  final Future<void> Function() minimize;

  /// Leaves the app (this window's process).
  final Future<void> Function() exit;

  /// Shows and focuses the window (before asking from the tray).
  final Future<void> Function() show;

  /// The window refused (3.x "窗口操作失败，请重试").
  final void Function() failed;

  /// macOS: the red button and ⌘W only hide the window, the app stays in the
  /// Dock and keeps recording; there is no close dialog and no "不再询问".
  final bool hideOnClose;

  Future<void>? _running;

  /// The title bar's ✕, Alt+F4 or the system's close; one at a time.
  Future<void> close() => _running ??= _close().whenComplete(() => _running = null);

  /// The tray's "退出应用"; one at a time.
  Future<void> exitFromTray() => _running ??= _exitFromTray().whenComplete(() => _running = null);

  Future<void> _close() async {
    if (hideOnClose) {
      try {
        await hide();
      } on Object catch (error, stack) {
        log('Window hide failed', name: 'Desktop', error: error, stackTrace: stack);
        failed();
      }
      return;
    }
    final count = recordings();
    if (!primary) {
      if (count == 0) {
        await _do(CloseAction.exit);
        return;
      }
      final choice = await ask(tray: false, recording: count, askRemember: false, remember: false);
      if (choice != null) await _do(choice.action);
      return;
    }
    final remembered = CloseAction.parse(settings.get(Settings.exitChoose));
    final dontAsk = settings.get(Settings.dontAskExit);
    if (dontAsk && !(remembered == CloseAction.exit && count > 0)) {
      if (!await _do(remembered)) await settings.set(Settings.dontAskExit, false);
      return;
    }
    final choice = await ask(tray: hasTray(), recording: count, askRemember: true, remember: dontAsk);
    if (choice == null) return;
    final before = <Setting<Object>, Object>{Settings.exitChoose: remembered.stored, Settings.dontAskExit: dontAsk};
    await settings.setAll({Settings.exitChoose: choice.action.stored, Settings.dontAskExit: choice.remember});
    if (!await _do(choice.action)) await settings.setAll(before);
  }

  Future<void> _exitFromTray() async {
    if (hideOnClose) {
      await _do(CloseAction.exit);
      return;
    }
    final count = recordings();
    if (count == 0) {
      await _do(CloseAction.exit);
      return;
    }
    await show();
    final choice = await ask(tray: hasTray(), recording: count, askRemember: false, remember: false);
    if (choice != null) await _do(choice.action);
  }

  Future<bool> _do(CloseAction action) async {
    try {
      switch (action) {
        case CloseAction.minimize:
          // Only the main window has the tray (c10).
          await (primary && hasTray() ? hide() : minimize());
        case CloseAction.exit:
          await exit();
      }
      return true;
    } on Object catch (error, stack) {
      log('Window action $action failed', name: 'Desktop', error: error, stackTrace: stack);
      failed();
      return false;
    }
  }
}

/// Shows [CloseWindowDialog] via canonical [showAppDialog]; null when
/// cancelled by Esc or tapping outside.
Future<CloseChoice?> showCloseWindowDialog(
  BuildContext context, {
  required bool tray,
  int recording = 0,
  bool askRemember = true,
  bool remember = false,
}) => showAppDialog<CloseChoice>(
  context: context,
  builder: (_) => CloseWindowDialog(tray: tray, recording: recording, askRemember: askRemember, remember: remember),
);

/// Thin preset on [AppModalDialog] (`DS-094`, Sheet 01): 16 px radius,
/// 18/w600 header, 14 px body & hint floor, unified [StatusBanner] recording
/// strip, and aligned 12 px action buttons with safe-button autofocus while
/// recording.
class CloseWindowDialog extends StatefulWidget {
  /// Creates the dialog.
  const new({required this.tray, this.recording = 0, this.askRemember = true, this.remember = false, super.key});

  /// Whether the window hides to a tray icon (else minimizes to taskbar).
  final bool tray;

  /// How many rooms are recording (shows the recording banner when > 0).
  final int recording;

  /// Whether "不再询问" is offered (only for the main window's ✕).
  final bool askRemember;

  /// Whether "不再询问" starts ticked.
  final bool remember;

  /// Canonical dialog max width (`440 px`).
  static const double width = appDialogMaxWidth;

  @override
  State<CloseWindowDialog> createState() => _CloseWindowDialogState();
}

class _CloseWindowDialogState extends State<CloseWindowDialog> {
  late bool _remember = widget.remember;

  void _answer(CloseAction action) =>
      Navigator.pop<CloseChoice>(context, (action: action, remember: widget.askRemember && _remember));

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;
    final body = styles.body.copyWith(color: tokens.ink);
    final rememberRow = InkWell(
      key: const ValueKey('close-remember'),
      onTap: () => setState(() => _remember = !_remember),
      borderRadius: AppRadii.sm,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(value: _remember, onChanged: (value) => setState(() => _remember = value ?? false)),
            Flexible(child: Text(i18n('dont_ask_again'), style: body)),
            const SizedBox(width: AppSpacing.xs),
          ],
        ),
      ),
    );
    return AppModalDialog(
      key: const ValueKey('close-dialog'),
      title: i18n('window_close'),
      autofocus: false,
      onEnter: widget.recording > 0 ? null : () => _answer(CloseAction.minimize),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            i18n(widget.tray ? 'window_close_question' : 'window_close_question_taskbar'),
            key: const ValueKey('close-question'),
            style: body,
          ),
          if (widget.recording > 0) ...[const SizedBox(height: AppSpacing.md), _recordingBanner(widget.recording)],
          if (widget.askRemember) ...[
            const SizedBox(height: AppSpacing.xs),
            Transform.translate(offset: const Offset(-12, 0), child: rememberRow),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 36),
              child: Text(i18n('window_close_hint'), key: const ValueKey('close-hint'), style: styles.bodyMuted),
            ),
          ],
        ],
      ),
      actions: [
        const DialogCancelButton(),
        OutlinedButton(
          key: const ValueKey('close-minimize'),
          autofocus: widget.recording > 0,
          onPressed: () => _answer(CloseAction.minimize),
          child: Text(i18n(widget.tray ? 'settings_exit_action_minimize' : 'minimize')),
        ),
        DialogActionButton(
          key: const ValueKey('close-exit'),
          danger: true,
          label: i18n('exit_app'),
          onPressed: () => _answer(CloseAction.exit),
        ),
      ],
    );
  }
}

Widget _recordingBanner(int count) => StatusBanner(
  key: const ValueKey('close-recording'),
  kind: StatusBannerKind.recording,
  margin: EdgeInsets.zero,
  title: i18n('recording_rooms_count', args: {'count': '$count'}),
  text: i18n('window_close_recording_desc'),
);

/// Asks "要退出纯粹直播吗？" while [recording] rooms record using the same
/// unified [AppModalDialog] + [StatusBanner] recording strip (`DS-094`);
/// returns `true` to quit.
Future<bool> showQuitWhileRecordingDialog(BuildContext context, {required int recording}) async =>
    await showAppDialog<bool>(
      context: context,
      builder: (context) => AppModalDialog(
        key: const ValueKey('quit-recording-dialog'),
        title: i18n('quit_app_question'),
        autofocus: false,
        content: _recordingBanner(recording),
        actions: [
          DialogCancelButton(autofocus: true, onPressed: () => Navigator.of(context).pop(false)),
          DialogActionButton(
            key: const ValueKey('quit-confirm'),
            danger: true,
            label: i18n('exit_app'),
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ) ??
    false;
