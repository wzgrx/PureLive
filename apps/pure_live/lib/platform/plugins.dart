import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:android_intent_plus/android_intent.dart';
import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pure_live/app/image_cache.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/backup/backup_page.dart';
import 'package:pure_live/features/backup/log_page.dart';
import 'package:pure_live/features/iptv/iptv_import.dart';
import 'package:pure_live/features/live_play/dialogs/external_player_dialog.dart';
import 'package:pure_live/features/record_settings/record_settings_dialogs.dart';
import 'package:pure_live/features/recorder/recorder_page.dart';
import 'package:pure_live/features/settings/data_tools.dart';
import 'package:pure_live/features/settings/font_manager_page.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/platform/directory_picker_path.dart';
import 'package:pure_live/platform/overlay_window.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/background/custom_background.dart';
import 'package:pure_live/shared/in_app_web.dart';
import 'package:pure_live/shared/qr_scan.dart';
import 'package:pure_live/shared/rooms/follow_batch.dart';
import 'package:pure_live/shared/rooms/follow_batch_page.dart';
import 'package:pure_live/shared/rooms/share_code.dart';
import 'package:pure_live/shared/watch_history/watch_journal_page.dart';
import 'package:share_plus/share_plus.dart' hide XFile;

/// Hands the plugins to the places that wait for them (M12.3); `main` calls
/// this once before the first frame.
///
/// - the room menu's share sheet ([SystemShare.sheet], share_plus);
/// - the image cache ([AppImageCache], flutter_cache_manager downloading
///   through the app proxy of [services]; Q02.1), which live_ui's images,
///   the flying emoticons and [ImageCacheTools.clearDisk] use, and once
///   emptying the default manager's cache that earlier versions filled;
/// - opening local files ([AppNavigator.openFile], open_filex on Android);
/// - opening the recording folder in Android's file manager
///   ([RecordFolderOpener.android], android_intent_plus);
/// - the QR scanner of device sync and TV sync on phones ([QrScan.camera],
///   mobile_scanner with the bundled ML Kit model, no Play services);
/// - the in-app browser ([InAppWeb.available], flutter_inappwebview;
///   Windows needs the WebView2 runtime).
void installPluginHooks(AppServices services) {
  SystemShare.sheet = shareText;
  final images = AppImageCache.install(() => appImageCacheConfig(services.proxy));
  ImageCacheTools.clearDisk = images.emptyCache;
  unawaited(AppImageCache.clearLegacyOnce(services.store.meta, () => DefaultCacheManager().emptyCache()));
  AppNavigator.openFile = openLocalFile;
  if (Platform.isAndroid) RecordFolderOpener.android = openAndroidFolder;
  if (Platform.isAndroid || Platform.isIOS) QrScan.camera = MobileQrCamera.new;
  unawaited(InAppWeb.detect().then((value) => InAppWeb.available = value));
  // The app's floating window over other apps (A07.25).
  OverlayWindow.start();
}

/// The page hooks that are providers (`ProviderScope.overrides` in `main`):
/// the system pickers of the IPTV import, the backups, the record folder and
/// the download folder; sharing the log file on phones.
List<Override> pluginOverrides() => [
  followBatchFilePickerProvider.overrideWithValue(pickFollowBatchFile),
  followBatchSaverProvider.overrideWithValue(saveFollowBatchWithPicker),
  localFontPickerProvider.overrideWithValue(pickLocalFont),
  localPlayerSelectorProvider.overrideWithValue(pickLocalPlayerExecutable),
  iptvFilePickerProvider.overrideWithValue(pickIptvFile),
  customBackgroundPickerProvider.overrideWithValue(pickBackgroundImage),
  backupPickerProvider.overrideWithValue(pickBackupPath),
  recordDirectoryPickerProvider.overrideWithValue(pickRecordDirectory),
  downloadDirectoryPickerProvider.overrideWithValue(pickDownloadDirectory),
  if (Platform.isAndroid || Platform.isIOS) logSharerProvider.overrideWithValue(shareFile),
  if (Platform.isAndroid) watchJournalSaverProvider.overrideWithValue(saveWatchJournalWithPicker),
];

/// Explicit, size-bounded room-list selection; Android returns an app-cache copy.
Future<({String name, Uint8List bytes})?> pickFollowBatchFile(int maxBytes) async {
  final picked = await FilePicker.pickFile(dialogTitle: i18n('follow_batch_file'));
  final path = picked?.path;
  if (path == null) return null;
  final file = File(path);
  if (await file.length() > maxBytes) throw const FollowBatchException('follow_batch_too_large');
  final bytes = BytesBuilder(copy: false);
  var length = 0;
  await for (final chunk in file.openRead()) {
    length += chunk.length;
    if (length > maxBytes) throw const FollowBatchException('follow_batch_too_large');
    bytes.add(chunk);
  }
  return (name: picked!.name, bytes: bytes.takeBytes());
}

/// Saves the room-only document; a canceled system picker remains cancellation.
Future<String?> saveFollowBatchWithPicker(String name, Uint8List bytes) async {
  final uri = await FilePicker.saveFile(
    fileName: name,
    bytes: bytes,
    mimeType: 'application/json',
    dialogTitle: i18n('follow_batch_export'),
  );
  return uri?.toString();
}

/// Saves the explicitly exported text through Android's system document picker.
/// A canceled picker returns null and never reports a successful export.
Future<String?> saveWatchJournalWithPicker(String text) async {
  final uri = await FilePicker.saveFile(
    fileName: 'purelive-watch-${DateTime.now().microsecondsSinceEpoch}.txt',
    bytes: Uint8List.fromList(utf8.encode(text)),
    mimeType: 'text/plain',
    dialogTitle: i18n('watch_journal_export'),
  );
  return uri?.toString();
}

/// The system share sheet with [file] (share_plus).
Future<bool> shareFile(File file) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fileSystem(path: file.path)],
      sharePositionOrigin: sheetOrigin(null),
    ),
  );
  return true;
}

/// Where an iPad's share sheet points (it needs a place, A18.1 c7): [tapped],
/// else the middle of the window; elsewhere [tapped] as it is.
Rect? sheetOrigin(Rect? tapped, {TargetPlatform? platform, Size? window}) {
  if ((platform ?? defaultTargetPlatform) != TargetPlatform.iOS || (tapped != null && !tapped.isEmpty)) return tapped;
  final size = window ?? _windowSize();
  return Rect.fromCenter(center: size.center(Offset.zero), width: 1, height: 1);
}

Size _windowSize() {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  return view.physicalSize / view.devicePixelRatio;
}

/// The update download folder (3.x `FileUtils.pickDirectory`).
Future<String?> pickDownloadDirectory() => _pickDirectory(i18n('download_directory'));

/// Opens [path] in the system file manager (DocumentsUI) with a document
/// folder intent (3.x `FileUtils.openDirectory`); false when the folder has
/// no document address ([androidDocumentFolderUri]) or nothing handles it.
///
/// android_intent_plus rather than open_filex: open_filex sends a
/// `content://` address of its own file provider with a type taken from the
/// file name, which file managers cannot browse as a folder; the system
/// file manager opens a folder only from an `externalstorage.documents`
/// address typed `vnd.android.document/directory`, a raw intent.
Future<bool> openAndroidFolder(String path) async {
  final uri = androidDocumentFolderUri(path);
  if (uri == null) return false;
  final intent = AndroidIntent(
    action: 'android.intent.action.VIEW',
    data: uri.toString(),
    type: 'vnd.android.document/directory',
    flags: const [0x10000000], // FLAG_ACTIVITY_NEW_TASK
  );
  try {
    if (await intent.canResolveActivity() != true) return false;
    await intent.launch();
    return true;
  } on Object {
    return false;
  }
}

/// The system share sheet with [text] (share_plus); true once it was shown.
/// An iPad's sheet points at [origin] ([sheetOrigin]).
Future<bool> shareText(String text, {Rect? origin}) async {
  await SharePlus.instance.share(ShareParams(text: text, sharePositionOrigin: sheetOrigin(origin)));
  return true;
}

/// Opens the local file at [path] with the app the system picks: open_filex
/// on Android (a content URI through its file provider; `url_launcher`
/// cannot hand out the app's private files), the shell elsewhere.
Future<bool> openLocalFile(String path) async {
  if (Platform.isAndroid) {
    final result = await OpenFilex.open(path);
    return result.type == ResultType.done;
  }
  return await AppNavigator.openExternal(Uri.file(path));
}

/// Desktop pickers filter by extension; Android's document picker filters by
/// MIME type, which most providers do not know for playlists and guides, so
/// it shows every file and the importer checks the content.
bool get _filterByExtension => !Platform.isAndroid;

/// A deliberate desktop file selection only; no software-directory scan or download.
Future<String?> pickLocalPlayerExecutable() async {
  if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return null;
  final selected = await FilePicker.pickFile(
    dialogTitle: i18n('external_player_choose'),
    type: Platform.isWindows ? FileType.custom : FileType.any,
    allowedExtensions: Platform.isWindows ? const ['exe'] : null,
  );
  return selected?.path;
}

/// Android providers often omit font MIME types; inspect the copied document.
Future<LocalFontSelection?> pickLocalFont() async {
  final selected = await FilePicker.pickFile(
    dialogTitle: i18n('font_import'),
    type: _filterByExtension ? FileType.custom : FileType.any,
    allowedExtensions: _filterByExtension ? const ['ttf', 'otf'] : null,
  );
  final path = selected?.path;
  return path == null ? null : (file: File(path), name: selected!.name);
}

/// Uses the system document picker; no broad filesystem permission is needed.
Future<File?> pickBackgroundImage() async {
  final file = await FilePicker.pickFile(dialogTitle: i18n('custom_background_image'), type: FileType.image);
  return file?.path == null ? null : File(file!.path!);
}

/// The IPTV import's file (3.x `FilePicker.platform.pickFiles` with the
/// kind's extensions). On Android the picker copies the chosen document into
/// the app's cache, so no storage permission is needed.
Future<File?> pickIptvFile(BuildContext context, IptvImportKind kind) async {
  final file = await FilePicker.pickFile(
    dialogTitle: importPickerTitle(kind),
    type: _filterByExtension ? FileType.custom : FileType.any,
    allowedExtensions: _filterByExtension ? importExtensions(kind) : null,
  );
  final path = file?.path;
  return path == null ? null : File(path);
}

/// A backup file to restore, or the folder backups go to (the backup page's
/// [BackupPicker]). Android uses the system document picker for both: a
/// picked file is copied into the app's cache; a picked folder is checked
/// for writing by the page. No "all files" access is asked for.
Future<String?> pickBackupPath(BuildContext context, {required String initial, required bool pickFile}) async {
  final start = Directory(initial).existsSync() ? initial : null;
  if (!pickFile) {
    return await _pickDirectory(i18n('backup_directory'), initialDirectory: start);
  }
  final file = await FilePicker.pickFile(
    dialogTitle: i18n('recover_backup'),
    initialDirectory: start,
    type: _filterByExtension ? FileType.custom : FileType.any,
    allowedExtensions: _filterByExtension ? const ['txt', 'json'] : null,
  );
  return file?.path;
}

/// The record folder (3.x `FilePicker.platform.getDirectoryPath`).
Future<String?> pickRecordDirectory() => _pickDirectory(i18n('record_save_path'));

Future<String?> _pickDirectory(String title, {String? initialDirectory}) async {
  final uri = await FilePicker.pickDirectory(dialogTitle: title, initialDirectory: initialDirectory);
  String? externalRoot;
  if (Platform.isAndroid && uri?.scheme == 'content') {
    final external = await getExternalStorageDirectory();
    final value = external?.path;
    if (value != null && value.contains('/Android/')) externalRoot = value.split('/Android/').first;
  }
  return pickedDirectoryPath(uri, windows: Platform.isWindows, externalStorageRoot: externalRoot);
}
