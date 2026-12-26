part of 'astra_adapters.dart';

/// The previous Android and Apple clients used the application support folder itself.
/// The empty-state hint checks only the known path's metadata. Only
/// an explicit migration request may open or inspect the database.
final class PriorInstallation {
  PriorInstallation._(this._file);
  final File _file;

  static Future<PriorInstallation?> find(Directory support) async {
    if (!support.isAbsolute) return null;
    final file = File.fromUri(support.uri.resolve('pure_live.db'));
    try {
      if (await FileSystemEntity.type(support.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file) return null;
      return PriorInstallation._(file);
    } on FileSystemException {
      return null;
    }
  }

  Future<TransferPlan> preview(RoomStore store) async {
    if (await find(_file.parent)==null) throw _LegacySnapshot.changed;
    return store.readLegacy(_file);
  }
}

/// Both the profile importer and recording matcher use this boundary.
/// Never let SQLite recover a journal or create shared memory in the source.
abstract final class _LegacySnapshot {
  static const changed=FormatException('旧版资料仍在使用或已变化。请关闭旧客户端后重新选择。');
  static const _limit=512*1024*1024;
  static const _invalid=FormatException('请检查所选的旧版数据库');

  static (int,DateTime,DateTime)? _stat(String path,{bool optional=false}) {
    final type=FileSystemEntity.typeSync(path,followLinks:false);
    if (optional && type==FileSystemEntityType.notFound) return null;
    if (type!=FileSystemEntityType.file) throw changed;
    final stat=FileStat.statSync(path);
    if (stat.type!=FileSystemEntityType.file) throw changed;
    return (stat.size,stat.modified,stat.changed);
  }

  static ((int,DateTime,DateTime),(int,DateTime,DateTime)?) _inspect(File file) {
    final main=_stat(file.path)!;
    final wal=_stat(file.path+'-wal',optional:true);
    final journal=_stat(file.path+'-journal',optional:true);
    _stat(file.path+'-shm',optional:true);
    if ((journal?.$1??0)>0) throw changed;
    if (main.$1<16 || main.$1+(wal?.$1??0)>_limit) {
      throw const FormatException('文件为空或超出大小限制');
    }
    return (main,wal);
  }

  static T read<T>(File source,T Function(Database) decode,{bool closed=false}) {
    final file=closed?source:File(source.resolveSymbolicLinksSync());
    final before=_inspect(file);
    final bytes=before.$2?.$1??0;
    Directory? scratch;
    try {
      var snapshot=file;
      if (bytes>0) {
        if (closed) throw changed;
        if (bytes<=32) throw _invalid;
        scratch=Directory.systemTemp.createTempSync('astra-upgrade-');
        final buffer=Uint8List(256*1024);
        snapshot=_copy(file,scratch.path+'/pure_live.db',before.$1.$1,buffer);
        final wal=_copy(File(file.path+'-wal'),snapshot.path+'-wal',bytes,buffer);
        if (_inspect(file)!=before) throw changed;
        _recover(snapshot,wal);
      }
      final name=snapshot.uri.replace(queryParameters:const {'immutable':'1'}).toString();
      final db=sqlite3.open(name,mode:OpenMode.readOnly,uri:true);
      final T result;
      try {
        db.execute('PRAGMA query_only=ON; PRAGMA trusted_schema=OFF; BEGIN');
        result=decode(db);
      } finally {
        db.close();
      }
      if (_inspect(file)!=before) throw changed;
      return result;
    } finally {
      scratch?.deleteSync(recursive:true);
    }
  }

  // File.copy can preserve read-only permissions. Create writable private
  // files, and never copy beyond the bounds checked before opening them.
  static File _copy(File source,String path,int remaining,Uint8List buffer) {
    final target=File(path);
    final input=source.openSync();
    try {
      final output=target.openSync(mode:FileMode.write);
      try {
        while (remaining>0) {
          final n=input.readIntoSync(buffer,0,remaining.clamp(0,buffer.length));
          if (n==0) throw changed;
          output.writeFromSync(buffer,0,n);
          remaining-=n;
        }
        if (input.readByteSync()!=-1) throw changed;
      } finally {
        output.closeSync();
      }
    } finally {
      input.closeSync();
    }
    return target;
  }

  // SQLite may silently ignore a damaged WAL and return a perfectly healthy
  // but obsolete main database. Checkpoint only the disposable copy and
  // require evidence of a complete commit before exposing any selection.
  static void _recover(File copy,File wal) {
    final db=sqlite3.open(copy.path,mode:OpenMode.readWrite);
    try {
      db.execute('PRAGMA trusted_schema=OFF');
      final size=db.select('PRAGMA main.page_size').single.values.single as int;
      final row=db.select('PRAGMA main.wal_checkpoint(PASSIVE)').single;
      final frames=row['log'] as int;
      if (row['busy']!=0 || frames<=0 || frames!=row['checkpointed']) throw _invalid;
      final frameSize=size+24;
      final used=32+frames*frameSize;
      final length=wal.lengthSync();
      if (length==used) return;
      if (length<used || (length-used)%frameSize!=0) throw _invalid;
      // WAL files can retain frames from a previous checkpoint cycle.
      // Reject an unverified suffix of the current cycle, not recycled space.
      final input=wal.openSync();
      try {
        int word(int offset) {
          input.setPositionSync(offset);
          final bytes=input.readSync(4);
          if (bytes.length!=4) throw _invalid;
          return ByteData.sublistView(bytes).getUint32(0);
        }
        // Reset increments the first salt and randomizes the second.
        // A single damaged salt is not evidence of an older WAL cycle.
        if (word(used)==0 || word(16)==word(used+8) || word(20)==word(used+12)) {
          throw _invalid;
        }
      } finally {
        input.closeSync();
      }
    } on SqliteException {
      throw _invalid;
    } finally {
      db.close();
    }
  }
}

final class TransferPlan {
  const TransferPlan._(
    this.signature,
    this.favorites,
    this.history,
    this.settings,
    this.untouched,
    this.notes,
    this.groups,
    this.tags,
    this.visits, [
    this.observations = const [],
    this.interactions = const [],
    this.television,
    this.previous,
    this.automation = const RoomAutomation(),
    this.recording=RecordingImport.none,
    this.historyDates=const {},
    this._incomplete=const {},
    this.activity=PastActivity.none,
    this.music=MusicTransfer.none,
    this.video=VideoTransfer.none,
    this.classic,
    this._fileServers=const [],
    this._presenters=const {},
    this._replayOrigins=const {},
    this._deviceTransfer=false,
  ]);
  final String signature;
  final List<Room> favorites, history;
  // Last seen is a property of the history row. It isn't a new visit or an
  // observation, and must never be counted as either during a restore.
  final Map<String,int> historyDates;
  // A missing origin in a dated legacy card means unknown, not an upload.
  final Map<String,bool> _replayOrigins;
  final ClassicImport? classic;
  final Set<DataPart> _incomplete;
  // A truncated old log may contain a valid prefix but no proof that
  // later removals survived. This restriction also covers derived plans.
  Set<DataPart> get incomplete=>classic==ClassicImport.partialSettings
      ?Set<DataPart>.unmodifiable({..._incomplete,...sections.keys}):_incomplete;
  final PastActivity activity;
  final Json settings;
  final List<String> untouched;
  final List<(Room, String, int)> notes;
  final List<List<Room>> groups;
  final Map<String, List<String>> tags;
  final List<(String, int)> visits;
  final List<WatchObservation> observations;
  final List<InteractionRecord> interactions;
  final TvTransfer? television;
  final PreviousStore? previous;
  final List<DavEndpoint> _fileServers;
  // Room-scoped presenter digests. Even standalone labels and notification
  // rules must respect conflicting claims in unselected follow/history rows.
  final Map<String,String?> _presenters;
  // Older devices may remove the only presenter card during selection.
  // Keep a missing owner distinct from two explicitly contradictory cards.
  final bool _deviceTransfer;
  bool _unattributed(String key)=>_deviceTransfer && key.startsWith('xiaohongshu:') &&
      !_presenters.containsKey(key);
  bool _unknownOwner(String key)=>_presenters[key]==null &&
      (_presenters.containsKey(key) || _unattributed(key));
  List<DavEndpoint> get serverAddresses=>previous?.endpoints??_fileServers;
  final RoomAutomation automation;
  final RecordingImport recording;
  final MusicTransfer music;
  final VideoTransfer video;

  bool get hasFollows => favorites.isNotEmpty ||
      (settings['savedAreas'] is List && (settings['savedAreas'] as List).isNotEmpty);

  bool get hasOtherData => history.isNotEmpty || notes.isNotEmpty || groups.isNotEmpty ||
      tags.isNotEmpty || visits.isNotEmpty || observations.isNotEmpty || interactions.isNotEmpty ||
      !activity.empty || television != null || previous != null || _fileServers.isNotEmpty ||
      !automation.empty || !video.empty || !music.empty || !recording.empty ||
      settings.keys.any((key)=>key!='savedAreas' && key!='_followDates');

  static DataPart _settingPart(String key) => switch(key) {
    '_followDates' => DataPart.follows,
    'savedAreas' => DataPart.areas,
    'shieldList' => DataPart.keywords,
    'blockedDanmakuUsers' => DataPart.users,
    'markedChatUsers' => DataPart.markedUsers,
    TagDirectory.key => DataPart.tags,
    _ => DataPart.settings,
  };

  static DataPart _planPart(Json row) =>
      const {'live','tag'}.contains(row['kind']) ? DataPart.roomLiveOpen : DataPart.roomSchedules;

  /// Only nonempty, decoded sections can be selected for replacement. Device
  /// archives, server addresses and recording jobs use their own opt-in path.
  Map<DataPart,int> get sections {
    final result=<DataPart,int>{};
    void add(DataPart part,int count) {
      if (count>0) result[part]=(result[part]??0)+count;
    }
    add(DataPart.follows,favorites.length);
    // A journal can outlive the recent-room list. Offer it separately from
    // settings even when the file contains no recent-room cards.
    add(DataPart.history,history.isNotEmpty?history.length:visits.length);
    add(DataPart.roomNotes,notes.length);
    add(DataPart.roomAssociations,groups.length);
    add(DataPart.savedQueue,automation.queue.length);
    for (final plan in automation.plans) {
      add(_planPart(plan),1);
    }
    for (final entry in settings.entries) {
      if (entry.key=='_followDates') continue;
      final kind=_settingPart(entry.key), data=entry.value;
      add(kind,kind==DataPart.settings ? 1 : data is List ? data.length : 0);
    }
    if (tags.isNotEmpty && !result.containsKey(DataPart.tags)) {
      add(DataPart.tags,tags.values.expand((v)=>v).toSet().length);
    }
    return result;
  }

  bool get hasAttachments=>observations.isNotEmpty || interactions.isNotEmpty ||
      !activity.empty || television?.empty==false || serverAddresses.isNotEmpty ||
      !video.empty || !music.empty || !recording.empty;

  TransferPlan selecting(Set<DataPart> chosen) {
    final available=sections.keys.toSet();
    // An empty set is an explicit opt-out of ordinary sections. Attachments
    // are still gated individually and this cannot enable a replacement.
    if (chosen.isEmpty && !hasAttachments || !available.containsAll(chosen)) {
      throw const FormatException('请选择可用的备份分组');
    }
    if (chosen.containsAll(available)) return this;
    final active=chosen.contains;
    final schedule=automation.plans.where((r)=>active(_planPart(r))).toList();
    final names=chosen.map((part)=>part.name).toList()..sort();
    return TransferPlan._(
      sha256.convert(utf8.encode(signature+'/'+names.join('/'))).toString(),
      active(DataPart.follows)?favorites:const [],
      active(DataPart.history)?history:const [],
      {for (final row in settings.entries) if (active(_settingPart(row.key))) row.key:row.value},
      untouched,active(DataPart.roomNotes)?notes:const [],
      active(DataPart.roomAssociations)?groups:const [],active(DataPart.tags)?tags:const {},
      active(DataPart.history)?visits:const [],observations,interactions,television,previous,
      RoomAutomation(queue:active(DataPart.savedQueue)?automation.queue:const [],plans:schedule,
          tagRules:schedule.where((r)=>r['kind']=='tag').length),
      recording,active(DataPart.history)?historyDates:const {},
      incomplete.intersection(chosen),activity,music,video,classic,_fileServers,
      active(DataPart.tags)||active(DataPart.settings)||active(DataPart.history)?_presenters:const {},
      active(DataPart.history)?_replayOrigins:const {},_deviceTransfer,
    );
  }

  TransferPlan televisionOnly()=>TransferPlan._(
    sha256.convert(utf8.encode('iptv/'+signature)).toString(),const [],const [],const {},
    const [],const [],const [],const {},const [],const [],const [],television,
  );

  // A later full import of the very same file must still be possible.
  TransferPlan followsOnly() => TransferPlan._(
    sha256.convert(utf8.encode('follows/'+signature)).toString(), favorites, const [],
    {for (final key in const ['savedAreas','_followDates'])
      if (settings.containsKey(key)) key:settings[key]},
    untouched,const [],const [],const {},const [],
    const [],const [],null,null,const RoomAutomation(),RecordingImport.none,const {},
    incomplete.intersection(const {DataPart.follows,DataPart.areas}),
    PastActivity.none,MusicTransfer.none,VideoTransfer.none,classic,
  );
}

extension Transfer on RoomStore {
  // Read one revision across all selected sections, including the data
  // used for a destructive preview. A merge already owns a write transaction.
  T _readTransfer<T>(T Function() read) {
    if (!_db.autocommit) return read();
    _db.execute('BEGIN DEFERRED');
    try {
      final result = read();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      if (!_db.autocommit) _db.execute('ROLLBACK');
      rethrow;
    }
  }

  // No cookies, secrets, request headers, arbitrary file names or authenticated URLs.
  static const _publicKeys = {
    'clipLimitMB',
    'language',
    'preferredVideoCodec',
    'videoFitIndex',
    'page_size_options_raw',
    'showElapsed',
    'hideEmptyFavoritePlatforms',
    'scrollHost',
    'useDark',
    'autoRecover',
    'hardware',
    'mirror',
    'detailedLines',
    'localOverlay',
    'savedAreas',
    'areaSource',
    'showChatGifts',
    'danmakuShowGifts',
    'chatGiftsAboveTier',
    'giftValueInYuan',
    'overlaySpeed',
    'overlaySize',
    'defaultSource',
    'wallFill',
    'wallVertical',
    'wallLabels',
    'mixAudio',
    'allowAutomaticFullRefresh',
    'livePlayRemoteSwitchRoom',
    'recordChat',
    'recordGifts',
    'remuxMP4',
  };
  // Restrict the SQLite projection before materializing any preference
  // values. Import and export must use the same portable field set.
  static final _portableKeys={..._publicKeys,...PortablePreferences.supportedKeys}.toList(growable:false);
  static final _keySlots=List<String>.filled(_portableKeys.length,'?').join(',');
  static Json _preferences(Json settings,{Set<DataPart>? incomplete}) {
    final result = PortablePreferences.accept(TranslationSyncIsolation.sanitizeForImport(settings),
        incomplete:incomplete==null?null:()=>incomplete.add(DataPart.settings));
    final saved=settings['savedAreas'];
    final areas=saved is List?_areas(saved):const <Json>[];
    if (saved is List) result['savedAreas']=areas;
    final fallback=result['autoSwitchFallback'];
    if (fallback is Json) {
      final clean=_fallbackAreas(fallback,areas);
      if (clean==null) {
        result.remove('autoSwitchFallback');
      } else {
        result['autoSwitchFallback']=clean;
      }
    }
    for (final k in _publicKeys.difference({
      'clipLimitMB',
      'savedAreas',
      'areaSource',
      'language',
      'preferredVideoCodec',
      'videoFitIndex',
      'page_size_options_raw',
      'defaultSource',
      'overlaySize',
      'overlaySpeed',
    })) {
      if (settings[k] is bool) result[k] = settings[k];
    }
    final areaSource = settings['areaSource'];
    if (areaSource is String && RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(areaSource)) {
      result['areaSource'] = areaSource;
    }
    final size = settings['clipLimitMB'];
    if (size is int && size >= 0 && size <= 65536) result['clipLimitMB'] = size;
    return result;
  }

  static void _decodeAlertScope(Json settings,_ImportTagIndex tags,
      Set<DataPart> incomplete,{required bool byName}) {
    const tagKey='liveAlertTagIds',roomKey='liveAlertRoomKeys';
    final selected=settings[tagKey],keys=settings[roomKey];
    final labels=selected is List?tags.alertLabels(selected,byName:byName):const <String>[];
    final rooms=<String>{};
    var invalid=labels==null;
    if(keys is List) {
      for(final entry in keys) {
        final key=_key(entry);
        if(key==null) { invalid=true;break; }
        rooms.add(key);
      }
    }
    if(invalid) {
      for(final key in PortablePreferences.alertScopeKeys) { settings.remove(key); }
      incomplete.add(DataPart.settings);
      return;
    }
    if(selected is List) settings[tagKey]=labels;
    if(keys is List) settings[roomKey]=rooms.toList();
  }

  // Rebuild YouTube entries from the public destination alone. No page
  // context or extra fields from an imported response belong in settings.
  static Json? _fallbackAreas(Json raw,List<Json> areas) {
    late final references=_youtubeReferences(areas);
    Json? clean(Json item) {
      if (item['platform']!='youtube') return item;
      if (item['mode']=='popular') return {'mode':'popular','platform':'youtube'};
      final saved=item['area'];
      if (item['mode']!='category' || saved is! Json || saved['platform']!='youtube') return null;
      final category=DirectoryArea.stored('youtube',saved);
      if (!category.valid) return null;
      final address=category.withYoutubeReference(references[category.code]);
      final name=saved['areaName'];
      return {'mode':'category','platform':'youtube','area':{
        'platform':'youtube','areaId':address.backupCode,
        if (address.backupType.isNotEmpty) 'areaType':address.backupType,
        'areaName':name is String && name.length<=150?name:address.code,
      }};
    }
    final sources=raw['sources'];
    if (sources is! List) return clean(raw);
    if (raw['platform']!='youtube' && !sources.whereType<Json>().any((e)=>e['platform']=='youtube')) return raw;
    if (raw['mode']=='stop') return {'mode':'stop'};
    final entries=sources.take(2048).whereType<Json>().map(clean).nonNulls.toList();
    if (entries.isEmpty) return null;
    return {...entries.first,'sources':entries};
  }

  static Map<String,String> _youtubeReferences(Iterable<Json> areas)=><String,String>{
    for (final row in areas)
      if (row['source']=='youtube' && row['youtubeReference'] is String)
        row['code'] as String:row['youtubeReference'] as String,
  };

  static List<Json> _areas(List records) {
    final areas = <String,Json>{};
    final games=TwitchAreaIndex(records.whereType<Json>().where((item) {
      final label=(item['areaName']??item['name']??'').toString().trim();
      return label.isNotEmpty && label.length<=150;
    }));
    for (final raw in records.whereType<Json>()) {
      final source = raw['platform'] ?? raw['source'];
      final site = source is String ? source.trim().toLowerCase() : '';
      final row=site=='twitch'?games.enrich(raw):raw;
      final name = (row['areaName'] ?? row['name'] ?? '').toString().trim();
      final parent = (row['typeName'] ?? '').toString().trim();
      final short = (row['shortName'] ?? '').toString().trim();
      final address=DirectoryArea.stored(site,row);
      final game=site=='twitch'?DirectoryArea.twitchNumber(row):'';
      if (!address.valid || name.isEmpty || name.length>150) continue;
      final label = parent.isEmpty || name.startsWith(parent+' · ') || parent.length + name.length > 147
          ? name : parent + ' · ' + name;
      final entry=areas.putIfAbsent(address.key, () => {
        'source':site,'code':address.code,'name':label,if(address.type.isNotEmpty) 'areaType':address.type,
        if (parent.isNotEmpty && parent.length<=120 && !parent.contains('://')) 'typeName':parent,
        if (game.isNotEmpty) 'legacyGameId':game,
        if (site=='twitch') 'shortName':game==address.code?'':address.code
        else if (site!='youtube' && RegExp(r'^[a-zA-Z0-9_.,-]{1,96}$').hasMatch(short)) 'shortName':short,
      });
      // Preserve the first label and order when an older hash-only copy
      // precedes the corresponding public destination.
      if (address.youtubeReference.isNotEmpty) entry['youtubeReference']=address.youtubeReference;
      if (areas.length>2048) throw const FormatException('关注分区总数超过上限');
    }
    return areas.values.toList();
  }

  static Json _exportArea(Json row) {
    final parent=row['typeName'] as String? ?? '';
    final name=row['name'] as String;
    final label=parent.isNotEmpty && name.startsWith(parent+' · ') ? name.substring(parent.length+3) : name;
    final site=row['source'] as String;
    final address=site=='youtube' || site=='cc'?DirectoryArea.stored(site,row):null;
    final type=address?.backupType??row['areaType']??'';
    final original=row['source']=='missevan'?switch(type) {
      'catalog'=>'catalog_id','tag'=>'tag_id','list'=>'type',_=>type,
    }:type;
    final game=row['source']=='twitch'?DirectoryArea.twitchNumber(row):'';
    final code=address?.backupCode??row['code'];
    return {'platform':site,'areaId':game.isEmpty?code:game,'areaName':label,
      'areaType':original,'typeName':parent,'shortName':row['shortName'] ?? ''};
  }

  static List<String> _rules(List raw) {
    final ordered = <String,String>{};
    for (final item in raw.whereType<String>()) {
      final text = item.trim();
      if (text.isEmpty || text.length > 500 || text.contains('\u0000')) continue;
      ordered.putIfAbsent(text.toLowerCase(),() => text);
      if (ordered.length>10000) throw const FormatException('屏蔽规则总数超过上限');
    }
    return ordered.values.toList();
  }

  TransferPlan previewBytes(Uint8List input) {
    if (input.length > 33554432) throw const FormatException('备份文件过大');
    return previewBackup(
      utf8.decode(WebTransport.unpack(input, limit: 33554432)),
    );
  }

  static Room _reference(Json data,{bool history=false}) {
    // Neon persisted the LiveStatus index, with isRecord taking precedence.
    // Unknown and closed rooms are not evidence of a current broadcast.
    final old=int.tryParse(data['liveStatus']?.toString()??'');
    final legacyState=data['isRecord']==true?Broadcast.replay:switch(old) {
      0=>Broadcast.live,1 || 5=>Broadcast.offline,2=>Broadcast.replay,
      3 || 4=>Broadcast.unknown,
      _=>data['status']==false?Broadcast.offline:null,
    };
    final r=Room.read(data['broadcast']==null && legacyState!=null
        ?{...data,'broadcast':legacyState.name}:data);
    if (r.id.key.length > 512 ||
        r.id.value.contains('://') ||
        r.id.value.contains('?'))
      throw const FormatException('房间标识格式无效');
    final youtube=history && r.id.source=='youtube';
    final upcoming=youtube && r.facts?.upcoming==true;
    final video=youtube && (r.status==Broadcast.live || upcoming)
        ?_youtubeVideo(r,data['broadcastId']):'';
    // Rebuild the public watch page only from a validated video ID.
    // Playback URLs, local paths, headers and image URLs are not imported.
    return Room(
      r.id,
      name: r.name,
      title: r.title,
      group: r.group,
      areaId:r.areaId,
      status: r.status,
      userId: r.userId,
      publicHandle:r.publicHandle,
      link:video.isEmpty?null:YouTubeAddress.page(video),
      facts:upcoming?r.facts:null,
      // Room.read restricts this flag to replay IDs and JD recordings.
      fromArchive:history && r.fromArchive,
      // A portable occurrence is only a hint for the provider to recheck.
      broadcastId:history && r.hasBaiduRecording?r.broadcastId:
          youtube && !upcoming?video:RedLiveLink.successor(r),
      started: r.started,
    );
  }

  static String _youtubeVideo(Room room,Object? stored) {
    final selected=YouTubeAddress.selected(room);
    if (stored is! String || !YouTubeAddress.video.hasMatch(stored)) return selected;
    return stored;
  }

  static bool _portable(Room room) =>
      !{'direct', 'file', 'iptv'}.contains(room.id.source) &&
      (room.id.source!='xiaohongshu' || RedLiveLink.valid(room.id.value)) &&
      !room.id.value.contains('://') &&
      !room.id.value.contains('?') &&
      room.id.key.length <= 512;
  static String? _key(Object? raw) {
    if (raw is! String || raw.length>512 || raw.contains('\u0000')) return null;
    final colon=raw.indexOf(':');
    if (colon<=0 || colon==raw.length-1) return null;
    final source=raw.substring(0,colon).trim().toLowerCase();
    final value=raw.substring(colon+1).trim();
    if (source=='youtube' && YouTubeAddress.valid(value)) return RoomId(source,value).key;
    if (const {'file','direct','iptv'}.contains(source) ||
        !RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(source) ||
        !RegExp(r'^[a-zA-Z0-9_.@~:-]+$').hasMatch(value)) return null;
    return RoomId(source,value).key;
  }

  static int? _millis(Object? value) {
    if (value is! num || !value.isFinite || value<=0 || value>=253402300800000) return null;
    final at=value.toInt();
    return at>0 ? at : null;
  }

  static Json _ref(Room r) => {
    'platform': r.id.source,
    'roomId': r.id.value,
    'nick': r.name,
    'title': r.title,
    if (r.group.isNotEmpty) 'area':r.group,
    if (r.areaId.isNotEmpty) 'areaId':r.areaId,
    if (r.id.source=='douyin' && Room.displayHandle(r.publicHandle).isNotEmpty)
      'publicHandle':Room.displayHandle(r.publicHandle),
    if (r.id.source=='xiaohongshu') ...RedLiveLink.reference(r)
    else if (r.userId.isNotEmpty) 'userId': r.userId,
  };

  static Json _historyProgramme(Room room) {
    final video=room.id.source=='youtube'?YouTubeAddress.selected(room):'';
    return {
      ...room.replayReference,
      // A BV page can be opened as an upload or from the creator's archive.
      // Never infer that context from the video ID or copy a temporary CID.
      if (room.id.source=='replay' && room.status==Broadcast.replay) ...{
        'broadcast':Broadcast.replay.name,
        'fromArchive':room.fromArchive,
      },
      if (const {'baidulive','jdlive','youtube'}.contains(room.id.source) &&
          room.status!=Broadcast.unknown) 'broadcast':room.status.name,
      if (video.isNotEmpty && (room.status==Broadcast.live || room.facts?.upcoming==true)) ...{
        'broadcastId':video,
        if (room.facts?.upcoming==true) 'upcoming':true,
        if (room.facts?.scheduledFor case final scheduled?)
          'scheduledFor':scheduled.toUtc().toIso8601String(),
      },
    };
  }
  TransferPlan previewBackup(String raw) =>
      _preview(raw,themeMigrated:preference('themeColorMigration')==1);

  Future<TransferPlan> readBackup(Uint8List data) {
    if (data.length>33554432) throw const FormatException('备份文件过大');
    return _decodeFile(data,preference('themeColorMigration')==1);
  }

  Future<TransferPlan> readOpenedBackup(OpenedBackup backup) =>
      _decodeFile(backup.profile,preference('themeColorMigration')==1,
          hasDeviceRecords:backup.sites.isNotEmpty);

  Future<TransferPlan> readTransfer(Json data) =>
      _decodeTransfer(data,preference('themeColorMigration')==1);

  // Only the transferable input and a scalar migration flag cross isolates.
  // SQLite handles and host objects never leave their owning isolate.
  static Future<TransferPlan> _decodeFile(Uint8List data,bool migrated,{bool hasDeviceRecords=false}) {
    final bytes=TransferableTypedData.fromList([data]);
    return Isolate.run(() {
      final raw=WebTransport.unpack(bytes.materialize().asUint8List(),limit:33554432);
      return _preview(utf8.decode(raw),themeMigrated:migrated,hasDeviceRecords:hasDeviceRecords);
    });
  }

  static Future<TransferPlan> _decodeTransfer(Json data,bool migrated) =>
      Isolate.run(()=>_preview(jsonEncode(data),themeMigrated:migrated,allowAttachments:false));

  static TransferPlan _preview(String raw, {required bool themeMigrated,bool hasLocalEvents = false,
      bool allowAttachments=true,bool hasDeviceRecords=false,bool neonDatabase=false,ClassicImport? classic,
      RecordingImport recording=RecordingImport.none}) {
    final obj = jsonDecode(raw);
    if (obj is! Json) throw const FormatException('备份格式错误');
    final v = obj['backupVersion'];
    if (v != null && (v is! int || v > 4 || v < 1))
      throw const FormatException('备份版本不支持');
    // Pre-section backups used JSON-encoded lists or individual rows.
    // Keep the regular v4 reader strict, even for malformed modern input.
    if (v==null && classic==null && const ['custom_tags_data','favoriteRooms','favoriteAreas',
        'historyRooms','user_custom_tags_v5','room_to_tags_mapping_v1'].any(obj.containsKey)) {
      final old=_ClassicProfile(false)..collections(obj);
      for (final name in const ['favoriteRooms','favoriteAreas','historyRooms','shieldList',
          'blockedDanmakuUsers','custom_tags_data','user_custom_tags_v5','room_to_tags_mapping_v1']) {
        obj.remove(name);
      }
      obj.addAll(old.data);
      if (old.partial) classic=ClassicImport.partialSettings;
    }
    final incomplete=<DataPart>{};
    void compare(DataPart part,Object? input,int kept) {
      if (input is List && input.length>kept) incomplete.add(part);
    }
    // Capture identity constraints BEFORE de-duplication and section
    // selection. Keep no card, URL or nickname from an unchecked section.
    final presenters=RedTransferOwners.read(
        allowAttachments?null:obj.remove(RedTransferOwners.field));
    final historyDates=<String,int>{};
    final replayOrigins=<String,bool>{};
    List<Room> section(String name, String key) {
      final nested = obj[name];
      if (nested != null && nested is! Json)
        throw FormatException('备份分组错误 $name');
      final items = (nested as Json?)?[key] ?? obj[key];
      if (items == null) return [];
      if (items is! List || items.length > 100000)
        throw const FormatException('列表无效');
      final result = <RoomId, Room>{};
      for (final data in items) {
        if (data is! Json) throw const FormatException('房间数据无效');
        final source=data['platform'];
        if (source is String && const {'iptv','direct','file'}.contains(source.trim().toLowerCase())) continue;
        final room = _reference(data,history:name=='history');
        if (!_portable(room)) {
          if (room.id.source=='xiaohongshu') {
            incomplete.add(name=='history'?DataPart.history:DataPart.follows);
          }
          continue;
        }
        RedTransferOwners.add(presenters,room);
        if (result.containsKey(room.id)) {
          incomplete.add(name=='history'?DataPart.history:DataPart.follows);
        }
        if (name=='history') {
          final at=_millis(data['lastWatchedAt']);
          if (data['lastWatchedAt']!=null && at==null) incomplete.add(DataPart.history);
          if (at!=null && at>(historyDates[room.id.key]??0)) {
            historyDates[room.id.key]=at;
            if (room.id.source=='replay') {
              // Never combine an older duplicate's entry point with a newer date.
              replayOrigins.remove(room.id.key);
              if (room.status==Broadcast.replay && data['fromArchive'] is bool) {
                replayOrigins[room.id.key]=room.fromArchive;
              }
            }
            result[room.id]=room;
          }
        }
        result.putIfAbsent(room.id, () => room);
      }
      return List.unmodifiable(result.values);
    }

    final only = obj['backupScope'] == 'favorites';
    final dav=obj['webdav'];
    final servers=only || !allowAttachments ? const <DavEndpoint>[] :
        PreviousStore.readServerAddresses(dav is Json?dav['webDavConfigs']:v==null?obj['webDavConfigs']:null);
    final tagIndex=_ImportTagIndex.read(only?null:obj['tags']);
    final archive = only ? null : obj['localEvents'];
    final interactions = <InteractionRecord>[];
    if (archive is Json && archive['events'] is List) {
      interactions.addAll(_InteractionStore._read((archive['events'] as List).whereType<Json>()));
    }
    if (!only && interactions.isEmpty && archive == null) {
      final section = obj['localInteraction'];
      if (section is Json) {
        interactions.addAll(_oldLines(section['localInteraction.history'] ?? section['history']));
      }
    }
    final favorites = section('favorite', 'favoriteRooms');
    final history = only ? <Room>[] : section('history', 'historyRooms');
    final astra=obj['settings'] is Json?obj['settings'] as Json:const <String,Object?>{};
    final namedAlerts=!neonDatabase && astra.containsKey('liveAlertTagIds') &&
        obj['settingsIncluded']==true;
    final settings = only || obj['settingsIncluded'] == false
        ? <String, Object?>{}
        : _preferences({
            ...obj,
            for (final e in obj.entries)
              if (e.key!='iptvLibrary' && e.key!='webdav' && e.value is Json) ...(e.value as Json),
            if(namedAlerts) 'liveAlertTagIds':astra['liveAlertTagIds'],
          },incomplete:incomplete);
    _decodeAlertScope(settings,tagIndex,incomplete,byName:namedAlerts);
    final version=int.tryParse(obj['backupVersion']?.toString()??'');
    if ((version==null || version<4) && !themeMigrated &&
        settings['themeColorSwitch'] is String) {
      final color=(settings['themeColorSwitch'] as String).trim().toUpperCase()
          .replaceFirst(RegExp(r'^(?:#|0X)'), '');
      if (color=='2196F3' || color=='FF2196F3') {
        settings['themeColorSwitch']='FF2E6FE0';
        settings['themeColorMigration']=1;
      }
    }
    final lists=obj['roomListPreferences'];
    if (lists is Json && lists['version']==1) {
      final dates = lists['followAddedAt'];
      if (dates is Json && dates.length<=100000) {
        final wanted=favorites.map((room)=>room.id.key).toSet();
        final canonical=<String,int>{};
        for (final row in dates.entries) {
          final key=_key(row.key), at=_millis(row.value);
          if (key==null || at==null || !wanted.contains(key)) continue;
          if (at<(canonical[key]??253402300800000)) canonical[key]=at;
        }
        settings['_followDates']=canonical;
      }
    }
    if (!only && obj['settingsIncluded']!=false && lists is Json && lists['version']==1) {
      final prefs=lists['preferences'];
      if (prefs is Json) {
        final decoded=tagIndex.ordering(prefs);
        if (decoded==null) {
          incomplete.add(DataPart.settings);
        } else {
          final additions = lists['astraOrders'];
          if (additions is Json) {
            for (final name in RoomOrdering.lists) {
              final ext = RoomOrder.values.where((v)=>v.extra && v.name==additions[name]).firstOrNull;
              if (ext!=null) decoded.orders[name]=ext;
            }
          }
          settings[RoomOrdering.key]=decoded.encode();
        }
        if (lists['astraVideoOrder'] case final String v when const {'source','recent','oldest',
            'longest','shortest','author','authorReverse'}.contains(v)) {
          settings['video.order']=v;
        }
      }
      if (prefs is Json && prefs['hideEmptyFavoritePlatforms'] is bool) {
        settings['hideEmptyFavoritePlatforms']=prefs['hideEmptyFavoritePlatforms'];
      }
    }
    final favorite = obj['favorite'] is Json ? obj['favorite'] as Json : obj;
    final areas = favorite['favoriteAreas'];
    if (areas is List) {
      final cleaned = _areas(areas);
      compare(DataPart.areas,areas,cleaned.length);
      if (cleaned.isNotEmpty || areas.isEmpty) settings['savedAreas'] = cleaned;
    }
    if (!only) {
      for (final field in ['shieldList','blockedDanmakuUsers']) {
        final raw = favorite[field];
        if (raw is List) {
          final rules=_rules(raw);
          compare(field=='shieldList'?DataPart.keywords:DataPart.users,raw,rules.length);
          settings[field]=rules;
        }
      }
    }
    final notes = <(Room, String, int)>[];
    final groups = <List<Room>>[];
    final labels = <String, List<String>>{};
    final journal = <(String, int)>[];
    if (!only) {
      List<Json> items(String key) {
        if (obj[key] == null) return [];
        final section = obj[key];
        if (section is! Json ||
            section['items'] is! List ||
            section['version'] != 1)
          throw FormatException('无效分组 ' + key);
        final rows = section['items'] as List;
        if (rows.length > 100000 || rows.any((v) => v is! Json))
          throw const FormatException('分组内容无效');
        return rows.cast<Json>();
      }

      if (obj['markedChatUsers'] != null) {
        final rows = items('markedChatUsers');
        final marked=[for (final m in SenderMark.clean(rows,strict:true)) m.data];
        compare(DataPart.markedUsers,rows,marked.length);
        settings['markedChatUsers']=marked;
      }
      final noted=<String>{};
      for (final entry in items('roomNotes')) {
        final payload = entry['room'];
        final text = entry['text'], time = entry['at'];
        if (payload is! Json ||
            text is! String ||
            text.runes.length > 2048 ||
            time is! int)
          throw const FormatException('房间备注无效');
        final r = _reference(payload);
        if (!_portable(r) || text.trim().isEmpty) {
          incomplete.add(DataPart.roomNotes);
          continue;
        }
        if (!noted.add(r.id.key) || _millis(time)==null || notes.length>=10000) {
          throw const FormatException('备注重复、日期无效或数量超限');
        }
        notes.add((r,text.trim(),time));
      }
      final linked = <RoomId>{};
      for (final entry in items('roomAssociations')) {
        final raw = entry['rooms'];
        if (raw is! List || raw.length > RelatedChange.limit)
          throw const FormatException('关联分组无效');
        final pack = <Room>[];
        for (final v in raw) {
          if (v is! Json) throw const FormatException('关联房间格式无效');
          final r = _reference(v);
          if (!_portable(r) || !RelatedChange.supports(r.id)) {
            incomplete.add(DataPart.roomAssociations);
            continue;
          }
          if (linked.length>=10000) throw const FormatException('关联房间数量超限');
          if (!linked.add(r.id)) throw const FormatException('房间重复关联');
          pack.add(r);
        }
        if (pack.length>1) { groups.add(pack); }
        else { incomplete.add(DataPart.roomAssociations); }
      }
      final tags = obj['tags'];
      if (tags is Json) {
        final list = tags['tags'] ?? [];
        final map = tags['roomTagsMap'] ?? <String, Object?>{};
        if (list is! List || map is! Json)
          throw const FormatException('标签结构无效');
        final catalog=tagIndex.catalog;
        if (tagIndex.hasConflicts) incomplete.add(DataPart.tags);
        compare(DataPart.tags,list,catalog.length);
        if(catalog.isNotEmpty) settings[TagDirectory.key]=TagDirectory.encode(catalog);
        final seenRooms=<String>{};
        // Some sectioned 3.x archives still use a bare room number. Resolve
        // it against this file's own follows and history, never local rows.
        final legacyTags=v==null || v is int && v<4;
        final byNumber=<String,Set<String>>{};
        if (legacyTags && map.keys.any((key)=>!key.contains(':'))) {
          for (final room in favorites.followedBy(history)) {
            (byNumber[room.id.value]??=<String>{}).add(room.id.key);
          }
        }
        var assignments=0;
        for (final e in map.entries) {
          final values = e.value;
          final bare=!e.key.contains(':');
          if (values is! List || e.key.length > 512 || bare && !legacyTags)
            throw const FormatException('标签映射无效');
          final tags = values
              .map(tagIndex.resolve)
              .whereType<String>()
              .where((v) => v.isNotEmpty && v.length <= 80)
              .toSet();
          final key=bare?null:_key(e.key);
          final targets=bare?byNumber[e.key.trim()]??const <String>{}:<String>{if (key!=null) key};
          if (targets.isEmpty || values.length!=tags.length || !tags.every(catalog.containsKey)) {
            incomplete.add(DataPart.tags);
          }
          tags.removeWhere((name)=>!catalog.containsKey(name));
          if (bare) {
            assignments+=targets.length*(tags.isEmpty?1:tags.length);
            if (assignments>200000) throw const FormatException('标签映射无效');
          }
          for (final target in targets) {
            if (target.startsWith('xiaohongshu:') &&
                !RedLiveLink.valid(target.substring('xiaohongshu:'.length))) {
              incomplete.add(DataPart.tags);
              continue;
            }
            if (!seenRooms.add(target)) incomplete.add(DataPart.tags);
            if (tags.isNotEmpty) labels[target]={...?labels[target],...tags}.toList();
          }
        }
        if (labels.keys.any((key)=>presenters.containsKey(key) && presenters[key]==null)) {
          incomplete.add(DataPart.tags);
        }
      }
      final seenVisits=<(String,int)>{};
      for (final v in items('astraVisits')) {
        final key = v['key'], at = v['at'];
        if (key is! String ||
            key.length > 512 ||
            at is! int ||
            at <= 0 ||
            at > 8640000000000000)
          throw const FormatException('观看记录时间错误');
        final normalized=_key(key);
        if (normalized==null || _millis(at)==null || !seenVisits.add((normalized,at))) {
          incomplete.add(DataPart.history);
          continue;
        }
        journal.add((normalized,at));
        // A visit may advance the displayed date, but carries no programme
        // data. Keep its timestamp separate from a card's lastWatchedAt.
      }
      // Visits have no room metadata. They can be merged by (identity,at)
      // but cannot stand in for a complete replacement of the room list.
      if (history.isEmpty && journal.isNotEmpty) incomplete.add(DataPart.history);
    }
    final automation = only ? const RoomAutomation() : RoomAutomation._parse(obj,tagIndex);
    // Neon v4 also attached the library to data-only archives.
    final activity=only || !allowAttachments?PastActivity.none:PastActivity._read(obj);
    final television=only || !allowAttachments?null:
        _TvArchive.decode(obj['iptvLibrary'],settings);
    if (!only) {
      for (final (key,part,n) in [
        ('savedRoomQueue',DataPart.savedQueue,automation.queue.length),
        ('roomSchedules',DataPart.roomSchedules,automation.plans.where((r)=>
            TransferPlan._planPart(r)==DataPart.roomSchedules).length),
        ('roomLiveOpen',DataPart.roomLiveOpen,automation.plans.where((r)=>
            TransferPlan._planPart(r)==DataPart.roomLiveOpen).length),
      ]) {
        final section=obj[key];
        if (section is Json) compare(part,section['items'],n);
      }
    }
    if (favorites.isEmpty &&
        automation.empty &&
        history.isEmpty &&
        settings.isEmpty &&
        notes.isEmpty &&
        groups.isEmpty &&
        labels.isEmpty &&
        journal.isEmpty && interactions.isEmpty && !hasLocalEvents && !hasDeviceRecords &&
        television?.empty!=false && activity.empty && servers.isEmpty && recording.empty)
      throw const FormatException('没有可合并的房间或设置');
    return TransferPlan._(
      sha256.convert(utf8.encode(recording.empty?raw:jsonEncode([raw,recording.rows]))).toString(),
      favorites,
      history,
      Map.unmodifiable(settings),
      const [],
      notes,
      groups,
      labels,
      journal,
      const [],
      interactions,
      television,
      null,
      automation,
      recording,
      Map.unmodifiable(historyDates),
      Set.unmodifiable(incomplete),activity,MusicTransfer.none,VideoTransfer.none,classic,servers,
      Map.unmodifiable(presenters),Map.unmodifiable(replayOrigins),!allowAttachments,
    );
  }

  static List<InteractionRecord> _oldLines(Object? raw) {
    if (raw is! List) return [];
    final rows = raw.whereType<String>().where((v) => v.trim().isNotEmpty && v.length <= 2048).take(2000);
    final now = DateTime.now();
    return [for (final pair in rows.indexed) InteractionRecord(
      'line-' + sha256.convert(utf8.encode(pair.$1.toString() + '/' + pair.$2)).toString(),
      now.subtract(Duration(milliseconds:pair.$1)),InteractionType.legacy,text:pair.$2,
    )];
  }

  TransferPlan previewLegacy(File source) =>
      _readLegacy(source.absolute.path,preference('themeColorMigration')==1);

  Future<TransferPlan> readLegacy(File source) =>
      _decodeDatabase(source.absolute.path,preference('themeColorMigration')==1);

  // Strict mode is for callers that require a checkpointed file.
  Future<TransferPlan> readClosedLegacy(File source) =>
      _decodeDatabase(source.absolute.path,preference('themeColorMigration')==1,closed:true);

  static Future<TransferPlan> _decodeDatabase(String path,bool migrated,{bool closed=false}) =>
      Isolate.run(()=>_readLegacy(path,migrated,closed:closed));

  // The independent 3.x TV library has no follows/settings tables and
  // its SQLite user_version is unrelated to the main client's version.
  static TransferPlan _classicTelevision(TvTransfer television) {
    if (television.empty) throw const FormatException('没有可合并的房间或设置');
    // Feed only logical rows to the receipt. File paths, raw pages and
    // unrelated SQLite data are never used as a portable identity.
    final signature=TvTransfer._hash([
      'classic-tv',
      for (final e in television._lists.entries)
        [e.key,e.value.label,e.value.updated,
          for (final room in e.value.entries) TvTransfer._hash([room.toJson()])],
      for (final e in television._schedules.entries)
        [e.key,e.value.label,e.value.updated,for (final channel in e.value.data.entries)
          TvTransfer._hash([channel.key,channel.value])],
    ]);
    return TransferPlan._(signature,const [],const [],const {},const [],const [],
        const [],const {},const [],const [],const [],television,null,const RoomAutomation(),
        RecordingImport.none,const {},const {},PastActivity.none,MusicTransfer.none,VideoTransfer.none,
        ClassicImport.television);
  }

  static TransferPlan _readLegacy(String path,bool migrated,{bool closed=false}) {
    // Document providers may stage the selection under a generated name.
    // Identify SQLite by its header, and the settings box by its frames.
    final source=File(path);
    final input=source.openSync(mode:FileMode.read);
    final bool sqlite;
    try {
      sqlite=latin1.decode(input.readSync(16))=='SQLite format 3\u0000';
    } finally {
      input.closeSync();
    }
    if (!sqlite) return _ClassicBox.load(source,migrated);
    return _LegacySnapshot.read(source,(old) {
      if (old.select('PRAGMA quick_check').first.values.first != 'ok')
        throw const FormatException('旧库校验未通过');
      final tables = old
          .select(
            "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
          )
          .map((r) => r['name'] as String)
          .toSet();
      const consumed = {'follows', 'history', 'settings'};
      if (!tables.containsAll(consumed)) {
        if (tables.intersection(consumed).isEmpty) {
          final television=TvTransfer.readClassic(old,tables);
          if (television!=null) return _classicTelevision(television);
        }
        throw const FormatException('缺少历史、关注或设置表');
      }
      if (old.userVersion < 1 || old.userVersion > 4)
        throw const FormatException('旧库版本不支持');
      // A damaged optional payload is isolated to the affected section.
      // The DB remains read-only. Keep all schema and integrity checks above
      // and prohibit using a partial list to replace existing records.
      final damaged=<DataPart>{};
      Object? setting(Object? value) {
        if (value is String && value.length<=33554432) {
          try { return jsonDecode(value); } on FormatException { /* mark below */ }
        }
        damaged.add(DataPart.settings);
        // Preserve the presence of an unreadable modern key so that a
        // retired setting in the same database cannot silently replace it.
        return null;
      }
      Json? payload(Row row,DataPart part) {
        final raw=row[part==DataPart.areas?'area':'room'];
        if (raw is String && raw.length<=33554432) {
          try {
            final value=jsonDecode(raw);
            if (value is Json) {
              if (part==DataPart.areas) return value;
              final identity=row['identity'];
              final site=value['platform'];
              if (site is String && (part==DataPart.history || part==DataPart.follows) &&
                  const {'iptv','direct','file'}.contains(site.trim().toLowerCase())) {
                if (identity is! String || !identity.startsWith(site.trim().toLowerCase()+':')) {
                  damaged.add(part);
                }
                return null;
              }
              // Neon stores a separate identity for every room reference.
              // Do not attach a valid JSON payload to a different room.
              final room=_reference(value,history:part==DataPart.history);
              if (identity==room.id.key || _key(identity)==room.id.key) return value;
            }
          } on FormatException { /* keep the rest of the section */ }
        }
        damaged.add(part);
        return null;
      }
      List<Json> rooms(String sql,DataPart part) => [
        for (final row in old.select(sql))
          if (payload(row,part) case final item?) item,
      ];
      final handled = {...consumed};
      final extra = <String, Object?>{if (tables.contains('meta')) ...RoomAutomation.sections(old)};
      var searchExclusions=const <String>[];
      final importedWall=<String,Object?>{};
      // Neon stores TV geometry in settings, separately from the per-cell
      // options in meta. Keep both behind the same opt-in and conflict check.
      const tvLayout='tvMultiviewLayout';
      final geometry=old.select(
          'SELECT value FROM settings WHERE key=? AND length(value)<=128 LIMIT 1',[tvLayout]);
      if (geometry.firstOrNull?['value'] case final String raw) {
        try {
          final layout=preferenceRules[tvLayout]!.read(jsonDecode(raw));
          if (layout!=null) importedWall[tvLayout]=layout;
        } on FormatException {
          // Invalid optional geometry must not block other settings or cells.
        }
      }
      if (tables.contains('meta')) {
        // Device-only fields. Never include room arrangements in
        // shared settings, exported files or device-to-device payloads.
        for(final row in old.select(
            'SELECT key,value FROM meta WHERE key IN (?,?) AND length(value)<=262144 ORDER BY key LIMIT 2',
            [WallMemory.session,WallMemory.television])) {
          final name=row['key'],raw=row['value'];
          if(name is! String || raw is! String) continue;
          try {
            importedWall.addAll(WallMemory.fromNeon(jsonDecode(raw),tv:name==WallMemory.television));
          } on FormatException {
            // A damaged optional wall must not abort favorites migration.
          }
        }
        for(final row in old.select(
            'SELECT key,value FROM meta WHERE key IN (?,?) AND length(value)<=65536 ORDER BY key LIMIT 2',
            [SearchMemory.recentKey,SearchMemory.scopeKey])) {
          final name=row['key'],raw=row['value'];
          if(name is! String || raw is! String) continue;
          try {
            final entries=SearchMemory.clean(jsonDecode(raw),scope:name==SearchMemory.scopeKey);
            if (entries.isEmpty) continue;
            if (name==SearchMemory.recentKey) {
              extra['search']={'history':entries};
            } else {
              searchExclusions=List.unmodifiable(entries);
            }
          } on FormatException {
            // A damaged search history does not invalidate the library.
          }
        }
        final saved = old.select('SELECT value FROM meta WHERE key=?',[RoomOrdering.key]);
        final dates = <String,Object?>{};
        const prefix = 'follow.addedAt.v1.';
        for (final pair in old.select('SELECT key,value FROM meta WHERE substr(key,1,?)=? LIMIT 100000',
            [prefix.length,prefix])) {
          final name = pair['key'];
          final time = int.tryParse(pair['value'].toString());
          if (name is String && time != null && time>0) dates[name.substring(prefix.length)]=time;
        }
        Object? rules;
        if (saved.isNotEmpty && saved.first['value'] is String) {
          try { rules = jsonDecode(saved.first['value'] as String); } on FormatException { rules=null; }
        }
        if (rules is Json || dates.isNotEmpty) {
          extra['roomListPreferences']={'version':1,if(rules is Json)'preferences':rules,'followAddedAt':dates};
        }
      }
      if (tables.contains('follow_areas')) {
        extra['favoriteAreas'] = [
          for (final area in old.select('SELECT area FROM follow_areas ORDER BY position,rowid'))
            if (payload(area,DataPart.areas) case final item?) item,
        ];
        handled.add('follow_areas');
      }
      if (tables.contains('block_rules')) {
        final blocked = _index(old.select('SELECT kind,value FROM block_rules ORDER BY position,rowid'),'kind','value');
        if (blocked.containsKey('keyword')) extra['shieldList'] = blocked['keyword'];
        if (blocked.containsKey('user')) extra['blockedDanmakuUsers'] = blocked['user'];
        if (blocked.keys.every((v) => ['keyword','user'].contains(v))) handled.add('block_rules');
      }
      if (tables.containsAll({'tags', 'room_tags'})) {
        final description=old.select('PRAGMA table_info(tags)').any((r)=>r['name']=='description');
        extra['tags'] = {
          'tags': [
            for (final r in old.select(
              description?'SELECT id,name,description FROM tags ORDER BY position':
                  'SELECT id,name FROM tags ORDER BY position',
            ))
              {'id':r['id'],'name':r['name'],if(description) 'description':r['description']},
          ],
          'roomTagsMap': _index(
            old.select('SELECT room,CAST(tag_id AS TEXT) AS tag_id FROM room_tags ORDER BY position,rowid'),
            'room',
            'tag_id',
          ),
        };
        handled.addAll(['tags', 'room_tags']);
      }
      if (tables.contains('marked_chat_users')) {
        extra['markedChatUsers'] = {
          'version':1,
          'items':[
            for (final m in old.select('SELECT platform,user_id,name,style FROM marked_chat_users ORDER BY platform,user_id'))
              {'platform':m['platform'],'userId':m['user_id'],'name':m['name'],'style':m['style']},
          ],
        };
        handled.add('marked_chat_users');
      }
      if (tables.contains('room_notes')) {
        final notes=<Json>[];
        for (final row in old.select('SELECT identity,room,note,updated FROM room_notes')) {
          final room=payload(row,DataPart.roomNotes);
          if (room==null) continue;
          final text=row['note'], at=row['updated'];
          if (text is! String || text.trim().isEmpty || text.runes.length>2048 ||
              at is! int || _millis(at)==null) {
            damaged.add(DataPart.roomNotes);
            continue;
          }
          notes.add({'room':room,'text':text,'at':at});
        }
        extra['roomNotes']={'version':1,'items':notes};
        handled.add('room_notes');
      }
      if (tables.contains('room_associations')) {
        final links=<String,List<Json>>{};
        for (final row in old.select(
            'SELECT identity,group_id,room FROM room_associations ORDER BY group_id,position,rowid')) {
          final group=row['group_id'];
          if (group is! String || group.trim().isEmpty) {
            damaged.add(DataPart.roomAssociations);
            continue;
          }
          final room=payload(row,DataPart.roomAssociations);
          if (room!=null) (links[group]??=[]).add(room);
        }
        extra['roomAssociations'] = {
          'version':1,
          'items':[for (final e in links.entries) {'id':e.key,'rooms':e.value}],
        };
        handled.add('room_associations');
      }
      final observationRows = <WatchObservation>[];
      if (tables.contains('local_events')) {
        final columns = old.select('PRAGMA table_info(local_events)').map((v) => v['name']).toSet();
        final style = columns.contains('style') ? 'style' : 'NULL AS style';
        final rows = old.select(
          'SELECT id,at,kind,platform,room_id AS roomId,room_name AS roomName,text,'
          'gift_id AS giftId,count,coins,' + style + ' FROM local_events ORDER BY at DESC,id DESC LIMIT 2000');
        extra['localEvents'] = {'events':[for (final r in rows) Map<String,Object?>.from(r)]};
        handled.add('local_events');
      }
      // Neon leaves the old setting intact, even when the user later clears
      // the journal. A marker with value zero is still a completed adoption.
      final adopted=tables.contains('meta') &&
          old.select("SELECT 1 FROM meta WHERE key='localEvents.legacyAdopted' LIMIT 1").isNotEmpty;
      final archive=extra['localEvents'];
      final existing=archive is Json?archive['events']:null;
      if (!adopted && (existing is! List || existing.length<2000 &&
          !existing.whereType<Json>().any((entry)=>entry['kind']=='legacy'))) {
        final prior=old.select("SELECT value FROM settings WHERE key='localInteraction.history'");
        if (prior.isNotEmpty) {
          final lines=_oldLines(setting(prior.first['value']));
          if (lines.isNotEmpty) {
            final entries=<Object?>[if (existing is List) ...existing];
            for (final line in lines.take(2000-entries.length)) {
              entries.add(line.data);
            }
            extra['localEvents']={'events':entries};
          }
        }
      }
      if (tables.contains('watch_journal')) {
        final now = DateTime.now();
        final rows = old.select(
          'SELECT at,kind,room_key,platform,label,session,reason FROM watch_journal WHERE at >= ? AND at <= ? ORDER BY at DESC,id DESC LIMIT ?',
          [now.subtract(_HistoryStore._retention).millisecondsSinceEpoch,now.millisecondsSinceEpoch,_HistoryStore._observationLimit]);
        for (final row in rows) {
          if (!['started','stopped'].contains(row['kind'])) continue;
          final key = row['room_key'], platform = row['platform'], at = row['at'], session = row['session'];
          if (key is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(key) ||
              platform is! String || !WatchObservation.supported(platform) ||
              at is! int || session is! String || session.isEmpty || session.length > 200) continue;
          observationRows.add(WatchObservation(at:DateTime.fromMillisecondsSinceEpoch(at),
            stopped:row['kind'] == 'stopped',platform:platform,
            roomHash:key,label:_HistoryStore._display(row['label'] as String),
            session:'old-' + sha256.convert(utf8.encode(session)).toString(),
            reason:row['reason'] as String));
        }
        handled.add('watch_journal');
      }
      final previous = PreviousStore.read(old,tables,handled);
      final recordings=RecordingImport.read(old,tables);
      final music=MusicTransfer.read(old,tables);
      final video=VideoTransfer.read(old,tables);
      final television = TvTransfer.read(old,tables,handled);
      final plan = _preview(
        jsonEncode({
          ...extra,
          'backupVersion':4,
          'favoriteRooms': rooms('SELECT identity,room FROM follows ORDER BY position ASC,rowid',DataPart.follows),
          'historyRooms': rooms('SELECT identity,room FROM history ORDER BY seq DESC,rowid DESC',DataPart.history),
          'settings': {
            for (final r in old.select(
              'SELECT key,value FROM settings WHERE key IN ('+_keySlots+') ORDER BY key',_portableKeys,
            ))
              r['key'] as String: setting(r['value']),
          },
        }),
        themeMigrated:migrated,neonDatabase:true,
        hasLocalEvents:searchExclusions.isNotEmpty || importedWall.isNotEmpty || !video.empty || !music.empty || !recordings.empty || observationRows.isNotEmpty || television?.empty == false ||
            previous.endpoints.isNotEmpty || previous.unknown + previous.protectedCount > 0,
      );
      return TransferPlan._(
        plan.signature,
        plan.favorites,
        plan.history,
        plan.settings,
        tables.difference(handled).toList()..sort(),
        plan.notes,
        plan.groups,
        plan.tags,
        plan.visits,
        observationRows,
        plan.interactions,
        television,
        previous,
        plan.automation,
        recordings,
        plan.historyDates,
        Set<DataPart>.unmodifiable({...plan.incomplete,...damaged}),
        PastActivity._(plan.activity.words,Map.unmodifiable({...plan.activity.wall,...importedWall}),
            excluded:searchExclusions),
        music,
        video,
        plan.classic,
        plan._fileServers,
        plan._presenters,plan._replayOrigins,
      );
    },closed:closed);
  }

  static Map<String, List<String>> _index(
    ResultSet rows,
    String key,
    String value,
  ) {
    final index = <String, List<String>>{};
    for (final row in rows)
      (index[row[key] as String] ??= []).add(row[value] as String);
    return index;
  }

  void _mergePlatformRooms(TransferPlan plan,bool replaceFollows,Map<String,String?> aliases) {
    if (plan.favorites.isEmpty) return;
    final dates=plan.settings['_followDates'];
    if (replaceFollows) {
      for (final room in plan.favorites.reversed) {
        final time=dates is Json ? dates[room.id.key] : null;
        _save('follow',room,keep:true,at:time is int ? time : null);
      }
      return;
    }
    // Hand-sorted local follows remain at the front. Append only new rooms in
    // the order of the incoming list without moving duplicate identities.
    var order=_db.select("SELECT coalesce(min(seq),1) AS n FROM library WHERE kind='follow'")
        .single['n'] as int;
    final add=_db.prepare("INSERT INTO library(kind,identity,data,seq,at) VALUES ('follow',?,?,?,?) "
        "ON CONFLICT(kind,identity) DO UPDATE SET at=excluded.at "
        "WHERE library.at IS NULL AND excluded.at IS NOT NULL");
    _followKeys=null;
    try {
      for (final room in plan.favorites) {
        final time=dates is Json ? dates[room.id.key] : null;
        if (aliases.containsKey(room.id.key)) {
          final saved=aliases[room.id.key];
          if (saved!=null && time is int) {
            _db.execute("UPDATE library SET at=? WHERE kind='follow' AND identity=? AND at IS NULL",
                [time,saved]);
          }
          continue;
        }
        add.execute([room.id.key,jsonEncode(room.toJson()),--order,time is int ? time : null]);
      }
    } finally { add.close(); }
  }

  int get _restoreChanges =>
      _db.select('SELECT total_changes() AS n').single['n'] as int;

  // The file digest identifies earlier imports, not the current state of a
  // section. Always re-evaluate missing data under the same write lock.
  void _mergePortableSettings(TransferPlan plan,TransferReview live,Map<String,String?> aliases,
      {required bool keepAlertScope}) {
    var revisePlayback=false;
    for (final entry in plan.settings.entries) {
      final key=entry.key;
      final value=entry.value;
      if (keepAlertScope && PortablePreferences.alertScopeKeys.contains(key)) continue;
      if (key=='_followDates' || key==TagDirectory.key ||
          key==SearchMemory.recentKey || key==SearchMemory.scopeKey) continue;
      if ((key=='selectedSourceId' || key=='selectedSourceName') &&
          importedGuides.containsKey(preference('selectedSourceId'))) continue;

      if (PortablePreferences.roomMaps.contains(key) && value is Json) {
        final raw=preference(key);
        final local=PortablePreferences.localRoomMap(key,raw);
        if (raw!=null && local==null) continue;
        final merged=<String,Object?>{...?local};
        var changed=local==null;
        for (final item in value.entries) {
          final current=merged[item.key],incoming=item.value;
          if (key=='roomPlaybackPreferences' && current is Json && incoming is Json) {
            final additions=<String,Object?>{
              for (final field in incoming.entries)
                if (!PortablePreferences.hasPlaybackValue(current[field.key])) field.key:field.value,
            };
            if (additions.isEmpty) continue;
            merged[item.key]={...current,...additions};
          } else {
            // Keep explicit zero volume, zero gain and automatic orientation.
            // A null field is not an override in any of the four readers.
            if (current!=null) continue;
            if (!merged.containsKey(item.key) && merged.length>=PortablePreferences.roomLimit(key)) {
              throw const FormatException('导入后的列表超出上限');
            }
            merged[item.key]=incoming;
          }
          changed=true;
        }
        if (changed) {
          setPreference(key,merged);
          if (key=='roomPlaybackPreferences') revisePlayback=true;
        }
        continue;
      }
      if (value is List && const {
        'savedAreas','shieldList','blockedDanmakuUsers','markedChatUsers',
      }.contains(key)) {
        _mergeListEntries(key,value);
        continue;
      }

      // A new history limit must fit every retained row, including local
      // video. A user-approved growth was already written by _restoreRecent.
      Object? next=key=='historyLimit' && live.historyLimit>0 && live.historyLimit<live.historyCount
          ?live.historyCount:value;
      if(key=='liveAlertRoomKeys' && value is List && aliases.isNotEmpty) {
        // Only unambiguous aliases survive the whole-scope check.
        next={for(final id in value.whereType<String>()) aliases[id]??id}.toList();
      }
      _db.execute('INSERT OR IGNORE INTO preferences VALUES (?,?)',[key,jsonEncode(next)]);
      if (key=='rememberRoomPlaybackSelection' &&
          _db.select('SELECT changes() AS n').single['n']!=0) revisePlayback=true;
    }
    if (revisePlayback) {
      const key=RoomPlaybackRevision.key;
      setPreference(key,RoomPlaybackRevision.advance(preference(key)));
    }
  }

  void _mergeListEntries(String key,List incoming) {
    final old=preference(key);
    if (old!=null && old is! List) return;
    final local=old is List ? old : const [];
    List normalize(List items) => switch(key) {
      'savedAreas'=>_areas(items),
      'markedChatUsers'=>[for (final mark in SenderMark.clean(items,strict:true)) mark.data],
      _=>_rules(items),
    };
    // Each normalizer keeps the first occurrence in insertion order. Keep
    // the original local records, including fields newer than this reader.
    var preserved=local;
    var enriched=false;
    if (key=='savedAreas') {
      final games=TwitchAreaIndex([...local,...incoming].whereType<Json>());
      preserved=local.map((row) {
        if (row is! Json || row['source']!='twitch') return row;
        final next=games.enrich(row);
        if (!identical(row,next)) enriched=true;
        return next;
      }).toList();
    }
    final retained=normalize(preserved).length;
    final merged=normalize([...preserved,...incoming]);
    if (key=='savedAreas') {
      final references=_youtubeReferences(merged.whereType<Json>());
      if (references.isNotEmpty) {
        preserved=preserved.map((row) {
          if (row is! Json || row['source']!='youtube') return row;
          final address=DirectoryArea.stored('youtube',row);
          final ref=references[address.code];
          if (!address.valid || ref==null || address.youtubeReference.isNotEmpty) return row;
          enriched=true;
          return {...row,'youtubeReference':ref};
        }).toList();
      }
    }
    if (!enriched && merged.length<=retained) return;
    final additions=merged.skip(retained);
    final limit=key=='savedAreas'?2048:10000;
    if (preserved.length+additions.length>limit) {
      throw const FormatException('导入后的列表超出上限');
    }
    setPreference(key,[...preserved,...additions]);
  }

  void _mergeLabels(TransferPlan plan,Map<String,String?> aliases) {
    if (plan.tags.isEmpty) return;
    final attach=_db.prepare('INSERT OR IGNORE INTO room_labels(identity,tag) VALUES (?,?)');
    try {
      for (final entry in plan.tags.entries) {
        if (plan._unknownOwner(entry.key)) continue;
        if (aliases.containsKey(entry.key) && aliases[entry.key]==null) continue;
        for (final label in entry.value) {
          attach.execute([aliases[entry.key]??entry.key,label]);
        }
      }
    } finally {
      attach.close();
    }
  }

  bool merge(TransferPlan plan, {bool replaceFollows = false, bool withLocalEvents = false,
      bool withInteractions = false,bool withTv = false,bool withServers = false,
      bool withSearch=false,bool withSearchScope=false,bool withLayout=false,bool withTvLayout=false,
      Set<String> recordSources=const {}, TransferReview? reviewed, MusicMerge? music,
      VideoMerge? video,Set<VideoImportPart> videoParts=const {},
      Set<String> replaceNotes=const {},Set<int> joinGroups=const {},bool growHistory=false,
      bool replaceSelected=false}) {
    bool applied = false;
    _write(() {
      var live=reviewTransfer(plan,replacing:replaceSelected);
      final parts=replaceSelected?plan.sections.keys.toSet():const <DataPart>{};
      // Recheck the same conflicts as the preview before deleting any rows.
      if (parts.any(live.replacementConflicts.contains) ||
          replaceFollows && live.sameIdConflicts>0) {
        throw const TransferChanged();
      }
      if (parts.any(plan.incomplete.contains) ||
          replaceFollows && plan.incomplete.contains(DataPart.follows)) {
        throw const FormatException('部分记录未完整保留，请合并或排除受影响分组');
      }
      final custom=replaceNotes.isNotEmpty || joinGroups.isNotEmpty || growHistory;
      if (reviewed==null && (custom || replaceSelected || replaceFollows) ||
          replaceSelected && (parts.isEmpty || custom || replaceFollows)) {
        throw const TransferChanged();
      }
      if (reviewed!=null) {
        if (withInteractions && !live._interactions.matches(reviewed._interactions)) {
          throw const TransferChanged();
        }
        if (withLocalEvents && !live._observations.matches(reviewed._observations)) {
          throw const TransferChanged();
        }
        live._check(reviewed,replaceNotes,joinGroups,growHistory,
            replaceFollows || parts.contains(DataPart.follows));
      }
      // Retain the decision made before deletion. A partial replacement
      // only deletes the keys present in the archive, not the whole group.
      // A conflicting ID must not attach to a different host. Dropping
      // the ID alone is unsafe too: an empty list selects all follows.
      final keepAlertScope=live.keepsAlertScope || live.hasAlertConflicts;
      final alertAliases=live._alertMatches;
      if (replaceSelected) {
        final before=_restoreChanges;
        _replaceSections(plan,parts,retainedTags:live._retainedTags);
        applied=_restoreChanges!=before;
        live=reviewTransfer(plan);
      }
      applied=_restoreDetails(plan,live,replaceNotes,joinGroups) || applied;
      // Merge local VOD metadata first. A regular card for the same video wins.
      if (videoParts.isNotEmpty) {
        if (video==null) throw const TransferChanged();
        applied=video._commit(this,plan.video,videoParts) || applied;
      }
      applied=_restoreRecent(plan,live,growHistory || parts.contains(DataPart.history)) || applied;
      if (withSearch || withSearchScope || withLayout || withTvLayout) {
        applied=plan.activity._apply(this,search:withSearch,scope:withSearchScope,layout:withLayout,
            tvLayout:withTvLayout,plan:plan) || applied;
      }
      if (withTv) applied = (plan.television?._apply(this) ?? false) || applied;
      if (music!=null) applied=music._commit(this,plan.music) || applied;
      if(recordSources.isNotEmpty && !plan.recording.empty) {
        applied=plan.recording.merge(this,recordSources)||applied;
      }
      if (withServers && plan._fileServers.isNotEmpty) {
        applied=PreviousStore.mergeAddresses(this,plan._fileServers) || applied;
      }
      if (plan.previous != null) {
        applied = plan.previous!._apply(this,plan.signature,withServers) || applied;
      }
      if (withLocalEvents && live.addedObservations>0) {
        _writeObservations(live._observations.accepted.reversed);
        applied=true;
      }
      if (withInteractions && live.addedInteractions>0) {
        _writeInteractions(live._interactions);
        applied=true;
      }
      final incomingTags=TagDirectory.read(plan.settings[TagDirectory.key]);
      if(incomingTags.isNotEmpty) {
        final previous=TagDirectory.read(preference(TagDirectory.key));
        final firstLength=previous.length;
        for(final entry in incomingTags.entries) {
          previous.putIfAbsent(entry.key,()=>entry.value);
        }
        if(previous.length>10000) throw const FormatException('标签数量超过上限');
        if(firstLength!=previous.length) {
          setPreference(TagDirectory.key,TagDirectory.encode(previous));
          applied=true;
        }
      }
      final beforeMerge=_restoreChanges;
      if (replaceFollows) {
        if (plan.favorites.isEmpty) throw const FormatException('备份中没有可替换的关注');
        _replaceSections(plan,const {DataPart.follows});
      }
      plan.automation.merge(this);
      final replacing=replaceFollows || parts.contains(DataPart.follows);
      final aliases=replacing ? const <String,String?>{} : live._followMatches;
      _mergePlatformRooms(plan,replacing,aliases);
      _mergePortableSettings(plan,live,replacing?const <String,String?>{}:alertAliases,
          keepAlertScope:keepAlertScope);
      _mergeLabels(plan,replacing?const <String,String?>{}:live._tagMatches);
      if (replaceFollows || parts.contains(DataPart.follows)) _trimAlertSelection();
      if (_restoreChanges!=beforeMerge) applied=true;
      if (applied) {
        _db.execute('INSERT OR IGNORE INTO imports VALUES(?,?)', [
          plan.signature,
          DateTime.now().millisecondsSinceEpoch,
        ]);
      }
    });
    // The transaction has already committed. A presentation listener cannot
    // turn a successful restore into a displayed rollback.
    if (applied) {
      try { _selectionUpdated(); } catch (_) { /* Refreshed on next read. */ }
    }
    return applied;
  }

  ({List<Json> rooms, Json dates}) _portableFollows() {
    final rooms = <Json>[], dates = <String, Object?>{};
    // The row owns the follow date. Most providers do not keep this
    // timestamp on the decoded Room, and watch times mean something else.
    for (final row in _db.select(
        "SELECT identity,data,at FROM library WHERE kind='follow' ORDER BY seq DESC")) {
      final at = row['at'];
      final room = RoomStore._localRoom(row['data'] as String, libraryTimeMs: at is int ? at : 0);
      if (!_portable(room)) continue;
      rooms.add(_ref(room));
      if (at is int && at > 0 && row['identity'] == room.id.key) dates[room.id.key] = at;
    }
    return (rooms: rooms, dates: dates);
  }

  // Visits travel in astraVisits. Sending their latest time on a card
  // would make a stale programme look newer after an intermediate export.
  Iterable<({Room room,int? at})> _historyCards() sync* {
    for (final row in _db.select("SELECT data,at FROM library WHERE kind='history' ORDER BY seq DESC")) {
      final at=row['at'] as int?;
      final room=RoomStore._localRoom(row['data'] as String,libraryTimeMs:at??0);
      if (_portable(room)) yield (room:room,at:at);
    }
  }

  bool get hasWallBackup=>WallLayoutBackup.capture(this)!=null;

  bool get hasInteractionBackup=>_db.select('SELECT 1 FROM local_activity LIMIT 1').isNotEmpty;

  String exportProfile({bool includeSettings=true,bool includeTv=false,bool includeWall=false,
      bool includeInteractions=false}) =>
      jsonEncode(_profileData(includeSettings:includeSettings,includeTv:includeTv,includeWall:includeWall,
          includeInteractions:includeInteractions));

  // Keep the snapshot on this isolate until the user chooses the sections.
  // Avoid serializing the full library twice just to display the checklist.
  DeviceData deviceSnapshot()=>DeviceData(_profileData(includeSettings:true,
      includeTv:false,includeWall:false,includeInteractions:true));

  Json _profileData({required bool includeSettings,required bool includeTv,required bool includeWall,
      required bool includeInteractions}) => _readTransfer(() {
    final follows = _portableFollows();
    // Device exchange filters the snapshot by the sender's chosen parts.
    // A file or WebDAV archive only reads private text on explicit opt-in.
    final events=includeInteractions?records():const <InteractionRecord>[];
    final order = RoomOrdering.read(this);
    final labels = _index(
      _db.select('SELECT identity,tag FROM room_labels ORDER BY rowid'),
      'identity',
      'tag',
    );
    final groups = _index(
      _db.select('SELECT grp,room FROM room_groups ORDER BY rowid'),
      'grp',
      'room',
    );
    final directory=TagDirectory.read(preference(TagDirectory.key));
    final all = {...directory.keys,for (final list in labels.values) ...list,
      for(final row in RoomAutomation._list(this,'watchAgenda'))
        if(row['kind']=='tag' && row['tagName'] is String) row['tagName'] as String,
      ...order.primary.labels,...order.secondary.labels,
      if(order.special!='特别关注' || order.primary.special || order.secondary.special) order.special};
    final ids = {
      for (final label in all)
        label: sha256.convert(utf8.encode(label)).toString().substring(0, 24),
    };
    Room read(String raw) => Room.read(jsonDecode(raw) as Json);
    final rooms = {
      for (final e in groups.entries)
        e.key: e.value.map(read).where(_portable).map(_ref).toList(),
    };
    bool keyAllowed(String key) => _key(key)==key;
    final rawSettings = <String,Object?>{};
    for (final row in _db.select('SELECT name AS key,data FROM preferences WHERE name IN ('+_keySlots+')',
        _portableKeys)) {
      rawSettings[row['key'] as String]=jsonDecode(row['data'] as String);
    }
    final settings = TranslationSyncIsolation.sanitizeForExport(_preferences(rawSettings), includeSensitiveBackup:false);
    final sections = includeSettings ? PortablePreferences.sections(settings) : <String,Json>{};
    // Keep the name-based Astra settings independently usable on a peer
    // that did not request tags. Neon reads the refresh section by ID.
    final alertTags=settings['liveAlertTagIds'];
    if (includeSettings && alertTags is List) {
      for(final label in alertTags.whereType<String>()) {
        ids.putIfAbsent(label,()=>sha256.convert(utf8.encode(label)).toString().substring(0,24));
      }
      sections['refresh']!['liveAlertTagIds']=[for(final label in alertTags) ids[label]!];
    }
    final areas = settings.remove('savedAreas');
    final layouts=includeSettings && includeWall?WallLayoutBackup.capture(this):null;
    return {
      ...sections,
      if (layouts!=null) WallLayoutBackup.section:layouts,
      if (events.isNotEmpty) 'localEvents':{'events':[for (final item in events) item.data]},
      ...RoomAutomation.exportSections(this),
      if (includeSettings && includeTv) 'iptvLibrary':_TvArchive.encode(this),
      'backupVersion': 4,
      // Neon reserves this flag specifically for account and login material.
      'sensitiveDataIncluded': false,
      'settingsIncluded': includeSettings,
      'roomListPreferences': {
        'version':1,
        'followAddedAt':follows.dates,
        if (includeSettings) ...{
          'preferences':{...order.encode(ids:ids),
            'hideEmptyFavoritePlatforms':preference('hideEmptyFavoritePlatforms')==true},
          'astraOrders':{for(final e in order.orders.entries)
            if (e.value.extra) e.key:e.value.name},
          if (preference('video.order') case final String orderName) 'astraVideoOrder':orderName,
        },
      },
      'favorite': {
        ...?sections['favorite'],
        'favoriteRooms': follows.rooms,
        if (areas is List) 'favoriteAreas': [
          for (final row in areas.whereType<Json>())
            _exportArea(row),
        ],
        for (final name in ['shieldList','blockedDanmakuUsers'])
          if (preference(name) case final List rules) name:_rules(rules),
      },
      'history': {
        ...?sections['history'],
        'historyRooms':[
          for (final row in _historyCards()) {
            ..._ref(row.room),
            ..._historyProgramme(row.room),
            if (row.at!=null) 'lastWatchedAt':row.at,
          },
        ],
      },
      if (includeSettings) 'settings': settings,
      'tags': {
        'tags': [
          for (final e in ids.entries)
            {'id':e.value,'name':e.key,'description':directory[e.key]??''},
        ],
        'roomTagsMap': {
          for (final row in labels.entries)
            if (keyAllowed(row.key))
              row.key: [for (final label in row.value) ids[label]],
        },
      },
      'roomNotes': {
        'version': 1,
        'items': [
          for (final row in _db.select('SELECT * FROM room_notes'))
            if (_portable(read(row['room'] as String)))
              {
                'room': _ref(read(row['room'] as String)),
                'text': row['note'],
                'at': row['updated'],
              },
        ],
      },
      'roomAssociations': {
        'version': 1,
        'items': [
          for (final e in rooms.entries)
            if (e.value.length > 1) {'id': e.key, 'rooms': e.value},
        ],
      },
      'markedChatUsers': {
        'version':1,
        'items':[for (final item in SenderMark.clean(preference('markedChatUsers'))) item.data],
      },
      'astraVisits': {
        'version': 1,
        'items': [
          for (final row in _db.select('SELECT * FROM watch_journal'))
            if (keyAllowed(row['identity'] as String))
              {'key': row['identity'], 'at': row['at']},
        ],
      },
    };
  });

  String exportFavorites() => jsonEncode(_readTransfer(() {
    final follows = _portableFollows();
    final raw = preference('savedAreas');
    return {
      'backupVersion': 4,
      'backupScope': 'favorites',
      'roomListPreferences':{'version':1,'followAddedAt':follows.dates},
      'favorite': {
        'favoriteRooms': follows.rooms,
        if (raw is List) 'favoriteAreas': [
          for (final row in _areas(raw))
            _exportArea(row),
        ],
      },
    };
  }));
}

/// Explicit options on a local file preview. These records are not public
/// settings. They must not be copied by the normal export or LAN payload.
final class PastActivity {
  const PastActivity._(this.words,this.wall,{this.excluded=const []});
  static const none=PastActivity._([],{});
  // Only the local SQLite reader can supply a search scope. It is not a
  // portable setting and never travels via ordinary backup or device sync.
  final List<String> words,excluded;
  final Json wall;
  bool get empty=>words.isEmpty && excluded.isEmpty && wall.isEmpty;
  int get rooms {
    final data=wall[WallMemory.session];
    final slots=data is Json?data['rooms']:null;
    return slots is List?slots.whereType<Json>().length:0;
  }

  static PastActivity _read(Json obj) {
    final search=obj['search'],multiview=obj['multiview'];
    final words=search is Json?SearchMemory.clean(search['history'],scope:false):const <String>[];
    final source=multiview is Json?multiview['session']:null;
    final wall=<String,Object?>{};
    if (obj['settingsIncluded']!=false) {
      wall.addAll(WallLayoutBackup.decode(obj[WallLayoutBackup.section]));
    }
    // Earlier local JSON files may have included a room arrangement. Accept
    // those only on import. A new archive never sends its room references.
    if (source is Json) {
      final rooms=source['rooms'];
      // A named layout or per-cell preference can survive the last room
      // being removed. Import those values even when every slot is empty.
      if (rooms==null || rooms is List && rooms.length<=9) {
        final decoded=WallMemory.fromNeon(source,tv:false);
        for (final entry in decoded.entries) {
          final old=entry.value,current=wall[entry.key];
          if (old is Json) {
            // Modern backups have no bindings. Retain the local visit but
            // prefer the newer appearance and separately stored layout.
            wall[entry.key]=<String,Object?>{
              ...old,
              if (current is Json) ...current,
              if (entry.key==WallMemory.session && wall.containsKey('wallLayout'))
                'layout':wall['wallLayout'],
            };
          } else {
            wall.putIfAbsent(entry.key,()=>entry.value);
          }
        }
      }
    }
    return PastActivity._(List.unmodifiable(words),Map.unmodifiable(wall));
  }

  bool _vacant(RoomStore store,Iterable<String> keys) {
    for (final key in keys) {
      if (store._db.select('SELECT 1 FROM preferences WHERE name=? LIMIT 1',[key]).isNotEmpty) return false;
    }
    return true;
  }
  bool canRestoreSearchScope(RoomStore store)=>excluded.isNotEmpty && _vacant(store,[SearchMemory.scopeKey]);
  bool canRestoreSearch(RoomStore store)=>words.isNotEmpty && _vacant(store,[SearchMemory.recentKey]);

  Set<String> _keys(bool tv)=>tv?WallLayoutBackup.televisionKeys:WallLayoutBackup.mobileKeys;
  bool hasWall({bool tv=false})=>_keys(tv).any(wall.containsKey);
  int rules({required bool tv})=>WallRule.read(wall[tv?WallRule.tvKey:WallRule.mobileKey]).length;
  bool canRestoreWall(RoomStore store,{bool tv=false})=>
      hasWall(tv:tv) && _vacant(store,_keys(tv));

  bool _apply(RoomStore store,{required bool search,required bool scope,required bool layout,required bool tvLayout,
      required TransferPlan plan}) {
    // Check every opted-in group before the first write. A cleared list
    // is a local choice too, including edits made after preview.
    if (search && !canRestoreSearch(store) || scope && !canRestoreSearchScope(store) ||
        layout && !canRestoreWall(store) || tvLayout && !canRestoreWall(store,tv:true)) {
      throw const TransferChanged();
    }
    if (search) store.setPreference(SearchMemory.recentKey,words);
    if (scope) store.setPreference(SearchMemory.scopeKey,excluded);
    var changed=search || scope;
    var importedRules=false;
    Set<String>? available;
    for (final tv in [if(layout) false,if(tvLayout) true]) {
      for (final key in _keys(tv)) {
        if (!wall.containsKey(key)) continue;
        if (key==WallRule.mobileKey || key==WallRule.tvKey) {
          final rules=WallRule.read(wall[key]);
          if (rules.values.any((rule)=>rule.source.pool==WallPool.tag)) {
            available??={
              ...TagDirectory.read(store.preference(TagDirectory.key)).keys,
              ...TagDirectory.read(plan.settings[TagDirectory.key]).keys,
              for (final labels in plan.tags.values) ...labels,
              for (final row in store._db.select('SELECT DISTINCT tag FROM room_labels'))
                if (row['tag'] is String) row['tag'] as String,
            };
            final tags=available;
            rules.removeWhere((_,rule)=>rule.source.pool==WallPool.tag &&
                !tags.contains(rule.source.argument));
          }
          if (rules.isEmpty) continue;
          store.setPreference(key,[for (final r in rules.entries) r.value.encode(r.key)]);
          importedRules=true;
        } else {
          store.setPreference(key,wall[key]);
        }
        changed=true;
      }
    }
    if (importedRules && wall.containsKey('wallPeriod') && _vacant(store,['wallPeriod'])) {
      store.setPreference('wallPeriod',wall['wallPeriod']);
    }
    return changed;
  }
}
