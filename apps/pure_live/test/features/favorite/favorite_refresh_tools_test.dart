import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/bootstrap.dart';
import 'package:pure_live/app/launch_args.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/favorite_refresh_scope.dart';
import 'package:pure_live/features/favorite/favorite_refresh_tools.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';

import '../../qa_capture.dart';
import '../../support.dart';

LiveRoom _room(String id, {String? nick}) =>
    LiveRoom(platform: SiteIds.douyu, roomId: id, nick: nick ?? 'Room $id', liveStatus: LiveStatus.live);

final class _Site extends LiveSite {
  @override
  String get id => SiteIds.douyu;
  @override
  String get name => 'Fixture';
  final requests = <String>[];
  final gates = <String, Completer<LiveRoom>>{};
  final started = <String, Completer<void>>{};
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) {
    requests.add(roomId);
    final signal = started[roomId];
    if (signal != null && !signal.isCompleted) signal.complete();
    return gates[roomId]?.future ?? Future.syncValue(_room(roomId, nick: 'Updated $roomId'));
  }
}

Future<void> _turn(WidgetTester tester) async {
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _tap(WidgetTester tester, Finder finder, {bool settle = true}) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder.hitTestable());
  await tester.pump();
  if (settle) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pump();
}

final class _Harness {
  new(this.services, this.controller, this.site, this.scopes);
  final AppServices services;
  final FavoriteController controller;
  final _Site site;
  final List<FollowRefreshScope> scopes;
}

Future<_Harness> _mount(
  WidgetTester tester, {
  bool tv = false,
  double scale = 1,
  Future<List<LiveRoom>?> Function(FollowRefreshScope)? resolve,
  List<LiveRoom> Function()? page,
  List<LiveRoom> Function()? list,
  Future<void> Function(LiveStore)? seed,
  ValueChanged<String?>? onViewSelected,
  Directory? dataRoot,
}) async {
  final site = _Site();
  final sites = SiteRegistry({SiteIds.douyu: () => site});
  late FavoriteController controller;
  final scopes = <FollowRefreshScope>[];
  final services = (await tester.runAsync(() async {
    final AppServices services;
    if (dataRoot == null) {
      services = await testServices();
    } else {
      final cipher = FakeCipher();
      final store = await LiveStore.open(dataRoot, cipher: cipher);
      services = AppBootstrap.wire(
        store: store,
        cipher: cipher,
        launch: const LaunchArgs(),
        dataRoot: dataRoot,
        http: NoNetworkHttp(),
        background: false,
      );
    }
    await services.store.settings.set(Settings.autoRefreshFavorite, false);
    for (var i = 1; i <= 3; i++) {
      await services.store.follows.add(_room('$i'));
    }
    if (seed != null) await seed(services.store);
    controller = FavoriteController(
      store: services.store,
      refresher: FollowRefresher(sites: sites),
    )..start();
    await controller.firstCheck;
    site.requests.clear();
    return services;
  }))!;
  addTearDown(() async {
    for (final gate in site.gates.entries) {
      if (!gate.value.isCompleted) gate.value.complete(_room(gate.key));
    }
    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      controller.dispose();
      await services.close();
    });
    await tester.pump(const Duration(seconds: 1));
  });
  Future<List<LiveRoom>?> defaultResolve(FollowRefreshScope scope) async {
    scopes.add(scope);
    return resolve != null ? await resolve(scope) : await resolveFollowRefreshScope(services.store, scope);
  }

  await prepareQaFonts(tester);
  final theme = const LiveTheme().dark;
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services), sitesProvider.overrideWithValue(sites)],
        child: MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: TvTheme(palette: TvPalette.of(theme.colorScheme), child: child!),
          ),
          home: Scaffold(
            body: FavoriteRefreshToolsButton(
              controller: controller,
              currentPage: page ?? () => [_room('2')],
              currentList: list ?? () => [_room('2'), _room('3')],
              resolveScope: defaultResolve,
              onViewSelected: onViewSelected,
              nativeTv: tv,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  });
  await tester.runAsync(() async {
    await _tap(tester, find.byType(FavoriteRefreshToolsButton));
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await _turn(tester);
  await tester.pumpAndSettle();
  return _Harness(services, controller, site, scopes);
}

Future<void> _until(WidgetTester tester, bool Function() done, {String reason = 'expected native UI result'}) async {
  for (var i = 0; i < 8 && !done(); i++) {
    await _turn(tester);
  }
  expect(done(), isTrue, reason: reason);
}

Future<void> _shown(WidgetTester tester, Finder target) => _until(tester, () => target.evaluate().isNotEmpty);
Future<void> _message(WidgetTester tester, String text) async {
  await _until(tester, () => find.text(text).evaluate().isNotEmpty);
  await tester.ensureVisible(find.text(text));
  await tester.pump();
}

bool _jobReady(WidgetTester tester) {
  final save = find.byKey(const ValueKey('favorite-refresh-job-save'));
  if (save.evaluate().isEmpty) return false;
  final widget = tester.widget(save);
  return widget is TextButton ? widget.onPressed != null : widget is TvButton && widget.onTap != null;
}

void main() {
  setUpAll(loadStrings);
  testWidgets('manual refresh can close while its exact request waits; no late success is displayed', (tester) async {
    final h = await _mount(tester);
    h.site.gates['2'] = Completer<LiveRoom>();
    h.site.started['2'] = Completer<void>();
    await tester.runAsync(() => _tap(tester, find.byKey(const ValueKey('favorite-refresh-page')), settle: false));
    for (var turn = 0; turn < 6 && !h.site.started['2']!.isCompleted; turn++) {
      await _turn(tester);
    }
    expect(
      h.site.started['2']!.isCompleted,
      isTrue,
      reason: 'the real metadata request must enter the gate before testing cancellation',
    );
    final route = ModalRoute.of(tester.element(find.byKey(const ValueKey('favorite-refresh-tools'))));
    await tester.binding.handlePopRoute();
    expect(route!.isCurrent, isFalse, reason: 'the actual dialog route must accept Back');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.byKey(const ValueKey('favorite-refresh-tools')),
      findsNothing,
      reason: 'manual request cancellation must remain reachable during a long metadata call',
    );
    h.site.gates['2']!.complete(_room('2', nick: 'Late result'));
    await _turn(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('favorite-refresh-message')), findsNothing);
  });

  testWidgets('closing one tools caller leaves a shared metadata owner running', (tester) async {
    final h = await _mount(tester);
    h.site.gates['2'] = Completer<LiveRoom>();
    h.site.started['2'] = Completer<void>();
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-page')), settle: false);
    await _until(tester, () => h.site.started['2']!.isCompleted);
    late Future<FollowRefreshOutcome> other;
    await tester.runAsync(() async {
      other = h.controller.refreshExact([_room('2')]);
    });
    await _turn(tester);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-close')), settle: false);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('favorite-refresh-tools')), findsNothing);
    h.site.gates['2']!.complete(_room('2', nick: 'Shared fresh'));
    FollowRefreshOutcome? result;
    unawaited(other.then((value) => result = value));
    await _until(tester, () => result != null);
    expect(result!.executed, isTrue);
    expect(result!.cancelled, isFalse);
    expect(result!.persisted, isTrue);
    expect(
      (await tester.runAsync(h.services.store.follows.all))!.firstWhere((r) => r.roomId == '2').nick,
      'Shared fresh',
    );
    expect(find.byKey(const ValueKey('favorite-refresh-message')), findsNothing);
  });

  testWidgets('page getter is captured at opening, and exact success uses actual attempted counts', (tester) async {
    final page = [_room('2')];
    final h = await _mount(tester, page: () => page);
    page
      ..clear()
      ..add(_room('1'));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-page')), settle: false);
    await _message(tester, i18n('favorite_refresh_done', args: {'count': '1', 'failed': '0'}));
    expect(h.site.requests, ['2']);
    expect(h.scopes.last.kind, 'keys');
    expect(h.scopes.last.keys, ['douyu:2']);
    await captureQaFrame(tester, 'issue323-tools-exact-success');
  });

  for (final unavailable in [true, false]) {
    testWidgets('an ${unavailable ? 'unavailable' : 'empty'} exact scope never falls back to a full refresh', (
      tester,
    ) async {
      final h = await _mount(tester, resolve: (_) async => unavailable ? null : []);
      await _tap(tester, find.byKey(const ValueKey('favorite-refresh-page')), settle: false);
      await _message(tester, i18n(unavailable ? 'favorite_refresh_invalid_scope' : 'favorite_refresh_empty'));
      expect(h.site.requests, isEmpty);
      expect(find.text(i18n('favorite_refresh_done', args: {'count': '0', 'failed': '0'})), findsNothing);
      await captureQaFrame(tester, 'issue323-tools-${unavailable ? 'unavailable' : 'empty'}');
    });
  }

  testWidgets('search selection reuses all and invert, then refreshes only the checked actual follow', (tester) async {
    final h = await _mount(tester);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-selection')));
    final row = find.byKey(const ValueKey('favorite-refresh-pick-pick-douyu:2'));
    await _shown(tester, row);
    await tester.enterText(find.byKey(const ValueKey('favorite-refresh-pick-picker-search')), '2');
    await tester.pump();
    expect(find.byKey(const ValueKey('favorite-refresh-pick-picker-history')), findsNothing);
    expect(find.byKey(const ValueKey('favorite-refresh-pick-pick-douyu:1')), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-pick-select-all')));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-pick-invert')));
    await _tap(tester, row);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-pick-confirm-many')), settle: false);
    await _message(tester, i18n('favorite_refresh_done', args: {'count': '1', 'failed': '0'}));
    expect(h.site.requests, ['2']);
  });

  testWidgets('named views require a filter, preserve literal query and combine tags with OR then text with AND', (
    tester,
  ) async {
    late StoreTag a;
    late StoreTag b;
    final h = await _mount(
      tester,
      seed: (store) async {
        a = (await store.tags.add('First'))!;
        b = (await store.tags.add('Second'))!;
        await store.tags.setTagsOf(_room('1'), [a.id]);
        await store.tags.setTagsOf(_room('2'), [b.id]);
      },
    );
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tab-1')));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-view-new')));
    await _shown(tester, find.byKey(const ValueKey('favorite-view-name')));
    await tester.enterText(find.byKey(const ValueKey('favorite-view-name')), 'View A');
    await _tap(tester, find.byKey(const ValueKey('favorite-view-save')));
    await _message(tester, i18n('favorite_view_invalid'));
    expect((await tester.runAsync(h.services.store.followRefresh.read))!.views, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('favorite-view-query')), '2');
    await _tap(tester, find.byKey(const ValueKey('favorite-view-tags')));
    await _tap(tester, find.byKey(ValueKey('favorite-refresh-tag-${a.id}')));
    await _tap(tester, find.byKey(ValueKey('favorite-refresh-tag-${b.id}')));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tags-confirm')));
    await _tap(tester, find.byKey(const ValueKey('favorite-view-save')));
    await _until(tester, () => find.byKey(const ValueKey('favorite-view-name')).evaluate().isEmpty);
    final view = (await tester.runAsync(h.services.store.followRefresh.read))!.views.single;
    expect(view.query, '2');
    expect(view.tagIds.toSet(), {a.id, b.id});
    final rooms = (await tester.runAsync(
      () => resolveFollowRefreshScope(h.services.store, FollowRefreshScope.view(view.id, view.revision)),
    ))!;
    expect(rooms.map((r) => r.roomId), ['2']);
    expect(h.site.requests, isEmpty, reason: 'saving a classification never starts a metadata refresh');
  });

  testWidgets(
    'new plans save paused; countdown validation and explicit enable stay independent of legacy auto refresh',
    (tester) async {
      final h = await _mount(tester);
      await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tab-2')));
      await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-new')));
      await _tap(tester, find.text('${i18n('favorite_refresh_scope_page')} (1)').last);
      await _shown(tester, find.byKey(const ValueKey('favorite-refresh-job-name')));
      await _until(
        tester,
        () => find.text(i18n('favorite_refresh_preview_count', args: {'count': '1'})).evaluate().isNotEmpty,
      );
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('favorite-refresh-plan-enabled'))).value, isFalse);
      await tester.enterText(find.byKey(const ValueKey('favorite-refresh-job-name')), 'Paused plan');
      await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-save')));
      await _until(tester, () => find.byKey(const ValueKey('favorite-refresh-job-name')).evaluate().isEmpty);
      var job = (await tester.runAsync(h.services.store.followRefresh.read))!.jobs.single;
      expect(job.enabled, isFalse);
      expect(job.mode, 'interval');
      expect(job.intervalMinutes, 30);
      expect(job.scope.keys, ['douyu:2']);
      await _shown(tester, find.byKey(ValueKey('favorite-refresh-job-${job.id}')));
      await _tap(tester, find.byKey(ValueKey('favorite-refresh-job-${job.id}')));
      await _tap(tester, find.text(i18n('favorite_refresh_job_edit')).last);
      await _shown(tester, find.byKey(const ValueKey('favorite-refresh-job-name')));
      await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-mode')));
      await _tap(tester, find.text(i18n('favorite_refresh_mode_countdown')).last);
      await tester.enterText(find.byKey(const ValueKey('favorite-refresh-countdown')), '0');
      await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-save')));
      await _message(tester, i18n('favorite_refresh_invalid_job'));
      await tester.enterText(find.byKey(const ValueKey('favorite-refresh-countdown')), '60');
      await _tap(tester, find.byKey(const ValueKey('favorite-refresh-plan-enabled')));
      await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-save')));
      await _until(tester, () => find.byKey(const ValueKey('favorite-refresh-job-name')).evaluate().isEmpty);
      job = (await tester.runAsync(h.services.store.followRefresh.read))!.jobs.single;
      expect(job.enabled, isTrue);
      expect(job.mode, 'countdown');
      expect(job.countdownSeconds, 60);
      expect(h.services.store.settings.get(Settings.autoRefreshFavorite), isFalse);
      expect(h.site.requests, isEmpty);
    },
  );

  testWidgets('waiting and interrupted plans never display previous or invented zero result counts', (tester) async {
    final h = await _mount(
      tester,
      seed: (store) async {
        final now = DateTime.now();
        await store.followRefresh.saveJob(
          FollowRefreshJob(
            id: 'waiting',
            name: 'Waiting plan',
            scope: const FollowRefreshScope.all(),
            nextAt: now.add(const Duration(seconds: 1)),
            enabled: true,
            lastAt: now.subtract(const Duration(hours: 1)),
            lastResult: 'completed',
            lastAttempted: 2,
            lastFailed: 1,
          ),
        );
        await store.followRefresh.claimDue(now.add(const Duration(seconds: 2)), 'fixture_owner');
        await store.followRefresh.saveJob(
          FollowRefreshJob(
            id: 'interrupted',
            name: 'Interrupted plan',
            scope: const FollowRefreshScope.all(),
            nextAt: now.add(const Duration(hours: 1)),
            lastAt: now,
            lastResult: 'interrupted',
            lastAttempted: 2,
            lastFailed: 1,
            lastCountsKnown: false,
          ),
        );
      },
    );
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tab-2')));
    await _shown(tester, find.byKey(const ValueKey('favorite-refresh-job-waiting')));
    expect(find.textContaining(i18n('favorite_refresh_state_waiting')), findsOneWidget);
    expect(find.textContaining(i18n('favorite_refresh_state_interrupted')), findsOneWidget);
    expect(
      find.textContaining(i18n('favorite_refresh_result_counts', args: {'count': '2', 'failed': '1'})),
      findsNothing,
    );
    expect(
      find.textContaining(i18n('favorite_refresh_result_counts', args: {'count': '0', 'failed': '0'})),
      findsNothing,
    );
    expect(h.site.requests, isEmpty);
    await captureQaFrame(tester, 'issue323-tools-unknown-counts');
  });

  for (final isView in [true, false]) {
    testWidgets('an editor rejects a ${isView ? 'view' : 'plan'} deleted by another connection and keeps the input', (
      tester,
    ) async {
      final dir = (await tester.runAsync(() => Directory.systemTemp.createTemp('purelive-tools-cas-')))!;
      addTearDown(() => tester.runAsync(() => dir.delete(recursive: true)));
      final h = await _mount(
        tester,
        dataRoot: dir,
        seed: (store) async {
          if (isView) {
            await store.followRefresh.saveView(FollowRefreshView(id: 'stale', name: 'Original', query: '2'));
          } else {
            await store.followRefresh.saveJob(
              FollowRefreshJob(
                id: 'stale',
                name: 'Original',
                scope: const FollowRefreshScope.all(),
                nextAt: DateTime.now().add(const Duration(hours: 1)),
              ),
            );
          }
        },
      );
      final other = (await tester.runAsync(() => LiveStore.open(dir, cipher: FakeCipher())))!;
      addTearDown(() => tester.runAsync(other.close));
      await _tap(tester, find.byKey(ValueKey('favorite-refresh-tab-${isView ? 1 : 2}')));
      await _shown(tester, find.byKey(ValueKey('favorite-refresh-${isView ? 'view' : 'job'}-stale')));
      await _tap(tester, find.byKey(ValueKey('favorite-refresh-${isView ? 'view' : 'job'}-stale')));
      await _tap(tester, find.text(i18n(isView ? 'favorite_view_edit' : 'favorite_refresh_job_edit')).last);
      final field = find.byKey(ValueKey(isView ? 'favorite-view-name' : 'favorite-refresh-job-name'));
      await _shown(tester, field);
      if (!isView) await _until(tester, () => _jobReady(tester));
      await tester.enterText(field, 'Kept input');
      await tester.runAsync(
        () => isView ? other.followRefresh.removeView('stale') : other.followRefresh.removeJob('stale'),
      );
      await tester.runAsync(() async {
        await _tap(
          tester,
          find.byKey(ValueKey(isView ? 'favorite-view-save' : 'favorite-refresh-job-save')),
          settle: false,
        );
        await Future<void>.delayed(const Duration(seconds: 1));
        await tester.pump();
      });
      final error = find.byKey(ValueKey(isView ? 'favorite-view-error' : 'favorite-refresh-job-error'));
      await _shown(tester, error);
      await tester.ensureVisible(error);
      await tester.pump();
      expect(tester.widget<TextField>(field).controller!.text, 'Kept input');
      final stored = (await tester.runAsync(other.followRefresh.read))!;
      expect(isView ? stored.views : stored.jobs, isEmpty);
      expect(h.site.requests, isEmpty);
      await captureQaFrame(tester, 'issue323-tools-stale-${isView ? 'view' : 'plan'}');
    });
  }

  testWidgets('phone absolute scheduling uses the real date and time pickers before explicit enable', (tester) async {
    final h = await _mount(tester);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tab-2')));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-new')));
    await _tap(tester, find.text('${i18n('favorite_refresh_scope_page')} (1)').last);
    final name = find.byKey(const ValueKey('favorite-refresh-job-name'));
    await _shown(tester, name);
    await _until(tester, () => _jobReady(tester));
    await tester.enterText(name, 'Once plan');
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-mode')));
    await _tap(tester, find.text(i18n('favorite_refresh_mode_once')).last);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-once-time')));
    await _shown(tester, find.byType(DatePickerDialog));
    var ok = MaterialLocalizations.of(tester.element(find.byType(DatePickerDialog))).okButtonLabel;
    await _tap(tester, find.text(ok).last);
    await _shown(tester, find.byType(TimePickerDialog));
    ok = MaterialLocalizations.of(tester.element(find.byType(TimePickerDialog))).okButtonLabel;
    await _tap(tester, find.text(ok).last);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-plan-enabled')));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-save')));
    await _until(tester, () => name.evaluate().isEmpty);
    final job = (await tester.runAsync(h.services.store.followRefresh.read))!.jobs.single;
    expect(job.mode, 'once');
    expect(job.enabled, isTrue);
    expect(job.nextAt.isUtc, isTrue);
    expect(job.nextAt.isAfter(DateTime.now()), isTrue);
    expect(h.site.requests, isEmpty);
  });

  testWidgets('TV native time input rejects silent date normalization and cancels without saving', (tester) async {
    final h = await _mount(tester, tv: true);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tab-2')));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-new')));
    await _tap(tester, find.text('${i18n('favorite_refresh_scope_page')} (1)').last);
    await _shown(tester, find.byKey(const ValueKey('favorite-refresh-job-name')));
    await _until(tester, () => _jobReady(tester));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-mode')));
    await _tap(tester, find.text(i18n('favorite_refresh_mode_once')).last);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-once-time')));
    await _shown(tester, find.byKey(const ValueKey('tv-text-input')));
    await tester.enterText(find.byKey(const ValueKey('tv-text-input')), '2026-02-30 25:10');
    await _tap(tester, find.byKey(const ValueKey('tv-input-confirm')));
    await _message(tester, i18n('favorite_refresh_invalid_job'));
    expect((await tester.runAsync(h.services.store.followRefresh.read))!.jobs, isEmpty);
    await captureQaFrame(tester, 'issue323-tools-tv-invalid-time');
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-cancel')));
    expect((await tester.runAsync(h.services.store.followRefresh.read))!.jobs, isEmpty);
  });

  for (final (size, scale, tv) in [
    (const Size(320, 720), 2.0, false),
    (const Size(740, 360), 1.5, false),
    (const Size(1280, 800), 2.0, false),
    (const Size(960, 540), 2.0, true),
  ]) {
    testWidgets('tools result and local plan state are readable at $size scale $scale tv=$tv', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _mount(
        tester,
        tv: tv,
        scale: scale,
        resolve: (_) async => null,
        seed: (store) async {
          await store.followRefresh.saveJob(
            FollowRefreshJob(
              id: 'unknown',
              name: 'Interrupted plan',
              scope: const FollowRefreshScope.all(),
              nextAt: DateTime.now().add(const Duration(hours: 1)),
              lastAt: DateTime.now(),
              lastResult: 'interrupted',
              lastCountsKnown: false,
              lastAttempted: 2,
              lastFailed: 1,
            ),
          );
        },
      );
      if (tv) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
      } else {
        await _tap(tester, find.byKey(const ValueKey('favorite-refresh-page')), settle: false);
      }
      await _message(tester, i18n('favorite_refresh_invalid_scope'));
      await captureQaFrame(tester, 'issue323-tools-error-${size.width.toInt()}');
      await tester.drag(find.byKey(const ValueKey('favorite-refresh-scroll')), const Offset(0, 600));
      await tester.pump(const Duration(seconds: 1));
      await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tab-2'), skipOffstage: false));
      final row = find.byKey(const ValueKey('favorite-refresh-job-unknown'));
      await _shown(tester, row);
      await tester.ensureVisible(row);
      await tester.pump();
      expect(find.textContaining(i18n('favorite_refresh_state_interrupted')), findsOneWidget);
      expect(
        find.textContaining(i18n('favorite_refresh_result_counts', args: {'count': '0', 'failed': '0'})),
        findsNothing,
      );
      await captureQaFrame(tester, 'issue323-tools-plan-${size.width.toInt()}');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('legacy refresh-all can close while a detail request waits without inventing a result', (tester) async {
    final h = await _mount(tester);
    h.site.gates['2'] = Completer<LiveRoom>();
    h.site.started['2'] = Completer<void>();
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-all')), settle: false);
    await _until(tester, () => h.site.started['2']!.isCompleted);
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-close')), settle: false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('favorite-refresh-tools')), findsNothing);
    h.site.gates['2']!.complete(_room('2'));
    await _turn(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('favorite-refresh-message')), findsNothing);
  });

  testWidgets('multiple tags refresh their union once without refreshing unrelated follows', (tester) async {
    late StoreTag a;
    late StoreTag b;
    final h = await _mount(
      tester,
      seed: (store) async {
        a = (await store.tags.add('A'))!;
        b = (await store.tags.add('B'))!;
        await store.tags.setTagsOf(_room('1'), [a.id]);
        await store.tags.setTagsOf(_room('2'), [a.id, b.id]);
      },
    );
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tags')));
    await _shown(tester, find.byKey(ValueKey('favorite-refresh-tag-${a.id}')));
    await _tap(tester, find.byKey(ValueKey('favorite-refresh-tag-${a.id}')));
    await _tap(tester, find.byKey(ValueKey('favorite-refresh-tag-${b.id}')));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tags-confirm')), settle: false);
    await _message(tester, i18n('favorite_refresh_done', args: {'count': '2', 'failed': '0'}));
    expect(h.site.requests.toSet(), {'1', '2'});
    expect(h.site.requests, hasLength(2));
    expect(h.scopes.last.kind, 'filter');
    expect(h.scopes.last.tagIds.toSet(), {a.id, b.id});
    await captureQaFrame(tester, 'issue323-tools-tag-union-success');
  });

  testWidgets('saved plan actions pause enable run once reschedule and remove without changing legacy settings', (
    tester,
  ) async {
    final h = await _mount(
      tester,
      seed: (store) async {
        await store.followRefresh.saveJob(
          FollowRefreshJob(
            id: 'actions',
            name: 'Actions plan',
            scope: FollowRefreshScope.keys(['douyu:2']),
            nextAt: DateTime.now().add(const Duration(hours: 1)),
          ),
        );
      },
    );
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-tab-2')));
    final row = find.byKey(const ValueKey('favorite-refresh-job-actions'));
    await _shown(tester, row);
    await _tap(tester, row);
    await _tap(tester, find.text(i18n('favorite_refresh_enable_plan_action')).last);
    await _message(tester, i18n('favorite_refresh_saved'));
    expect((await tester.runAsync(h.services.store.followRefresh.read))!.jobs.single.enabled, isTrue);
    await _until(tester, () => find.textContaining(i18n('favorite_refresh_state_scheduled')).evaluate().isNotEmpty);
    await _tap(tester, row);
    await _tap(tester, find.text(i18n('favorite_refresh_pause_plan')).last);
    await _message(tester, i18n('favorite_refresh_saved'));
    expect((await tester.runAsync(h.services.store.followRefresh.read))!.jobs.single.enabled, isFalse);
    await _until(tester, () => find.textContaining(i18n('favorite_refresh_state_paused')).evaluate().isNotEmpty);
    await _tap(tester, row);
    await _tap(tester, find.text(i18n('favorite_refresh_run_now')).last, settle: false);
    await _message(tester, i18n('favorite_refresh_done', args: {'count': '1', 'failed': '0'}));
    expect(h.site.requests, ['2']);
    expect((await tester.runAsync(h.services.store.followRefresh.read))!.jobs.single.enabled, isFalse);
    await _tap(tester, row);
    await _tap(tester, find.text(i18n('favorite_refresh_reschedule')).last);
    await _shown(tester, find.byKey(const ValueKey('favorite-refresh-job-name')));
    await _until(tester, () => _jobReady(tester));
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-mode')));
    await _tap(tester, find.text(i18n('favorite_refresh_mode_countdown')).last);
    await tester.enterText(find.byKey(const ValueKey('favorite-refresh-countdown')), '120');
    await _tap(tester, find.byKey(const ValueKey('favorite-refresh-job-save')));
    await _until(tester, () => find.byKey(const ValueKey('favorite-refresh-job-name')).evaluate().isEmpty);
    final job = (await tester.runAsync(h.services.store.followRefresh.read))!.jobs.single;
    expect(job.id, 'actions');
    expect(job.mode, 'countdown');
    expect(job.countdownSeconds, 120);
    expect(job.enabled, isFalse);
    await _shown(tester, row);
    await _tap(tester, row);
    await _tap(tester, find.text(i18n('favorite_refresh_remove')).last);
    await _tap(tester, find.text(i18n('cancel')).last);
    expect((await tester.runAsync(h.services.store.followRefresh.read))!.jobs, hasLength(1));
    await _tap(tester, row);
    await _tap(tester, find.text(i18n('favorite_refresh_remove')).last);
    await _tap(tester, find.text(i18n('delete')).last);
    await _until(tester, () => row.evaluate().isEmpty);
    expect((await tester.runAsync(h.services.store.followRefresh.read))!.jobs, isEmpty);
    expect(h.services.store.settings.get(Settings.autoRefreshFavorite), isFalse);
  });
}
