import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  testWidgets(
    'Studio and player use one discussion layout with reachable overflow',
    (t) async {
      final events = <String>[];
      var selected = false;
      final menu = find.byTooltip('更多操作');
      final settings = find.byTooltip('弹幕设置');
      Future<void> show(double width, double scale) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  height: 360,
                  child: MediaQuery(
                    data: MediaQueryData(
                      size: const Size(980, 640),
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: StatefulBuilder(
                      builder: (context, update) {
                        DiscussionAction action(String name) =>
                            DiscussionAction(
                              name,
                              const Icon(Icons.info),
                              () => events.add(name),
                            );
                        return LiveDiscussionPanel(
                          messagesLabel: '弹幕列表',
                          onMessages: () => update(() => selected = false),
                          onHighlights: () => update(() => selected = true),
                          featured: selected,
                          count: 120,
                          settings: action('弹幕设置'),
                          actions: [
                            action('字幕记录'),
                            action('重连'),
                            action('统计'),
                            action('开播预告'),
                          ],
                          messages: Center(child: Text(selected ? '精选' : '消息')),
                          composer: LocalMessageBar(onSend: events.add),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await show(760, 1);
      expect(menu, findsNothing);
      await t.tap(find.byTooltip('字幕记录'));
      await t.enterText(find.byType(TextField), '保留草稿');
      await t.tap(find.text('醒目留言'));
      await t.pumpAndSettle();
      expect(find.text('精选'), findsOneWidget);
      await show(305, 1.65);
      expect(find.text('保留草稿'), findsOneWidget);
      expect(find.text('99+'), findsOneWidget);
      expect(
        t.getRect(menu).right,
        lessThanOrEqualTo(t.getRect(settings).left),
      );
      await t.tap(menu);
      await t.pumpAndSettle();
      await t.tap(find.text('开播预告'));
      await t.pumpAndSettle();
      await t.tap(settings);
      expect(events, ['字幕记录', '开播预告', '弹幕设置']);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Short chat can send without occluding the text field or activating an empty draft',
    (t) async {
      final sent = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 288,
              height: 98,
              child: LiveDiscussionPanel(
                messagesLabel: '本地弹幕',
                onMessages: () {},
                settings: DiscussionAction(
                  '弹幕设置',
                  const Icon(Icons.settings),
                  () {},
                ),
                messages: const Text('等待消息'),
                retry: const Text('稍后重试'),
                composer: LocalMessageBar(onSend: sent.add),
              ),
            ),
          ),
        ),
      );
      final button = find.byKey(const ValueKey('local-composer-send'));
      expect(t.widget<IconButton>(button).onPressed, isNull);
      await t.enterText(find.byType(TextField), ' hello ');
      await t.pumpAndSettle();
      expect(t.getRect(button).shortestSide, greaterThanOrEqualTo(48));
      await t.tap(button);
      await t.pumpAndSettle();
      expect(sent, ['hello']);
      expect(t.widget<IconButton>(button).onPressed, isNull);
      expect(t.takeException(), isNull);
    },
  );
}
