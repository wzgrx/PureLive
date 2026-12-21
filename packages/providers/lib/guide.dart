import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:xml/xml.dart' show XmlException;
import 'package:xml/xml_events.dart';

/// XMLTV times with a numeric offset are real instants, even across midnight.
/// XMLTV uses UTC when an offset is absent.
DateTime? readGuideTime(String text) {
  final parts = RegExp(
    r'^(\d{4})(\d\d)(\d\d)(\d\d)?(\d\d)?(\d\d)?\s*(?:([+-])(\d\d):?(\d\d)|Z|UTC)?$',
    caseSensitive: false,
  ).firstMatch(text.trim());
  if (parts == null) return null;
  int number(int n) => int.parse(parts[n] ?? '0');
  final value = DateTime.utc(
    number(1),
    number(2),
    number(3),
    number(4),
    number(5),
    number(6),
  );
  if (value.month != number(2) ||
      value.day != number(3) ||
      number(4) > 23 ||
      number(5) > 59 ||
      number(6) > 59 ||
      number(8) > 23 ||
      number(9) > 59)
    return null;
  final delta = Duration(hours: number(8), minutes: number(9));
  return (parts[7] == '-' ? value.add(delta) : value.subtract(delta)).toLocal();
}

String normalizedName(String name) => name
    .toLowerCase()
    .split('@')
    .first
    .replaceAll(RegExp(r'\.(?:cn|hk|tv|tw)$'), '')
    .replaceAll(RegExp(r'[\s_\-·]'), '')
    .replaceAll('＋', '+')
    .replaceFirst(RegExp(r'(?:\((?:\d+p|hd|sd)\)|超高清|高清|频道)$'), '');

class GuideSnapshot {
  const GuideSnapshot(this.programmes, this.names, this.count);
  final Map<String, String> programmes;
  final Map<String, String> names;
  final int count;
}

/// Stream XMLTV fields so a multi-day guide doesn't retain a full DOM.
/// Both import paths build the same cache, including its compact record format.
GuideSnapshot parseGuide(String document) {
  if (document.length > 48 * 1024 * 1024) {
    throw const FormatException('节目单格式或长度异常');
  }
  final data = document.trimLeft();
  final index = _GuideIndex();
  if (data.startsWith('{') || data.startsWith('[')) {
    index.readJson(jsonDecode(data));
  } else {
    if (data.contains('<!ENTITY')) throw const FormatException('节目单格式或长度异常');
    try {
      index.readXml(data);
    } on XmlException {
      throw const FormatException('节目单格式或长度异常');
    }
  }
  return index.finish();
}

class _GuideIndex {
  final channels = <String, Set<String>>{};
  final listings = <String, Map<int, Programme>>{};
  int count = 0;

  void alias(String id, String name) {
    if (id.isEmpty || name.isEmpty || id == name) return;
    (channels[id] ??= <String>{}).add(name);
  }

  void add(String id, DateTime? start, DateTime? stop, String title, {
    String subtitle = '', String category = '', String episode = '',
    String description = '', String catchup = '',
  }) {
    if (id.isEmpty || title.isEmpty || start == null || stop == null ||
        !start.isBefore(stop)) return;
    final list = listings[id] ??= <int, Programme>{};
    final key = start.millisecondsSinceEpoch;
    if (!list.containsKey(key) && ++count > 400000) {
      throw const FormatException('节目单过大');
    }
    final extra = {subtitle, category, episode}..removeAll(['', title, description]);
    final detail = [
      if (extra.isNotEmpty) extra.join(' · '),
      if (description.isNotEmpty) description,
    ].join('\n');
    list[key] = Programme(start, stop, title, detail: detail, catchupId: catchup);
  }

  void readXml(String xml) {
    String id = '', field = '', archive = '', record = '';
    int depth = 0, recordDepth = 0;
    DateTime? begin, end;
    final fields = <String, String>{};
    final buffer = StringBuffer();
    const programmeFields = {'title', 'desc', 'sub-title', 'category', 'episode-num'};
    for (final event in parseEvents(xml, validateNesting: true, validateDocument: true)) {
      if (event is XmlStartElementEvent) {
        if (event.isSelfClosing) continue;
        depth++;
        final name = event.localName;
        if (record.isEmpty && (name == 'channel' || name == 'programme')) {
          String attr(String key) =>
              event.attributes.where((v) => v.localName == key).firstOrNull?.value.trim() ?? '';
          record = name;
          recordDepth = depth;
          if (record == 'channel') {
            id = attr('id');
          } else {
            id = attr('channel');
            begin = readGuideTime(attr('start'));
            end = readGuideTime(attr('stop'));
            archive = attr('catchup-id');
            if (archive.isEmpty) archive = attr('catchup_id');
            fields.clear();
          }
        } else if (depth == recordDepth + 1 &&
            (record == 'channel' && name == 'display-name' ||
             record == 'programme' && programmeFields.contains(name))) {
          field = name;
          buffer.clear();
        }
      } else if (event is XmlEndElementEvent) {
        if (depth == recordDepth + 1 && event.localName == field) {
          final value = buffer.toString().trim();
          if (field == 'display-name') {
            alias(id, value);
          } else if (value.isNotEmpty) {
            fields[field] ??= value;
          }
          field = '';
        } else if (depth == recordDepth && event.localName == record) {
          if (record == 'programme') {
            add(id, begin, end, fields['title'] ?? '',
                subtitle: fields['sub-title'] ?? '', category: fields['category'] ?? '',
                episode: fields['episode-num'] ?? '', description: fields['desc'] ?? '',
                catchup: archive);
          }
          record = '';
          id = '';
        }
        depth--;
      } else if (field.isNotEmpty) {
        if (event is XmlTextEvent) buffer.write(event.value);
        if (event is XmlCDATAEvent) buffer.write(event.value);
      }
    }
  }

  // Check Unix timestamps before ISO dates. A ten-digit string can otherwise
  // be interpreted as a six-digit year followed by month and day.
  static DateTime? _time(String text) {
    if (text.isEmpty) return null;
    final n = int.tryParse(text, radix: 10);
    if (n == null) return readGuideTime(text) ?? DateTime.tryParse(text)?.toLocal();
    if (text.length == 8 || text.length == 12 || text.length == 14) {
      final stamp = readGuideTime(text);
      if (stamp != null) return stamp;
    }
    if (n < -8640000000000000 || n > 8640000000000000) return null;
    final ms = n.abs() < 10000000000 ? n * 1000 : n;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  void readJson(Object? data) {
    String first(Map<String, Object?> row, List<String> keys) {
      for (final key in keys) {
        final value = row[key];
        if (value is String || value is int) {
          final text = value.toString().trim();
          if (text.isNotEmpty) return text;
        }
      }
      return '';
    }

    Object? programmes = data;
    if (data is Map<String, Object?>) {
      final stations = data['channels'];
      if (stations is List) {
        for (final row in stations.whereType<Map<String, Object?>>()) {
          final id = first(row, const ['id', 'channelId', 'name']);
          alias(id, first(row, const ['displayName']));
          alias(id, first(row, const ['name']));
          final names = row['displayNames'];
          if (names is List) {
            for (final name in names.whereType<String>()) {
              alias(id, name.trim());
            }
          }
        }
      }
      programmes = data['programmes'] ?? data['epg'] ?? data['events'];
    }
    if (programmes is! List) return;
    for (final row in programmes.whereType<Map<String, Object?>>()) {
      final id = first(row, const ['channelId', 'channel']);
      final title = first(row, const ['title', 'name', 'programme']);
      if (id.isEmpty || title.isEmpty) continue;
      final start = _time(first(row, const ['startTime', 'start', 'starttime', 'time']));
      if (start == null) continue;
      final until = first(row, const ['endTime', 'end', 'endtime', 'stop']);
      var stop = _time(until);
      if (stop == null) {
        final duration = first(row, const ['duration']);
        final minutes = duration.isEmpty ? 30 : int.tryParse(duration);
        if (minutes == null || minutes <= 0 ||
            minutes > (8640000000000000 - start.millisecondsSinceEpoch) ~/ 60000) continue;
        stop = DateTime.fromMillisecondsSinceEpoch(start.millisecondsSinceEpoch + minutes * 60000);
      }
      add(id, start, stop, title,
          description: first(row, const ['description', 'desc', 'summary']),
          subtitle: first(row, const ['subtitle', 'subTitle']),
          category: first(row, const ['category', 'genre']),
          episode: first(row, const ['episodeNum', 'episode']),
          catchup: first(row, const ['catchupId', 'catchup-id', 'catchup_id']));
    }
  }

  GuideSnapshot finish() {
    if (count == 0) throw const FormatException('未找到有效的节目');
    final aliases = <String, String>{};
    final all = <String, String>{};
    void bind(String key, String id) {
      if (key.isEmpty) return;
      aliases[key] = aliases.containsKey(key) && aliases[key] != id ? '' : id;
    }
    // A JSON channel declaration can use "B" while its programmes use "b".
    // Reuse display names only if neither side has multiple case variants.
    final declarations = <String, String>{};
    final unique = <String>{};
    for (final id in channels.keys) {
      final key = id.toLowerCase();
      declarations[key] = declarations.containsKey(key) ? '' : id;
    }
    for (final id in listings.keys) {
      final key = id.toLowerCase();
      if (declarations.containsKey(key) && !unique.add(key)) declarations.remove(key);
    }
    for (final entry in listings.entries) {
      final names = channels[entry.key] ?? channels[declarations[entry.key.toLowerCase()]];
      for (final n in [entry.key, ...?names]) {
        // Keep original spellings for case-only id matches and named
        // stations. A shortened alias may be shared by several channels.
        bind(n, entry.key);
        bind(normalizedName(n), entry.key);
      }
      final sorted = entry.value.values.toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      all[entry.key] = jsonEncode(sorted.map((p) => p.encode()).toList());
    }
    aliases.removeWhere((k, v) => v.isEmpty);
    return GuideSnapshot(all, aliases, count);
  }
}

// Match only explicit identifiers used by the default CN playlist. Do not
// infer a station from a province alone or map HD/4K variants interchangeably.
String? cnStation(String raw) {
  final id = raw.split('@').first;
  if (!id.endsWith('.cn')) return null;
  return const <String, String>{
    'AndoTV': '安多卫视',
    'AnhuiTV': '安徽卫视',
    'BeijingSatelliteTV': '北京卫视',
    'BingtuanSatelliteTV': '兵团卫视',
    'BRTVKakuChildrensChannel': '卡酷少儿',
    'CCTV5Plus': 'CCTV5+',
    'CHCAction': 'CHC动作电影',
    'CHCHomeTheater': 'CHC家庭影院',
    'ChinaWeatherChannel': '中国天气',
    'GoldenEagleCartoon': '金鹰卡通',
    'GuangdongSatelliteTV': '广东卫视',
    'GuangxiSatelliteTV': '广西卫视',
    'GuizhouTV': '贵州卫视',
    'HebeiTV': '河北卫视',
    'HeilongjiangTV': '黑龙江卫视',
    'HunanTV': '湖南卫视',
    'JiangsuSatelliteTV': '江苏卫视',
    'JiangxiTV': '江西卫视',
    'KangbaTV': '康巴卫视',
    'LiaoningTV': '辽宁卫视',
    'NeiMonggolTV': '内蒙古卫视',
    'NingxiaSatelliteChannel': '宁夏卫视',
    'QinghaiTV': '青海卫视',
    'ShandongSatelliteTV': '山东卫视',
    'ShenzhenSatelliteTV': '深圳卫视',
    'SichuanSatelliteTV': '四川卫视',
    'TianjinTV': '天津卫视',
    'XiamenStarTVChina': '厦门卫视',
    'XinjiangTV1': '新疆卫视',
    'XizangTVChinese': '西藏卫视',
    'YanbianSatelliteTV': '延边卫视',
    'YouManCartoonChannel': '优漫卡通',
    'YunnanSatelliteTV': '云南卫视',
    'ZhejiangSatelliteTV': '浙江卫视',
  }[id.substring(0, id.length - 3)];
}
