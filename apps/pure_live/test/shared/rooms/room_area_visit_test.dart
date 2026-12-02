import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/rooms/room_area.dart';

import '../../support.dart';

class _Site extends LiveSite {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => 'Fixture';
}

void main() {
  setUpAll(loadStrings);
  testWidgets('duplicate area actions share actual route ownership until return', (tester) async {
    late BuildContext anchor;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            anchor = context;
            return const SizedBox();
          },
        ),
      ),
    );
    final resolved = Completer<LiveArea?>();
    final returned = Completer<void>();
    var resolves = 0;
    var navigations = 0;
    final visit = RoomAreaVisit(
      resolve: ({required site, required room, cancel}) {
        resolves++;
        return resolved.future;
      },
      navigate: (site, area) {
        navigations++;
        return returned.future;
      },
    );
    final site = _Site();
    final room = LiveRoom(platform: site.id, roomId: '1', areaId: '86', area: 'Fixture');
    final first = visit.open(anchor: anchor, site: site, room: room, isCurrent: () => true);
    await visit.open(anchor: anchor, site: site, room: room, isCurrent: () => true);
    expect(resolves, 1);
    expect(visit.busy, isTrue);
    resolved.complete(const LiveArea(platform: 'bilibili', areaId: '86', areaName: 'Fixture'));
    await tester.pump();
    expect(navigations, 1);
    expect(visit.busy, isTrue, reason: 'lookup completion does not mean the pushed page returned');
    await visit.open(anchor: anchor, site: site, room: room, isCurrent: () => true);
    expect(navigations, 1);
    returned.complete();
    await tester.pump();
    await first;
    expect(visit.busy, isFalse);
    visit.dispose();
  });
  testWidgets('a replaced room cannot navigate from a late area result', (tester) async {
    late BuildContext anchor;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            anchor = context;
            return const SizedBox();
          },
        ),
      ),
    );
    final resolved = Completer<LiveArea?>();
    var navigations = 0;
    var current = true;
    final visit = RoomAreaVisit(
      resolve: ({required site, required room, cancel}) => resolved.future,
      navigate: (site, area) async {
        navigations++;
      },
    );
    final room = LiveRoom(platform: 'bilibili', roomId: '1', area: 'Fixture');
    final first = visit.open(anchor: anchor, site: _Site(), room: room, isCurrent: () => current);
    current = false;
    resolved.complete(const LiveArea(platform: 'bilibili', areaId: '86'));
    await tester.pump();
    await first;
    expect(navigations, 0);
    expect(visit.busy, isFalse);
    visit.dispose();
  });
  testWidgets('an unavailable reference releases the action so a new request can succeed', (tester) async {
    late BuildContext anchor;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            anchor = context;
            return const SizedBox();
          },
        ),
      ),
    );
    var attempts = 0;
    var navigations = 0;
    final visit = RoomAreaVisit(
      resolve: ({required site, required room, cancel}) async {
        attempts++;
        return attempts == 1 ? null : const LiveArea(platform: 'bilibili', areaId: '86');
      },
      navigate: (site, area) async {
        navigations++;
      },
    );
    final room = LiveRoom(platform: 'bilibili', roomId: '1', area: 'Fixture');
    await visit.open(anchor: anchor, site: _Site(), room: room, isCurrent: () => true);
    expect(visit.busy, isFalse);
    await visit.open(anchor: anchor, site: _Site(), room: room, isCurrent: () => true);
    expect(navigations, 1);
    expect(visit.busy, isFalse);
    visit.dispose();
  });
}
