import 'dart:convert';
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets('open every overlay in a real nested scene', (t) async {
    final book = (await t.runAsync(() => Atlas64.load()))!;
    final output = Platform.environment['PL64_PANEL_AUDIT'];
    final profiles =
        Platform.environment['PL64_PANEL_PROFILES']?.split(',') ??
        ['android', 'land', 'windows', 'tv'];
    final target = GlobalKey();
    final issues = <String>[];
    final images = <String, ImageProvider>{};
    final prior = FlutterError.onError;
    final recent = <String>[];
    final summary = <Map>[];
    t.view.devicePixelRatio = 1;
    expect(tools64, hasLength(35));
    try {
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      final here = t.element(find.byType(Scaffold));
      await t.runAsync(() async {
        for (final (family, path) in [
          ('StudioSans', 'samples/NotoSansSC.ttf'),
          (
            'packages/purelive_astra_ui/PureLiveMedia',
            'packages/purelive_astra_ui/assets/PureLiveMedia.ttf',
          ),
          ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
        ]) {
          final data = await rootBundle.load(path);
          await (FontLoader(family)..addFont(Future.value(data))).load();
        }
        for (final file in Directory('samples').listSync().whereType<File>()) {
          final f = file.uri.pathSegments.last;
          if (f.endsWith('ttf')) continue;
          final image = ResizeImage(
            FileImage(file),
            width: f.startsWith('avatar')
                ? 100
                : f.endsWith('jpg')
                ? 660
                : 80,
          );
          await precacheImage(image, here, onError: (err, st) => throw err);
          images[f] = image;
        }
      });
      FlutterError.onError = (details) {
        recent.add(details.exceptionAsString().split('\n').take(2).join(' '));
      };

      for (final profile in profiles) {
        final device = book.boards.firstWhere((e) => e.profile == profile);
        for (final (i, entry) in tools64.entries.indexed) {
          recent.clear();
          final id = entry.key;
          final scene = entry.value.$2;
          final base = book.byEntry['route.' + scene]!.first;
          // TVs expose recording settings, not the mobile recording centre.
          final spec = id == 'dock' && device.tv
              ? book.keys['tv.shell.RecordSettings--' + profile]!
              : SurfaceSpec64([
                  base.key.split('--').first + '--' + profile,
                  device.width,
                  device.height,
                  device.dark,
                  ...base.board.skip(4),
                ], base.record);
          final key = '${(i + 1).toString().padLeft(2, '0')}-$id-$profile';
          t.view.physicalSize = Size(spec.width, spec.height);
          await t.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              home: RepaintBoundary(
                key: target,
                child: SurfaceFrame64(
                  key: ValueKey(key),
                  spec: spec,
                  fontFamily: 'StudioSans',
                  reduce: true,
                  previewTool: id,
                  onAction: (_) {},
                  image: (id) => images[id]!,
                ),
              ),
            ),
          );
          await t.pump();
          await t.pump(const Duration(milliseconds: 320));
          await t.pump(const Duration(milliseconds: 250));
          final title =
              {'platform': '直播平台', 'dock': '区域布局', 'layout': '布局与操作'}[id] ??
              entry.value.$1;
          if (find.text(title, findRichText: true).evaluate().isEmpty)
            recent.add('missing title ' + title);
          if (id == 'dock') {
            if (device.tv) {
              for (final title in ['01  类别与说明','固定','04  电视导航']) {
                if(find.text(title,findRichText:true).evaluate().isEmpty)recent.add('missing TV zone '+title);
              }
            }
            if (profile == 'land') {
              final footer = t.getTopLeft(find.byTooltip('撤销')).dy;
              for (final title in [
                '01  录制页头',
                '02  管理与筛选',
                '03  录制清单',
                '04  主导航',
              ]) {
                final row = find.text(title, findRichText: true);
                if (row.evaluate().isEmpty || t.getBottomLeft(row).dy > footer)
                  recent.add('hidden area ' + title);
              }
            }
            for (final retired in [
              '上 · 左',
              '工具库',
              '在画面上调整',
              '固定到主导航',
              '移除快捷入口',
            ]) {
              if (find.text(retired, findRichText: true).evaluate().isNotEmpty)
                recent.add('obsolete toolbar ' + retired);
            }
          }
          if (output != null) {
            final box =
                target.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
            await t.runAsync(() async {
              final img = await box.toImage(pixelRatio: 1);
              try {
                final data = await img.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                final f = File('$output/$key.png');
                f.parent.createSync(recursive: true);
                f.writeAsBytesSync(data!.buffer.asUint8List());
              } finally {
                img.dispose();
              }
            });
          }
          if (recent.isNotEmpty) issues.add('$key ${recent.first}');
          summary.add({
            'profile': profile,
            'entry': id,
            'issues': recent.take(3).toList(),
          });
        }
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    } finally {
      FlutterError.onError = prior;
      if (output != null)
        File('$output/result.json').writeAsStringSync(jsonEncode(summary));
    }
    print('panels ${summary.length}, issues ${issues.length}');
    expect(issues, isEmpty, reason: issues.take(8).join('\n'));
  });
}
