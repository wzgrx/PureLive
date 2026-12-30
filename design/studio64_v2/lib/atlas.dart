import 'dart:convert';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart';
import 'package:purelive_astra_ui/studio64.dart';

const Map<String, String> clients64 = {
  'android': '安卓手机',
  'phone360': '手机 360',
  'narrow': '窄屏 320',
  'ios': 'iPhone',
  'iosland': 'iPhone 横屏',
  'land': '安卓横屏',
  'ipad': 'iPad',
  'pad': '安卓平板',
  'padmini': '小平板',
  'fold': '折叠屏',
  'androidDark': '安卓深色',
  'tv': 'Android TV',
  'fire': '电视大字',
  'tvwide': '电视宽屏',
  'windows': 'Windows',
  'mac': 'macOS',
  'linux': 'Linux',
  'miniwin': '窄窗口',
  'large': '大字体',
  'short': '短窗',
};

const Map<String, String> pins64 = {
  'route.Favorite': '关注',
  'route.LivePlay': '直播间',
  'route.Popular': '热门',
  'route.Areas': '分区',
  'route.Recorder': '录制',
  'route.Settings': '设置',
  'translation.live': '翻译',
  'tv.route.Initial': '电视',
  'proxy.hub': '代理VPN',
  'translation.zones4': '四区翻译',
  'room.zone4_tabs': '弹幕SC',
  'platforms.badges_ranks': '35平台',
  'system.resilience_matrix': '韧性边界',
  'compliance.hymt_territory_notice': '合规门禁',
  'verification.certification_dashboard': '32K认证',
  'tv.surfaceview_lifecycle': '运行韧性',
  'translation.pinned_settings': '顶固设置',
  'translation.companion_host': '伴侣主机',
  'mini.translated_window': '小窗翻译',
};

class FeaturePack64 {
  const FeaturePack64({
    required this.id,
    required this.label,
    required this.group,
    required this.source,
    required this.summary,
    this.boardCount = 0,
    this.entryCount = 0,
  });

  final String id;
  final String label;
  final String group;
  final String source;
  final String summary;
  final int boardCount;
  final int entryCount;

  String get shortLabel => switch (id) {
    'proxy_vpn' => '代理VPN',
    'translation_v2' => '四区翻译',
    'craft_64_motion' => '动效质感',
    'multi_client_chrome' => '多端适配',
    'tv_issues_362' => 'Issue修复',
    'portrait_discussion' => '竖屏弹幕SC',
    'platform_ecosystem' => '35平台生态',
    'blindspots_64' => '边界韧性',
    'blueprint_compliance' => '合规门禁',
    'blueprint_runtime' => '运行韧性',
    'mainline_v611' => '主线6.1.1',
    _ => label,
  };
}

class ParityManifest64 {
  const ParityManifest64({
    required this.raw,
    required this.clientVersion,
    required this.counts,
    required this.metrics,
    required this.githubCensus,
    required this.androidToolchain,
    required this.platforms,
    required this.issues,
    required this.mainlineFeatures,
    required this.historicalClusters,
    required this.statusSource,
  });

  final Map<String, dynamic> raw;
  final String clientVersion;
  final Map<String, dynamic> counts;
  final Map<String, dynamic> metrics;
  final Map<String, dynamic> githubCensus;
  final Map<String, dynamic> androidToolchain;
  final List<Map<String, dynamic>> platforms;
  final List<Map<String, dynamic>> issues;
  final List<Map<String, dynamic>> mainlineFeatures;
  final List<Map<String, dynamic>> historicalClusters;
  final String statusSource;

  bool get isEmpty => counts.isEmpty && platforms.isEmpty;

  static const empty = ParityManifest64(
    raw: {},
    clientVersion: '',
    counts: {},
    metrics: {},
    githubCensus: {},
    androidToolchain: {},
    platforms: [],
    issues: [],
    mainlineFeatures: [],
    historicalClusters: [],
    statusSource: '',
  );

  static Map<String, dynamic> _asMap(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};

  static List<Map<String, dynamic>> _asList(Object? v) => v is List
      ? [for (final item in v) if (item is Map) Map<String, dynamic>.from(item)]
      : const <Map<String, dynamic>>[];

  factory ParityManifest64.fromJson(Map<String, dynamic> json) {
    if (json.isEmpty) return empty;
    return ParityManifest64(
      raw: json,
      clientVersion: (json['client_version'] ?? '').toString(),
      counts: _asMap(json['counts']),
      metrics: _asMap(json['metrics']),
      githubCensus: _asMap(json['github_census']),
      androidToolchain: _asMap(json['android_toolchain']),
      platforms: _asList(json['platforms']),
      issues: _asList(json['issues']),
      mainlineFeatures: _asList(json['mainline_features']),
      historicalClusters: _asList(json['historical_clusters']),
      statusSource: (json['status_source'] ?? '').toString(),
    );
  }
}

class CompareCapture {
  const CompareCapture({
    required this.id,
    required this.title,
    required this.subtitle,
    this.assetPath,
    this.isCurrentBoardFrame = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final String? assetPath;
  final bool isCurrentBoardFrame;

  static const all = <CompareCapture>[
    CompareCapture(
      id: 'current_frame',
      title: '当前画布 6.4 渲染图',
      subtitle: '批处理缩略图 · /frames/<key>.png',
      isCurrentBoardFrame: true,
    ),
    CompareCapture(
      id: 'oneplus_real',
      title: '一加 13 实机 PJZ110',
      subtitle: 'Android 实机直截 · 关注首页',
      assetPath: 'assets/compare/oneplus_real.png',
    ),
    CompareCapture(
      id: 'following_light',
      title: '关注浅色 393',
      subtitle: '6.4 真实字体核验渲染',
      assetPath: 'assets/compare/01_following_light_393.png',
    ),
    CompareCapture(
      id: 'following_oled',
      title: '关注 OLED 393',
      subtitle: '6.4 OLED 纯黑核验渲染',
      assetPath: 'assets/compare/02_following_oled_393.png',
    ),
    CompareCapture(
      id: 'following_narrow',
      title: '窄屏 320 · 1.35x',
      subtitle: '6.4 压力态核验渲染',
      assetPath: 'assets/compare/03_following_narrow_320_135.png',
    ),
    CompareCapture(
      id: 'side_drawer',
      title: '左侧浮层抽屉',
      subtitle: '6.4 PanelHost64 核验渲染',
      assetPath: 'assets/compare/04_side_drawer_light_393.png',
    ),
    CompareCapture(
      id: 'portrait_room',
      title: '竖屏直播间 6.4',
      subtitle: '6.4 六分区实况渲染',
      assetPath: 'assets/compare/05_portrait_room_light_393.png',
    ),
    CompareCapture(
      id: 'settings_light',
      title: '设置中心浅色',
      subtitle: '6.4 12 分类语义设置',
      assetPath: 'assets/compare/06_settings_light_393.png',
    ),
    CompareCapture(
      id: 'settings_dark',
      title: '设置中心深色',
      subtitle: '6.4 暗色设置中心',
      assetPath: 'assets/compare/07_settings_dark_393.png',
    ),
  ];

  static CompareCapture byId(String id) =>
      all.firstWhere((e) => e.id == id, orElse: () => all.first);
}

class ReviewMeta64 {
  const ReviewMeta64({
    required this.observations,
    required this.nativeNotes,
    required this.paired,
    required this.compared64,
    required this.extensionReviews,
    required this.versions,
    this.stats = const <String, int>{},
    this.loadError,
  });

  final Map<String, String> observations;
  final Map<String, String> nativeNotes;
  final Map<String, Map<String, String>> paired;
  final Map<String, Map<String, String>> compared64;
  final Map<String, Map<String, String>> extensionReviews;
  final Map<String, Map<String, String>> versions;
  final Map<String, int> stats;
  final String? loadError;

  static const empty = ReviewMeta64(
    observations: {},
    nativeNotes: {},
    paired: {},
    compared64: {},
    extensionReviews: {},
    versions: {},
  );
}

/// Complete PureLive 6.4 atlas merging all 1,120 canonical identities / 10,139
/// base boards with modular 6.4+ extension Feature Packs (11 packs / 51
/// identities / 511 boards = 10,650 total boards / 1,171 identities), parity
/// manifest, and review records.
class Atlas64 {
  Atlas64._({
    required this.groups,
    required this.entries,
    required this.boards,
    required this.review,
    required this.baseBoardCount,
    required this.extensionBoardCount,
    required this.baseEntryCount,
    required this.extensionEntryCount,
    required this.packs,
    required this.extensionBoards,
    required this.packByKey,
    required this.packByEntry,
    required this.parity,
    required this.parityManifest,
    this.loadWarnings = const <String>[],
  });

  final Map<String, String> groups;
  final Map<String, dynamic> entries;
  final List<SurfaceSpec64> boards;
  final ReviewMeta64 review;
  final int baseBoardCount;
  final int extensionBoardCount;
  final int baseEntryCount;
  final int extensionEntryCount;
  final List<FeaturePack64> packs;
  final List<SurfaceSpec64> extensionBoards;
  final Map<String, FeaturePack64> packByKey;
  final Map<String, FeaturePack64> packByEntry;
  final Map<String, dynamic> parity;
  final ParityManifest64 parityManifest;
  final List<String> loadWarnings;

  bool isExtensionKey(String key) => packByKey.containsKey(key);
  bool isExtensionEntry(String id) => packByEntry.containsKey(id);

  FeaturePack64? packById(String id) {
    for (final p in packs) {
      if (p.id == id) return p;
    }
    return null;
  }

  late final Map<String, SurfaceSpec64> keys = {
    for (final b in boards) b.key: b,
  };

  late final Map<String, List<SurfaceSpec64>> byEntry = () {
    final m = <String, List<SurfaceSpec64>>{};
    for (final b in boards) {
      (m[b.id] ??= <SurfaceSpec64>[]).add(b);
    }
    return m;
  }();

  late final Map<String, int> boardCountByGroup = () {
    final m = <String, int>{};
    for (final b in boards) {
      m[b.group] = (m[b.group] ?? 0) + 1;
    }
    return m;
  }();

  late final Map<String, int> entryCountByGroup = () {
    final m = <String, int>{};
    for (final id in byEntry.keys) {
      final g = entries[id]['group'] as String;
      m[g] = (m[g] ?? 0) + 1;
    }
    return m;
  }();

  static bool freezeEffects(SurfaceSpec64 target) =>
      !target.portraitPlayer &&
      !const {
        'route.DanmakuSettings',
        'setting.portrait_display',
        'ui.room.portrait-fit',
      }.contains(target.id);

  Map<String, int> reviewedCountByGroup(Map<String, String> reviews) {
    final counts = {for (final group in groups.keys) group: 0};
    for (final b in boards) {
      if (reviews[b.key] == '已审' && counts.containsKey(b.group)) {
        counts[b.group] = counts[b.group]! + 1;
      }
    }
    return counts;
  }

  SurfaceSpec64? nextUnreviewedBoard(
    Map<String, String> reviews, {
    String? afterKey,
    String groupFilter = '',
    String packFilter = '',
  }) {
    final start = afterKey == null
        ? 0
        : boards.indexWhere((b) => b.key == afterKey) + 1;
    for (var offset = 0; offset < boards.length; offset++) {
      final b = boards[(start + offset) % boards.length];
      if (groupFilter.isNotEmpty && b.group != groupFilter) continue;
      if (packFilter == '__ext__' && !isExtensionKey(b.key)) continue;
      if (packFilter.isNotEmpty &&
          packFilter != '__ext__' &&
          packByKey[b.key]?.id != packFilter) {
        continue;
      }
      if (reviews[b.key] != '已审') return b;
    }
    return null;
  }

  SurfaceSpec64? child(String route, SurfaceSpec64 host) {
    final options = byEntry[route];
    if (options == null || options.isEmpty) return null;
    final same = options.where((o) => o.profile == host.profile);
    final exact =
        same.where((o) => o.stage == 'main').firstOrNull ?? same.firstOrNull;
    if (exact != null) return exact;
    final base =
        options.where((o) => o.stage == 'main').firstOrNull ?? options.first;
    return SurfaceSpec64([
      [route, host.profile, if (base.stage != 'main') base.stage].join('--'),
      host.width,
      host.height,
      host.dark,
      ...base.board.skip(4),
    ], base.record);
  }

  SurfaceSpec64 variantForProfile(
    String entryId,
    String targetProfile, {
    required Size fallbackSize,
    required bool fallbackDark,
  }) {
    final options = byEntry[entryId] ?? const <SurfaceSpec64>[];
    final same = options.where((o) => o.profile == targetProfile);
    final exact =
        same.where((o) => o.stage == 'main').firstOrNull ?? same.firstOrNull;
    if (exact != null) return exact;
    final base =
        options.where((o) => o.stage == 'main').firstOrNull ?? options.first;
    return SurfaceSpec64([
      [
        entryId,
        targetProfile,
        if (base.stage != 'main') base.stage,
      ].join('--'),
      fallbackSize.width,
      fallbackSize.height,
      fallbackDark,
      ...base.board.skip(4),
    ], base.record);
  }

  static Future<void>? _fontNotice;
  static Future<void> _registerFontNotice() async {
    try {
      final text = await rootBundle.loadString('fonts/OFL.txt');
      LicenseRegistry.addLicense(() async* {
        yield LicenseEntryWithLineBreaks(const ['Studio 字体'], text);
      });
    } catch (_) {}
  }

  static Future<Atlas64> load() async {
    await (_fontNotice ??= _registerFontNotice());
    final data =
        jsonDecode(await rootBundle.loadString('assets/catalog.json')) as Map;
    final entries = Map<String, dynamic>.from(data['entries'] as Map);

    for (final pair in const {
      'music-rename': 'music-list',
      'music-delete': 'music-list',
      'music-add': 'music-playlists',
      'music-import': 'music-playlists',
      'music-import-url': 'music-playlists',
      'music-save': 'music-now',
      'song': 'music-now',
      'music-source': 'music-daily',
      'music-clear': 'music-recent',
      'music-mode': 'music-now',
      'music-quality': 'music-player',
      'music-queue': 'music-player',
      'video-login': 'video-mine',
      'video-order': 'video-space',
      'video-favorite': 'video-detail',
      'video-actions': 'video-history',
      'video-confirm': 'video-history',
      'unfollow-season': 'video-season',
      'unfollow-creator': 'video-space',
      'video-comments': 'video-detail',
      'video-parts': 'video-player',
      'video-quality': 'video-player',
    }.entries) {
      final base = 'ui.tv.${pair.value}';
      entries['ui.tv.${pair.key}']['backplate'] = [base, entries[base]];
    }

    for (final (page, choices) in [
      ('video-recommended', ['动态', '推荐', '热门', '换一批']),
      ('video-popular', ['动态', '推荐', '热门', '刷新']),
      (
        'video-areas',
        [
          '全部',
          '动画',
          '音乐',
          '舞蹈',
          '游戏',
          '知识',
          '科技',
          '运动',
          '汽车',
          '生活',
          '美食',
          '动物',
          '鬼畜',
          '影视',
          '排行榜',
        ],
      ),
      ('video-comments', ['热门', '最新']),
      ('video-favorite', ['稍后欣赏=已收藏 · 移出', '户外纪录片=加入', '音乐现场=加入']),
      ('music-playlists', ['新建歌单', '导入歌单', '同步收藏夹']),
      ('exit', ['取消', '退出应用']),
    ]) {
      entries['ui.tv.$page']['modes']['main']['options'] = choices;
    }

    entries['ui.tv.video-detail']['modes']['scroll1']['options'] =
        entries['ui.tv.video-detail']['modes']['main']['options'];
    entries['ui.tv.text']['modes']['main'] = {
      'name': '编辑列表',
      'layout': 'form',
      'options': ['列表名称=我的歌单', '确认'],
      'note': '',
    };
    entries['ui.tv.keyboard']['modes']['main'] = {
      'name': '输入文字',
      'layout': 'form',
      'options': ['名称=请输入名称', '确认'],
      'note': '',
    };

    final portraitLabels = StudioVideoModes64.portrait.values.toList();
    for (final (key, options) in [
      ('ui.room.fit', [...StudioVideoModes64.labels, '水平镜像-']),
      ('ui.room.portrait-fit', portraitLabels),
      ('ui.multi.aspect', StudioVideoModes64.wallLabels),
    ]) {
      final entry = entries[key] as Map;
      entry['modes']['main']['options'] = options;
      if (key.startsWith('ui.room.')) {
        entry['fields'] = key == 'ui.room.fit'
            ? StudioVideoModes64.labels
            : portraitLabels;
      }
    }

    for (final (key, labels, index) in [
      ('setting.video_fit', StudioVideoModes64.labels, 0),
      ('setting.portrait_display', portraitLabels, 1),
    ]) {
      final config = entries[key]['config'] as Map;
      config['options'] = List<String>.of(labels)
        ..[index] = config['initial'] as String;
    }

    entries['route.Settings']['directory'] = <String, dynamic>{
      for (final String key in entries.keys)
        if (key.startsWith('setting.') ||
            key.startsWith('search.') ||
            key.startsWith('route.') && key != 'route.Settings' ||
            key == 'translation.service' ||
            key == 'translation.settings')
          key: entries[key],
    };
    final directory = entries['route.Settings']['directory'] as Map;
    for (final key in directory.keys.where(
      (s) => s.startsWith('search.') || s.startsWith('setting.'),
    )) {
      entries[key] = {...directory[key] as Map, 'directory': directory};
    }

    final names = <String, List<String>>{};
    for (final String key in directory.keys) {
      if (!key.startsWith('setting.') && !key.startsWith('search.')) continue;
      (names[directory[key]['title']] ??= []).add(key);
    }

    for (final String key in entries.keys.toList()) {
      if (!key.startsWith('category.') && !key.startsWith('subpage.')) continue;
      final item = entries[key] as Map;
      final labels = item['fields'] as List;
      final ids = <String>[];
      for (final name in labels) {
        final candidates = (names[name] ?? [])
            .where(
              (k) =>
                  key.startsWith('subpage.') ||
                  directory[k]['fields'].first == item['title'],
            )
            .toList();
        if (candidates.length > 1 &&
            candidates.contains('setting.pip_auto_fps')) {
          candidates.retainWhere(
            (k) =>
                k ==
                (ids.contains('setting.pip_danmaku')
                    ? 'setting.pip_auto_fps'
                    : 'setting.danmaku_auto_fps'),
          );
        }
        if (candidates.length != 1 || ids.contains(candidates.first)) {
          throw FormatException('设置分组缺少唯一入口 $key / $name');
        }
        ids.add(candidates.first);
      }
      entries[key] = {...item, 'directory': directory, 'members': ids};
    }

    entries['route.RecordSettings'] = {
      ...entries['route.RecordSettings'] as Map,
      'directory': directory,
      'members': entries['category.recording']['members'],
    };
    entries['route.LocalInteraction'] = {
      ...entries['route.LocalInteraction'] as Map,
      'directory': directory,
      'members': [
        for (final String key in directory.keys)
          if (key.startsWith('search.local_') &&
              directory[key]['fields'].first == '弹幕与屏蔽' &&
              key != 'search.local_interaction_entry')
            key,
      ],
    };
    for (final String key in entries.keys.toList()) {
      if (key.startsWith('ui.settings.') ||
          key.startsWith('ui.record.') ||
          key == 'detail.transient') {
        entries[key] = {...entries[key] as Map, 'directory': directory};
      }
    }

    final baseBoards = [
      for (final row in data['boards'] as List)
        SurfaceSpec64(row, entries[row.first.split('--').first]),
    ];
    final baseKeys = {for (final b in baseBoards) b.key};
    final baseEntryCount = entries.length;
    if (baseBoards.length != 10139 ||
        baseKeys.length != 10139 ||
        baseEntryCount != 1120) {
      throw const FormatException('Studio 6.4 基准画布索引不完整');
    }

    final groups = <String, String>{
      for (final e in (data['groups'] as Map).entries)
        e.key.toString(): e.value.toString(),
    };

    final ext = await _loadExtensions(
      baseKeys: baseKeys,
      baseEntries: entries,
      groups: groups,
    );
    for (final key in const [
      'proxy.hub',
      'proxy.nodes',
      'proxy.tv',
      'translation.pinned_settings',
      'translation.companion_host',
      'translation.engines_v2',
      'translation.hud_dual',
      'translation.zones4',
      'translation.model_governance',
      'compliance.distribution_flavors',
    ]) {
      if (entries.containsKey(key)) directory[key] = entries[key];
    }
    final mergedBoards = <SurfaceSpec64>[...baseBoards, ...ext.boards];

    final review = await _loadReviewMeta();
    final parityRaw = await _loadParityManifest();
    final warnings = <String>[
      if (ext.warning != null) ext.warning!,
      if (review.loadError != null) review.loadError!,
      if (parityRaw.isEmpty) 'parity_manifest.json 为空或加载失败',
    ];
    final atlas = Atlas64._(
      groups: groups,
      entries: entries,
      boards: mergedBoards,
      review: review,
      baseBoardCount: baseBoards.length,
      extensionBoardCount: ext.boards.length,
      baseEntryCount: baseEntryCount,
      extensionEntryCount: ext.entryCount,
      packs: ext.packs,
      extensionBoards: ext.boards,
      packByKey: ext.packByKey,
      packByEntry: ext.packByEntry,
      parity: parityRaw,
      parityManifest: ParityManifest64.fromJson(parityRaw),
      loadWarnings: warnings,
    );
    if (atlas.keys.length != mergedBoards.length ||
        atlas.byEntry.length != entries.length) {
      throw const FormatException('Studio 6.4 画布索引不完整');
    }
    return atlas;
  }

  static Future<
    ({
      List<FeaturePack64> packs,
      List<SurfaceSpec64> boards,
      Map<String, FeaturePack64> packByKey,
      Map<String, FeaturePack64> packByEntry,
      int entryCount,
      String? warning,
    })
  >
  _loadExtensions({
    required Set<String> baseKeys,
    required Map<String, dynamic> baseEntries,
    required Map<String, String> groups,
  }) async {
    try {
      final raw = await rootBundle.loadString('assets/catalog_extensions.json');
      if (raw.trim().isEmpty) {
        return (
          packs: const <FeaturePack64>[],
          boards: const <SurfaceSpec64>[],
          packByKey: const <String, FeaturePack64>{},
          packByEntry: const <String, FeaturePack64>{},
          entryCount: 0,
          warning: 'catalog_extensions.json 内容为空',
        );
      }
      final decoded = jsonDecode(raw) as Map;
      final rawPacks = decoded['packs'] as List? ?? const [];
      final rawGroups = decoded['groups'] as Map? ?? const {};
      final rawEntries = decoded['entries'] as Map? ?? const {};
      final rawBoards = decoded['boards'] as List? ?? const [];

      final pendingGroups = <String, String>{
        for (final e in rawGroups.entries)
          if (!groups.containsKey(e.key.toString()))
            e.key.toString(): e.value.toString(),
      };
      final allGroupKeys = <String>{...groups.keys, ...pendingGroups.keys};

      final basePackDefs = <String, FeaturePack64>{};
      for (final item in rawPacks) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString();
        final group = (item['group'] ?? '').toString();
        if (id.isEmpty ||
            basePackDefs.containsKey(id) ||
            !allGroupKeys.contains(group)) {
          continue;
        }
        basePackDefs[id] = FeaturePack64(
          id: id,
          label: (item['label'] ?? id).toString(),
          group: group,
          source: (item['source'] ?? '').toString(),
          summary: (item['summary'] ?? '').toString(),
        );
      }

      final candidateEntries = <String, Map<String, dynamic>>{};
      final candidatePackByEntry = <String, FeaturePack64>{};
      final seenKeys = Set<String>.of(baseKeys);

      for (final e in rawEntries.entries) {
        final id = e.key.toString();
        if (id.isEmpty || baseEntries.containsKey(id) || e.value is! Map) {
          continue;
        }
        final map = Map<String, dynamic>.from(e.value as Map);
        final packId = (map['pack'] ?? '').toString();
        final group = (map['group'] ?? '').toString();
        final pack = basePackDefs[packId];
        if (pack == null || !allGroupKeys.contains(group)) continue;
        candidateEntries[id] = map;
        candidatePackByEntry[id] = pack;
      }

      final extBoards = <SurfaceSpec64>[];
      final extPackByKey = <String, FeaturePack64>{};
      final usedEntries = <String>{};
      final boardCountByPack = <String, int>{};
      for (final row in rawBoards) {
        if (row is! List || row.length != 8) continue;
        final key = row.first.toString();
        final entryId = key.split('--').first;
        final record = candidateEntries[entryId];
        final pack = candidatePackByEntry[entryId];
        if (key.isEmpty || record == null || pack == null) continue;
        if (!seenKeys.add(key)) continue;
        extBoards.add(SurfaceSpec64(row, record));
        extPackByKey[key] = pack;
        usedEntries.add(entryId);
        boardCountByPack[pack.id] = (boardCountByPack[pack.id] ?? 0) + 1;
      }

      final entryCountByPack = <String, int>{};
      for (final id in usedEntries) {
        final packId = candidatePackByEntry[id]!.id;
        entryCountByPack[packId] = (entryCountByPack[packId] ?? 0) + 1;
      }

      final finalizedPacks = <String, FeaturePack64>{};
      final packList = <FeaturePack64>[];
      for (final p in basePackDefs.values) {
        final built = FeaturePack64(
          id: p.id,
          label: p.label,
          group: p.group,
          source: p.source,
          summary: p.summary,
          boardCount: boardCountByPack[p.id] ?? 0,
          entryCount: entryCountByPack[p.id] ?? 0,
        );
        finalizedPacks[p.id] = built;
        packList.add(built);
      }

      // Commit groups and accepted entries atomically only after full validation.
      final usedGroups = <String>{
        for (final id in usedEntries)
          (candidateEntries[id]!['group'] ?? '').toString(),
        for (final p in packList) p.group,
      };
      for (final e in pendingGroups.entries) {
        if (usedGroups.contains(e.key)) {
          groups[e.key] = e.value;
        }
      }
      final resolvedByEntry = <String, FeaturePack64>{};
      for (final id in usedEntries) {
        baseEntries[id] = candidateEntries[id]!;
        resolvedByEntry[id] = finalizedPacks[candidatePackByEntry[id]!.id]!;
      }
      final resolvedByKey = <String, FeaturePack64>{
        for (final e in extPackByKey.entries)
          e.key: finalizedPacks[e.value.id]!,
      };

      return (
        packs: packList,
        boards: extBoards,
        packByKey: resolvedByKey,
        packByEntry: resolvedByEntry,
        entryCount: usedEntries.length,
        warning: null,
      );
    } catch (err) {
      return (
        packs: const <FeaturePack64>[],
        boards: const <SurfaceSpec64>[],
        packByKey: const <String, FeaturePack64>{},
        packByEntry: const <String, FeaturePack64>{},
        entryCount: 0,
        warning: '扩展画布索引加载失败：$err',
      );
    }
  }

  static Future<Map<String, dynamic>> _loadParityManifest() async {
    try {
      final raw = await rootBundle.loadString('assets/parity_manifest.json');
      if (raw.trim().isEmpty) return const <String, dynamic>{};
      final decoded = jsonDecode(raw);
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  static Map<String, Map<String, String>> _parseNestedStringMap(Object? raw) {
    final out = <String, Map<String, String>>{};
    if (raw is! Map) return out;
    for (final e in raw.entries) {
      final key = e.key.toString();
      final v = e.value;
      if (v is Map) {
        out[key] = {
          for (final sub in v.entries) sub.key.toString(): sub.value.toString(),
        };
      } else if (v is List && v.isNotEmpty && v.first is Map) {
        final first = v.first as Map;
        out[key] = {
          for (final sub in first.entries)
            sub.key.toString(): sub.value.toString(),
        };
      }
    }
    return out;
  }

  static Future<ReviewMeta64> _loadReviewMeta() async {
    try {
      final raw = await rootBundle.loadString('assets/review_meta.json');
      final decoded = jsonDecode(raw) as Map;
      final obs = <String, String>{
        for (final e in (decoded['observations'] as Map? ?? const {}).entries)
          e.key.toString(): e.value.toString(),
      };
      final nat = <String, String>{
        for (final e in (decoded['native'] as Map? ?? const {}).entries)
          e.key.toString(): e.value.toString(),
      };
      final pair = _parseNestedStringMap(decoded['paired']);
      final cmp64 = _parseNestedStringMap(decoded['compared64']);
      final extRev = _parseNestedStringMap(decoded['extension_reviews']);
      final ver = <String, Map<String, String>>{};
      for (final e in (decoded['versions'] as Map? ?? const {}).entries) {
        final v = e.value as Map;
        ver[e.key.toString()] = {
          'neon': (v['neon'] ?? '').toString(),
          'old': (v['old'] ?? '').toString(),
        };
      }
      final stats = <String, int>{
        for (final e in (decoded['stats'] as Map? ?? const {}).entries)
          if (e.value is num) e.key.toString(): (e.value as num).toInt(),
      };
      return ReviewMeta64(
        observations: obs,
        nativeNotes: nat,
        paired: pair,
        compared64: cmp64,
        extensionReviews: extRev,
        versions: ver,
        stats: stats,
      );
    } catch (err) {
      return ReviewMeta64(
        observations: const {},
        nativeNotes: const {},
        paired: const {},
        compared64: const {},
        extensionReviews: const {},
        versions: const {},
        loadError: 'review_meta.json 加载失败：$err',
      );
    }
  }
}
