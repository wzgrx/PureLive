import 'package:flutter/services.dart' show LogicalKeyboardKey, PhysicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  test('a sub-cent fraction never silently disables a spending limit', () {
    int? amount(String text) => parseTranslationBudgetCents(text, maxCents: 1000000);
    expect(amount('0'), 0);
    expect(amount(' 0.01 '), 1);
    expect(amount('1,25'), 125);
    expect(amount('1,000'), isNull);
    expect(amount('10000.00'), 1000000);
    for (final bad in ['0.001', '1e3', '-1', '10000.01', 'NaN', '']) {
      expect(amount(bad), isNull);
    }
  });

  group('LiveCaptionOverlay & Geometry', () {
    test('tight captions never reclaim a side panel or a display cutout', () {
      const view = Rect.fromLTWH(0, 0, 320, 160);
      for (final panel in [const Rect.fromLTWH(58, 0, 262, 160),
                           const Rect.fromLTWH(0, 0, 262, 160)]) {
        final safe = CaptionLayoutGeometry(
          viewport: view, videoContent: view, modalPanel: panel,
        ).computeSafeRect();
        expect(safe.overlaps(panel), isFalse);
      }
      final safe = const CaptionLayoutGeometry(
        viewport: view, videoContent: view,
        systemInsets: EdgeInsets.only(left: 260),
      ).computeSafeRect();
      expect(safe.left, greaterThanOrEqualTo(260));
      expect(safe.width, greaterThanOrEqualTo(48));
    });

    testWidgets('tight captions open history only for the translation tile', (t) async {
      var selected = 0;
      final opened = <String>[];
      final plan = WallPlan()..fillAvailable = true;
      Widget overlay(String id, CaptionLayoutGeometry geometry) => LiveCaptionOverlay(
        enabled: true, geometry: geometry, controlsVisible: false,
        appearance: const CaptionAppearanceConfig(targetFontSize: 26),
        caption: const CaptionLineModel(utteranceId: 'a', phase: StudioCaptionPhase.committed,
            sourceText: 'Next stop', targetText: '下一站'),
        onOpenTranscript: () => opened.add(id),
      );
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(
        width: 520, height: 132,
        child: MultiRoomPanel(
          value: ViewingSelection(slots: ['a','b'], layout: MatrixLayout.duo,
              active: 0, sound: 1, full: true),
          plan: plan, translationEnabled: true, translationSlot: 1,
          video: (_, __) => const SizedBox.expand(),
          captionOverlay: (id, slot, geometry) => overlay(id, geometry),
          sources: const {}, catalogue: const [], onSettings: () {}, onBack: () {},
          onChange: (v) => selected = v.active,
        ),
      )))));
      await t.pumpAndSettle();
      final history = find.bySemanticsLabel('字幕记录');
      expect(history, findsOneWidget);
      final hit = t.getRect(history);
      expect(hit.width, greaterThanOrEqualTo(48));
      // A tap on the card padding opens the transcript just like the glyph.
      await t.tapAt(hit.centerLeft + const Offset(2, 0));
      await t.pump();
      expect(opened, ['b']);
      expect(selected, 0);
      await t.tapAt(t.getTopLeft(find.byKey(const ValueKey('slot-1'))) + const Offset(18, 18));
      await t.pump();
      expect(selected, 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('tight captions stay passive when history is unavailable or locked', (t) async {
      const rect = Rect.fromLTWH(0, 0, 280, 45);
      for (final locked in [false,true]) {
        await t.pumpWidget(MaterialApp(home: Center(child: SizedBox.fromSize(
          size: rect.size, child: LiveCaptionOverlay(
            enabled: true, locked: locked, onOpenTranscript: locked ? () {} : null,
            geometry: const CaptionLayoutGeometry(viewport: rect, videoContent: rect),
            appearance: const CaptionAppearanceConfig(targetFontSize: 25),
            caption: const CaptionLineModel(utteranceId: 'b', phase: StudioCaptionPhase.committed,
                sourceText: 'Next stop', targetText: '下一站'),
          ),
        ))));
        await t.pumpAndSettle();
        expect(find.bySemanticsLabel('字幕记录'), findsNothing);
        expect(find.text('下一站'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('captions clear an expanding replay bar on its first frame', (t) async {
      const viewport = Rect.fromLTWH(0, 0, 800, 600);
      Rect? occupied;
      Widget scene(double height) => MaterialApp(
        home: LiveCaptionOverlay(
          enabled: true,
          geometry: CaptionLayoutGeometry(
            viewport: viewport,
            videoContent: viewport,
            bottomControls: Rect.fromLTWH(0, 600 - height, 800, height),
          ),
          appearance: const CaptionAppearanceConfig(),
          caption: const CaptionLineModel(
            utteranceId: 'same',
            phase: StudioCaptionPhase.committed,
            sourceText: 'Evening news',
            targetText: '晚间新闻',
          ),
          onOccupiedRectChanged: (rect) => occupied = rect,
        ),
      );
      for (final height in [76.0, 101.0, 76.0]) {
        await t.pumpWidget(scene(height));
        expect(occupied!.bottom, closeTo(600 - height - 8, .5));
      }
    });

    test('TV letterbox respects overscan and measured playback controls', () {
      const geometry = CaptionLayoutGeometry(
        viewport: Rect.fromLTWH(0, 0, 1920, 1080),
        videoContent: Rect.fromLTWH(0, 0, 1920, 900),
        letterboxBottom: Rect.fromLTWH(0, 900, 1920, 180),
      );
      final hidden = geometry.computeSafeRect(
        isTelevision: true, controlsVisible: false, preferLetterboxBottom: true,
      );
      expect(hidden.left, 96);
      expect(hidden.right, 1824);
      expect(hidden.top, greaterThanOrEqualTo(900));
      expect(hidden.bottom, 1026);
      expect(geometry.computeSafeRect(isTelevision: true).bottom, 916);
      const obstructed = CaptionLayoutGeometry(
        viewport: Rect.fromLTWH(0, 0, 1280, 720),
        videoContent: Rect.fromLTWH(0, 0, 1280, 720),
        bottomControls: Rect.fromLTWH(0, 510, 1280, 210),
      );
      expect(obstructed.computeSafeRect(isTelevision: true).bottom, 502);
    });

    testWidgets('default OFF renders zero caption UI', (t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                LiveCaptionOverlay(
                  enabled: false,
                  geometry: CaptionLayoutGeometry(
                    viewport: Rect.fromLTWH(0, 0, 393, 852),
                    videoContent: Rect.fromLTWH(0, 0, 393, 852),
                  ),
                  appearance: CaptionAppearanceConfig(),
                  caption: CaptionLineModel(
                    utteranceId: 'u1',
                    phase: StudioCaptionPhase.committed,
                    sourceText: 'Hello world',
                    targetText: '你好世界',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('你好世界'), findsNothing);
      expect(find.text('Hello world'), findsNothing);
    });

    testWidgets(
      'Douyin vertical enforces bottomInset >= max(152, measured + 8) even when locked',
      (t) async {
        const geom = CaptionLayoutGeometry(
          viewport: Rect.fromLTWH(0, 0, 393, 852),
          videoContent: Rect.fromLTWH(0, 0, 393, 852),
          topControls: Rect.fromLTWH(0, 0, 393, 54),
          streamerBar: Rect.fromLTWH(0, 708, 393, 68),
          bottomControls: Rect.fromLTWH(0, 796, 393, 56),
          lockButton: Rect.fromLTWH(321, 400, 72, 48),
        );
        final safe = geom.computeSafeRect(
          isDouyinVertical: true,
          controlsVisible: false,
        );
        expect(852.0 - safe.bottom, greaterThanOrEqualTo(152.0));
        expect(safe.bottom, lessThanOrEqualTo(700.0));
        expect(safe.right, lessThanOrEqualTo(321.0));

        t.view.physicalSize = const Size(393, 852);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);

        Rect? occupied;
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  LiveCaptionOverlay(
                    enabled: true,
                    isDouyinVertical: true,
                    locked: true,
                    controlsVisible: false,
                    geometry: geom,
                    appearance: const CaptionAppearanceConfig(),
                    caption: const CaptionLineModel(
                      utteranceId: 'k1',
                      phase: StudioCaptionPhase.committed,
                      sourceText: '오늘 방송에 와 주셔서 감사합니다!',
                      targetText: '感谢大家来看今天的直播！',
                    ),
                    onOccupiedRectChanged: (r) => occupied = r,
                  ),
                ],
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('感谢大家来看今天的直播！'), findsOneWidget);
        expect(occupied, isNotNull);
        expect(occupied!.bottom, lessThanOrEqualTo(700.0));
      },
    );

    testWidgets('draft phase never borrows or displays target translation', (
      t,
    ) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                LiveCaptionOverlay(
                  enabled: true,
                  geometry: CaptionLayoutGeometry(
                    viewport: Rect.fromLTWH(0, 0, 780, 360),
                    videoContent: Rect.fromLTWH(0, 0, 780, 360),
                  ),
                  appearance: CaptionAppearanceConfig(),
                  caption: CaptionLineModel(
                    utteranceId: 'u2',
                    phase: StudioCaptionPhase.draft,
                    sourceText: '오늘 방송에 와 주셔서…',
                    targetText: '不应显示的上一句译文',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('오늘 방송에 와 주셔서…'), findsOneWidget);
      expect(find.text('不应显示的上一句译文'), findsNothing);
    });

    testWidgets('large TextScaler (2.0x) degrades cleanly without overflow', (
      t,
    ) async {
      t.view.physicalSize = const Size(393, 221);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: const Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                LiveCaptionOverlay(
                  enabled: true,
                  geometry: CaptionLayoutGeometry(
                    viewport: Rect.fromLTWH(0, 0, 393, 221),
                    videoContent: Rect.fromLTWH(0, 0, 393, 221),
                    topControls: Rect.fromLTWH(0, 0, 393, 46),
                    bottomControls: Rect.fromLTWH(0, 165, 393, 56),
                  ),
                  appearance: CaptionAppearanceConfig(),
                  caption: CaptionLineModel(
                    utteranceId: 'scale2',
                    phase: StudioCaptionPhase.committed,
                    sourceText: 'We just cut frame time down to 4 milliseconds',
                    targetText: '我们把单帧渲染耗时压到了 4 毫秒',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });

  group('Minimal Player Bar & MultiView Single Lease', () {
    testWidgets(
      'Phone portrait bottom bar has 0 new CC buttons; wide bar mounts single CC',
      (t) async {
        // Portrait 393px: even if showTranslateButton=true, width budget hides CC
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 393,
                height: 56,
                child: LiveControlBar(
                  quality: '原画 1080P60',
                  line: '线路 1',
                  paused: false,
                  full: false,
                  showTranslateButton: true,
                  onAction: (_) {},
                ),
              ),
            ),
          ),
        );
        expect(find.byKey(const ValueKey('live-translate-cc')), findsNothing);

        // Landscape/Desktop 780px: mounts single CC button
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 780,
                height: 56,
                child: LiveControlBar(
                  quality: '原画 1080P60',
                  line: '线路 1',
                  paused: false,
                  full: true,
                  showTranslateButton: true,
                  translationActive: true,
                  onAction: (_) {},
                ),
              ),
            ),
          ),
        );
        expect(find.byKey(const ValueKey('live-translate-cc')), findsOneWidget);
      },
    );

    testWidgets(
      'MultiView decouples focus cell (slot 1) from active CC lease badge (slot 0)',
      (t) async {
        t.view.physicalSize = const Size(1100, 820);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);

        final sel = ViewingSelection(
          slots: ['r1', 'r2', 'r3', 'r4'],
          active: 1, // focus on cell 2
          sound: 0, // audio on cell 1
          layout: MatrixLayout.grid,
        );
        await t.pumpWidget(
          MaterialApp(
            home: MultiRoomPanel(
              value: sel,
              onChange: (_) {},
              video: (id, audible) =>
                  ColoredBox(color: Colors.black, key: ValueKey('v-$id')),
              sources: const {
                '关注': ['r1', 'r2', 'r3', 'r4'],
              },
              catalogue: const [
                Channel('r1', '星空ミオ', '夜歌回'),
                Channel('r2', 'DevAlex', '60fps Engine'),
                Channel('r3', '소울키친', '요리'),
                Channel('r4', '山野阿澈', '徒步'),
              ],
              onBack: () {},
              onSettings: () {},
              translationSlot: 0, // single CC lease on cell 1
              translationBadgeLabel: '日→中',
              onTranslation: () {},
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('multiview-cc-lease-0')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('multiview-cc-lease-1')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('multiview-cc-lease-2')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('multiview-cc-lease-3')),
          findsNothing,
        );
      },
    );
  });

  group('Studio Translation Settings, TV D-Pad & Recording SRT', () {
    testWidgets(
      'Standard hides localOffline segment; PureLive AI shows 5 models & committed/reserved storage bar',
      (t) async {
        t.view.physicalSize = const Size(1100, 820);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);

        var cleared = 0;
        String? removed;
        Widget buildSettings({
          required bool ai,
          required TranslationEngineMode mode,
        }) => MaterialApp(
          home: TranslationSettingsPanel(
            onBack: () {},
            isAiEdition: ai,
            mode: mode,
            targetLanguageLabel: '简体中文',
            preferExistingSubtitles: true,
            appearance: const CaptionAppearanceConfig(),
            silenceGate: StudioSilenceGateLevel.standard,
            cloudProviderSummary: 'OpenAI · gpt-4o-mini',
            maskedApiKey: 'sk-••••3f9a',
            connectionSummary: '鉴权通过 · 182 ms',
            testingConnection: false,
            usageSummary: '本地估算 ¥1.42',
            budgetLimitLabel: '¥10.00 / 天',
            glossaryRoomCount: 3,
            glossaryEntryCount: 48,
            onClearOfflineCache: () => cleared++,
            onModelDelete: (model) => removed = model.id,
            offlineModels: const [
              OfflineModelItem(
                id: 'vad',
                title: 'Silero VAD',
                subtitle: 'vad',
                diskSizeMb: 15,
                ramEstimateMb: 15,
                metadataNote: 'MIT',
                phase: OfflineModelPhase.ready,
              ),
              OfflineModelItem(
                id: 'asr',
                title: 'Streaming Zipformer INT8',
                subtitle: 'asr',
                diskSizeMb: 118,
                ramEstimateMb: 110,
                metadataNote: 'Apache-2.0',
                phase: OfflineModelPhase.ready,
              ),
              OfflineModelItem(
                id: 'ja-zh',
                title: 'MarianMT INT8（日 → 中）',
                subtitle: 'mt',
                diskSizeMb: 88,
                ramEstimateMb: 110,
                metadataNote: 'MPL-2.0',
                phase: OfflineModelPhase.downloading,
                progress: 0.64,
                downloadedMb: 56.3,
              ),
              OfflineModelItem(
                id: 'en-zh',
                title: 'MarianMT INT8（英 → 中）',
                subtitle: 'mt',
                diskSizeMb: 84,
                ramEstimateMb: 105,
                metadataNote: 'MPL-2.0',
                phase: OfflineModelPhase.notInstalled,
              ),
              OfflineModelItem(
                id: 'ko-zh',
                title: 'MarianMT INT8（韩 → 中）',
                subtitle: 'mt',
                diskSizeMb: 86,
                ramEstimateMb: 108,
                metadataNote: 'MPL-2.0',
                phase: OfflineModelPhase.notInstalled,
              ),
            ],
            deviceRamGb: 8,
            hardwareAdmitted: true,
            estimatedRuntimeRamMb: 235,
            diskCommittedMb: 133,
            diskReservedTotalMb: 221,
            companionHosts: const [],
            onModeChanged: (_) {},
            onPickTargetLanguage: () {},
            onTogglePreferExistingSubtitles: (_) {},
            onConfigureCloudProvider: () {},
            onConfigureApiKeyAndEndpoint: () {},
            onTestConnection: () {},
            onConfigureBudget: () {},
            onAppearanceChanged: (_) {},
            onPickSilenceGate: () {},
            onOpenGlossary: () {},
            onOpenCompanionPairing: () {},
          ),
        );

        // Standard: no localOffline segment
        await t.pumpWidget(
          buildSettings(ai: false, mode: TranslationEngineMode.cloudByok),
        );
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('engine-mode-localOffline')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('translate-preview-canvas')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('preview-chip-committed')),
          findsOneWidget,
        );

        // PureLive AI: localOffline segment + 5 items + P2 committed/reserved bar
        await t.pumpWidget(
          buildSettings(ai: true, mode: TranslationEngineMode.localOffline),
        );
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('engine-mode-localOffline')),
          findsOneWidget,
        );
        expect(find.text('5 项 · 已安装 2 项'), findsOneWidget);
        expect(find.text('已落盘 133 MB / 预留总计 221 MB'), findsOneWidget);
        final clear = find.text('清理临时缓存');
        await t.ensureVisible(clear);
        await t.tap(clear);
        await t.pumpAndSettle();
        expect(cleared, 0);
        await t.tap(find.text('取消').last);
        await t.pumpAndSettle();
        expect(cleared, 0);
        final delete = find.byTooltip('删除离线模型').first;
        await t.ensureVisible(delete);
        await t.tap(delete);
        await t.pumpAndSettle();
        expect(removed, isNull);
        await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('删除')));
        await t.pumpAndSettle();
        expect(removed, 'vad');
      },
    );

    testWidgets(
      'TV translation dialog maintains unique white focus inside modal and splits input/engine',
      (t) async {
        t.view.physicalSize = const Size(1280, 720);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);

        var offset = 0;
        var pairings = 0;
        var exits = 0;
        var retries = 0;
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: TvTranslationMenuDialog(
                systemBack: true,
                rowStyle: const TextStyle(fontSize: 23),
                headingStyle: const TextStyle(fontSize: 26),
                enabled: true,
                inputOrigin: TranslationInputOrigin.speechOnly,
                engineMode: TranslationEngineMode.companion,
                engineLabel: '局域网翻译主机',
                targetLanguageLabel: '简体中文',
                displayFormat: CaptionDisplayFormat.bilingual,
                capabilities: const CaptionCapabilityFlags(),
                offsetMs: 0,
                onToggleEnabled: (_) {},
                onChangeInputOrigin: (_) {},
                onChangeEngineMode: (_) {},
                onCycleTargetLanguage: (_) {},
                onChangeDisplayFormat: (_) {},
                onAdjustOffsetMs: (delta) => offset += delta,
                guardBanner: const GuardBannerModel(
                  kind: GuardBannerKind.playbackUnsupported,
                  title: '翻译连接中断',
                  message: '已有字幕仍可查看',
                  actionLabel: '重试',
                ),
                onGuardAction: () => retries++,
                onOpenCompanionPairing: () => pairings++,
                onClose: () => exits++,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('输入来源'), findsOneWidget);
        expect(find.text('推理方式'), findsOneWidget);
        expect(t.widget<Text>(find.text('输入来源')).style?.fontSize, 23);
        expect(t.widget<Text>(find.text('◀ 语音识别 ▶')).style?.fontSize, 23);
        expect(t.widget<Text>(find.text('实时字幕与翻译')).style?.fontSize, 26);
        // Count widgets with active white 2px focus border inside dialog: strictly 1!
        final boxes = t.widgetList<DecoratedBox>(find.byType(DecoratedBox));
        final whiteFocusCount = boxes.where((b) {
          final dec = b.decoration;
          if (dec is! BoxDecoration) return false;
          final border = dec.border;
          return border is Border &&
              border.top.color == Colors.white &&
              border.top.width == 2.0;
        }).length;
        expect(whiteFocusCount, 1);
        Future<void> press(LogicalKeyboardKey key) async {
          await t.sendKeyEvent(key);
          await t.pumpAndSettle();
        }
        await press(LogicalKeyboardKey.arrowRight);
        expect(retries, 0);
        await press(LogicalKeyboardKey.select);
        expect(retries, 1);
        await press(LogicalKeyboardKey.arrowDown);
        for (var i = 0; i < 5; i++) {
          await press(LogicalKeyboardKey.arrowDown);
        }
        await press(LogicalKeyboardKey.arrowLeft);
        expect(offset, -100);
        await press(LogicalKeyboardKey.arrowDown);
        await press(LogicalKeyboardKey.arrowDown);
        await press(LogicalKeyboardKey.arrowRight);
        expect(pairings, 0);
        await press(LogicalKeyboardKey.select);
        expect(pairings, 1);
        await press(LogicalKeyboardKey.arrowUp);
        await press(LogicalKeyboardKey.arrowRight);
        expect(offset, 0);
        t.view.physicalSize = const Size(480, 300);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.sendKeyEvent(LogicalKeyboardKey.goBack,
          platform: 'android', physicalKey: PhysicalKeyboardKey.escape);
      await t.pumpAndSettle();
        expect(exits, 0); // Physical Android Back belongs to the embedding.
        await press(LogicalKeyboardKey.escape);
        expect(exits, 1);
      },
    );

    testWidgets(
      'Short MultiView viewport (48px) skips layout without negative clamp crash, and edit cancel discards draft',
      (t) async {
        // P1-21: 48px viewport with 36px bottom bar returns empty safeRect without throwing.
        final shortGeom = const CaptionLayoutGeometry(
          viewport: Rect.fromLTWH(0, 0, 200, 48),
          videoContent: Rect.fromLTWH(0, 0, 200, 48),
          bottomControls: Rect.fromLTWH(0, 12, 200, 36),
        );
        expect(shortGeom.computeSafeRect().isEmpty, isTrue);

        // P1-13: Douyin 208px viewport with 48px top bar NEVER relaxes top above 56px!
        final tightDouyinGeom = const CaptionLayoutGeometry(
          viewport: Rect.fromLTWH(0, 0, 360, 208),
          videoContent: Rect.fromLTWH(0, 0, 360, 208),
          topControls: Rect.fromLTWH(0, 0, 360, 48),
        );
        expect(
          tightDouyinGeom.computeSafeRect(isDouyinVertical: true).isEmpty,
          isTrue,
        );

        // P1-13: Editing mode on empty safeRect still exposes Cancel/Done controls!
        var exitedEmptyEdit = false;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 48,
                child: LiveCaptionOverlay(
                  enabled: true,
                  editing: true,
                  geometry: shortGeom,
                  appearance: const CaptionAppearanceConfig(),
                  onEditCancel: () => exitedEmptyEdit = true,
                ),
              ),
            ),
          ),
        );
        expect(find.text('取消'), findsOneWidget);
        await t.tap(find.text('取消'));
        await t.pump();
        expect(exitedEmptyEdit, isTrue);

        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 48,
                child: LiveCaptionOverlay(
                  enabled: true,
                  geometry: shortGeom,
                  appearance: const CaptionAppearanceConfig(),
                  caption: const CaptionLineModel(
                    utteranceId: 'u-short',
                    phase: StudioCaptionPhase.committed,
                    sourceText: 'Hello',
                    targetText: '你好',
                  ),
                ),
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
        expect(find.text('你好'), findsNothing);

        // P1-23: Canceling position edit never calls onAnchorChanged.
        Offset? committedAnchor;
        var cancelled = false;
        var resets = 0;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: LiveCaptionOverlay(
                  enabled: true,
                  editing: true,
                  geometry: const CaptionLayoutGeometry(
                    viewport: Rect.fromLTWH(0, 0, 400, 300),
                    videoContent: Rect.fromLTWH(0, 0, 400, 300),
                  ),
                  appearance: const CaptionAppearanceConfig(),
                  anchor: const Offset(0.5, 1.0),
                  onAnchorChanged: (v) => committedAnchor = v,
                  onEditCancel: () => cancelled = true,
                  onEditReset: () => resets++,
                ),
              ),
            ),
          ),
        );
        await t.pump();
        final preview = find.text('感谢大家来看今天的直播！');
        final bottom = t.getCenter(preview).dy;
        await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await t.pump();
        expect(t.getCenter(preview).dy, closeTo(bottom - 8, 1));
        await t.drag(preview, const Offset(0, -40));
        await t.pump();
        expect(committedAnchor, isNull);
        await t.tap(find.text('取消'));
        await t.pump();
        expect(cancelled, isTrue);
        expect(committedAnchor, isNull);
        await t.tap(find.text('恢复默认'));
        await t.pump();
        expect(resets, 0);
        await t.tap(find.text('取消'));
        await t.pump();
        expect(resets, 0);
        await t.tap(find.text('恢复默认'));
        await t.pump();
        await t.tap(find.text('完成'));
        await t.pump();
        expect(resets, 1);
        expect(committedAnchor, isNull);
      },
    );

    testWidgets(
      'RecordingSubtitleCardSection renders yielded-for-recording & failed intact video states',
      (t) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  RecordingSubtitleCardSection(
                    job: const RecordingSubtitleView(
                      recordingId: 'r1',
                      phase: StudioRecordingSubtitlePhase.yieldedForRecording,
                      checkpointLabel: '24:10',
                    ),
                    onCancel: () {},
                  ),
                  RecordingSubtitleCardSection(
                    job: const RecordingSubtitleView(
                      recordingId: 'r2',
                      phase: StudioRecordingSubtitlePhase.failed,
                      errorReason: '云端接口超时',
                    ),
                    onRetry: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        expect(find.text('已让渡 · 等待录制结束'), findsOneWidget);
        expect(find.textContaining('24:10'), findsOneWidget);
        expect(find.text('正在优先录制直播，结束后会自动核对文件并继续生成字幕。'), findsOneWidget);
      },
    );
  });
}
