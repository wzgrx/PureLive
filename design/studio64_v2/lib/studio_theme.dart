import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

import 'atlas.dart';
import 'client_config_export.dart';
import 'storage.dart';
import 'studio_chrome_tokens.dart';

export 'studio_chrome_tokens.dart';

typedef TrailRecord = ({
  SurfaceSpec64 board,
  StudioVisit64 visit,
  String? area,
  ChannelPosition64? cursor,
  String? section,
});

/// Central reactive state driving all 1,171 UIs, 10,650 canvas boards, real
/// cross-page navigation, ZONES layout persistence, 10,650-frame gallery, and
/// 6.4 Design OS knobs.
class StudioDeskState extends ChangeNotifier {
  static const _validReviewValues = <String>{'需调整', '已审'};

  StudioDeskState(this.atlas, {String? initialBoardKey}) {
    _memo = loadDeskStorage();
    plans = Map<String, dynamic>.from((_memo['plans'] as Map?) ?? const {});
    reviews = <String, String>{};
    for (final e in ((_memo['reviews'] as Map?) ?? const {}).entries) {
      final k = e.key.toString();
      final v = e.value.toString();
      if (atlas.keys.containsKey(k) && _validReviewValues.contains(v)) {
        reviews[k] = v;
      }
    }
    notes = <String, String>{};
    for (final e in ((_memo['notes'] as Map?) ?? const {}).entries) {
      final k = e.key.toString();
      final v = e.value.toString().trim();
      if (atlas.keys.containsKey(k) && v.isNotEmpty) {
        notes[k] = v;
      }
    }
    for (final rawKey in (_memo['dirty_reviews'] as List?) ?? const []) {
      final k = rawKey.toString();
      if (atlas.keys.containsKey(k)) _dirtyReviewSeq[k] = ++_editSeq;
    }
    for (final rawKey in (_memo['dirty_notes'] as List?) ?? const []) {
      final k = rawKey.toString();
      if (atlas.keys.containsKey(k)) _dirtyNoteSeq[k] = ++_editSeq;
    }
    final frag = initialBoardKey ?? initialFragmentKey();
    final savedLast = _memo['last']?.toString();
    board =
        atlas.keys[frag] ??
        atlas.keys[savedLast] ??
        atlas.keys['route.Favorite--android'] ??
        atlas.boards.first;
    previewTool = initialQueryParam('tool');
    framesTotalCount = atlas.boards.length;
    if (atlas.loadWarnings.isNotEmpty) {
      statusNote = '资产诊断告警：${atlas.loadWarnings.join(' · ')}';
    }
    _rebuildFilteredEntries();
  }

  final Atlas64 atlas;
  late Map<String, dynamic> _memo;
  late Map<String, dynamic> plans;
  late Map<String, String> reviews;
  late Map<String, String> notes;

  late SurfaceSpec64 board;
  final List<TrailRecord> trail = <TrailRecord>[];
  StudioVisit64 visit = StudioVisit64();
  int? pendingRecording;
  ChannelPosition64? channelPosition;
  String? areaName;
  Set<String>? followedAreas;
  String? openingSection;
  String? previewTool;

  final ValueNotifier<int> editRequest = ValueNotifier<int>(0);
  final GlobalKey<PortraitRoom64State> roomKey = GlobalKey<PortraitRoom64State>();

  StudioStageMode stageMode = StudioStageMode.live;
  StudioTone tone = StudioTone.original;
  Color? customAccent;
  MaterialityTier64 materiality = MaterialityTier64.liquidGlass;
  DensityMode64 density = DensityMode64.balanced;
  MotionProfile64 motionProfile = MotionProfile64.spring;
  bool leftHandArc = false;
  double fontScale = 1.0;
  bool simulateIme = false;
  double zoom = 0.0; // 0 = auto-fit
  int revision = 0;

  bool darkChrome = true;
  bool sidebarOpen = true;
  bool inspectorOpen = true;

  String groupFilter = '';
  String packFilter = '';
  String query = '';
  bool onlyUnreviewed = false;
  List<String> filteredEntryIds = const <String>[];

  String galleryProfile = '';
  String galleryReviewFilter = '';
  int framesRenderedCount = 0;
  int framesTotalCount = 10650;
  int framesCacheBust = 0;

  bool storageSaveFailed = false;
  bool serverReviewsSynced = false;
  bool serverSaveFailed = false;
  int? _serverRevision;
  int _editSeq = 0;
  final Map<String, int> _dirtyReviewSeq = <String, int>{};
  final Map<String, int> _dirtyNoteSeq = <String, int>{};
  Future<bool>? _persistChain;
  bool _persistQueued = false;
  String? serverSyncNote;

  String compareCaptureId = 'oneplus_real';
  bool compareOverlay = false;
  double compareSplit = 0.5;
  double compareZoom = 1.0;

  String statusNote = '就绪 · 点击画布内控件即可真实跳转，长按工具可拖放布局';

  StudioChromeColors get chrome => StudioChromeColors.resolve(darkChrome);

  bool get embeddedChild => !atlas.keys.containsKey(board.key);

  List<SurfaceSpec64> get variants => [
    if (embeddedChild) board,
    ...(atlas.byEntry[board.id] ?? const <SurfaceSpec64>[]),
  ];

  String scopeFor(SurfaceSpec64 spec) =>
      spec.miniPlayer ? spec.previewRoute.key : '${spec.id}--${spec.profile}';

  String roomSlotFor(SurfaceSpec64 spec) => spec.id == 'site.iptv'
      ? 'iptv:${spec.profile}'
      : spec.previewRoute.id == 'route.ArchivePlayer'
      ? 'archive:${spec.profile}'
      : spec.tv
      ? 'room:tv'
      : spec.stage == 'vertical'
      ? 'room:vertical'
      : spec.stage == 'full' || spec.width > spec.height && !spec.wide
      ? 'room:landscape'
      : spec.wide
      ? 'room:wide'
      : 'room:portrait';

  bool supportsRoomEditorFor(SurfaceSpec64 spec) =>
      (spec.kind == 'live' && !spec.miniPlayer ||
          spec.id == 'translation.live' ||
          spec.id == 'tv.route.LivePlay' ||
          spec.id == 'route.ArchivePlayer') &&
      !const {'pip', 'lock', 'clean'}.contains(spec.stage);

  String get scope => scopeFor(board);

  String get roomSlot => roomSlotFor(board);

  bool get supportsRoomEditor => supportsRoomEditorFor(board);

  int get frameDensity => switch (density) {
    DensityMode64.gallery => 0,
    DensityMode64.balanced => 1,
    DensityMode64.hunter => 2,
  };

  Brightness get effectiveBrightness {
    if (tone == StudioTone.original) {
      return board.dark ? Brightness.dark : Brightness.light;
    }
    return tone.frameTheme >= 2 ? Brightness.dark : Brightness.light;
  }

  Color get effectiveAccent =>
      customAccent ??
      (effectiveBrightness == Brightness.dark
          ? const Color(0xFF93BAFF)
          : const Color(0xFF1E56C5));

  Map<String, int>? _reviewedByGroupCache;

  String get reviewStatus => reviews[board.key] ?? '待审';

  int get reviewedCount =>
      reviews.values.where((v) => v == '已审').length;

  Map<String, int> get reviewedByGroup =>
      _reviewedByGroupCache ??= atlas.reviewedCountByGroup(reviews);

  int reviewedCountForGroup(String groupKey) =>
      reviewedByGroup[groupKey] ?? 0;

  int reviewedCountForPack(String packId) {
    if (packId == '__ext__') {
      return atlas.extensionBoards
          .where((b) => reviews[b.key] == '已审')
          .length;
    }
    return atlas.boards
        .where((b) => atlas.packByKey[b.key]?.id == packId && reviews[b.key] == '已审')
        .length;
  }

  int boardCountForPack(String packId) {
    if (packId == '__ext__') return atlas.extensionBoardCount;
    return atlas.packById(packId)?.boardCount ?? 0;
  }

  bool jumpNextUnreviewed({
    bool respectGroupFilter = true,
    bool switchToLive = true,
  }) {
    final next = atlas.nextUnreviewedBoard(
      reviews,
      afterKey: embeddedChild ? null : board.key,
      groupFilter: respectGroupFilter ? groupFilter : '',
      packFilter: respectGroupFilter ? packFilter : '',
    );
    if (next == null) {
      statusNote = respectGroupFilter &&
              (groupFilter.isNotEmpty || packFilter.isNotEmpty)
          ? '当前筛选范围内全部画布均已审阅完毕'
          : '全部 ${atlas.boards.length} 张画布均已审阅完毕';
      notifyListeners();
      return false;
    }
    select(next, switchToLive: switchToLive);
    statusNote = '巡检跳转 · ${next.title} (${clients64[next.profile] ?? next.profile})';
    notifyListeners();
    return true;
  }

  int get boardIndex => atlas.boards.indexOf(
    embeddedChild ? atlas.byEntry[board.id]!.first : board,
  );

  List<SurfaceSpec64> get filteredGalleryBoards {
    final ids = filteredEntryIds.toSet();
    return [
      for (final x in atlas.boards)
        if (ids.contains(x.id) &&
            (galleryProfile.isEmpty || x.profile == galleryProfile) &&
            (!onlyUnreviewed || reviews[x.key] != '已审') &&
            (galleryReviewFilter.isEmpty ||
                (reviews[x.key] ?? '待审') == galleryReviewFilter))
          x,
    ];
  }

  void _writeStorage() {
    _memo['plans'] = plans;
    _memo['reviews'] = reviews;
    _memo['notes'] = notes;
    _memo['dirty_reviews'] = _dirtyReviewSeq.keys.toList();
    _memo['dirty_notes'] = _dirtyNoteSeq.keys.toList();
    if (!embeddedChild) _memo['last'] = board.key;
    final ok = saveDeskStorage(_memo);
    storageSaveFailed = !ok;
    if (!ok) {
      statusNote = '警告：浏览器本地存储写入失败（配额不足或无痕模式），请使用“导出全部审阅 JSON”保存进度';
    }
  }

  void _applyRemoteSnapshot(
    Map<String, String> remoteReviews,
    Map<String, String> remoteNotes, {
    required bool preserveDirtyOnly,
  }) {
    final nextReviews = <String, String>{};
    for (final e in remoteReviews.entries) {
      if (atlas.keys.containsKey(e.key) && _validReviewValues.contains(e.value)) {
        nextReviews[e.key] = e.value;
      }
    }
    if (preserveDirtyOnly) {
      for (final k in _dirtyReviewSeq.keys) {
        if (reviews.containsKey(k)) {
          nextReviews[k] = reviews[k]!;
        } else {
          nextReviews.remove(k);
        }
      }
    }
    final nextNotes = <String, String>{};
    for (final e in remoteNotes.entries) {
      final clean = e.value.trim();
      if (atlas.keys.containsKey(e.key) && clean.isNotEmpty) {
        nextNotes[e.key] = clean;
      }
    }
    if (preserveDirtyOnly) {
      for (final k in _dirtyNoteSeq.keys) {
        if (notes.containsKey(k)) {
          nextNotes[k] = notes[k]!;
        } else {
          nextNotes.remove(k);
        }
      }
    }
    reviews = nextReviews;
    notes = nextNotes;
  }

  Future<void> syncReviewsFromServer() async {
    if (_persistChain != null) {
      await _persistChain;
    }
    final remote = await fetchServerReviews();
    if (remote == null) {
      serverReviewsSynced = false;
      return;
    }
    // Reject stale out-of-order pull responses that trail an already observed revision.
    if (_serverRevision != null && remote.revision < _serverRevision!) {
      return;
    }
    // Re-read shared localStorage dirty markers so another tab's already-synced
    // offline edit is never replayed over newer server state.
    final latestDisk = loadDeskStorage();
    if (latestDisk.containsKey('dirty_reviews')) {
      final diskDirtyR = {
        for (final k in (latestDisk['dirty_reviews'] as List?) ?? const [])
          k.toString(),
      };
      _dirtyReviewSeq.removeWhere((k, _) => !diskDirtyR.contains(k));
    }
    if (latestDisk.containsKey('dirty_notes')) {
      final diskDirtyN = {
        for (final k in (latestDisk['dirty_notes'] as List?) ?? const [])
          k.toString(),
      };
      _dirtyNoteSeq.removeWhere((k, _) => !diskDirtyN.contains(k));
    }
    _serverRevision = remote.revision;
    serverReviewsSynced = true;
    serverSaveFailed = false;
    final hasPendingDirty =
        _dirtyReviewSeq.isNotEmpty || _dirtyNoteSeq.isNotEmpty;
    if (remote.revision > 0 || remote.reviews.isNotEmpty || remote.notes.isNotEmpty) {
      _applyRemoteSnapshot(
        remote.reviews,
        remote.notes,
        preserveDirtyOnly: true,
      );
      _reviewedByGroupCache = null;
      _rebuildFilteredEntries();
      _writeStorage();
    }
    notifyListeners();
    if (hasPendingDirty) {
      await _persistReviewsToServer();
    }
  }

  Future<bool> _persistReviewsToServer() {
    if (_dirtyReviewSeq.isEmpty && _dirtyNoteSeq.isEmpty) {
      return Future<bool>.value(true);
    }
    if (_persistChain != null) {
      _persistQueued = true;
      return _persistChain!;
    }
    final future = _drainPersistQueue();
    _persistChain = future;
    return future;
  }

  Future<bool> _drainPersistQueue() async {
    var lastOk = true;
    try {
      do {
        _persistQueued = false;
        if (_dirtyReviewSeq.isEmpty && _dirtyNoteSeq.isEmpty) break;
        lastOk = await _persistOnce();
      } while (_persistQueued && lastOk);
    } finally {
      _persistChain = null;
    }
    return lastOk;
  }

  Future<bool> _persistOnce() async {
    if (_serverRevision == null) {
      final remote = await fetchServerReviews();
      if (remote == null) {
        serverReviewsSynced = false;
        serverSaveFailed = true;
        serverSyncNote = '本机服务不可达，待恢复后同步';
        if (storageSaveFailed) {
          statusNote = '警告：浏览器本地与本机服务均保存失败，请立即导出审阅 JSON 防止丢失';
        }
        notifyListeners();
        return false;
      }
      _serverRevision = remote.revision;
      if (remote.revision > 0 || remote.reviews.isNotEmpty || remote.notes.isNotEmpty) {
        _applyRemoteSnapshot(
          remote.reviews,
          remote.notes,
          preserveDirtyOnly: true,
        );
        _reviewedByGroupCache = null;
        _rebuildFilteredEntries();
        _writeStorage();
      }
    }

    final submittedReviewSeq = Map<String, int>.of(_dirtyReviewSeq);
    final submittedNoteSeq = Map<String, int>.of(_dirtyNoteSeq);
    final snapshotReviews = Map<String, String>.of(reviews);
    final snapshotNotes = Map<String, String>.of(notes);

    var result = await saveServerReviews(
      snapshotReviews,
      snapshotNotes,
      baseRevision: _serverRevision!,
    );
    if (result.conflict &&
        result.serverReviews != null &&
        result.serverNotes != null) {
      _serverRevision = result.revision ?? _serverRevision;
      _applyRemoteSnapshot(
        result.serverReviews!,
        result.serverNotes!,
        preserveDirtyOnly: true,
      );
      _reviewedByGroupCache = null;
      _rebuildFilteredEntries();
      _writeStorage();
      final retryReviewSeq = Map<String, int>.of(_dirtyReviewSeq);
      final retryNoteSeq = Map<String, int>.of(_dirtyNoteSeq);
      result = await saveServerReviews(
        Map<String, String>.of(reviews),
        Map<String, String>.of(notes),
        baseRevision: _serverRevision!,
      );
      if (result.ok) {
        submittedReviewSeq
          ..clear()
          ..addAll(retryReviewSeq);
        submittedNoteSeq
          ..clear()
          ..addAll(retryNoteSeq);
      }
    }
    if (result.ok) {
      _serverRevision = result.revision ?? ((_serverRevision ?? 0) + 1);
      for (final e in submittedReviewSeq.entries) {
        if (_dirtyReviewSeq[e.key] == e.value) {
          _dirtyReviewSeq.remove(e.key);
        }
      }
      for (final e in submittedNoteSeq.entries) {
        if (_dirtyNoteSeq[e.key] == e.value) {
          _dirtyNoteSeq.remove(e.key);
        }
      }
      if (_dirtyReviewSeq.isNotEmpty || _dirtyNoteSeq.isNotEmpty) {
        _persistQueued = true;
      }
      _writeStorage();
      serverReviewsSynced = true;
      serverSaveFailed = false;
      serverSyncNote = '已写入本机 user_reviews.local.json (rev $_serverRevision)';
      notifyListeners();
      return true;
    }
    serverReviewsSynced = false;
    serverSaveFailed = true;
    serverSyncNote = result.conflict
        ? '本机审阅版本冲突，请刷新后重试'
        : '本机服务保存失败';
    if (storageSaveFailed) {
      statusNote = '警告：浏览器本地与本机服务均保存失败，请立即导出审阅 JSON 防止丢失';
    }
    notifyListeners();
    return false;
  }

  String exportReviewsJson() {
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'studio64-reviews/1',
      'total_boards': atlas.boards.length,
      'reviewed_count': reviewedCount,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'reviews': reviews,
      'notes': notes,
    });
  }

  Future<bool> importReviewsJson(String raw) async {
    try {
      final decoded = jsonDecode(raw) as Map;
      final incomingReviews = decoded['reviews'];
      final incomingNotes = decoded['notes'];
      if (incomingReviews is! Map && incomingNotes is! Map) {
        throw const FormatException();
      }
      var importedReviews = 0;
      var importedNotes = 0;
      if (incomingReviews is Map) {
        for (final e in incomingReviews.entries) {
          final k = e.key.toString();
          final v = e.value.toString();
          if (atlas.keys.containsKey(k) && _validReviewValues.contains(v)) {
            reviews[k] = v;
            _dirtyReviewSeq[k] = ++_editSeq;
            importedReviews++;
          }
        }
      }
      if (incomingNotes is Map) {
        for (final e in incomingNotes.entries) {
          final k = e.key.toString();
          final v = e.value.toString().trim();
          if (atlas.keys.containsKey(k) && v.isNotEmpty) {
            notes[k] = v;
            _dirtyNoteSeq[k] = ++_editSeq;
            importedNotes++;
          }
        }
      }
      _reviewedByGroupCache = null;
      _rebuildFilteredEntries();
      _writeStorage();
      final serverOk = await _persistReviewsToServer();
      if (storageSaveFailed && !serverOk) {
        statusNote =
            '警告：已导入 $importedReviews 条状态、$importedNotes 条备注到内存，但浏览器与本机服务均保存失败，刷新将丢失！';
        notifyListeners();
        return false;
      }
      statusNote = storageSaveFailed
          ? '已导入并同步本机服务（浏览器本地存储不可用）：$importedReviews 条状态、$importedNotes 条备注'
          : '已导入审阅进度：$importedReviews 条状态、$importedNotes 条备注';
      notifyListeners();
      return true;
    } catch (_) {
      statusNote = '审阅 JSON 格式无效，未导入';
      notifyListeners();
      return false;
    }
  }

  void _rebuildFilteredEntries() {
    final text = query.toLowerCase().trim();
    filteredEntryIds = atlas.byEntry.keys.where((k) {
      final e = atlas.entries[k];
      final okPack = packFilter.isEmpty ||
          (packFilter == '__ext__' ? atlas.isExtensionEntry(k) : atlas.packByEntry[k]?.id == packFilter);
      return okPack && (groupFilter.isEmpty || groupFilter == e['group']) &&
          (!onlyUnreviewed || atlas.byEntry[k]!.any((s) => reviews[s.key] != '已审')) &&
          (text.isEmpty || ('$k ${e['title']} ${e['fields']}').toLowerCase().contains(text) || text.startsWith('${k.toLowerCase()}--'));
    }).toList();
  }

  void select(
    SurfaceSpec64? target, {
    String? preview,
    String? subpage,
    bool remember = true,
    String? area,
    ChannelPosition64? cursor,
    StudioVisit64? restoreVisit,
    bool switchToLive = false,
  }) {
    if (target == null) return;
    if (remember && board.key != target.key) {
      trail.add((
        board: board,
        visit: visit,
        area: areaName,
        cursor: channelPosition,
        section: openingSection,
      ));
      if (trail.length > 64) trail.removeAt(0);
    }
    visit =
        restoreVisit ??
        (target.id == 'ui.remote.dpad' && board.id == 'route.PlaybackRemote'
            ? visit
            : null) ??
        StudioVisit64(
          parent: visit,
          recordingOrigin: target.id.startsWith('ui.record.')
              ? (visit.shelf != null ? visit : visit.recordingOrigin)
              : null,
          recording: target.id.startsWith('ui.record.')
              ? pendingRecording ??
                    (board.id.startsWith('ui.record.') ? visit.recording : null)
              : null,
        );
    pendingRecording = null;
    channelPosition = cursor;
    areaName = area;
    openingSection = cursor?.section ?? subpage;
    previewTool = preview;
    board = target;
    statusNote = '${target.title} · ${clients64[target.profile] ?? target.profile} (${target.label})';
    if (switchToLive) stageMode = StudioStageMode.live;
    revision++;
    _writeStorage();
    notifyListeners();
  }

  void jump(
    String id, {
    String? subpage,
    String? area,
    bool inPlace = false,
    bool switchToLive = false,
  }) {
    if (atlas.keys[id] != null) {
      select(atlas.keys[id], switchToLive: switchToLive);
      return;
    }
    final choices = atlas.byEntry[id];
    if (choices == null || choices.isEmpty) {
      statusNote = '样本操作 · $id';
      notifyListeners();
      return;
    }
    if (inPlace) {
      select(
        atlas.child(id, board),
        subpage: subpage,
        area: area,
        switchToLive: switchToLive,
      );
      return;
    }
    select(
      choices
              .where((s) => s.profile == board.profile && s.stage == 'main')
              .firstOrNull ??
          choices.where((s) => s.profile == board.profile).firstOrNull ??
          choices.first,
      subpage: subpage,
      area: area,
      switchToLive: switchToLive,
    );
  }

  void goBack() {
    if (trail.isEmpty) return;
    final previous = trail.removeLast();
    select(
      previous.board,
      remember: false,
      area: previous.area,
      cursor: previous.cursor,
      restoreVisit: previous.visit,
      subpage: previous.section,
    );
  }

  void move(int dir) {
    final i = boardIndex;
    final next = (i + dir) % atlas.boards.length;
    select(atlas.boards[next < 0 ? next + atlas.boards.length : next]);
  }

  void command(String id) {
    if ((id.startsWith('route.') || id.startsWith('tv.route.')) &&
        id.contains('/')) {
      final parts = id.split('/');
      jump(parts.first, subpage: parts.last, inPlace: true);
      return;
    }
    if (id == 'areaBack' &&
        (trail.isEmpty ||
            !const {
              'route.Areas',
              'route.FavoriteAreas',
            }.contains(trail.last.board.id))) {
      jump('route.Areas');
      return;
    }
    if ((id == 'back' || id == 'areaBack') && trail.isNotEmpty) {
      goBack();
      return;
    }
    if (id.startsWith('area:')) {
      jump('route.AreaRooms', area: id.substring(5), inPlace: true);
      return;
    }
    if (id.startsWith('stage:')) {
      final stage = id.split(':').last;
      final match = variants
          .where((a) => a.profile == board.profile && a.stage == stage)
          .firstOrNull;
      if (match != null) {
        select(
          match,
          subpage:
              board.id == 'route.ArchivePlayer' ||
                  (board.id == 'route.LivePlay' &&
                      (openingSection?.startsWith('history:') ?? false))
              ? openingSection
              : null,
        );
        return;
      }
      if (stage == 'pip') {
        final fallback =
            atlas.keys['route.LivePlay--android--pip'] ??
            atlas.keys['mini.translated_window--android'];
        if (fallback != null) {
          select(fallback);
          statusNote = '当前端型无独立 PiP 变体，已跳转小窗预览（${fallback.key}）';
          notifyListeners();
          return;
        }
      }
    }
    if (id == 'density') {
      final idx = (DensityMode64.values.indexOf(density) + 1) %
          DensityMode64.values.length;
      density = DensityMode64.values[idx];
      notifyListeners();
      return;
    }
    if (id == 'look') {
      final idx = (StudioTone.values.indexOf(tone) + 1) % StudioTone.values.length;
      tone = StudioTone.values[idx];
      notifyListeners();
      return;
    }
    if (id == 'reload' || id == 'refresh') {
      revision++;
      statusNote = '已重新加载当前界面';
      notifyListeners();
      return;
    }
    final next =
        const {
          'search': 'route.Search',
          'clock': 'route.History',
          'favorite': 'route.Favorite',
          'settings': 'route.Settings',
          'back': 'route.Favorite',
          'scan': 'route.QrScan',
          'filter': 'ui.chat.filter',
          'cap': 'translation.controls',
          'pip': 'route.LivePlay--android--pip',
          'flip': 'ui.room.switch',
          'quality': 'ui.room.quality-menu',
          'line': 'ui.room.line-menu',
          'stats': 'ui.chat.diagnostics',
          'snap': 'ui.room.info',
          'phrases': 'ui.chat.phrase',
          'listen': 'ui.room.audio-only',
          'sort': 'ui.home.actions',
          'style': 'route.LocalInteraction',
          'translation': 'translation.history',
          'recent': 'route.History',
          'cast': 'route.ScreenMirror',
          'record': 'route.Recorder',
        }[id] ??
        id;
    final exact = atlas.entries.keys
        .where((k) => atlas.entries[k]['title'] == next && k != board.id)
        .firstOrNull;
    jump(exact ?? next, inPlace: true);
  }

  void playTool(String key) {
    if (!tools64.containsKey(key) && key != 'home' && key != 'arrange') return;
    if (key == 'dock' && supportsIndividual64(board)) {
      triggerZoneEditor();
      return;
    }
    if (key == 'arrange') {
      select(board, preview: 'arrange', switchToLive: true);
      return;
    }
    final target = tools64[key]?.$2 ?? 'Favorite';
    final id = 'route.$target';
    final candidates = atlas.byEntry[id];
    if (candidates == null || candidates.isEmpty) return;
    final base =
        candidates
            .where((s) => s.stage == 'main' && s.profile == board.profile)
            .firstOrNull ??
        candidates.first;
    final ready = board.tv && key == 'dock'
        ? atlas.keys['tv.shell.RecordSettings--${board.profile}'] ?? base
        : board.tv && target == 'LivePlay'
        ? atlas.keys['tv.route.LivePlay--${board.profile}'] ?? base
        : base;
    select(ready, preview: key, switchToLive: true);
  }

  void triggerZoneEditor() {
    final switched = stageMode != StudioStageMode.live;
    stageMode = StudioStageMode.live;
    notifyListeners();
    void fire() {
      editRequest.value = -editRequest.value.abs() - 1;
    }

    if (switched) {
      WidgetsBinding.instance.addPostFrameCallback((_) => fire());
    } else {
      fire();
    }
  }

  void triggerRoomEditor() {
    final switched = stageMode != StudioStageMode.live;
    stageMode = StudioStageMode.live;
    notifyListeners();
    void fire() {
      roomKey.currentState?.edit(3);
    }

    if (switched) {
      WidgetsBinding.instance.addPostFrameCallback((_) => fire());
    } else {
      fire();
    }
  }

  void savePlanFor(SurfaceSpec64 spec, Map value) {
    plans[scopeFor(spec)] = value;
    statusNote = '已保存区域布局到本机浏览器';
    _writeStorage();
    notifyListeners();
  }

  void savePlan(Map value) => savePlanFor(board, value);

  void saveChromeFor(SurfaceSpec64 spec, Map value) {
    plans['chrome:${spec.profile}'] = value;
    _writeStorage();
  }

  void saveChrome(Map value) => saveChromeFor(board, value);

  void saveCaptionLayoutFor(SurfaceSpec64 spec, Map value) {
    plans['captions:${spec.profile}'] = value;
    _writeStorage();
  }

  void saveCaptionLayout(Map value) => saveCaptionLayoutFor(board, value);

  void saveRoomPlanFor(SurfaceSpec64 spec, RoomPlan plan) {
    if (!supportsRoomEditorFor(spec)) return;
    plans[roomSlotFor(spec)] = plan.toMap();
    statusNote = '已保存直播间 6 区布局';
    _writeStorage();
    notifyListeners();
  }

  void saveRoomPlan(RoomPlan plan) => saveRoomPlanFor(board, plan);

  void resetCurrentPlan() {
    plans.remove(scope);
    if (supportsRoomEditor) {
      plans.remove(roomSlot);
    }
    revision++;
    statusNote = '已恢复当前页面默认布局';
    _writeStorage();
    notifyListeners();
  }

  String exportLayoutJson() {
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'studio64/1',
      'board': embeddedChild ? atlas.byEntry[board.id]!.first.key : board.key,
      'state': reviewStatus,
      'layout': plans[scope],
      if (supportsRoomEditor) 'room': plans[roomSlot],
    });
  }

  static bool _isLockedPlacement(Object? raw) =>
      raw is List && raw.length == 6 && raw[4] == 1;

  static bool _samePlacement(Object? a, Object? b) {
    if (a is! List || b is! List || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _deepEqual(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_deepEqual(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final entry in a.entries) {
        if (!b.containsKey(entry.key) || !_deepEqual(entry.value, b[entry.key])) {
          return false;
        }
      }
      return true;
    }
    return a == b;
  }

  static const _cardLayoutKeys = <String>{
    'history',
    'columns',
    'density',
    'gap',
    'cardBadge',
    'cardState',
    'avatar',
    'cardInfo',
    'cardHeader',
    'cardTime',
    'marquee',
  };

  static bool _isCardLayoutKey(String key) {
    final sep = key.indexOf('@');
    final base = sep < 0 ? key : key.substring(0, sep);
    return _cardLayoutKeys.contains(base);
  }

  static bool _violatesWorkspaceLocks(
    Object? currentPlan,
    Map<String, dynamic>? candidatePlan,
  ) {
    if (currentPlan is! Map) return false;
    final curWs = currentPlan['workspace'];
    if (curWs is! Map) return false;
    final normCurWs = readLayout64(curWs);
    final nextWs = candidatePlan?['workspace'];
    final normNextWs = nextWs is Map
        ? readLayout64(nextWs)
        : const <String, dynamic>{};

    if (normCurWs['frozen'] == 1) {
      if (candidatePlan == null) return true;
      if (normNextWs['frozen'] != 1) return true;
      final normalizedCurrent = {
        'rails': currentPlan['rails'],
        'workspace': normCurWs,
      };
      if (!_deepEqual(normalizedCurrent, candidatePlan)) {
        return true;
      }
    }

    if (normCurWs['cardFreeze'] == 1) {
      if (candidatePlan == null || normNextWs['cardFreeze'] != 1) return true;
      final keys = <String>{...normCurWs.keys, ...normNextWs.keys};
      for (final key in keys) {
        if (!_isCardLayoutKey(key)) continue;
        if (!_deepEqual(normCurWs[key], normNextWs[key])) return true;
      }
    }

    final curItems = normCurWs['zoneItems'];
    if (curItems is Map) {
      final nextItems = normNextWs['zoneItems'];
      for (final entry in curItems.entries) {
        if (!_isLockedPlacement(entry.value)) continue;
        if (nextItems is! Map ||
            !_samePlacement(entry.value, nextItems[entry.key])) {
          return true;
        }
      }
    }
    return false;
  }

  static bool _violatesRoomPins(RoomPlan? currentRoom, RoomPlan? nextRoom) {
    if (currentRoom == null || currentRoom.pins.isEmpty) return false;
    if (nextRoom == null) return true;
    for (final pinnedId in currentRoom.pins) {
      if (!nextRoom.pins.contains(pinnedId)) return true;
      final curZone = currentRoom.zone(pinnedId);
      final nextZone = nextRoom.zone(pinnedId);
      if (curZone != nextZone || curZone < 0) return true;
      if (currentRoom.rows[curZone].indexOf(pinnedId) !=
          nextRoom.rows[nextZone].indexOf(pinnedId)) {
        return true;
      }
      if (currentRoom.anchor(pinnedId) != nextRoom.anchor(pinnedId)) {
        return true;
      }
    }
    return false;
  }

  bool importLayoutJson(String raw) {
    try {
      final m = jsonDecode(raw) as Map;
      final source = atlas.keys[m['board']];
      final candidateRoom = m['room'] != null ? RoomPlan.decode(m['room']) : null;
      if (m['format'] != 'studio64/1' ||
          source == null ||
          source.id != board.id ||
          source.miniPlayer != board.miniPlayer ||
          m['layout'] != null && !validStudioRails64(m['layout']) ||
          m['room'] != null && candidateRoom == null) {
        throw const FormatException();
      }
      final Map<String, dynamic>? candidateLayout = m['layout'] != null
          ? <String, dynamic>{
              'rails': m['layout']['rails'],
              'workspace': readLayout64(m['layout']['workspace']),
            }
          : null;

      if (_violatesWorkspaceLocks(plans[scope], candidateLayout)) {
        statusNote = '当前页面存在锁定布局，拒绝导入冲突配置';
        notifyListeners();
        return false;
      }
      if (supportsRoomEditor) {
        final currentRoom = RoomPlan.decode(plans[roomSlot]);
        if (_violatesRoomPins(currentRoom, candidateRoom)) {
          statusNote = '当前直播间存在锁定工具，拒绝导入冲突配置';
          notifyListeners();
          return false;
        }
      }

      if (candidateLayout != null) {
        plans[scope] = candidateLayout;
      } else {
        plans.remove(scope);
      }
      if (supportsRoomEditor) {
        if (candidateRoom != null) {
          plans[roomSlot] = candidateRoom.toMap();
        } else {
          plans.remove(roomSlot);
        }
      }
      revision++;
      statusNote = '已导入布局配置';
      _writeStorage();
      notifyListeners();
      return true;
    } catch (_) {
      statusNote = '配置格式或页面不匹配，未导入';
      notifyListeners();
      return false;
    }
  }

  void setReviewStatus(String value) {
    if (embeddedChild) return;
    if (value == '待审') {
      reviews.remove(board.key);
    } else {
      reviews[board.key] = value;
    }
    _dirtyReviewSeq[board.key] = ++_editSeq;
    _reviewedByGroupCache = null;
    _rebuildFilteredEntries();
    _writeStorage();
    _persistReviewsToServer();
    notifyListeners();
  }

  void setPersonalNote(String value) {
    if (embeddedChild) return;
    final clean = value.trim();
    if (clean.isEmpty) {
      notes.remove(board.key);
    } else {
      notes[board.key] = clean;
    }
    _dirtyNoteSeq[board.key] = ++_editSeq;
    _writeStorage();
    _persistReviewsToServer();
    notifyListeners();
  }

  void setStageMode(StudioStageMode mode) {
    if (stageMode == mode) return;
    stageMode = mode;
    if (mode == StudioStageMode.gallery) {
      refreshFramesStatus();
    }
    notifyListeners();
  }

  void setTone(StudioTone value) {
    if (tone == value) return;
    tone = value;
    notifyListeners();
  }

  void setCustomAccent(Color? value) {
    customAccent = value;
    notifyListeners();
  }

  void setMateriality(MaterialityTier64 value) {
    if (materiality == value) return;
    materiality = value;
    notifyListeners();
  }

  void setDensity(DensityMode64 value) {
    if (density == value) return;
    density = value;
    notifyListeners();
  }

  void setMotionProfile(MotionProfile64 value) {
    if (motionProfile == value) return;
    motionProfile = value;
    notifyListeners();
  }

  void setLeftHandArc(bool value) {
    if (leftHandArc == value) return;
    leftHandArc = value;
    revision++;
    notifyListeners();
  }

  void setFontScale(double value) {
    final clamped = (value.clamp(0.85, 2.0) * 100).round() / 100.0;
    if ((fontScale - clamped).abs() < 0.001) return;
    fontScale = clamped;
    notifyListeners();
  }

  void setSimulateIme(bool value) {
    if (simulateIme == value) return;
    simulateIme = value;
    notifyListeners();
  }

  void setZoom(double value) {
    zoom = value <= 0 ? 0.0 : value.clamp(0.25, 2.0);
    notifyListeners();
  }

  void toggleChromeBrightness() {
    darkChrome = !darkChrome;
    notifyListeners();
  }

  void toggleSidebar() {
    sidebarOpen = !sidebarOpen;
    notifyListeners();
  }

  void toggleInspector() {
    inspectorOpen = !inspectorOpen;
    notifyListeners();
  }

  void selectBoardById(
    String id, {
    String? preferredProfile,
    String? preferredStage,
  }) {
    final choices = atlas.byEntry[id];
    if (choices == null || choices.isEmpty) return jump(id, switchToLive: true);
    final p = preferredProfile ?? board.profile;
    final st = preferredStage;
    select(
      (st != null
          ? choices.where((s) => s.profile == p && s.stage == st).firstOrNull ??
                choices.where((s) => s.stage == st).firstOrNull
          : null) ??
          choices.where((s) => s.profile == p && s.stage == 'main').firstOrNull ??
          choices.where((s) => s.profile == p).firstOrNull ??
          choices.where((s) => s.stage == 'main').firstOrNull ??
          choices.first,
      switchToLive: true,
    );
  }

  String buildClientConfigJson() {
    final exportKey = embeddedChild ? atlas.byEntry[board.id]!.first.key : board.key;
    return encodeClientConfigJson64(
      boardKey: exportKey,
      brightness: effectiveBrightness.name, tone: tone.name,
      oled: tone == StudioTone.oled, highContrast: tone.isHighContrast,
      accentHex: hexOf(effectiveAccent), fontScale: fontScale,
      materiality: materiality.name, motionProfile: motionProfile.name,
      density: density.name, leftHandArc: leftHandArc,
      scope: scope, zonesPlan: plans[scope],
      roomSlot: supportsRoomEditor ? roomSlot : null,
      roomPlan: supportsRoomEditor ? plans[roomSlot] : null,
      atlas: atlas, packFilter: packFilter,
      activePack: atlas.packByKey[exportKey] ?? atlas.packByEntry[board.id],
    );
  }

  void setGroupFilter(String value) {
    final clearPack = value.isEmpty && packFilter.isNotEmpty;
    if (groupFilter == value && !clearPack) return;
    groupFilter = value;
    if (value.isNotEmpty || clearPack) packFilter = '';
    _rebuildFilteredEntries();
    notifyListeners();
  }

  void setPackFilter(String value) {
    final clearGroup = value.isEmpty && groupFilter.isNotEmpty;
    if (packFilter == value && !clearGroup) return;
    packFilter = value;
    if (value.isNotEmpty || clearGroup) groupFilter = '';
    _rebuildFilteredEntries();
    notifyListeners();
  }

  void setQuery(String value) {
    if (query == value) return;
    query = value;
    _rebuildFilteredEntries();
    notifyListeners();
  }

  void setOnlyUnreviewed(bool value) {
    if (onlyUnreviewed == value) return;
    onlyUnreviewed = value;
    _rebuildFilteredEntries();
    notifyListeners();
  }

  void setGalleryProfile(String value) {
    if (galleryProfile == value) return;
    galleryProfile = value;
    notifyListeners();
  }

  void setGalleryReviewFilter(String value) {
    if (galleryReviewFilter == value) return;
    galleryReviewFilter = value;
    notifyListeners();
  }

  Future<void> refreshFramesStatus() async {
    final info = await fetchFramesStatus();
    if (info != null) {
      framesRenderedCount = info.rendered;
      framesTotalCount = info.total;
      framesCacheBust++;
      notifyListeners();
    }
  }

  void setCompareCaptureId(String id) {
    if (compareCaptureId == id) return;
    compareCaptureId = id;
    notifyListeners();
  }

  void setCompareOverlay(bool value) {
    if (compareOverlay == value) return;
    compareOverlay = value;
    notifyListeners();
  }

  void setCompareSplit(double value) {
    compareSplit = value.clamp(0.05, 0.95);
    notifyListeners();
  }

  void setCompareZoom(double value) {
    compareZoom = value.clamp(0.5, 1.5);
    notifyListeners();
  }

  String hexOf(Color color) {
    final argb = color.toARGB32() & 0x00FFFFFF;
    return '#${argb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  @override
  void dispose() {
    editRequest.dispose();
    super.dispose();
  }
}
