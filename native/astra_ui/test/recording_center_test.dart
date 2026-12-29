import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  testWidgets(
    'Switching tasks and files preserves selection and separates empty states',
    (t) async {
      bool files = false;
      String filter = '全部';
      int open = 0, refresh = 0, total = 3;
      late StateSetter update;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 330,
                height: 490,
                child: StatefulBuilder(
                  builder: (context, change) {
                    update = change;
                    return AstraRecordingCenter(
                      files: files,
                      selectFiles: (v) => change(() => files = v),
                      counts: {'全部': total, '录制中': total, '待开播': 0},
                      filter: filter,
                      selectFilter: (v) => change(() => filter = v),
                      refresh: IconButton(
                        tooltip: '刷新',
                        icon: const Icon(Icons.refresh),
                        onPressed: () => refresh++,
                      ),
                      itemCount: files ? 0 : total,
                      itemBuilder: (_, i) => Text('任务 $i'),
                      goLive: () => open++,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('待开播 0'), findsNothing);
      await t.tap(find.byKey(const ValueKey('recorder-filter-active')));
      await t.pumpAndSettle();
      expect(filter, '录制中');
      await t.tap(find.text('已保存文件'));
      await t.pumpAndSettle();
      expect(files, isTrue);
      expect(find.text('暂无已保存文件'), findsOneWidget);
      expect(find.text('暂无录制任务'), findsNothing);
      await t.tap(find.byTooltip('刷新'));
      expect(refresh, 1);
      await t.tap(find.text('任务'));
      await t.pumpAndSettle();
      expect(filter, '录制中');
      update(() => total = 0);
      await t.pumpAndSettle();
      await t.tap(find.text('查看全部任务'));
      await t.pumpAndSettle();
      expect(filter, '全部');
      expect(find.byType(ChoiceChip), findsNothing);
      await t.tap(find.text('去看直播'));
      expect(open, 1);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Zoomed recording panel can scroll in a short window without hiding reload',
    (t) async {
      var selected = true;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SizedBox(
                width: 298,
                height: 174,
                child: AstraRecordingCenter(
                  files: true,
                  selectFiles: (v) => selected = v,
                  counts: const {'全部': 0},
                  filter: '全部',
                  selectFilter: (_) {},
                  itemCount: 0,
                  itemBuilder: (_, i) => const SizedBox(),
                  goLive: () {},
                  refresh: IconButton(
                    tooltip: '刷新',
                    icon: const Icon(Icons.refresh),
                    onPressed: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byTooltip('刷新').hitTestable(), findsOneWidget);
      await t.tap(find.text('任务'));
      expect(selected, isFalse);
      await t.ensureVisible(find.text('去看直播'));
      await t.pumpAndSettle();
      expect(find.text('去看直播').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
