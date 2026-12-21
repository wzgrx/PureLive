import 'dart:async';
import 'package:astra_contracts/astra_contracts.dart';

/// An in-memory selection only. Refreshing a line must not change the user's
/// saved quality, select a different room, or attach a second control lease.
final class FreshLine {
  const FreshLine(this.media, this.index);
  final StreamInfo media;
  final int index;
  Line get line => media.lines[index];

  /// A late response may already own a loopback listener. Drop only inputs
  /// that were never picked up; a claimed one belongs to its consumer.
  static void abandonUnused(StreamInfo? media) {
    if (media==null) return;
    for (final line in media.lines) {
      final lease=line.lease;
      if (lease is DedicatedInput) lease.abandon();
    }
  }

  static Future<StreamInfo> bounded(Future<StreamInfo> pending,Duration limit) {
    var overdue=false;
    return pending.then((result) {
      if (overdue) abandonUnused(result);
      return result;
    }).timeout(limit,onTimeout:() {
      overdue=true;
      throw TimeoutException('获取直播线路超时',limit);
    });
  }

  /// Distinct requests may legitimately use different CDN hosts. Compare
  /// the broadcaster, occurrence and rendition instead of the local port.
  static Future<FreshLine> reopenDedicated(Source site,Room room,Line old) async {
    if (room.id.source!=site.id || old.lease is! DedicatedInput) {
      throw const Failure(Problem.cancelled,'房间线路已更改');
    }
    final next=await bounded(site.resolve(room),const Duration(seconds:20));
    if (!sameShow(room,next.room) || !acceptsPresenter(room,next.room) ||
        room.broadcastId.isNotEmpty && room.broadcastId!=next.room.broadcastId) {
      abandonUnused(next);
      throw const Failure(Problem.cancelled,'直播场次已更改，请重新打开房间');
    }
    final index=next.lines.indexWhere((line)=>line.lease is DedicatedInput &&
        !identical(line.lease,old.lease) && line.uri!=old.uri &&
        line.sameTier(old) && line.formatId==old.formatId);
    if (index<0) {
      abandonUnused(next);
      throw const Failure(Problem.unavailable,'未取得本场直播的独立输入');
    }
    return FreshLine(next,index);
  }

  // The public TikTok quality is codec:tier. Its menu groups both codecs
  // under one label. Recovery may switch transports within that choice,
  // but a change of decoder remains a separate, explicit operation.
  static bool _recoveryTier(Room room,Line previous,Line fresh) =>
      fresh.sameTier(previous) && (room.id.source!='tiktok' ||
          previous.codec.isEmpty || previous.codec==fresh.codec);

  /// A viewer can follow a restarted broadcast only when the provider
  /// explicitly supports resolving a stable presenter. Do not relax sameShow
  /// for a writer, a scheduled refresh or any other current-show request.
  static Future<FreshLine> reopenPresenter(PresenterRecovery source,Room previous,
      Line selected,Set<Object> failed,DateTime Function() clock) async {
    final old=previous.liveOccurrence;
    if (previous.id.source!=source.id || previous.userId.isEmpty || old.isEmpty ||
        previous.finitePlayback || previous.listingNotice!=null) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    final request=source is PresenterLineRecovery
        ? source.refreshPresenterLine(previous,selected,Set<Object>.unmodifiable(failed))
        : source.refreshPresenter(previous);
    final media=await bounded(request,const Duration(seconds:15));
    final current=media.room;
    final same=current.liveOccurrence==old;
    final older=previous.started!=null && current.started!=null &&
        current.started!.isBefore(previous.started!);
    if (previous.id!=current.id || previous.userId!=current.userId ||
        current.status!=Broadcast.live || current.liveOccurrence.isEmpty || current.finitePlayback ||
        current.listingNotice!=null || (same ? !sameShow(previous,current) : older)) {
      abandonUnused(media);
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    final now=clock();
    int best=-1,penalty=6;
    for (final (index,line) in media.lines.indexed) {
      if (!_recoveryTier(previous,selected,line) || line.audioIdentity!=selected.audioIdentity ||
          line.lease!=null || line.carousel!=null || line.validity?.expired(now)==true ||
          same && failed.contains(line.deliveryKey)) continue;
      // After a verified restart a stable manifest may have new contents.
      // Prefer untouched URLs, then a confirmed reused URL over losing the
      // selected tier. Same-show retries never re-open a failed delivery.
      final cost=(failed.contains(line.deliveryKey)?3:0)+
          (line.routeId==selected.routeId?0:line.formatId==selected.formatId?1:2);
      if (cost<penalty) {
        best=index;
        penalty=cost;
      }
    }
    if (best<0) {
      abandonUnused(media);
      if (media.lines.any((line)=>_recoveryTier(previous,selected,line))) {
        throw const Failure(Problem.unavailable,'播放连接失败，请检查网络或切换线路');
      }
      throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
    }
    return FreshLine(media,best);
  }

  static bool due(Line line, DateTime now) =>
      line.lease == null && line.carousel == null && line.validity?.due(now) == true;

  static String route(StreamInfo? before, Line line) {
    if (before == null || line.hlsPair!=null && before.routes.isEmpty) return line.routeId ?? '';
    if (before.routes.isNotEmpty || before.currentRoute.isEmpty) return before.currentRoute;
    return line.routeId?.isNotEmpty == true ? line.routeId! : before.currentRoute;
  }

  /// Chapter continuity belongs to the VOD player. A live variant, on the
  /// other hand, must still refer to the broadcast that offered the choice.
  static bool sameVariant(Room before,Room after) {
    // Live and every catch-up slot share the same IPTV channel id.
    if (before.timeshift!=null || after.timeshift!=null) {
      return before.id==after.id && before.playlist==after.playlist &&
          before.timeshift?.sameSlot(after.timeshift)==true;
    }
    if (before.huyaRecording || after.huyaRecording) {
      return before.hasHuyaVideo && after.hasHuyaVideo && before.id==after.id &&
          before.broadcastId==after.broadcastId;
    }
    if (before.baiduReplay || after.baiduReplay) {
      return before.hasBaiduRecording && after.hasBaiduRecording &&
          before.id==after.id && before.broadcastId==after.broadcastId;
    }
    if (before.finitePlayback || after.finitePlayback) {
      // A retained selection must not silently lose its verified content
      // binding. A creator can move the same part to another page.
      return before.finitePlayback && after.finitePlayback &&
          (before.episodeCid.isEmpty || after.episodeCid.isNotEmpty) &&
          before.sameEpisode(after);
    }
    return sameShow(before,after);
  }

  /// An old TikTok feed can label the presenter with a short display
  /// number. A detail response may fill in the numeric owner only when the
  /// same live room ID was confirmed. Never relax a verified owner binding.
  static bool acceptsPresenter(Room before,Room after) {
    if (before.id!=after.id) return false;
    final prior=before.userId;
    if (before.id.source!='tiktok') return prior.isEmpty || prior==after.userId;
    final anchor=before.facts?.anchorId??'';
    final owner=TikTokLiveLink.number(after.userId);
    final nextAnchor=after.facts?.anchorId??'';
    if (nextAnchor.isNotEmpty && nextAnchor!=owner) return false;
    if (anchor.isNotEmpty && anchor!=owner) return false;
    if (prior.isEmpty || prior==after.userId) return true;
    final show=TikTokLiveLink.number(before.liveOccurrence);
    return anchor.isEmpty && TikTokLiveLink.owner(prior).isNotEmpty &&
        TikTokLiveLink.number(prior).isEmpty && owner.isNotEmpty &&
        show.isNotEmpty && show==after.liveOccurrence;
  }

  static bool sameShow(Room a, Room b) {
    if (a.id != b.id || a.finitePlayback || b.finitePlayback ||
        b.status == Broadcast.offline || a.listingNotice != b.listingNotice) return false;
    final one = a.streamOccurrence, two = b.streamOccurrence;
    if (one.isNotEmpty && one != two) return false;
    if (a.status == Broadcast.live && b.status == Broadcast.replay ||
        a.status == Broadcast.replay && b.status == Broadcast.live) return false;
    if (const {'yy','liveme','looklive','sixroom','pandalive','17live','inke','kilakila','weibo','kugoulive','baidulive'}.contains(a.id.source) &&
        a.userId.isNotEmpty && a.userId!=b.userId) return false;
    if (a.id.source=='tiktok' && !acceptsPresenter(a,b)) return false;
    if (a.id.source=='yy' && a.facts!=null && a.facts?.channel!=b.facts?.channel) return false;
    if (a.id.source=='twitch') {
      final owner=a.facts?.anchorId??'';
      if (owner.isNotEmpty && owner!=b.facts?.anchorId ||
          one.isEmpty && a.started!=null && b.started==null) return false;
      // Search and detail timestamps differ even for the same stream.
      if (one.isNotEmpty && one==two) return true;
    }
    if (a.id.source=='douyu' && (a.chatRoom!=b.chatRoom ||
        a.userId.isNotEmpty && a.userId!=b.userId ||
        a.started!=null && b.started==null)) return false;
    if (a.id.source=='bilibili') {
      if (a.userId.isNotEmpty && a.userId!='0' && a.userId!=b.userId ||
          a.facts?.channel.isNotEmpty==true && a.chatRoom!=b.chatRoom ||
          a.started!=null && b.started==null) return false;
    }
    if (a.id.source == 'cc') {
      final presenter=a.facts?.anchorId??'';
      if (a.userId.isNotEmpty && a.userId!=b.userId ||
          presenter.isNotEmpty && presenter!=b.facts?.anchorId ||
          a.started!=null && b.started==null) return false;
    }
    // Some sources report the start only on the live detail. When both
    // details have a platform timestamp it distinguishes consecutive shows.
    if (a.started != null && b.started != null && a.started != b.started) return false;
    return true;
  }

  /// A new reply may place the requested CDN at any index. Prefer stable
  /// provider identifiers, then format and host. Never match by array index.
  static FreshLine? match(Room room, Line old, StreamInfo next, DateTime now,
      {StreamInfo? before, bool exact = true, Set<Object> failed = const {},bool recovering=false}) {
    if (!sameShow(room, next.room) || next.carousel != null) return null;
    final level = before?.currentLevel ?? '';
    final adaptive=recovering && !exact && (before?.unratedFallback==true || next.unratedFallback);
    if (!adaptive && level.isNotEmpty && level != next.currentLevel) return null;
    final remote = before?.routes.isNotEmpty == true;
    if (exact && remote && before != null && before.currentRoute.isNotEmpty &&
        next.currentRoute != before.currentRoute) return null;
    final cdn = old.routeId;
    int best = -1, score = -1;
    for (final (i, line) in next.lines.indexed) {
      if (line.lease != null || line.carousel != null || failed.contains(line.deliveryKey) ||
          old.audioIdentity!=null && line.audioIdentity!=old.audioIdentity ||
          line.validity?.expired(now) == true || old.audioOnly!=line.audioOnly ||
          recovering && room.id.source=='tiktok' && !_recoveryTier(room,old,line) ||
          !adaptive && !old.sameTier(line)) continue;
      final sameRoute = cdn != null && cdn.isNotEmpty && line.routeId == cdn;
      final host = line.uri.host == old.uri.host;
      final format = line.formatId == old.formatId;
      final codec = line.codec == old.codec && line.requestedCodec == old.requestedCodec;
      if (exact && (!format || !codec ||
          (cdn != null && cdn.isNotEmpty ? !sameRoute : !remote && !host))) continue;
      final rank = (sameRoute ? 32 : 0) + (format ? 16 : 0) +
          (codec ? 8 : 0) + (host ? 4 : 0) + (due(line, now) ? 0 : 2);
      if (rank > score) {
        best = i;
        score = rank;
      }
    }
    return best < 0 ? null : FreshLine(next, best);
  }

  /// Some providers publish all rendition IDs directly on their lines.
  /// They can renew a failed URL without exposing a separate variant menu.
  static bool byLine(Source? source,StreamInfo media,Line current)=>
      source is RecoverySource && source is! VariantSource &&
      media.currentLevel.isEmpty && media.levels.isEmpty &&
      current.qualityId?.isNotEmpty==true && current.lease==null && current.carousel==null;

  // A flat public listing can change CDN addresses without publishing an
  // expiry time. Keep the same retry budget and never renew a replay or
  // a channel with a separate input lifecycle through this path.
  static bool refreshableList(Source? source,StreamInfo media,Line line)=>
      source is FreshPlaybackSource && source is! VariantSource &&
      source is! PresenterRecovery && source is! RecoverySource &&
      media.room.status==Broadcast.live && !media.room.finitePlayback &&
      media.room.listingNotice==null && media.currentLevel.isEmpty &&
      media.levels.isEmpty && media.carousel==null && line.lease==null &&
      line.carousel==null && line.validity==null;

  static Future<FreshLine> renewTier(RecoverySource source,StreamInfo prior,
      Line previous,String codec,Set<Object> attempted,DateTime Function() clock) async {
    final level=previous.qualityId!;
    final route=previous.routeId??'';
    final fresh=await bounded(source.recover(prior.room,level:level,route:route,codec:codec),
        const Duration(seconds:12));
    try {
      if (fresh.room.status!=prior.room.status || !sameVariant(prior.room,fresh.room) ||
          fresh.carousel!=null || fresh.currentLevel.isNotEmpty || fresh.levels.isNotEmpty ||
          !acceptsPresenter(prior.room,fresh.room)) {
        throw const Failure(Problem.unavailable,'直播场次已变化，请刷新房间');
      }
      final now=clock();
      var best=-1,score=-1;
      for (final (index,line) in fresh.lines.indexed) {
        if (line.qualityId!=level || !previous.sameTier(line) || line.lease!=null ||
            line.carousel!=null || line.validity?.expired(now)==true ||
            line.audioIdentity!=previous.audioIdentity) continue;
        // A new response can confirm the same stable manifest URL. Give it
        // one fresh open after unused routes, never a new retry budget.
        final rank=(attempted.contains(line.deliveryKey)?0:8)+
            (route.isNotEmpty && line.routeId==route?4:0)+
            (previous.formatId==line.formatId?2:0)+
            (previous.uri.host==line.uri.host?1:0);
        if (rank>score) {best=index;score=rank;}
      }
      if (best<0) throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
      return FreshLine(fresh,best);
    } catch (_) {
      abandonUnused(fresh);
      rethrow;
    }
  }

  static Future<StreamInfo> fetch(Source source, Room room, Line line, String codec,
      {StreamInfo? before, bool recovering = false}) async {
    if (source.id != room.id.source || before != null && before.room.id != room.id ||
        line.lease != null || line.carousel != null || room.finitePlayback) {
      throw const Failure(Problem.cancelled, '当前播放已变更');
    }
    final flat=before!=null && byLine(source,before,line);
    final level=flat?line.qualityId!:before?.currentLevel??line.qualityId??'';
    final key=flat?line.routeId??'':route(before,line);
    final Future<StreamInfo> task;
    if (recovering && source is RecoverySource) {
      task = (source as RecoverySource).recover(room, level: level, route: key, codec: codec);
    } else if (source is VariantSource) {
      task = (source as VariantSource).variant(room, level: level, route: key, codec: codec);
    } else if (source is FreshPlaybackSource) {
      task = source.resolveFresh(room,codec);
    } else if (source is PreferredPlayback) {
      task = source.resolveWith(room, codec);
    } else {
      task = source.resolve(room);
    }
    final next = await bounded(task,const Duration(seconds: 12));
    if (!sameShow(room, next.room) || source is FreshPlaybackSource &&
        !acceptsPresenter(room,next.room)) {
      abandonUnused(next);
      throw const Failure(Problem.cancelled, '直播场次已变化，请刷新房间');
    }
    return next;
  }

  static Future<FreshLine> reopen(Source source, Room room, Line line, String codec,
      {StreamInfo? before, bool exact = true, DateTime Function()? clock}) async {
    final next = await fetch(source, room, line, codec, before: before);
    final choice = match(room, line, next, (clock ?? DateTime.now)(),
        before: before, exact: exact);
    if (choice == null) {
      throw const Failure(Problem.unavailable, '原画质或线路已变化，请重新选择');
    }
    return choice;
  }
}
