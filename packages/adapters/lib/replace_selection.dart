part of 'astra_adapters.dart';

/// Private optimistic lock for the selected sections. Other windows can keep
/// writing playback metrics while a user compares a backup. No record values
/// or digests are persisted or sent over the network.
final class _SectionDigest implements Sink<Digest> {
  late final Digest value;
  @override
  void add(Digest data) { value=data; }
  @override
  void close() {}
}

extension _ReplaceSelection on RoomStore {
  static const _platform="identity NOT LIKE 'direct:%' AND identity NOT LIKE 'file:%' AND identity NOT LIKE 'iptv:%'";

  Set<String> _replacementKeys(TransferPlan plan,Set<DataPart> parts) {
    // Device-local file choices, dormant media, credentials and previous
    // search queries can be filled if missing but are never reset by a backup.
    const keep={
      'backupDirectory','backupContents','backupCompression',
      SearchMemory.recentKey,SearchMemory.scopeKey,
      ...WallLayoutBackup.mobileKeys,...WallLayoutBackup.televisionKeys,'wallPeriod',
      'selectedSourceId','selectedSourceName','_followDates',
    };
    return {
      for (final key in plan.settings.keys)
        if (!keep.contains(key) && parts.contains(TransferPlan._settingPart(key))) key,
      if (parts.contains(DataPart.savedQueue)) 'savedRoomQueue',
    };
  }

  // Replacing portable tag assignments must not erase the description of a
  // tag that still drives a local playlist, alert, saved view or schedule.
  // Capture only referenced, local-only names so unrelated edits do not
  // invalidate a preview. Incoming definitions keep their explicit order.
  Map<String,String> _retainedTagInfo(TransferPlan plan,Set<DataPart> parts) {
    if (!parts.contains(DataPart.tags) || !plan.settings.containsKey(TagDirectory.key)) return const {};
    final local=TagDirectory.read(preference(TagDirectory.key));
    if (local.isEmpty) return const {};
    final incoming=TagDirectory.read(plan.settings[TagDirectory.key]);
    final kept=<String>{};
    void need(Object? name) {
      if (name is String && local.containsKey(name) && !incoming.containsKey(name)) {
        kept.add(name);
      }
    }
    void group(Object? names) {
      if (names is List) { for (final name in names) { need(name); } }
    }
    for (final row in _db.select('SELECT DISTINCT tag FROM room_labels WHERE NOT ('+_platform+')')) {
      need(row['tag']);
    }
    final replaced=_replacementKeys(plan,parts);
    Object? after(String key)=>replaced.contains(key)?plan.settings[key]:preference(key);
    group(after('liveAlertTagIds'));
    final policy=after('roomLiveOpenPolicy');
    if (policy is Json) need(policy['priorityTag']);
    final order=RoomOrdering.decode(after(RoomOrdering.key));
    if (order.special!='特别关注' || order.primary.special || order.secondary.special) need(order.special);
    for (final tag in [...order.primary.labels,...order.secondary.labels]) { need(tag); }
    if (!parts.contains(DataPart.roomLiveOpen)) {
      for (final row in RoomAutomation._list(this,'watchAgenda')) {
        if (row['kind']=='tag') need(row['tagName']);
      }
    }
    for (final row in plan.automation.plans) {
      if (row['kind']=='tag') need(row['tagName']);
    }
    for (final key in const [WallRule.mobileKey,WallRule.tvKey]) {
      for (final rule in WallRule.read(after(key)).values) {
        if (rule.source.pool==WallPool.tag) need(rule.source.argument);
      }
    }
    final refresh=after('follow.refresh.jobs.v1');
    void scope(Object? item) {
      if (item is Json) group(item['tags']);
    }
    if (refresh is Json) {
      final views=refresh['views'],jobs=refresh['plans'];
      if (views is Json) { for (final view in views.values) { scope(view); } }
      if (jobs is List) { for (final job in jobs.whereType<Json>()) { scope(job['scope']); } }
    }
    return {for (final row in local.entries) if (kept.contains(row.key)) row.key:row.value};
  }

  String _snapshot(TransferPlan plan,Set<DataPart> parts,{Map<String,String> retainedTags=const {}}) {
    if (parts.isEmpty) return '';
    final out=_SectionDigest(), digest=sha256;
    final stream=digest.startChunkedConversion(out);
    void append(Object? row)=>stream.add(utf8.encode(jsonEncode(row)+'\n'));
    void table(String name,String fields,{String where='1'}) {
      append(name);
      for (final row in _db.select('SELECT '+fields+' FROM '+name+' WHERE '+where+' ORDER BY rowid')) {
        append(row.values.toList());
      }
    }
    append(plan.signature);
    for (final part in DataPart.values.where(parts.contains)) {
      append(part.name);
      switch (part) {
        case DataPart.follows:
          table('library','identity,seq,at,data',where:"kind='follow' AND "+_platform);
        case DataPart.history:
          table('library','identity,seq,at,data',where:"kind='history' AND "+_platform);
          table('watch_journal','identity,at',where:_platform);
          append(preference('historyLimit'));
        case DataPart.roomNotes:
          table('room_notes','identity,room,note,updated',where:_platform);
        case DataPart.roomAssociations:
          table('room_groups','identity,grp,room',where:_platform);
        case DataPart.tags:
          table('room_labels','identity,tag',where:_platform);
          append(retainedTags);
        case DataPart.roomSchedules:
        case DataPart.roomLiveOpen:
          append(preference('watchAgendaGeneration'));
          if (part==DataPart.roomLiveOpen) {
            append(preference('watchTagClaims'));
            append(preference('watchLastOpened'));
            append(preference('watchConfirmedEnds'));
          }
          append(RoomAutomation._list(this,'watchAgenda').where(
              (row)=>TransferPlan._planPart(row)==part).toList());
        default:
          break;
      }
    }
    final keys=_replacementKeys(plan,parts);
    // Replacing follows prunes explicit alert IDs and may turn off the
    // last alert. A scope edited after the preview must survive that race.
    if (parts.contains(DataPart.follows) || keys.any(PortablePreferences.alertScopeKeys.contains)) {
      keys.addAll(PortablePreferences.alertScopeKeys);
    }
    for (final name in keys.toList()..sort()) {
      append([name,preference(name)]);
    }
    stream.close();
    return out.value.toString();
  }

  void _replaceSections(TransferPlan plan,Set<DataPart> parts,{Map<String,String> retainedTags=const {}}) {
    if (parts.isEmpty) return;
    // A visit-only archive cannot supply the cards that would be deleted.
    if (parts.contains(DataPart.history) && plan.history.isEmpty) {
      throw const FormatException('备份中只有观看记录，缺少可替换的历史房间');
    }
    if (parts.contains(DataPart.follows)) {
      _followKeys=null;
      _db.execute("DELETE FROM library WHERE kind='follow' AND "+_platform);
    }
    if (parts.contains(DataPart.history)) {
      _db.execute("DELETE FROM library WHERE kind='history' AND "+_platform);
      _db.execute('DELETE FROM watch_journal WHERE '+_platform);
    }
    if (parts.contains(DataPart.tags)) {
      _db.execute('DELETE FROM room_labels WHERE '+_platform);
    }
    if (parts.contains(DataPart.roomNotes)) {
      _db.execute('DELETE FROM room_notes WHERE '+_platform);
    }
    if (parts.contains(DataPart.roomAssociations)) {
      // This table accepts only fixed platform room IDs. No direct streams
      // or playlist channels are allowed when creating associations.
      _db.execute('DELETE FROM room_groups WHERE '+_platform);
    }
    if (parts.contains(DataPart.roomLiveOpen) || parts.contains(DataPart.roomSchedules)) {
      if (parts.contains(DataPart.roomLiveOpen)) {
        // A replacement imports disabled definitions without local receipts.
        setPreference('watchTagClaims',<String,Object?>{});
        setPreference('watchLastOpened',0);
        setPreference('watchConfirmedEnds',<String,Object?>{});
      }
      final rows=RoomAutomation._editable(this,'watchAgenda');
      setPreference('watchAgenda',[for (final row in rows)
        if (!parts.contains(TransferPlan._planPart(row))) row]);
    }
    for (final name in _replacementKeys(plan,parts)) {
      // Sound overrides for local files and private channels are absent
      // from a portable backup. Carry them through a settings replacement.
      if (name=='roomVolumes' || name=='roomVolumeGains') {
        final current=PortablePreferences.localRoomMap(name,preference(name));
        if (current!=null) {
          final local=<String,Object?>{for (final row in current.entries)
            if (PortablePreferences.deviceAudio(name,row.key)) row.key:row.value};
          if (local.isNotEmpty) {
            setPreference(name,local);
            continue;
          }
        }
      }
      _db.execute('DELETE FROM preferences WHERE name=?',[name]);
    }
    if (parts.contains(DataPart.tags) && retainedTags.isNotEmpty) {
      final directory=TagDirectory.read(plan.settings[TagDirectory.key])..addAll(retainedTags);
      if (directory.length>10000) throw const FormatException('标签数量超过上限');
      setPreference(TagDirectory.key,TagDirectory.encode(directory));
    }
  }
}
