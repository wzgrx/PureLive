import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' show AesCbc, MacAlgorithm, SecretKey;
part 'bilibili.dart';
part 'douyu.dart';
part 'huya.dart';
part 'huya_chat.dart';
part 'douyu_chat.dart';
part 'chat.dart';
part 'guest.dart';
part 'yy.dart';
part 'twitch.dart';
part 'bigo.dart';
part 'liveme.dart';
part 'registry.dart';
part 'text_chat.dart';
part 'kuaishou_chat.dart';
part 'wire.dart';
part 'douyin_chat.dart';
part 'niconico.dart';
part 'control.dart';
part 'cn_catalog.dart';
part 'look.dart';
part 'baidu.dart';
part 'replay.dart';
part 'web_channels.dart';
part 'more_channels.dart';
part 'room_shares.dart';
part 'red_chat.dart';
part 'acfun.dart';
part 'global_channels.dart';
part 'douyu_video.dart';
part 'cn_streams.dart';
part 'international.dart';

String _identity(String value) => sha256.convert(utf8.encode(value)).toString();
bool _safe(Uri? uri) =>
    uri != null &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    const {
      'https',
      'http',
      'rtmp',
      'rtmps',
      'rtsp',
      'udp',
      'rtp',
    }.contains(uri.scheme);

/// Keep query tokens intact. Strip only terminal share punctuation.
Iterable<Uri> shareLinks(String input) sync* {
  final pattern = RegExp(
    r'''(?:[a-z][a-z0-9+.-]*://|(?<![\w.@-])(?:[a-z0-9-]+\.)+[a-z]{2,20}/)[^\s<>"'，。、；！【】（）「」《》]+''',
    caseSensitive: false,
  );
  for (final match in pattern.allMatches(input)) {
    var text = match.group(0)!.replaceFirst(RegExp(r'[\])）!.,;]+$'), '');
    if (!text.contains('://')) text = 'https://$text';
    final link = Uri.tryParse(text);
    if (_safe(link)) yield link!;
  }
}

final class DirectSource implements Source {
  const DirectSource();
  @override
  String get id => 'direct';
  @override
  String get title => '媒体直链';
  @override
  Set<Capability> get capabilities => const {Capability.playback};
  static Room media(Uri uri, {String? name}) {
    if (!_safe(uri) && uri.scheme != 'file')
      throw const FormatException('播放地址不支持');
    final display =
        name ??
        (uri.pathSegments.lastOrNull?.isNotEmpty == true
            ? uri.pathSegments.last
            : uri.host);
    return Room(
      RoomId('direct', _identity(uri.toString())),
      name: display,
      title: uri.scheme == 'file' ? '本地视频' : uri.host,
      link: uri,
      status: Broadcast.live,
    );
  }

  @override
  Room? recognize(String input) {
    for (final uri in shareLinks(input)) {
      if (!{'http', 'https'}.contains(uri.scheme) ||
          RegExp(
            r'\.(m3u8|flv|mp4|mkv|mp3|ts|aac|webm|mov|mpd|m4a)$',
            caseSensitive: false,
          ).hasMatch(uri.path)) {
        return media(uri);
      }
    }
    return null;
  }

  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async =>
      const [];
  @override
  Future<StreamInfo> resolve(Room room) async {
    final link = room.link;
    if (link == null || (!_safe(link) && link.scheme != 'file'))
      throw const Failure(Problem.malformed, '地址已失效');
    return StreamInfo(room, [Line(link, quality: '原始', label: link.host)]);
  }
}

final class PlaylistSource implements Source {
  PlaylistSource(this.channels);
  final List<Room> Function() channels;
  @override
  String get id => 'iptv';
  @override
  String get title => '网络电视';
  @override
  Set<Capability> get capabilities => const {
    Capability.directory,
    Capability.search,
    Capability.playback,
    Capability.guide,
  };
  @override
  Room? recognize(String input) => null;
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async {
    final query = keyword.trim().toLowerCase();
    return channels()
        .where((r) => (r.group + ' ' + r.name).toLowerCase().contains(query))
        .skip((page - 1) * 50)
        .take(50)
        .toList();
  }

  @override
  Future<StreamInfo> resolve(Room room) async {
    final link = room.link;
    if (link == null || !_safe(link))
      throw const Failure(Problem.malformed, '频道缺少有效播放地址');
    return StreamInfo(room, [Line(link, quality: '原始')]);
  }

  static String identifier(String name) => _identity(name.trim());

  /// M3U and name,url (#genre#) files. Never interpret file:// links in remote lists.
  static List<Room> parse(String raw, String playlist, {Uri? base}) {
    if (raw.length > 16 * 1024 * 1024)
      throw const FormatException('播放列表超过 16 MB');
    final records = <String, Room>{};
    var category = '', group = '', name = '', epg = '', icon = '';
    for (final row in const LineSplitter().convert(
      raw.replaceFirst('\ufeff', ''),
    )) {
      var line = row.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF:')) {
        final fields = <String, String>{
          for (final m in RegExp(r'([\w-]+)="([^"]*)"').allMatches(line))
            m[1]!.toLowerCase(): m[2]!,
        };
        final comma = line.indexOf(',', line.lastIndexOf('"') + 1);
        name = comma < 0 ? '' : line.substring(comma + 1).trim();
        if (name.isEmpty) name = fields['tvg-name'] ?? '';
        group = fields['group-title'] ?? '';
        epg = fields['tvg-id'] ?? '';
        icon = fields['tvg-logo'] ?? '';
        continue;
      }
      if (line.startsWith('#EXTGRP:')) {
        group = line.substring(8).trim();
        continue;
      }
      if (line.startsWith('#')) continue;
      final comma = line.indexOf(',');
      if (comma > 0 &&
          !line.substring(0, comma).contains('://') &&
          !line.startsWith('/')) {
        name = line.substring(0, comma).trim();
        line = line.substring(comma + 1).trim();
        if (line == '#genre#') {
          category = name;
          name = '';
          continue;
        }
      }
      final ref = Uri.tryParse(line);
      final link = ref != null && base != null ? base.resolveUri(ref) : ref;
      if (link != null && _safe(link)) {
        final label = name.isEmpty ? link.host : name;
        final code = _identity(
          jsonEncode([playlist, epg, label, link.toString()]),
        );
        final logo = Uri.tryParse(icon);
        records[code] = Room(
          RoomId('iptv', code),
          name: label,
          title: group.isEmpty ? category : group,
          group: group.isEmpty ? category : group,
          programmeId: epg,
          playlist: playlist,
          link: link,
          avatar: logo != null && ['http', 'https'].contains(logo.scheme)
              ? logo
              : null,
          status: Broadcast.live,
        );
      }
      name = '';
      epg = '';
      icon = '';
      group = '';
    }
    if (records.isEmpty) throw const FormatException('没有找到可播放频道');
    return records.values.toList(growable: false);
  }
}
