import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const Key _captureKey = ValueKey('follow-refresh-qa-screen');

String? get followRefreshQaFont =>
    Platform.environment['PURELIVE_FEEDBACK_FONT'] == null ? null : 'FollowRefreshNotoQA';

Future<void> loadFollowRefreshQaFonts() async {
  if (Platform.environment['PURELIVE_FOLLOW_REFRESH_QA_OUT'] == null) return;
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<Object?>;
  for (final entry in manifest) {
    final font = entry! as Map<String, Object?>;
    final loader = FontLoader(font['family']! as String);
    for (final item in font['fonts']! as List<Object?>) {
      final asset = item! as Map<String, Object?>;
      loader.addFont(rootBundle.load(asset['asset']! as String));
    }
    await loader.load();
  }
  final path = Platform.environment['PURELIVE_FEEDBACK_FONT'];
  if (path != null) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader('FollowRefreshNotoQA')..addFont(Future.syncValue(bytes.buffer.asByteData()))).load();
  }
}

Widget followRefreshQaFrame(BuildContext context, Widget? child) => RepaintBoundary(key: _captureKey, child: child);

Future<void> captureFollowRefreshQa(WidgetTester tester, String name) async {
  final output = Platform.environment['PURELIVE_FOLLOW_REFRESH_QA_OUT'];
  if (output == null) return;
  expect(tester.takeException(), isNull);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_captureKey));
  await tester.runAsync(() async {
    final picture = await boundary.toImage(pixelRatio: 1);
    final data = await picture.toByteData(format: ui.ImageByteFormat.png);
    picture.dispose();
    final directory = await Directory(output).create(recursive: true);
    await File('${directory.path}/$name.png').writeAsBytes(data!.buffer.asUint8List());
  });
}
