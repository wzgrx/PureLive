import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/platform/plugins.dart';

import '../support.dart';

final class _SavePicker extends FilePickerPlatform {
  Uri? result;
  Error? error;
  String? name;
  String? mime;
  Uint8List? data;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    name = fileName;
    mime = mimeType;
    data = bytes;
    if (error case final Error e) throw e;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadStrings);

  test('local journal export uses an explicit document save and preserves its returned URI', () async {
    final old = FilePickerPlatform.instance;
    final picker = _SavePicker()..result = Uri.parse('content://generated-documents/journal.txt');
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = old);
    expect(await saveWatchJournalWithPicker('本地脱敏记录'), 'content://generated-documents/journal.txt');
    expect(picker.name, matches(RegExp(r'^purelive-watch-[0-9]+\.txt$')));
    expect(picker.mime, 'text/plain');
    expect(utf8.decode(picker.data!), '本地脱敏记录');
  });

  test('canceling the document picker is not a successful export', () async {
    final old = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _SavePicker();
    addTearDown(() => FilePickerPlatform.instance = old);
    expect(await saveWatchJournalWithPicker('safe'), isNull);
  });

  test('a document-provider failure is returned to the page error handler', () async {
    final old = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _SavePicker()..error = StateError('generated failure');
    addTearDown(() => FilePickerPlatform.instance = old);
    await expectLater(saveWatchJournalWithPicker('safe'), throwsStateError);
  });
}
