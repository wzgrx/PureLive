import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:xml/xml_events.dart';

/// XMLTV times with a numeric offset are real instants, even across midnight.
/// XMLTV uses UTC when an offset is absent.
DateTime? readGuideTime(String text) {
  final parts = RegExp(
    r'^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)?\s*(?:([+-])(\d\d)(\d\d)|Z|UTC)?$',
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
    .replaceFirst(RegExp(r'(?:\((?:\d+p|hd|sd|4k)\)|超高清|高清|频道)$'), '');

class GuideSnapshot {
  const GuideSnapshot(this.programmes, this.names, this.count);
  final Map<String, String> programmes;
  final Map<String, String> names;
  final int count;
}

/// Iterate over leaf fields without retaining a DOM for every channel.
GuideSnapshot parseGuide(String xml) {
  if (xml.length > 48 * 1024 * 1024 || xml.contains('<!ENTITY'))
    throw const FormatException('节目单格式或长度异常');
  final channels = <String, Set<String>>{};
  final listings = <String, Map<int, Programme>>{};
  String channel = '', field = '', display = '', title = '', detail = '';
  DateTime? begin, end;
  String archive = '';
  var count = 0;
  for (final event in parseEvents(xml, validateNesting: true)) {
    if (event is XmlStartElementEvent) {
      String attribute(String name) =>
          event.attributes
              .where((v) => v.name == name)
              .firstOrNull
              ?.value
              .trim() ??
          '';
      switch (event.name) {
        case 'channel':
          channel = attribute('id');
          display = '';
        case 'programme':
          channel = attribute('channel');
          begin = readGuideTime(attribute('start'));
          end = readGuideTime(attribute('stop'));
          title = detail = '';
          archive = attribute('catchup-id');
          if (archive.isEmpty) archive = attribute('catchup_id');
        case 'display-name':
        case 'title':
        case 'desc':
          field = event.name;
      }
      if (event.isSelfClosing) field = '';
    } else if (event is XmlEndElementEvent) {
      if (event.name == field) field = '';
      if (event.name == 'channel' && channel.isNotEmpty) {
        (channels[channel] ??= <String>{}).addAll([channel, display.trim()]);
      }
      if (event.name == 'programme' &&
          channel.isNotEmpty &&
          title.trim().isNotEmpty &&
          begin != null &&
          end != null &&
          begin.isBefore(end)) {
        final list = listings[channel] ??= <int, Programme>{};
        if (!list.containsKey(begin.millisecondsSinceEpoch)) count++;
        if (count > 400000) throw const FormatException('节目单过大');
        list[begin.millisecondsSinceEpoch] = Programme(
          begin,
          end,
          title.trim(),
          detail: detail.trim(),
          catchupId:archive,
        );
      }
    } else {
      final text = switch (event) {
        XmlTextEvent t => t.value,
        XmlCDATAEvent t => t.value,
        _ => '',
      };
      if (field == 'title') title += text;
      if (field == 'display-name') display += text;
      if (field == 'desc') detail += text;
    }
  }
  if (count == 0) throw const FormatException('未找到有效的节目');
  final aliases = <String, String>{};
  final all = <String, String>{};
  for (final entry in listings.entries) {
    for (final n in [entry.key, ...?channels[entry.key]]) {
      final key = normalizedName(n);
      if (key.isEmpty) continue;
      aliases[key] = aliases.containsKey(key) && aliases[key] != entry.key
          ? ''
          : entry.key;
    }
    final sorted = entry.value.values.toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    all[entry.key] = jsonEncode(sorted.map((p) => p.encode()).toList());
  }
  aliases.removeWhere((k, v) => v.isEmpty);
  return GuideSnapshot(all, aliases, count);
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
