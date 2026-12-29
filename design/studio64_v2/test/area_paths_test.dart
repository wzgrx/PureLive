// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

import 'support/live_path.dart';
import 'support/tv_media_path.dart';
import 'support/entry_path.dart';
import 'support/replay_path.dart';
import 'support/replay_sheet_path.dart';
import 'support/archive_player_path.dart';
import 'support/history_path.dart';
import 'support/migration_path.dart';
import 'support/moderation_path.dart';
import 'support/setting_results_path.dart';
import 'support/category_path.dart';
import 'support/wall_path.dart';
import 'support/search_path.dart';
import 'support/record_path.dart';
import 'support/backup_path.dart';
import 'support/about_path.dart';
import 'support/release_path.dart';
import 'support/device_path.dart';
import 'support/fit_path.dart';
import 'support/receiver_path.dart';
import 'support/settings_path.dart';
import 'support/extension_path.dart';

void main() => batch(0, 1);

void batch(int shard, int total) {
  testWidgets(
    'Area catalogue and rooms keep the active page and its editable regions',
    (t) async {
      final all = (await t.runAsync(() => Atlas64.load()))!;
      final output = Platform.environment['PL64_AREA_WALK'];
      final dir = output == null
          ? null
          : (Directory(output)..createSync(recursive: true));
      final keyFile = Platform.environment['PL64_VISIT_KEYS'];
      final keys = keyFile == null
          ? Platform.environment['PL64_VISITS']?.split(',').toSet()
          : File(keyFile).readAsLinesSync().toSet();
      // Avoid evicting the first avatars before the featured tab is opened.
      final cache = PaintingBinding.instance.imageCache;
      final ceiling = cache.maximumSizeBytes;
      cache.maximumSizeBytes = 320 << 20;
      addTearDown(() => cache.maximumSizeBytes = ceiling);
      final images = <String, ImageProvider>{};
      final results = <String, Object>{};
      final failed = <String>[];
      final view = GlobalKey();
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      final ctx = t.element(find.byType(Scaffold));
      await t.runAsync(() async {
        for (final (family, path) in [
          ('StudioSans', 'samples/NotoSansSC.ttf'),
          (
            'packages/purelive_astra_ui/PureLiveMedia',
            'packages/purelive_astra_ui/assets/PureLiveMedia.ttf',
          ),
          ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
        ]) {
          await (FontLoader(
            family,
          )..addFont(Future.value(await rootBundle.load(path)))).load();
        }
        for (final f in Directory('samples').listSync().whereType<File>()) {
          final id = f.uri.pathSegments.last;
          if (id.startsWith('sheet') || id.endsWith('ttf')) continue;
          images[id] = FileImage(f);
          await precacheImage(images[id]!, ctx);
        }
      });
      Finder word(String s) => find.text(s, findRichText: true);
      Finder tip(String s) => find.byTooltip(s);
      final shadows = debugDisableShadows;
      debugDisableShadows = false;
      try {
        final chosen = all.boards.where(
          (s) => keys == null || keys.contains(s.key),
        );
        for (final (ordinal, spec) in chosen.indexed) {
          if (ordinal % total != shard) continue;
          final category =
              spec.id.startsWith('category.') || spec.id.startsWith('subpage.');
          final tvMedia =
              spec.id.startsWith('ui.tv.video-') ||
              spec.id.startsWith('ui.tv.music-') ||
              const {
                'detail.tvRestore',
                'detail.tvUpdate',
                'ui.tv.exit',
                'ui.tv.mode',
                'ui.tv.text',
                'ui.tv.keyboard',
                'ui.tv.song',
                'ui.tv.anime',
                'ui.tv.series',
                'ui.tv.unfollow-season',
                'ui.tv.unfollow-creator',
              }.contains(spec.id);
          final entryPage = const {
            'route.HuyaCookie',
            'route.DouyuAccountCookie',
            'route.DouyinCookie',
            'route.TwitchCookie',
            'route.YyCookie',
            'route.Soop',
            'route.DouyuCookie',
            'route.KuaishouCookie',
            'route.SettingsAccount',
            'route.Toolbox',
            'route.BiliBiliQRLogin',
            'route.BiliBiliWebLogin',
          }.contains(spec.id);
          final replayPage = const {
            'route.VideoCatalog',
            'route.HuyaArchives',
            'route.DouyuVod',
            'route.ReplayArchives',
            'ui.media.platforms',
            'detail.videoBrowser',
            'ui.replay.douyu',
            'ui.replay.creator',
            'detail.archiveFind',
            'detail.archiveEmpty',
            'detail.archiveMore',
            'detail.archiveEnd',
          }.contains(spec.id);
          final archivePlayer = const {
            'route.ArchivePlayer',
            'ui.replay.controls',
            'ui.replay.seek',
            'detail.seek',
          }.contains(spec.id);
          final replaySheet = const {
            'ui.replay.clear',
            'ui.replay.date',
            'ui.replay.collection',
            'ui.replay.speed',
            'ui.replay.speed-panel',
            'ui.replay.scenes',
            'ui.replay.date-range',
            'ui.media.filter',
            'ui.media.author-order',
          }.contains(spec.id);
          final providerPage =
              spec.id.startsWith('site.') && spec.id != 'site.iptv';
          final extensionPage = all.isExtensionEntry(spec.id);
          if (!extensionPage &&
              !providerPage &&
              !replaySheet &&
              !archivePlayer &&
              !replayPage &&
              !entryPage &&
              !category &&
              !tvMedia &&
              !const {
                'ui.settings.search',
                'route.Mine',
                'route.SignIn',
                'route.UserManage',
                'route.FollowBatch',
                'route.SettingsDanmuShield',
                'route.DanmakuSettings',
                'route.SettingsHotAreas',
                'route.History',
                'route.WatchJournal',
                'route.Areas',
                'route.FavoriteAreas',
                'route.AreaRooms',
                'route.Popular',
                'route.LivePlay',
                'route.Multiview',
                'route.Search',
                'route.Settings',
                'route.Backup',
                'route.About',
                'ui.remote.receiver',
                'ui.remote.dpad',
                'route.VersionPage',
                'route.VersionHistory',
                'setting.video_fit',
                'setting.portrait_display',
                'ui.room.fit',
                'ui.room.portrait-fit',
                'ui.multi.aspect',
                'ui.tv.multi-actions',
                'ui.tv.multi-confirm',
                'ui.tv.multi-danmaku',
                'ui.tv.multi-help',
                'ui.tv.multi-layout',
                'ui.tv.multi-line',
                'ui.tv.multi-link',
                'ui.tv.multi-options',
                'ui.tv.multi-overlay',
                'ui.tv.multi-quality',
                'ui.tv.multi-record',
                'ui.tv.overlay-choice',
                'ui.tv.overlay-preset',
                'ui.tv.shared-overlay',
                'route.RemoteSync',
                'route.PlaybackRemote',
                'route.ScreenMirror',
                'route.Recorder',
                'route.RecordPage',
              }.contains(spec.id))
            continue;
          if (output == null && spec.profile != 'narrow') continue;
          final steps = <String>[];
          final commands = <String>[];
          final room = spec.id == 'route.AreaRooms';
          final popular = spec.id == 'route.Popular';
          final standard = spec.stage == 'main';
          final capture = dir == null
              ? null
              : (Directory('${dir.path}/${spec.key}')
                  ..createSync(recursive: true));
          Future<void> ready() async {
            await t.pump();
            await t.pump(const Duration(milliseconds: 515));
            await t.pump(const Duration(milliseconds: 180));
            final error = t.takeException();
            if (error != null)
              throw StateError(error.toString().split('\n').first);
          }

          Future<void> press(Finder f) async {
            expect(f.hitTestable(), findsWidgets, reason: spec.key);
            await t.tap(f.hitTestable().first);
            await ready();
          }

          Future<void> check(String name, Finder f) async {
            expect(f, findsWidgets, reason: spec.key + ' ' + name);
            // A control in the outer Studio navigator can be tapped but is
            // absent from a screenshot of the device. Reject that evidence.
            expect(
              f.evaluate().any((element) {
                var inside = false;
                element.visitAncestorElements((parent) {
                  inside = identical(parent, view.currentContext);
                  return !inside;
                });
                return inside;
              }),
              isTrue,
              reason: 'Outside device frame: ' + spec.key + ' / ' + name,
            );
            steps.add(name);
            if (capture == null) return;
            final box =
                view.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
            await t.runAsync(() async {
              final img = await box.toImage(pixelRatio: 1);
              try {
                final bytes = (await img.toByteData(
                  format: ui.ImageByteFormat.png,
                ))!;
                File('${capture.path}/$name.png')
                    .writeAsBytesSync(bytes.buffer.asUint8List());
              } finally {
                img.dispose();
              }
            });
          }

          Future<void> reveal(Finder f) async {
            if (f.hitTestable().evaluate().isNotEmpty) return;
            final editor = find.byKey(const ValueKey('area-panel-null'));
            if (editor.evaluate().isNotEmpty) {
              await t.scrollUntilVisible(
                f,
                75,
                scrollable: find
                    .descendant(of: editor, matching: find.byType(Scrollable))
                    .first,
                maxScrolls: 10,
              );
            }
            await t.ensureVisible(f.first);
            await ready();
          }

          final areas = <String>[];
          final parentVisit = StudioVisit64();
          int? recording;

          Future<void> load([SurfaceSpec64? target, String? section]) async {
            t.view.physicalSize = Size(spec.width, spec.height);
            await t.pumpWidget(
              MaterialApp(
                debugShowCheckedModeBanner: false,
                home: RepaintBoundary(
                  key: view,
                  child: SurfaceFrame64(
                    spec: target ?? spec,
                    initial: target == null
                        ? parentVisit.shelfLayout
                        : const {},
                    visit:
                        target == null ||
                            (target.id == 'ui.remote.dpad' &&
                                spec.id == 'route.PlaybackRemote')
                        ? parentVisit
                        : target.id.startsWith('ui.record.')
                        ? StudioVisit64(
                            parent: parentVisit,
                            recordingOrigin: parentVisit.shelf != null
                                ? parentVisit
                                : parentVisit.recordingOrigin,
                            recording: recording,
                          )
                        : StudioVisit64(parent: parentVisit),
                    entrySection: target == null
                        ? parentVisit.recordTab
                        : section,
                    recordingSelection: target == null ? null : recording,
                    onRecordingSelected: (index) => recording = index,
                    key: UniqueKey(),
                    onAction: commands.add,
                    reduce: Atlas64.freezeEffects(target ?? spec),
                    fontFamily: 'StudioSans',
                    image: (name) => images[name]!,
                    onFunctionalAreas: (a) {
                      areas
                        ..clear()
                        ..addAll(a);
                    },
                  ),
                ),
              ),
            );
            await ready();
          }

          // A child is opened only after its real entry dispatched the route.
          // If Studio has no standalone plate for this device, host that same
          // route's component in the current window, retaining size and theme.
          Future<void> open(String? route) async {
            if (route == null) {
              await load();
              return;
            }
            expect(commands.last, route);
            final parts = route.split('/');
            final child = all.child(parts.first, spec)!;
            expect(child.profile, spec.profile);
            expect((child.width, child.height), (spec.width, spec.height));
            await load(
              child,
              parts.length > 1 ? parts.skip(1).join('/') : null,
            );
          }

          try {
            await load();
            final visit = switch (spec.id) {
              _ when extensionPage => visitExtension,
              _ when category => visitCategory,
              _ when tvMedia => visitTvMedia,
              _ when archivePlayer => visitArchivePlayer,
              _ when replaySheet => visitReplaySheet,
              _ when replayPage => visitReplay,
              _ when entryPage => visitEntry,
              'ui.settings.search' => visitSettingResults,
              'route.SettingsDanmuShield' ||
              'route.DanmakuSettings' ||
              'route.SettingsHotAreas' => visitModeration,
              'route.Mine' ||
              'route.SignIn' ||
              'route.UserManage' ||
              'route.FollowBatch' => visitMigration,
              'route.History' || 'route.WatchJournal' => visitHistory,
              'route.Backup' => visitBackup,
              'route.About' => visitAbout,
              'ui.remote.receiver' || 'ui.remote.dpad' => visitReceiver,
              'route.VersionPage' || 'route.VersionHistory' => visitRelease,
              'setting.video_fit' ||
              'setting.portrait_display' ||
              'ui.room.fit' ||
              'ui.room.portrait-fit' ||
              'ui.multi.aspect' ||
              'ui.tv.multi-actions' ||
              'ui.tv.multi-confirm' ||
              'ui.tv.multi-danmaku' ||
              'ui.tv.multi-help' ||
              'ui.tv.multi-layout' ||
              'ui.tv.multi-line' ||
              'ui.tv.multi-link' ||
              'ui.tv.multi-options' ||
              'ui.tv.multi-overlay' ||
              'ui.tv.multi-quality' ||
              'ui.tv.multi-record' ||
              'ui.tv.overlay-choice' ||
              'ui.tv.overlay-preset' ||
              'ui.tv.shared-overlay' => visitFit,
              'route.RemoteSync' ||
              'route.PlaybackRemote' ||
              'route.ScreenMirror' => visitDevice,
              'route.Settings' => visitSettings,
              'route.RecordPage' || 'route.Recorder' => visitRecord,
              _ => null,
            };
            if (visit != null) {
              await visit(
                t,
                spec.stage,
                areas,
                commands,
                ready,
                press,
                check,
                reveal,
                open,
              );
              continue;
            }
            if (spec.id == 'route.Search') {
              await visitSearch(
                t,
                spec.stage,
                areas,
                commands,
                ready,
                press,
                check,
                reveal,
              );
              continue;
            }
            if (spec.id == 'route.Multiview') {
              await visitWall(t, spec.stage, ready, press, check, reveal);
              continue;
            }
            if (providerPage) {
              await visitLiveRoom(
                t,
                spec.stage,
                commands,
                ready,
                press,
                check,
                provider: true,
                localOnly: const {
                  'site.inke',
                  'site.weibo',
                  'site.liveme',
                }.contains(spec.id),
                television: spec.tv,
              );
              continue;
            }
            if (spec.id == 'route.LivePlay') {
              await visitLiveRoom(t, spec.stage, commands, ready, press, check);
              continue;
            }
            await press(tip('编辑工具'));
            await check('zones', word('区域布局'));
            final expected = room
                ? ['分区与平台', '关注与筛选', '房间卡片', if (spec.wide) '主导航']
                : ['页头栏目', '筛选工具', popular ? '房间卡片' : '分区卡片', '主导航'];
            expect(areas, expected);
            for (final (i, title) in expected.indexed) {
              final row = word('0${i + 1}  $title');
              await reveal(row);
              await press(row);
              await check(
                'region-${i + 1}',
                i == 2 ? word('锁定卡片布局') : tip('返回区域'),
              );
              if (i == 2 && standard) {
                await press(word('锁定卡片布局'));
                expect(word('卡片间距'), findsNothing);
                await press(word('锁定卡片布局'));
                expect(word('卡片间距'), findsOneWidget);
              }
              await press(tip('返回区域'));
            }
            await press(word('取消'));
            await press(tip('排序'));
            await check('sort', word('排序方式'));
            await press(word(room || popular ? '人气优先' : '直播间数量'));
            if (popular) {
              if (tip('全部平台').evaluate().isNotEmpty) {
                await press(tip('全部平台'));
                await check('platform', word('切换直播平台'));
              }
              await press(word('快手'));
              await check('network', word('正在热播'));
              expect(word('快手').hitTestable(), findsWidgets);
              await press(word('哔哩哔哩'));
            } else if (!room) {
              await press(word('全部平台'));
              await check('platform', word('直播平台'));
              await press(word('斗鱼'));
              await check('filtered', word('斗鱼'));
            }
            if (spec.stage == 'error' || spec.stage == 'empty') {
              await load();
              if (spec.stage == 'error') {
                await press(word('详情'));
                await check(
                  'error-info',
                  find.byKey(const ValueKey('area-failure-detail')),
                );
                await press(word('收起详情'));
                expect(word('收起详情'), findsNothing);
              }
              final action = spec.stage == 'error'
                  ? '重试'
                  : room
                  ? '返回分区'
                  : '刷新';
              await press(word(action));
              if (action == '返回分区') {
                expect(commands.last, 'route.Areas');
                steps.add('route.Areas');
              } else {
                await check('retry', find.byType(GridView));
              }
            }
            if (standard) {
              await load();
              final card = word(
                room || popular
                    ? '风起雪山，等日照金山'
                    : spec.id == 'route.FavoriteAreas'
                    ? '自然'
                    : '户外',
              );
              await t.longPress(card.hitTestable().first);
              await ready();
              await check('hold-card', word('锁定卡片布局'));
              await press(word('取消'));
              if (room) {
                await press(tip('关注分区 · 户外'));
                await check('follow', tip('已关注 · 户外'));
              }
              if (room || popular) {
                await press(tip('批量关注'));
                await check('batch', tip('取消多选'));
                await press(word('全选'));
                await press(word('取消全选'));
                await press(tip('取消多选'));
              }
              if (room) {
                Future<void> drag(Finder from, Offset to) async {
                  final handle = t.getCenter(from.hitTestable().first);
                  final gesture = await t.startGesture(handle);
                  await t.pump(const Duration(milliseconds: 550));
                  await gesture.moveTo(to);
                  await t.pump(const Duration(milliseconds: 65));
                  await gesture.up();
                  await ready();
                }

                final origin = t.getCenter(tip('已关注 · 户外'));
                final search = t.getCenter(tip('搜索').hitTestable().first);
                await drag(tip('已关注 · 户外'), search.translate(-68, 0));
                await check('reorder', tip('已关注').hitTestable());
                expect(
                  t.getCenter(tip('已关注').hitTestable()).dy,
                  lessThan(origin.dy - 15),
                );
                await press(tip('已关注'));
                await drag(tip('关注分区'), origin);
                await check('restored', tip('关注分区 · 户外').hitTestable());
                expect(
                  word('关注分区').evaluate().isNotEmpty ||
                      word('关注').evaluate().isNotEmpty,
                  isTrue,
                );
                await press(tip('关注分区 · 户外'));
                expect(tip('已关注 · 户外'), findsOneWidget);
              }
              await press(card);
              expect(
                commands.last,
                room || popular
                    ? 'route.LivePlay'
                    : spec.id == 'route.FavoriteAreas'
                    ? 'area:自然'
                    : 'area:户外',
              );
              steps.add('tap-card');
            }
          } catch (e, st) {
            final err = e.toString().split('\n').take(5).join(' ');
            failed.add(spec.key);
            steps.add(
              'ERROR ' +
                  err +
                  ' ' +
                  st
                      .toString()
                      .split('\n')
                      .firstWhere(
                        (l) => l.contains('area_paths_test'),
                        orElse: () => '',
                      ),
            );
            if (failed.length <= 6) print('${spec.key} ${steps.last}');
          } finally {
            results[spec.key] = {'steps': steps, 'actions': commands};
            if (dir != null)
              File(
                '${dir.path}/${total == 1 ? 'visits' : 'visits-$shard'}.json',
              ).writeAsStringSync(jsonEncode(results));
            await t.pumpWidget(const SizedBox());
            await t.pump(const Duration(seconds: 1));
          }
        }
      } finally {
        debugDisableShadows = shadows;
      }
      print('area paths ${results.length} · errors ${failed.length}');
      expect(results, isNotEmpty);
      expect(failed, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 45)),
  );
}
