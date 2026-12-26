import 'dart:async';
import 'dart:io';

import 'package:nativeapi/nativeapi.dart' show Size;
import 'package:pure_live/app/desktop/app_window_api.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:tray_manager/tray_manager.dart';

/// The rows of the desktop tray menu (`DS-096`, Sheet 20): full Windows, Linux,
/// and macOS parity — while recording, shows the live count and a direct
/// `"录制中心…"` shortcut above Show/Hide and Quit.
enum TrayRow {
  /// "正在录制 N 个直播间", not clickable.
  recording,

  /// "录制中心…" quick jump under the active recording count.
  recordCenter,

  /// A separator line.
  separator,

  /// "隐藏窗口" or "显示窗口".
  window,

  /// "退出应用" (asks first while recording).
  exit,
}

/// The tray menu's rows while [recording] rooms record (`DS-096`: full
/// `"录制中心…"` parity across Windows, Linux, and macOS).
List<TrayRow> trayMenuRows({required int recording, bool mac = false}) => [
  if (recording > 0) ...[TrayRow.recording, TrayRow.recordCenter, TrayRow.separator],
  TrayRow.window,
  TrayRow.separator,
  TrayRow.exit,
];

/// The words of [row] ([visible]: the window is showing).
String trayRowLabel(TrayRow row, {required bool visible, required int recording}) => switch (row) {
  TrayRow.recording => i18n('recording_rooms_count', args: {'count': '$recording'}),
  TrayRow.recordCenter => '${i18n('record_center')}…',
  TrayRow.separator => '',
  TrayRow.window => i18n(visible ? 'hide_window' : 'show_window'),
  TrayRow.exit => i18n('exit_app'),
};

/// The tray icon's hint: "纯粹直播", and how many rooms record.
String trayTooltip({required int recording}) =>
    recording > 0 ? i18n('tray_tooltip_recording', args: {'count': '$recording'}) : i18nOr('app_name', 'PureLive');

/// Platform-specific tray icon asset path (#359): Windows uses a tightly
/// cropped full-bleed icon so 16/20/24 px taskbar slots stay visually full.
String trayIconAsset({required bool mac, bool windows = false}) {
  if (mac) return 'assets/icons/tray_template.png';
  if (windows) return 'assets/icons/tray_windows.png';
  return 'assets/icons/icon.png';
}

/// The tray icon of the main window (`DS-096`): uniform recording-dot icon swap
/// and `"录制中心…"` shortcut across Windows, Linux, and macOS.
final class DesktopTray {
  new _(
    this._icon,
    this._image,
    this._menu,
    this._recordingItem,
    this._recordCenterItem,
    this._windowItem,
    this._exitItem, {
    required this.mac,
    this._recordingImage,
  });

  /// Makes the tray icon; throws when the system refuses.
  factory create({
    required Future<void> Function() onShow,
    required Future<void> Function() onHide,
    required Future<void> Function() onExit,
    bool mac = false,
    Future<void> Function()? onRecordCenter,
  }) {
    final icon = TrayIcon.create() ?? (throw StateError('No tray icon'));
    Image asset(String path) => ImageAsset.fromAsset(path) ?? (throw StateError('No tray image'));
    final windows = !mac && Platform.isWindows;
    final image =
        ImageAsset.fromAsset(trayIconAsset(mac: mac, windows: windows)) ??
        (windows ? ImageAsset.fromAsset('assets/icons/tray_windows.ico') : null) ??
        asset('assets/icons/icon.png');
    final recordingImage = ImageAsset.fromAsset('assets/icons/tray_recording.png');
    final menu = Menu.create() ?? (throw StateError('No tray menu'));
    MenuItem item() => MenuItem.createWithLabelAndType('', MenuItemType.normal) ?? (throw StateError('No menu item'));
    final recordingItem = item()..isEnabled = false;
    final recordCenterItem = item();
    final windowItem = item();
    final exitItem = item();
    final tray = DesktopTray._(
      icon,
      image,
      menu,
      recordingItem,
      recordCenterItem,
      windowItem,
      exitItem,
      mac: mac,
      recordingImage: recordingImage,
    );
    icon
      ..icon = image
      ..setContextMenuTrigger(ContextMenuTrigger.none);
    if (mac) {
      icon
        ..isIconTemplate = true
        ..iconSize = const Size(width: 18, height: 18);
    }
    tray._listeners.add(() {
      final id = icon.addListener((event) {
        // macOS menu bar icons open their menu with either click; Win/Linux
        // left-click shows the window and right-click opens the menu.
        if (event is TrayIconClickedEvent) unawaited(mac ? tray._openMenu() : onShow());
        if (event is TrayIconRightClickedEvent) unawaited(tray._openMenu());
      });
      return () => icon.removeListener(id);
    }());
    if (onRecordCenter != null) {
      tray._listeners.add(() {
        final id = recordCenterItem.addListener((event) {
          if (event is MenuItemClickedEvent) unawaited(onRecordCenter());
        });
        return () => recordCenterItem.removeListener(id);
      }());
    }
    Future<void> toggle() async {
      if (await appWindow.isVisible()) {
        await onHide();
      } else {
        await onShow();
      }
    }

    tray._listeners.add(() {
      final id = windowItem.addListener((event) {
        if (event is MenuItemClickedEvent) unawaited(toggle());
      });
      return () => windowItem.removeListener(id);
    }());
    tray._listeners.add(() {
      final id = exitItem.addListener((event) {
        if (event is MenuItemClickedEvent) unawaited(onExit());
      });
      return () => exitItem.removeListener(id);
    }());
    tray._fill(visible: true);
    icon.setContextMenu(menu);
    if (!icon.setVisible(true)) {
      tray.dispose();
      throw StateError('The tray icon was not shown');
    }
    return tray;
  }

  /// Whether this is the macOS menu bar icon.
  final bool mac;

  final TrayIcon _icon;
  final Image _image;
  final Menu _menu;
  final MenuItem _recordingItem;
  final MenuItem _recordCenterItem;
  final MenuItem _windowItem;
  final MenuItem _exitItem;
  final Image? _recordingImage;
  final List<void Function()> _listeners = [];
  int _recording = 0;

  void _fill({required bool visible}) {
    _menu.clear();
    for (final row in trayMenuRows(recording: _recording, mac: mac)) {
      final item = switch (row) {
        TrayRow.recording => _recordingItem,
        TrayRow.recordCenter => _recordCenterItem,
        TrayRow.window => _windowItem,
        TrayRow.exit => _exitItem,
        TrayRow.separator => null,
      };
      if (item == null) {
        _menu.addSeparator();
      } else {
        item.label = trayRowLabel(row, visible: visible, recording: _recording);
        _menu.addItem(item);
      }
    }
    _icon.setTooltip(trayTooltip(recording: _recording));
  }

  /// Updates active recording count, tooltip, and swaps the recording-dot tray
  /// icon on Windows, Linux, and macOS (`DS-096`).
  void setRecording(int count) {
    if (count == _recording) return;
    final was = _recording;
    _recording = count;
    _icon.setTooltip(trayTooltip(recording: count));
    if (_recordingImage case final recording? when (was > 0) != (count > 0)) {
      if (mac) _icon.isIconTemplate = count == 0;
      _icon.icon = count > 0 ? recording : _image;
    }
  }

  /// Updates the words (the language may have changed).
  void relabel({bool visible = true}) => _fill(visible: visible);

  Future<void> _openMenu() async {
    relabel(visible: await appWindow.isVisible());
    _icon.openContextMenu();
  }

  /// Removes the icon.
  void dispose() {
    for (final remove in _listeners) {
      remove();
    }
    _listeners.clear();
    _icon
      ..setContextMenu(null)
      ..setVisible(false)
      ..dispose();
    _menu.dispose();
    _recordingItem.dispose();
    _recordCenterItem.dispose();
    _windowItem.dispose();
    _exitItem.dispose();
    _image.dispose();
    _recordingImage?.dispose();
  }
}
