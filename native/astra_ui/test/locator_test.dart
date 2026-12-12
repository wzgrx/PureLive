import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  final rows = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final x in rows.where((b) => b['view'] == 'locator63')) {
    testWidgets(x['key'], (t) async {
      t.view.physicalSize = Size(x['width'] * 1.0, x['height'] * 1.0);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final target = lookupDirectory.firstWhere(
        (v) => v.id == (x['key'] as String).split('--').first,
      );
      SettingAddress? opened;
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: x['dark'] ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(
            body: SettingsLookup(
              entries: lookupDirectory,
              categories: lookupGroups,
              onOpen: (v) => opened = v,
              onBack: () {},
              onCategory: (_) {},
              initialQuery: target.title,
              preferredId: target.id,
            ),
          ),
        ),
      );
      await t.pump();
      await t.tap(find.byKey(ValueKey('open-' + target.id)));
      expect(opened, target);
    });
  }
  test('aliases, AND matching and no implicit destructive actions', () {
    expect(
      locateSettings(
        lookupDirectory,
        'record 画质',
      ).any((x) => x.id == 'search.rec_default_quality'),
      isTrue,
    );
    expect(
      locateSettings(lookupDirectory, 'DOUYU 登录').any((x) => x.site == 'douyu'),
      isTrue,
    );
    expect(
      locateSettings(lookupDirectory, '清空录制文件目录').first.destination,
      'route.RecordSettings',
    );
    expect(locateSettings(lookupDirectory, '  '), isEmpty);
  });
}
