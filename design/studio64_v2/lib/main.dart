import 'dart:async' show unawaited;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

import 'atlas.dart';
import 'compare_view.dart';
import 'gallery_view.dart';
import 'inspector_panel.dart';
import 'lab_map_view.dart';
import 'live_stage.dart';
import 'native_inspect_modal.dart';
import 'studio_theme.dart';

/// Enables desktop mouse drag + wheel + trackpad scrolling across every
/// scrollable inside Studio 6.4 and embedded device frames on Flutter Web.
class StudioScrollBehavior extends MaterialScrollBehavior {
  const StudioScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  };
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final atlas = await Atlas64.load();
  runApp(PureLiveStudioApp(atlas: atlas));
}

class PureLiveStudioApp extends StatefulWidget {
  const PureLiveStudioApp({
    super.key,
    required this.atlas,
    this.initialBoardKey,
  });

  final Atlas64 atlas;
  final String? initialBoardKey;

  @override
  State<PureLiveStudioApp> createState() => _PureLiveStudioAppState();
}

class _PureLiveStudioAppState extends State<PureLiveStudioApp> {
  late final StudioDeskState _state = StudioDeskState(
    widget.atlas,
    initialBoardKey: widget.initialBoardKey,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_state.syncReviewsFromServer());
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _state,
      builder: (context, _) {
        final chrome = _state.chrome;
        final scheme = ColorScheme.fromSeed(
          seedColor: chrome.accent,
          brightness: chrome.isDark ? Brightness.dark : Brightness.light,
        ).copyWith(
          surface: chrome.panel,
          onSurface: chrome.ink,
          outlineVariant: chrome.border,
        );
        return MaterialApp(
          title: 'PureLive Studio 6.4',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const StudioScrollBehavior(),
          themeAnimationDuration: Duration.zero,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: scheme,
            fontFamily: 'StudioSans',
            scaffoldBackgroundColor: chrome.bg,
          ),
          home: StudioWorkbenchShell(state: _state),
        );
      },
    );
  }
}

class StudioWorkbenchShell extends StatefulWidget {
  const StudioWorkbenchShell({super.key, required this.state});
  final StudioDeskState state;

  @override
  State<StudioWorkbenchShell> createState() => _StudioWorkbenchShellState();
}

class _StudioWorkbenchShellState extends State<StudioWorkbenchShell> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _sidebarScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onGlobalKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onGlobalKey);
    _searchCtrl.dispose();
    _sidebarScroll.dispose();
    super.dispose();
  }

  bool _hasEditableFocus() {
    final focusCtx = FocusManager.instance.primaryFocus?.context;
    if (focusCtx == null) return false;
    if (focusCtx.widget is EditableText) return true;
    return focusCtx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _onGlobalKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent || _hasEditableFocus()) {
      return false;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      return false;
    }
    final key = event.logicalKey;
    final hw = HardwareKeyboard.instance;
    if (hw.isAltPressed &&
        !hw.isControlPressed &&
        !hw.isMetaPressed &&
        key == LogicalKeyboardKey.arrowLeft) {
      widget.state.goBack();
      return true;
    }
    if (hw.isAltPressed || hw.isControlPressed || hw.isMetaPressed) {
      return false;
    }
    if (key == LogicalKeyboardKey.bracketLeft) {
      widget.state.move(-1);
      return true;
    }
    if (key == LogicalKeyboardKey.bracketRight) {
      widget.state.move(1);
      return true;
    }
    final targetMode = switch (key) {
      LogicalKeyboardKey.digit1 => StudioStageMode.live,
      LogicalKeyboardKey.digit2 => StudioStageMode.matrix,
      LogicalKeyboardKey.digit3 => StudioStageMode.gallery,
      LogicalKeyboardKey.digit4 => StudioStageMode.compare,
      LogicalKeyboardKey.digit5 => StudioStageMode.labMap,
      _ => null,
    };
    if (targetMode != null) {
      widget.state.setStageMode(targetMode);
      return true;
    }
    return false;
  }

  Future<void> _openOverlaysPicker() async {
    final chrome = widget.state.chrome;
    String term = '';
    final key = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) {
          final rows = tools64.entries
              .toList()
              .indexed
              .where(
                (e) =>
                    '${e.$1 + 1} ${e.$2.value.$1} ${e.$2.value.$3} ${e.$2.value.$3}.dart'
                        .toLowerCase()
                        .contains(term),
              )
              .toList();
          final showHomeDrawer = term.isEmpty ||
              '左侧主菜单抽屉 home menu drawer'.contains(term);
          return Dialog(
            backgroundColor: chrome.panel,
            insetPadding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500, maxHeight: 660),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '浮层与编辑 · ${tools64.length} 个交互入口 + 主菜单',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: chrome.ink,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(c),
                          icon: Icon(Icons.close_rounded, color: chrome.inkMuted),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      autofocus: true,
                      style: TextStyle(fontSize: 13, color: chrome.ink),
                      decoration: InputDecoration(
                        hintText: '搜索浮层名称、序号或源码...',
                        hintStyle: TextStyle(color: chrome.inkSubtle),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 18,
                          color: chrome.inkSubtle,
                        ),
                        filled: true,
                        fillColor: chrome.panelElevated,
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(9),
                          borderSide: BorderSide(color: chrome.border),
                        ),
                      ),
                      onChanged: (v) =>
                          setLocal(() => term = v.trim().toLowerCase()),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      children: [
                        if (showHomeDrawer)
                          ListTile(
                            dense: true,
                            leading: Icon(
                              Icons.menu_rounded,
                              color: chrome.accent,
                            ),
                            title: Text(
                              '左侧主菜单抽屉',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: chrome.ink,
                              ),
                            ),
                            onTap: () => Navigator.pop(c, 'home'),
                          ),
                        for (final (idx, e) in rows)
                          ListTile(
                            dense: true,
                            leading: Text(
                              (idx + 1).toString().padLeft(2, '0'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: chrome.accent,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            title: Text(
                              e.value.$1,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: chrome.ink,
                              ),
                            ),
                            subtitle: Text(
                              '${e.value.$3}.dart',
                              style: TextStyle(
                                fontSize: 11,
                                color: chrome.inkMuted,
                              ),
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: chrome.inkSubtle,
                            ),
                            onTap: () => Navigator.pop(c, e.key),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || key == null) return;
    widget.state.playTool(key);
  }

  Future<void> _openTextDialog({required bool importLayout}) async {
    final state = widget.state;
    final chrome = state.chrome;
    var value = importLayout ? '' : (state.notes[state.board.key] ?? '');
    final answer = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: chrome.panel,
        title: Text(
          importLayout ? '导入当前页面布局 JSON' : '编辑本画布设计复核意见',
          style: TextStyle(fontSize: 15, color: chrome.ink),
        ),
        content: SizedBox(
          width: 440,
          child: TextFormField(
            initialValue: value,
            maxLines: 6,
            autofocus: true,
            style: TextStyle(fontSize: 13, color: chrome.ink),
            decoration: InputDecoration(
              hintText: importLayout
                  ? '粘贴从 Studio 6.4 复制的 studio64/1 布局配置'
                  : '记录差异、交互问题或调整建议...',
              hintStyle: TextStyle(color: chrome.inkSubtle),
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => value = v,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: Text(importLayout ? '应用布局' : '保存'),
          ),
        ],
      ),
    );
    if (!mounted || answer == null) return;
    if (importLayout) {
      state.importLayoutJson(answer);
    } else {
      state.setPersonalNote(answer);
    }
  }

  Future<void> _openImportReviewsDialog() async {
    final state = widget.state;
    final chrome = state.chrome;
    var value = '';
    final answer = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: chrome.panel,
        title: Text(
          '导入个人审阅进度 JSON',
          style: TextStyle(fontSize: 15, color: chrome.ink),
        ),
        content: SizedBox(
          width: 440,
          child: TextFormField(
            maxLines: 6,
            autofocus: true,
            style: TextStyle(fontSize: 13, color: chrome.ink),
            decoration: InputDecoration(
              hintText: '粘贴导出的 studio64-reviews/1 或 user_reviews.local.json 内容',
              hintStyle: TextStyle(color: chrome.inkSubtle),
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => value = v,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: const Text('导入进度'),
          ),
        ],
      ),
    );
    if (!mounted || answer == null || answer.trim().isEmpty) return;
    await state.importReviewsJson(answer);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final chrome = state.chrome;

    return Scaffold(
      backgroundColor: chrome.bg,
      body: LayoutBuilder(
          builder: (context, constraints) {
            final showSidebar = state.sidebarOpen && constraints.maxWidth >= 700;
            final showInspector =
                state.inspectorOpen && constraints.maxWidth >= 1020;
            return Column(
              children: [
                _TopCommandBar(
                  state: state,
                  showSidebar: showSidebar,
                  showInspector: showInspector,
                ),
                Expanded(
                  child: Row(
                    children: [
                      if (showSidebar)
                        _CatalogSidebar(
                          state: state,
                          searchController: _searchCtrl,
                          scrollController: _sidebarScroll,
                        ),
                      Expanded(
                        child: switch (state.stageMode) {
                          StudioStageMode.live => StudioLiveStage(
                            state: state,
                            onOpenOverlays: _openOverlaysPicker,
                            onOpenInspect: () =>
                                openNativeInspectModal(context, state),
                          ),
                          StudioStageMode.matrix => StudioMatrixView(
                            state: state,
                          ),
                          StudioStageMode.gallery => StudioGalleryView(
                            state: state,
                            onOpenInspect: (target) => openNativeInspectModal(
                              context,
                              state,
                              initialBoard: target,
                            ),
                          ),
                          StudioStageMode.compare => StudioCompareView(
                            state: state,
                            onOpenInspect: () =>
                                openNativeInspectModal(context, state),
                          ),
                          StudioStageMode.labMap => StudioLabMapView(
                            state: state,
                          ),
                        },
                      ),
                      if (showInspector)
                        StudioInspectorPanel(
                          state: state,
                          onOpenOverlays: _openOverlaysPicker,
                          onEditNote: () => _openTextDialog(importLayout: false),
                          onImportLayout: () =>
                              _openTextDialog(importLayout: true),
                          onImportReviews: _openImportReviewsDialog,
                        ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TopCommandBar extends StatelessWidget {
  const _TopCommandBar({
    required this.state,
    required this.showSidebar,
    required this.showInspector,
  });

  final StudioDeskState state;
  final bool showSidebar;
  final bool showInspector;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: chrome.panel,
        border: Border(bottom: BorderSide(color: chrome.border)),
      ),
      child: Row(
        children: [
          _ChromeIconButton(
            chrome: chrome,
            tooltip: showSidebar
                ? '收起 ${state.atlas.byEntry.length} 界面目录'
                : '展开 ${state.atlas.byEntry.length} 界面目录',
            icon: Icons.view_sidebar_outlined,
            active: showSidebar,
            onTap: state.toggleSidebar,
          ),
          const SizedBox(width: 8),
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1E56C5), Color(0xFF4F86F7)],
              ),
              borderRadius: BorderRadius.circular(7),
            ),
            child: const Text(
              '6.4',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            'PureLive Studio 6.4',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: chrome.ink,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: chrome.panelElevated,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: chrome.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final mode in StudioStageMode.values)
                        GestureDetector(
                          key: ValueKey('stage-mode-${mode.name}'),
                          onTap: () => state.setStageMode(mode),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: state.stageMode == mode
                                  ? chrome.panel
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                              border: state.stageMode == mode
                                  ? Border.all(color: chrome.borderStrong)
                                  : null,
                            ),
                            child: Text(
                              mode == StudioStageMode.gallery
                                  ? '${mode.shortLabel} · ${state.atlas.boards.length} 图墙'
                                  : '${mode.shortLabel} · ${mode.label}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: state.stageMode == mode
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: state.stageMode == mode
                                    ? chrome.ink
                                    : chrome.inkMuted,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          _ChromeIconButton(
            chrome: chrome,
            tooltip: state.darkChrome ? '切换浅色工作台外壳' : '切换深色工作台外壳',
            icon: state.darkChrome
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            active: false,
            onTap: state.toggleChromeBrightness,
          ),
          const SizedBox(width: 6),
          _ChromeIconButton(
            key: const ValueKey('toggle-inspector'),
            chrome: chrome,
            tooltip: showInspector ? '收起检查器' : '展开检查器',
            icon: Icons.tune_rounded,
            active: showInspector,
            onTap: state.toggleInspector,
          ),
        ],
      ),
    );
  }
}

class _CatalogSidebar extends StatelessWidget {
  const _CatalogSidebar({
    required this.state,
    required this.searchController,
    required this.scrollController,
  });

  final StudioDeskState state;
  final TextEditingController searchController;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final list = state.filteredEntryIds;
    final atlas = state.atlas;

    return Container(
      width: 264,
      decoration: BoxDecoration(
        color: chrome.panel,
        border: Border(right: BorderSide(color: chrome.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Text(
                  '全部界面',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: chrome.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${list.length}/${atlas.byEntry.length} · ${atlas.boards.length}图',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 11,
                      color: chrome.accent,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final pin in pins64.entries)
                  InkWell(
                    key: ValueKey('pin-${pin.key}'),
                    onTap: () => state.jump(pin.key, switchToLive: true),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: state.board.id == pin.key
                            ? chrome.accentSoft
                            : chrome.panelElevated,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: state.board.id == pin.key
                              ? chrome.accent.withValues(alpha: 0.6)
                              : chrome.border,
                        ),
                      ),
                      child: Text(
                        pin.value,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: state.board.id == pin.key
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: state.board.id == pin.key
                              ? chrome.accent
                              : chrome.inkMuted,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: SizedBox(
              height: 34,
              child: TextField(
                key: const ValueKey('sidebar-search'),
                controller: searchController,
                onChanged: state.setQuery,
                onSubmitted: (s) {
                  final trimmed = s.trim();
                  if (atlas.keys.containsKey(trimmed)) {
                    state.jump(trimmed, switchToLive: true);
                  } else if (list.isNotEmpty) {
                    state.jump(list.first, switchToLive: true);
                  }
                },
                style: TextStyle(fontSize: 12.5, color: chrome.ink),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: chrome.panelElevated,
                  hintText: '搜索 ${atlas.byEntry.length} 界面或画布键...',
                  hintStyle: TextStyle(fontSize: 12, color: chrome.inkSubtle),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 16,
                    color: chrome.inkSubtle,
                  ),
                  suffixIcon: state.query.isEmpty
                      ? null
                      : IconButton(
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: chrome.inkSubtle,
                          ),
                          onPressed: () {
                            searchController.clear();
                            state.setQuery('');
                          },
                        ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: chrome.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: chrome.border),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: PopupMenuButton<String>(
              tooltip: '按 ${atlas.groups.length} 业务模块筛选',
              onSelected: state.setGroupFilter,
              itemBuilder: (_) => [
                PopupMenuItem<String>(
                  value: '',
                  child: Text(
                    '全部 ${atlas.groups.length} 模块 (${state.reviewedCount}/${atlas.boards.length})',
                  ),
                ),
                for (final g in atlas.groups.entries)
                  PopupMenuItem<String>(
                    value: g.key,
                    child: Text(
                      '${g.value} (${state.reviewedCountForGroup(g.key)}/${atlas.boardCountByGroup[g.key] ?? 0})',
                    ),
                  ),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: chrome.panelElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: chrome.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        state.groupFilter.isEmpty
                            ? '全部 ${atlas.groups.length} 模块'
                            : (atlas.groups[state.groupFilter] ??
                                  state.groupFilter),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: chrome.ink,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.expand_more_rounded,
                      size: 16,
                      color: chrome.inkMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: StudioPackFilterStrip(state: state, compact: true),
          ),
          _WalkthroughStrip(state: state),
          Expanded(
            child: ListView.builder(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
              itemCount: list.length,
              itemBuilder: (context, index) {
                final id = list[index];
                final entry = atlas.entries[id];
                final count = atlas.byEntry[id]!.length;
                final selected = id == state.board.id;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Material(
                    color: selected ? chrome.accentSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      onTap: () => state.jump(id),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 7.5,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry['title'].toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: selected
                                      ? chrome.ink
                                      : chrome.inkMuted,
                                ),
                              ),
                            ),
                            if (atlas.isExtensionEntry(id)) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4.5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: chrome.accentSoft,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  '6.4+',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: chrome.accent,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 6),
                            Text(
                              '$count',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: selected
                                    ? chrome.accent
                                    : chrome.inkSubtle,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: chrome.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '仅看未审界面',
                    style: TextStyle(fontSize: 12, color: chrome.inkMuted),
                  ),
                ),
                Transform.scale(
                  scale: 0.78,
                  child: Switch(
                    value: state.onlyUnreviewed,
                    onChanged: state.setOnlyUnreviewed,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WalkthroughStrip extends StatelessWidget {
  const _WalkthroughStrip({required this.state});
  final StudioDeskState state;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final hasPack = state.packFilter.isNotEmpty;
    final hasGroup = state.groupFilter.isNotEmpty;
    final total = hasPack
        ? state.boardCountForPack(state.packFilter)
        : hasGroup
        ? (state.atlas.boardCountByGroup[state.groupFilter] ?? 0)
        : state.atlas.boards.length;
    final done = hasPack
        ? state.reviewedCountForPack(state.packFilter)
        : hasGroup
        ? state.reviewedCountForGroup(state.groupFilter)
        : state.reviewedCount;
    final ratio = total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    final label = hasPack
        ? (state.packFilter == '__ext__'
              ? '6.4+ 扩展'
              : (state.atlas.packById(state.packFilter)?.shortLabel ??
                    state.packFilter))
        : hasGroup
        ? (state.atlas.groups[state.groupFilter] ?? '当前模块')
        : '个人巡检进度';

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
        decoration: BoxDecoration(
          color: chrome.panelElevated,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: chrome.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$label · $done/$total',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: chrome.inkMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  key: const ValueKey('sidebar-next-unreviewed'),
                  onTap: () => state.jumpNextUnreviewed(),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: chrome.accentSoft,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: chrome.accent.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Text(
                      '下一张待审',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: chrome.accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 4,
                color: chrome.panel,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: ratio,
                  child: Container(
                    color: ratio >= 1.0 ? chrome.statusWired : chrome.accent,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChromeIconButton extends StatelessWidget {
  const _ChromeIconButton({
    super.key,
    required this.chrome,
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final StudioChromeColors chrome;
  final String tooltip;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? chrome.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(7),
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(
              icon,
              size: 16,
              color: active ? chrome.accent : chrome.inkMuted,
            ),
          ),
        ),
      ),
    );
  }
}
