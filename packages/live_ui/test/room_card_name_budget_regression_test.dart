import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

const _cardWidth = 188.0;
const _data = RoomCardData(
  platformId: 'douyu',
  title: '这是一个需要完整标题行宽度的直播间标题',
  anchorName: '这是一个很长很长不能被直播时长挤成几个字的主播名称',
  durationLabel: '已播 12 小时 59 分',
  isLive: true,
);

Widget _host(double scale) => MaterialApp(
  theme: const LiveTheme(primaryColor: Colors.blue).light,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: _cardWidth,
            child: LiveRoomCard(data: _data, appearance: RoomCardAppearance.standard.copyWith(showLiveDuration: true)),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets('188 dense card preserves the full name budget with a long duration at scale $scale', (tester) async {
      await tester.pumpWidget(_host(scale));

      final card = tester.getRect(find.byType(LiveRoomCard));
      final title = tester.getRect(find.byKey(const ValueKey('room-card-title')));
      final name = tester.getRect(find.byKey(const ValueKey('room-card-anchor-name')));
      final duration = tester.getRect(find.byKey(const ValueKey('room-card-duration')));

      expect(card.width, _cardWidth);
      // Dense caption: 20 padding + 34 avatar + 8 gap leaves C - 62.
      // A positive remainder is insufficient: the old 70% time allocation
      // left only about one quarter of this actual name/title region.
      expect(title.width, greaterThanOrEqualTo(card.width - 64));
      expect(
        name.width,
        greaterThanOrEqualTo(card.width - 64),
        reason: 'The streamer keeps the full caption text width; time must not consume its name budget.',
      );
      expect(name.left, closeTo(title.left, 0.5));
      expect(name.right, closeTo(title.right, 0.5));
      expect(name.width, closeTo(title.width, 0.5));
      expect(duration.width, greaterThan(0), reason: 'Preserving the name must also keep the duration visible.');
      expect(tester.takeException(), isNull);
    });
  }
}
