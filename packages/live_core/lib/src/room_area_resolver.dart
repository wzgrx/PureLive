import 'dart:async';
import 'dart:convert';

import 'package:live_core/src/live_area.dart';
import 'package:live_core/src/live_room.dart';
import 'package:live_core/src/live_site.dart';
import 'package:live_core/src/sites.dart';
import 'package:live_core/src/sites/chzzk/chzzk_api.dart';
import 'package:live_core/src/sites/douyin/douyin_api.dart';
import 'package:live_net/live_net.dart';

/// Some platforms publish recommendations/regions rather than a content
/// taxonomy. Their navigation caption must describe a list, not a genre.
bool roomAreaIsBrowseList(LiveRoom room) =>
    room.areaId != null &&
    const {
      SiteIds.bigo,
      SiteIds.steamBroadcast,
      SiteIds.jdLive,
      SiteIds.lookLive,
      SiteIds.pandaLive,
      SiteIds.seventeenLive,
    }.contains(room.platform);

/// A complete, shape-checked target available without loading a catalog.
/// Incomplete legacy ids (notably Twitch slugs and YY modules) need resolution.
LiveArea? knownRoomAreaReference(LiveRoom room) {
  final given = room.areaReference;
  if (given != null && _validReference(given)) return given;
  final id = room.areaId;
  if (id == null) return null;
  final name = room.area?.trim() ?? '';
  LiveArea target({String type = '', String? key}) =>
      LiveArea(platform: room.platform, areaId: key ?? id, areaType: type, areaName: name);
  switch (room.platform) {
    case SiteIds.douyu || SiteIds.huya || SiteIds.bilibili || SiteIds.kuaishou:
      return _positive.hasMatch(id) ? target() : null;
    case SiteIds.cc:
      return _digits.hasMatch(id) ? target(type: 'game') : null;
    case SiteIds.soop:
      if (!_digits.hasMatch(id) || id.length > 8 || int.tryParse(id) == 0) return null;
      return target(key: id.padLeft(8, '0'));
    case SiteIds.missevan:
      return _positive.hasMatch(id) ? target(type: 'catalog_id') : null;
    case SiteIds.douyin:
      final normalized = DouyinApi.normalizePartitionId(id);
      return normalized == null ? null : target(key: normalized);
    case SiteIds.chzzk:
      final comma = id.indexOf(',');
      if (comma <= 0) return null;
      final candidate = target(type: id.substring(0, comma), key: id.substring(comma + 1));
      try {
        ChzzkApi.checkArea(candidate);
        return candidate;
      } on Object {
        return null;
      }
    case SiteIds.picarto:
      return _positive.hasMatch(id) ? target(type: 'category') : null;
    case SiteIds.showroom:
      return _digits.hasMatch(id) ? target(type: 'genre') : null;
    case SiteIds.kick:
      return _slug.hasMatch(id) ? target(type: 'subcategory') : null;
    case SiteIds.twitcasting:
      return _genre.hasMatch(id) ? target(type: 'category') : null;
    default:
      return null;
  }
}

bool _validReference(LiveArea area) {
  if (area.platform.isEmpty || area.areaId.isEmpty) return false;
  switch (area.platform) {
    case SiteIds.twitch:
      return _positive.hasMatch(area.areaId) && _slug.hasMatch(area.shortName);
    case SiteIds.chzzk:
      try {
        ChzzkApi.checkArea(area);
        return true;
      } on Object {
        return false;
      }
    case SiteIds.douyin:
      return DouyinApi.normalizePartitionId(area.areaId) != null;
    case SiteIds.jdLive || SiteIds.lookLive:
      return area.areaType == 'official';
    case SiteIds.missevan:
      return const {'catalog_id', 'tag_id', 'type'}.contains(area.areaType) && _digits.hasMatch(area.areaId);
    default:
      return true;
  }
}

/// Resolves metadata to a canonical catalog target. Fresh detail is consulted
/// before using a display-name fallback, so an invalidated old name is not a
/// routing claim. The entire operation is bounded and cancellation suppresses
/// late results; it never writes a follow or changes playback.
Future<LiveArea?> resolveRoomAreaReference({
  required LiveSite site,
  required LiveRoom room,
  CancelToken? cancel,
  Duration timeout = const Duration(seconds: 12),
}) async {
  void check() {
    if (cancel?.isCancelled ?? false) throw TransportFailure(site.id, TransportReason.cancelled);
  }

  if (room.platform != site.id || room.platform == SiteIds.iptv) return null;
  Future<LiveArea?> work() async {
    check();
    final direct = knownRoomAreaReference(room);
    if (direct != null) return direct;
    List<LiveArea>? catalog;
    Future<List<LiveArea>> areas() async {
      if (catalog != null) return catalog!;
      final values = await site.getCategories(1, site.id == SiteIds.yy ? 1000 : 100);
      check();
      return catalog = [for (final group in values.take(100)) ...group.children.take(2000)].take(4000).toList();
    }

    if (room.areaId != null) {
      final values = await areas();
      final existing = _match(values, room, byName: false);
      if (existing != null) return existing;
      // YY's room field is a module key. Its named catalog result supplies
      // the actual page/type; never hand that module directly to the pager.
      if (site.id == SiteIds.yy) {
        final named = _match(values, room, byName: true);
        if (named != null) return named;
      }
    }
    check();
    final fresh = site is LiveSiteSelectedRoomResolver
        ? await (site as LiveSiteSelectedRoomResolver).getSelectedRoomDetail(room, refresh: true)
        : await site.getRoomDetail(roomId: room.roomId);
    check();
    if (!fresh.hasSameIdentity(room) ||
        room.broadcastId != null && fresh.broadcastId != null && room.broadcastId != fresh.broadcastId) {
      return null;
    }
    final current = knownRoomAreaReference(fresh);
    if (current != null) return current;
    return _match(await areas(), fresh, byName: false) ?? _match(await areas(), fresh, byName: true);
  }

  return await Future.any<LiveArea?>([
    work(),
    if (cancel != null)
      cancel.whenCancelled.then<LiveArea?>((_) => throw TransportFailure(site.id, TransportReason.cancelled)),
  ]).timeout(timeout);
}

LiveArea? _match(List<LiveArea> catalog, LiveRoom room, {required bool byName}) {
  final raw = room.areaId;
  final name = room.area?.trim().toLowerCase() ?? '';
  final candidates = <String, LiveArea>{};
  for (final area in catalog) {
    if (area.platform != room.platform || !_validReference(area)) continue;
    final matches = byName
        ? name.isNotEmpty && (area.areaName.trim().toLowerCase() == name || area.shortName.trim().toLowerCase() == name)
        : raw != null &&
              room.platform != SiteIds.yy &&
              (room.platform == SiteIds.twitch ? area.shortName == raw : area.areaId == raw);
    if (!matches) continue;
    // Tag parents do not change a Twitch game's identity. Namespaces really
    // are distinct for Missevan, CHZZK and AcFun and must not collapse.
    final type = const {SiteIds.missevan, SiteIds.chzzk, SiteIds.acfun}.contains(room.platform) ? area.areaType : '';
    candidates[jsonEncode([area.platform, type, area.areaId, area.shortName])] = area;
  }
  return candidates.length == 1 ? candidates.values.single : null;
}

final RegExp _positive = RegExp(r'^[1-9][0-9]{0,23}$');
final RegExp _digits = RegExp(r'^[0-9]{1,24}$');
final RegExp _slug = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,127}$');
final RegExp _genre = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$');
