import 'dart:convert';
import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_adapters/legacy_files.dart';
import 'package:astra_adapters/local_exchange.dart' show DataPart;
import 'package:astra_contracts/astra_contracts.dart' show RelatedChange, Room, RoomId, SearchMemory, VideoBookmark, WallLayoutSession, WallMemory;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  group('legacy Douyu watch history', () {
    const replays=VideoImportPart.replays;
    late RoomStore store, viewer;
    late TransferPlan plan;
    setUp(() async {
      final root=await Directory.systemTemp.createTemp('astra-douyu-');
      addTearDown(() => root.delete(recursive:true));
      final path=root.uri.resolve('library.db').toFilePath();
      store=RoomStore.open(path);
      viewer=RoomStore.open(path);
      addTearDown(store.close);
      addTearDown(viewer.close);
      final file=File.fromUri(root.uri.resolve('pure_live.db'));
      final old=sqlite3.open(file.path);
      try {
        old.execute('''
          PRAGMA user_version=4;
          CREATE TABLE follows (identity TEXT PRIMARY KEY, position INTEGER, room TEXT);
          CREATE TABLE history (identity TEXT PRIMARY KEY, seq INTEGER, room TEXT);
          CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT);
          CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
        ''');
        old.execute('INSERT INTO meta VALUES (?,?)',['douyu-vod-history-v1',jsonEncode([
          {'id':'A1234567','title':'赛后复盘','authorName':'远山','authorId':'Up99',
            'position':0,'updated':'2026-12-16T09:00:00Z','replay':true},
          {'id':'B1234567','title':'周末户外','authorName':'远山','authorId':'Up99',
            'position':75000,'updated':'2026-12-15T09:00:00Z'},
          {'id':'A1234567','title':'更早的标题','position':10000,'updated':'2026-12-14T09:00:00Z'},
        ])]);
      } finally { old.close(); }
      plan=await store.readClosedLegacy(file);
    });

    test('Douyu cards are opt-in, independent of positions and absent from portable history', () {
      const history=VideoImportPart.douyuHistory;
      final choices=plan.video.preview(store);
      expect(choices.counts,{history:2,replays:2});
      expect(store.merge(plan),isFalse);
      expect(viewer.douyuVisits(),isEmpty);
      expect(store.merge(plan,video:choices,videoParts:{history}),isTrue);
      final rows=viewer.douyuVisits();
      expect(rows.map((r)=>r.room.title),['赛后复盘','周末户外']);
      expect(rows.first.room.userId,'Up99');
      expect(rows.first.room.fromArchive,isTrue);
      expect(rows.first.seen!.toUtc(),DateTime.utc(2026,12,16,9));
      expect(viewer.douyuFootprint(),(visits:2,positions:0));
      expect(viewer.recentVisits(),isEmpty);
      expect(viewer.visits(rows.first.room.id).visits,0);
      expect(viewer.exportProfile(),isNot(contains('A1234567')));
      expect(jsonEncode(viewer.deviceSnapshot().data),isNot(contains('远山')));

      final before=viewer.douyuSnapshot();
      final positions=plan.video.preview(store);
      expect(positions.counts,{replays:2});
      expect(store.merge(plan,video:positions,videoParts:{replays}),isTrue);
      expect(viewer.preference('resume.replay:douyu:A1234567'),0);
      expect(viewer.preference('resume.replay:douyu:B1234567'),75000);
      expect(plan.video.preview(store).counts,isEmpty);
      expect(viewer.clearExpectedDouyu(before.fingerprint),isFalse);
      final after=viewer.douyuSnapshot();
      expect(after.counts,(visits:2,positions:1));
      expect(viewer.clearExpectedDouyu(after.fingerprint),isTrue);
      expect(viewer.douyuVisits(),isEmpty);
      expect(viewer.preference('resume.replay:douyu:A1234567'),isNull);
    });

    test('another player or a clear retires a pending Douyu import', () {
      const history=VideoImportPart.douyuHistory;
      final before=plan.video.preview(store);
      final watched=Room(RoomId('replay','douyu:A1234567'),name:'本机',title:'本机标题');
      viewer.watched(watched,DateTime.utc(2026,12,18));
      expect(()=>store.merge(plan,video:before,videoParts:{history,replays}),
          throwsA(isA<TransferChanged>()));
      expect(viewer.douyuVisits().single.room.title,'本机标题');
      expect(viewer.preference('resume.replay:douyu:B1234567'),isNull);
      final retry=plan.video.preview(store);
      expect(retry.counts[history],1);
      viewer.clearDouyuReplays();
      expect(()=>store.merge(plan,video:retry,videoParts:{history}),throwsA(isA<TransferChanged>()));
      expect(store.merge(plan,video:plan.video.preview(store),videoParts:{history}),isTrue);
      viewer.watched(watched,DateTime.utc(2026,12,18));
      expect(store.douyuFootprint().visits,2);
      expect(store.douyuVisits().first.room.title,'本机标题');
      viewer.removeRecent(watched.id);
      expect(store.douyuVisits().single.room.title,'周末户外');
      viewer.clearHistory();
      expect(store.douyuVisits(),isEmpty);
    });
  });

  group('legacy video and replay positions', () {
    late RoomStore store, viewer;
    late TransferPlan plan;
    const series='BV1234567890', other='BV1234567891';
    const stem='resume.replay:bilibili:$series';
    const progress=VideoImportPart.progress, replays=VideoImportPart.replays;
    setUp(() async {
      final root=await Directory.systemTemp.createTemp('astra-video-');
      addTearDown(() => root.delete(recursive:true));
      final path=root.uri.resolve('library.db').toFilePath();
      store=RoomStore.open(path);
      viewer=RoomStore.open(path);
      addTearDown(store.close);
      addTearDown(viewer.close);
      final file=File.fromUri(root.uri.resolve('pure_live.db'));
      final old=sqlite3.open(file.path);
      try {
        old.execute('''
          PRAGMA user_version=4;
          CREATE TABLE follows (identity TEXT PRIMARY KEY, position INTEGER, room TEXT);
          CREATE TABLE history (identity TEXT PRIMARY KEY, seq INTEGER, room TEXT);
          CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT);
          CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
        ''');
        old.execute('INSERT INTO meta VALUES (?,?)',['tv_video.progress',jsonEncode({
          series:{'cid':'773','page':1,'position':30,'duration':120,'updatedAt':1700000000},
          other:{'cid':'777','page':1,'position':32,'duration':125,'updatedAt':1700000001},
        })]);
        old.execute('INSERT INTO meta VALUES (?,?)',['bilibili-replay-progress-v1',
          jsonEncode({'$series:773':30000,'$series:774':45000})]);
      } finally {
        old.close();
      }
      plan=await store.readClosedLegacy(file);
    });

    test('a completed local part keeps its place and other missing positions still merge', () {
      viewer.setPreference('$stem~c774',0);
      viewer.setPreference('$stem~last','774');
      final preview=plan.video.preview(store);
      expect(preview.counts,{progress:1,replays:1});
      expect(store.merge(plan,video:preview,videoParts:{progress,replays}),isTrue);
      final marks=VideoBookmark.read(viewer.preference(VideoBookmark.key));
      expect(marks.keys,[other]);
      expect(marks[other]!.positionMs,32000);
      expect(viewer.preference('$stem~c773'),30000);
      expect(viewer.preference('$stem~c774'),0);
      expect(viewer.preference('$stem~last'),'774');
      expect(plan.video.preview(store).counts,isEmpty);
    });

    test('a page saved after preview blocks either conflicting section before any writes', () {
      final preview=plan.video.preview(store);
      expect(preview.counts,{progress:2,replays:2});
      viewer.setPreference('$stem~p2~s2',75000);
      for (final part in [progress,replays]) {
        expect(()=>store.merge(plan,video:preview,videoParts:{part}),throwsA(isA<TransferChanged>()));
      }
      expect(store.preference(VideoBookmark.key),isNull);
      expect(store.preference('$stem~c773'),isNull);
      expect(plan.video.preview(store).counts,{progress:1});
    });

    test('a concurrent unrelated bookmark survives a selective catalogue merge', () {
      final preview=plan.video.preview(store);
      const peer=VideoBookmark(series:'BV1234567892',cid:'888',page:1,episode:'',
          positionMs:85000,durationMs:125000,updated:1700000002000);
      viewer.setPreference(VideoBookmark.key,{peer.series:peer.encode()});
      expect(store.merge(plan,video:preview,videoParts:{progress}),isTrue);
      final marks=VideoBookmark.read(viewer.preference(VideoBookmark.key));
      expect(marks.keys,[series,other,peer.series]);
      expect(marks[peer.series]!.positionMs,85000);
      expect(store.preference('$stem~last'),isNull);
    });
  });

  test('peer follow replacement invalidates membership and presenter lookups without opening the list', () async {
    final root = await Directory.systemTemp.createTemp('astra-follow-peer-');
    addTearDown(() => root.delete(recursive: true));
    final path = root.uri.resolve('library.db').toFilePath();
    final viewer = RoomStore.open(path), importer = RoomStore.open(path);
    addTearDown(viewer.close);
    addTearDown(importer.close);
    final source = RoomStore.open(':memory:');
    addTearDown(source.close);

    final old = Room(RoomId('douyu', '1234'), name: 'A', title: '');
    final next = Room(RoomId('douyu', '5678'), name: 'B', title: '');
    final host = Room(RoomId('xiaohongshu', '123'), name: 'C', title: '',
        userId: '123456781234567812345678', broadcastId: '456', redHostVerified: true);
    final live = Room(RoomId('xiaohongshu', '456'), name: 'C', title: '');
    viewer.favorite(old, true);
    viewer.favorite(host, true);
    source.favorite(next, true);
    final plan = importer.previewBackup(source.exportFavorites());
    final preview = importer.reviewTransfer(plan);
    expect(viewer.follows(old.id), isTrue);
    expect(viewer.follows(next.id), isFalse);
    expect(viewer.redFollow(live)?.id, host.id);
    expect(importer.merge(plan, reviewed: preview, replaceFollows: true), isTrue);
    expect(viewer.redFollow(live), isNull);
    expect(viewer.follows(old.id), isFalse);
    expect(viewer.follows(next.id), isTrue);

    // A connection outside this isolate has no access to its in-memory signal.
    final other = sqlite3.open(path);
    try {
      other.execute("DELETE FROM library WHERE kind='follow'");
    } finally {
      other.close();
    }
    await Future<void>.value();
    expect(viewer.follows(next.id), isFalse);
  });

  test('a corrupt room reference cannot move a note, link or subscription', () async {
    final root = await Directory.systemTemp.createTemp('astra-room-key-');
    addTearDown(() => root.delete(recursive: true));
    final file = File.fromUri(root.uri.resolve('pure_live.db'));
    final db = sqlite3.open(file.path);
    try {
      db.execute('''
        PRAGMA user_version=4;
        CREATE TABLE follows (identity TEXT PRIMARY KEY, position INTEGER, room TEXT);
        CREATE TABLE history (identity TEXT PRIMARY KEY, seq INTEGER, room TEXT);
        CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT);
        CREATE TABLE room_notes (identity TEXT PRIMARY KEY, room TEXT, note TEXT, updated INTEGER);
        CREATE TABLE room_associations (identity TEXT PRIMARY KEY, group_id TEXT, position INTEGER, room TEXT);
      ''');
      const wrong = 'bilibili:42';
      const good = 'twitch:MixedCase';
      const room = '{"platform":"douyu","roomId":"42","nick":"wrong room"}';
      const channel = '{"platform":"twitch","roomId":"mixedcase","nick":"live"}';
      for (final (key, raw) in [(wrong, room), (good, channel)]) {
        db.execute('INSERT INTO follows VALUES(?,0,?)', [key, raw]);
        db.execute('INSERT INTO history VALUES(?,0,?)', [key, raw]);
        db.execute('INSERT INTO room_notes VALUES(?,?,?,1780000000123)', [key, raw, key]);
        db.execute('INSERT INTO room_associations VALUES(?,?,0,?)', [key, 'one', raw]);
      }
    } finally {
      db.close();
    }
    final store = RoomStore.open(':memory:');
    addTearDown(store.close);
    final plan = await store.readClosedLegacy(file);
    expect(plan.incomplete, containsAll([
      DataPart.follows, DataPart.history, DataPart.roomNotes, DataPart.roomAssociations,
    ]));
    expect(() => store.merge(plan, reviewed: store.reviewTransfer(plan), replaceFollows: true),
        throwsFormatException);
    expect(store.merge(plan), isTrue);
    final kept = RoomId('twitch', 'mixedcase');
    expect(store.favorites.single.id, kept);
    expect(store.history.single.id, kept);
    expect(store.related(kept), isEmpty);
    expect(store.note(kept), 'twitch:MixedCase');
    expect(store.note(RoomId('douyu', '42')), isEmpty);
  });

  test('an old merge preview cannot resurrect notes or links removed in another window', () async {
    final root = await Directory.systemTemp.createTemp('astra-detail-review-');
    addTearDown(() => root.delete(recursive: true));
    final path = root.uri.resolve('library.db').toFilePath();
    final store = RoomStore.open(path), peer = RoomStore.open(path);
    final source = RoomStore.open(':memory:');
    addTearDown(store.close);
    addTearDown(peer.close);
    addTearDown(source.close);
    Room channel(String id) => Room(RoomId('douyu', id), name: id, title: '');
    final a = channel('101'), b = channel('102'), c = channel('103');
    source.annotate(a, 'backup', expected: '');
    source.connectRooms(RelatedChange.preview(source, a, b));
    source.favorite(a, true);
    final plan = store.previewBackup(source.exportProfile());

    // Even a note with identical text has no implicit permission to reappear.
    peer.annotate(a, 'backup', expected: '');
    final same = store.reviewTransfer(plan);
    expect(same.notes, isEmpty);
    peer.annotate(a, '', expected: 'backup');
    expect(() => store.merge(plan, reviewed: same), throwsA(isA<TransferChanged>()));
    expect(store.note(a.id), isEmpty);
    expect(store.follows(a.id), isFalse);

    peer.connectRooms(RelatedChange.preview(peer, a, c));
    final declined = store.reviewTransfer(plan);
    expect(declined.associations, hasLength(1));
    peer.disconnect(a.id, expected: RelatedChange.members(peer, a.id));
    expect(() => store.merge(plan, reviewed: declined), throwsA(isA<TransferChanged>()));
    expect(store.related(a.id), isEmpty);
    expect(store.note(a.id), isEmpty);
    expect(store.follows(a.id), isFalse);

    // A fresh decision can overwrite the chosen note and join the groups.
    peer.annotate(a, 'local', expected: '');
    peer.connectRooms(RelatedChange.preview(peer, a, c));
    final fresh = store.reviewTransfer(plan);
    peer.annotate(b, 'unrelated', expected: '');
    expect(store.merge(plan, reviewed: fresh, replaceNotes: {a.id.key}, joinGroups: {0}), isTrue);
    expect(peer.note(a.id), 'backup');
    expect(peer.note(b.id), 'unrelated');
    expect(peer.related(a.id).map((r) => r.id), [c.id, b.id]);
    expect(peer.related(b.id).map((r) => r.id), [a.id, c.id]);
    expect(peer.follows(a.id), isTrue);
    expect(store.merge(plan, reviewed: store.reviewTransfer(plan)), isFalse);
  });

  test('a stale preview preserves peer edits and a failed export releases its snapshot', () async {
    final root = await Directory.systemTemp.createTemp('astra-follow-review-');
    addTearDown(() => root.delete(recursive: true));
    final path = root.uri.resolve('library.db').toFilePath();
    final store = RoomStore.open(path);
    addTearDown(store.close);
    final incoming = RoomStore.open(':memory:');
    addTearDown(incoming.close);
    final first = Room(RoomId('douyu', '1234'), name: 'A', title: '');
    final second = Room(RoomId('douyu', '5678'), name: 'B', title: '');
    incoming.favorite(first, true);
    final plan = store.previewBackup(incoming.exportFavorites());
    final review = store.reviewTransfer(plan, replacing: true);
    final peer = RoomStore.open(path);
    addTearDown(peer.close);
    peer.favorite(second, true);
    expect(() => store.merge(plan, reviewed: review, replaceSelected: true),
        throwsA(isA<TransferChanged>()));
    expect(store.favorites.single.id, second.id);
    expect(store.merge(plan), isTrue);
    final db = sqlite3.open(path);
    try {
      db.execute("UPDATE library SET at=1780000000000 WHERE identity=?", [first.id.key]);
      db.execute("UPDATE library SET at=1780000000123 WHERE identity=?", [second.id.key]);
      db.execute("INSERT INTO preferences(name,data) VALUES('language','{')");
      expect(() => store.exportProfile(), throwsFormatException);
      db.execute("DELETE FROM preferences WHERE name='language'");
    } finally {
      db.close();
    }
    final backups = [store.exportFavorites(), store.exportProfile(includeTv: true)];
    for (final (i, file) in backups.indexed) {
      final target = root.uri.resolve('restored-$i.db').toFilePath();
      final restored = RoomStore.open(target);
      try {
        expect(restored.merge(restored.previewBackup(file)), isTrue);
      } finally {
        restored.close();
      }
      final reopened = RoomStore.open(target);
      addTearDown(reopened.close);
      expect(reopened.favorites.map((r) => r.id), [second.id, first.id]);
      expect(reopened.followDates(), {first.id.key: 1780000000000, second.id.key: 1780000000123});
      expect(reopened.merge(reopened.previewBackup(file)), isFalse);
    }
  });

  test('only known desktop paths are offered and changes invalidate selection', () async {
    final root = await Directory.systemTemp.createTemp('astra #100% ');
    addTearDown(() => root.delete(recursive: true));
    const paths = [
      'UserData/pure_live.db',
      '.local/share/com.mystyle.purelive/pure_live.db',
      '.local/share/pure_live/pure_live.db',
      'Library/Application Support/com.mystyle.pureLive/pure_live.db',
      'Documents/PURE_LIVE/HIVE_DB/app_settings.hive',
      'AppData/IPTV_CACHE/pure_live_tv/pure_live_tv.db',
    ];
    for (final path in [...paths, 'unrelated/pure_live.db']) {
      final file = File.fromUri(root.uri.resolve(path));
      await file.parent.create(recursive: true);
      await file.writeAsString('sample');
    }
    if (!Platform.isWindows) {
      await Link.fromUri(root.uri.resolve('pure_live')).create(root.uri.resolve('unrelated').toFilePath());
    }
    final entries = await LegacyDataFile.find(root);
    expect(entries.map((entry) => entry.relative), unorderedEquals(paths));
    final selected = entries.firstWhere((entry) => entry.relative == paths[1]);
    final wal = File(selected.file.path + '-wal');
    await wal.writeAsString('pending');
    expect(await selected.unchanged(), isFalse);
    await wal.delete();
    expect(await selected.unchanged(), isTrue);
    await selected.file.writeAsString('changed');
    expect(await selected.unchanged(), isFalse);
  });

  test('open wall rejects stale geometry and commits its layout, cells and plan together', () async {
    final root=await Directory.systemTemp.createTemp('astra-wall-session-');
    addTearDown(()=>root.delete(recursive:true));
    final path=root.uri.resolve('session.db').toFilePath();
    final db=RoomStore.open(path),peer=RoomStore.open(path);
    addTearDown(db.close);
    addTearDown(peer.close);
    db.setPreference('wallVertical',true);
    final mobile=WallLayoutSession(db,tv:false);
    final tv=WallLayoutSession(db,tv:true);
    peer.setPreference('tvMultiviewLayout','quad');
    expect(tv.current,isFalse);
    expect(tv.save({'danmaku':true},layout:'overlay',plan:{'count':2}),isFalse);
    expect(tv.save({'danmaku':true}),isFalse);
    expect(peer.preference('tvMultiviewLayout'),'quad');
    for(final key in [WallMemory.television,'tvWallPlan','tvWallOverlay']) {
      expect(peer.preference(key),isNull);
    }
    expect(mobile.current,isTrue);
    final cells={'layout':'grid','cellOptions':[{'fit':2}]};
    expect(mobile.save(cells,layout:'grid',plan:{'count':3}),isTrue);
    expect(mobile.current,isTrue);
    expect(mobile.vertical,isFalse);
    final second=WallLayoutSession(peer,tv:false);
    expect(second.plan,{'count':3});
    expect(second.memory,cells);
    expect(second.layout,'grid');
    final fault=sqlite3.open(path);
    try {
      fault.execute("CREATE TRIGGER fail_layout BEFORE INSERT ON preferences "
          "WHEN NEW.name='wallLayout' BEGIN SELECT RAISE(ABORT,'test layout failure'); END");
      expect(()=>mobile.save({'layout':'single'},layout:'single',plan:{'count':1}),throwsA(isA<SqliteException>()));
      expect(second.current,isTrue);
      expect(mobile.current,isTrue);
      fault.execute('DROP TRIGGER fail_layout');
    } finally { fault.close(); }
    expect(second.save({'layout':'single'},layout:'single'),isTrue);
    expect(mobile.save(cells),isFalse);
    expect(WallLayoutSession(db,tv:false).memory,{'layout':'single'});
  });

  test('TV geometry is opt-in even without a meta table and survives a layout-only backup', () async {
    final root=await Directory.systemTemp.createTemp('astra-tv-geometry-');
    addTearDown(()=>root.delete(recursive:true));
    final file=File.fromUri(root.uri.resolve('pure_live.db'));
    final old=sqlite3.open(file.path);
    try {
      old.execute('''
        PRAGMA user_version=4;
        CREATE TABLE follows (identity TEXT PRIMARY KEY, position INTEGER, room TEXT);
        CREATE TABLE history (identity TEXT PRIMARY KEY, seq INTEGER, room TEXT);
        CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT);
        INSERT INTO settings VALUES ('tvMultiviewLayout','"quad"');
      ''');
    } finally { old.close(); }
    final store=RoomStore.open(':memory:');
    addTearDown(store.close);
    final plan=await store.readClosedLegacy(file);
    expect(plan.sections,isEmpty);
    expect(plan.activity.canRestoreWall(store,tv:true),isTrue);
    expect(store.preference('tvMultiviewLayout'),isNull);
    store.merge(plan,withTvLayout:true);
    expect(store.preference('tvMultiviewLayout'),'quad');
    expect(store.exportProfile(),isNot(contains('tvMultiviewLayout')));
    final copy=store.previewBackup(store.exportProfile(includeWall:true));
    expect(copy.activity.wall,{'tvMultiviewLayout':'quad'});
    expect(copy.activity.canRestoreWall(store,tv:true),isFalse);
  });

  test('private activity and settings respect separate selections and newer window edits', () async {
    final root=await Directory.systemTemp.createTemp('astra-activity-');
    addTearDown(()=>root.delete(recursive:true));
    final file=File.fromUri(root.uri.resolve('pure_live.db'));
    final old=sqlite3.open(file.path);
    try {
      old.execute('''
        PRAGMA user_version=4;
        CREATE TABLE follows (identity TEXT PRIMARY KEY, position INTEGER, room TEXT);
        CREATE TABLE history (identity TEXT PRIMARY KEY, seq INTEGER, room TEXT);
        CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT);
        CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
        INSERT INTO settings VALUES ('tvMultiviewLayout','"stacked"');
        INSERT INTO meta VALUES ('tv.multiview.cellOptions','{"cellOptions":[{},{"fit":5}]}');
        INSERT INTO meta VALUES ('multiview.session','{"layout":"dual","rooms":[null,{"platform":"douyu","roomId":"9789"}]}');
        INSERT INTO meta VALUES ('search.history','["主播","Live","live","https://example.org"]');
        INSERT INTO meta VALUES ('search.allExcluded','["Huya"]');
      ''');
    } finally { old.close(); }
    final path=root.uri.resolve('astra.db').toFilePath();
    final store=RoomStore.open(path),peer=RoomStore.open(path);
    addTearDown(store.close);
    addTearDown(peer.close);
    final memory=SearchMemory(store),other=SearchMemory(peer);
    final plan=await store.readClosedLegacy(file);
    final only=plan.selecting({});
    memory.remember('https://example.org');
    expect(only.activity.canRestoreSearch(store),isTrue);
    final review=store.reviewTransfer(only);
    peer.setPreference('tvMultiviewLayout','single');
    expect(()=>store.merge(only,reviewed:review,withSearch:true,withLayout:true,withTvLayout:true),
        throwsA(isA<TransferChanged>()));
    expect(store.preference(SearchMemory.recentKey),isNull);
    expect(store.preference(WallMemory.session),isNull);
    expect(store.preference(WallMemory.television),isNull);
    store.merge(only,withSearch:true,withLayout:true);
    expect(memory.history,['主播','Live']);
    expect(memory.excluded,isEmpty);
    expect(store.preference('tvMultiviewLayout'),'single');
    expect(store.exportProfile(includeWall:true),isNot(contains('9789')));
    final shown=memory.history,scope=memory.excluded;
    peer.merge(plan);
    expect(memory.excluded,isEmpty);
    expect(plan.activity.canRestoreSearchScope(store),isTrue);
    peer.merge(only,withSearchScope:true);
    other.remember('新记录');
    expect(memory.omit({'douyu'},expected:scope),isFalse);
    expect(memory.excluded,{'huya'});
    expect(memory.forget(null,shown),isFalse);
    expect(memory.history,['新记录','主播','Live']);
    expect(memory.forget('Live'),isTrue);
    expect(memory.forget(null,['新记录','主播']),isTrue);
    expect(plan.activity.canRestoreSearch(store),isFalse);
    expect(plan.activity.canRestoreWall(store),isFalse);
    expect(other.omit({}),isTrue);
    expect(plan.activity.canRestoreSearchScope(store),isFalse);
    expect(()=>store.merge(only,withSearchScope:true),throwsA(isA<TransferChanged>()));
    expect(memory.excluded,isEmpty);
  });

  test('v4 TV settings survive SQLite import and a sectioned backup round trip', () async {
    final root = await Directory.systemTemp.createTemp('astra-tv-rail-');
    addTearDown(() => root.delete(recursive: true));
    final source = File.fromUri(root.uri.resolve('AppData/Roaming/com.mystyle/纯粹直播 Pure Live/pure_live.db'));
    await source.parent.create(recursive: true);
    const app = {
      'tvMode': 'video',
      'tvMenuAlwaysExpanded': true,
      'enableMultiView': false,
      'tvMenuOrder': ['popular', 'multiview', 'videoMine', 'favorites', 'musicMine'],
      'tvMenuHidden': ['history', 'musicSearch'],
      'tvMenuIcons': ['multiview:star', 'musicMine:moon'],
    };
    const font = {'textScaleFactor': 1.5, 'fontSizeTitleMedium': 19.0};
    final old = sqlite3.open(source.path);
    try {
      old.execute('''
        PRAGMA user_version=4;
        CREATE TABLE follows (identity TEXT NOT NULL PRIMARY KEY, position INTEGER NOT NULL, room TEXT NOT NULL);
        CREATE TABLE history (identity TEXT NOT NULL PRIMARY KEY, seq INTEGER NOT NULL, room TEXT NOT NULL);
        CREATE TABLE settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL);
      ''');
      for (final entry in {...app, ...font}.entries) {
        old.execute('INSERT INTO settings VALUES (?, ?)', [entry.key, jsonEncode(entry.value)]);
      }
    } finally {
      old.close();
    }

    final path = root.uri.resolve('astra.db').toFilePath();
    final store = RoomStore.open(path);
    try {
      store.setPreference('uiMode', 'tv');
      final entry = (await LegacyDataFile.find(root)).single;
      expect(entry.file.path, source.path);
      expect(await entry.unchanged(), isTrue);
      final plan = await store.readClosedLegacy(entry.file);
      expect(await entry.unchanged(), isTrue);
      expect(source.parent.listSync(), hasLength(1));
      expect(store.preference('tvMenuOrder'), isNull);
      expect(store.merge(plan), isTrue);
      expect(store.merge(plan), isFalse);
    } finally {
      store.close();
    }

    final reopened = RoomStore.open(path);
    addTearDown(reopened.close);
    expect(reopened.preference('uiMode'), 'tv');
    expect(reopened.preference('tvPlaybackMode'), 'video');
    final backup = jsonDecode(reopened.exportProfile()) as Map<String, dynamic>;
    for (final section in {'app': app, 'font': font}.entries) {
      for (final entry in section.value.entries) {
        expect(backup[section.key][entry.key], entry.value, reason: entry.key);
      }
    }
    // Neon exports sections only. The receiving device keeps its own layout.
    final other = RoomStore.open(root.uri.resolve('peer.db').toFilePath());
    addTearDown(other.close);
    other.setPreference('uiMode', 'phone');
    final profile = jsonEncode({
      'backupVersion': 4, 'settingsIncluded': true,
      'app': backup['app'], 'font': backup['font'],
    });
    expect(other.merge(other.previewBackup(profile)), isTrue);
    expect(other.preference('uiMode'), 'phone');
    expect(other.preference('tvPlaybackMode'), 'video');
    expect(other.preference('tvMenuOrder'), app['tvMenuOrder']);
    expect(other.preference('textScaleFactor'), 1.5);
  });

  test('full watch journal keeps local ties and only admits events that survive', () async {
    final root = await Directory.systemTemp.createTemp('astra-observations-');
    addTearDown(() => root.delete(recursive: true));
    final path = root.uri.resolve('astra.db').toFilePath();
    final store = RoomStore.open(path);
    addTearDown(store.close);
    final at = DateTime.now().millisecondsSinceEpoch - 60000;
    final key = store.observationKey(RoomId('douyu', '123'));
    final db = sqlite3.open(path);
    addTearDown(db.close);
    db.execute("""
      WITH RECURSIVE ids(n) AS (VALUES(0) UNION ALL SELECT n+1 FROM ids WHERE n<9999)
      INSERT INTO local_watch(at,ended,platform,room_hash,label,session,reason)
      SELECT ?+n,0,'douyu',?,'local','local-'||n,'' FROM ids
    """, [at, key]);
    final source = File.fromUri(root.uri.resolve('pure_live.db'));
    final old = sqlite3.open(source.path);
    old.execute("""
      PRAGMA user_version=4;
      CREATE TABLE follows (identity, position, room);
      CREATE TABLE history (identity, seq, room);
      CREATE TABLE settings (key, value);
      INSERT INTO settings VALUES('localWatchJournalEnabled','true');
      CREATE TABLE watch_journal (id INTEGER PRIMARY KEY, at, kind, room_key, platform, label, session, reason);
    """);
    void event(int time) => old.execute(
      "INSERT INTO watch_journal VALUES(NULL,?,'started',?,'douyu','old',?,'')",
      [time, key, 'old-$time'],
    );
    event(at - 1);
    event(at);
    old.close();
    final stale = await store.readClosedLegacy(source);
    expect(stale.observations, hasLength(2));
    expect(store.reviewTransfer(stale).addedObservations, 0);
    expect(store.merge(stale, withLocalEvents: true), isFalse);
    expect(db.select("SELECT session FROM local_watch ORDER BY at LIMIT 1").single['session'], 'local-0');
    final latest = sqlite3.open(source.path);
    latest.execute("INSERT INTO watch_journal VALUES(NULL,?,'started',?,'douyu','fresh','new','')", [at+20000,key]);
    latest.close();
    final plan = await store.readClosedLegacy(source);
    final review = store.reviewTransfer(plan);
    expect(review.addedObservations, 1);
    expect(review.displacedObservations, 1);
    // Another window rotates the oldest row, leaving the count unchanged.
    db.execute("UPDATE local_watch SET at=? WHERE session='local-0'", [at+15000]);
    expect(() => store.merge(plan, reviewed: review, withLocalEvents: true), throwsA(isA<TransferChanged>()));
    final updated = store.reviewTransfer(plan);
    expect(updated.displacedObservations, 1);
    expect(store.merge(plan, reviewed: updated, withLocalEvents: true), isTrue);
    expect(store.merge(plan, withLocalEvents: true), isFalse);
    final rows = store.observations();
    expect(rows, hasLength(10000));
    expect(rows.first.label, 'fresh');
    expect(rows.last.session, 'local-2');
    expect(store.preference('localWatchJournalEnabled'), isNull);
  });

  test('two guide identities on one feed keep their own locked programmes', () async {
    final root = await Directory.systemTemp.createTemp('astra-epg-');
    addTearDown(() => root.delete(recursive: true));
    final source = File.fromUri(root.uri.resolve('pure_live.db'));
    final old = sqlite3.open(source.path);
    final start = DateTime.utc(2026, 12, 20, 23, 30).microsecondsSinceEpoch;
    try {
      old.execute('''
        PRAGMA user_version=4;
        CREATE TABLE follows (identity, position, room);
        CREATE TABLE history (identity, seq, room);
        CREATE TABLE settings (key, value);
        INSERT INTO settings VALUES ('selectedSourceId', '"b"');
        CREATE TABLE iptv_playlists (id, position, name, format, source, last_refresh);
        INSERT INTO iptv_playlists VALUES ('p', 0, '频道', 'm3u', '', NULL);
        CREATE TABLE iptv_channels (id, playlist_id, position, name, stream_url, tvg_id,
          tvg_name, tvg_logo, group_title, channel_number, stream_type, catchup_mode,
          catchup_source, catchup_days, catchup_correction_hours, http_headers,
          favorite, hidden, sort_order, auto_update);
        CREATE TABLE iptv_epg_sources (id, position, name, source, last_refresh);
        CREATE TABLE iptv_epg_channels (source_id, position, channel_id, display_name);
        CREATE TABLE iptv_epg_programmes (source_id, channel_id, start, stop, title,
          subtitle, description, category, episode_num, catchup_id);
        CREATE TABLE iptv_epg_mappings (playlist_id, channel_id, epg_channel_key,
          epg_source_id, origin, locked);
      ''');
      for (final (index, id) in ['a', 'b'].indexed) {
        old.execute('''
          INSERT INTO iptv_channels VALUES ('$id', 'p', $index, '频道$id',
            'https://example.org/$id', '1', '', '', '', 1, 'live', NULL,
            NULL, NULL, NULL, NULL, 0, 0, 0, 1);
          INSERT INTO iptv_epg_sources VALUES
            ('$id', $index, '节目源$id', 'https://example.org/tv.xml', NULL);
          INSERT INTO iptv_epg_channels VALUES ('$id', 0, '1', '同名台');
          INSERT INTO iptv_epg_programmes VALUES ('$id', '1', $start,
            $start + 3600000000, '节目$id', NULL, NULL, NULL, NULL, '回看$id');
          INSERT INTO iptv_epg_mappings VALUES
            ('p', '$id', 'epg:["$id","1"]', '$id', 'manual', 1);
        ''');
      }
    } finally {
      old.close();
    }

    final path = root.uri.resolve('astra.db').toFilePath();
    final store = RoomStore.open(path);
    try {
      final plan = (await store.readClosedLegacy(source)).televisionOnly();
      expect(plan.television!.sources, 2);
      expect(store.merge(plan, withTv: true), isTrue);
      expect(store.merge(plan, withTv: true), isFalse);
    } finally {
      store.close();
    }

    final reopened = RoomStore.open(path);
    addTearDown(reopened.close);
    final list = reopened.playlists.keys.single;
    final channels = reopened.channels(list);
    expect(channels, hasLength(2));
    expect(reopened.importedGuides[reopened.defaultGuide], '节目源b');
    for (final (i, id) in ['a', 'b'].indexed) {
      final channel = channels[i];
      final row = reopened.guideRows(list, channel, const []).single;
      expect(row.name, '节目$id');
      expect(row.catchupId, '回看$id');
      expect(row.start.microsecondsSinceEpoch, start);
      expect(row.end.difference(row.start), const Duration(hours: 1));
      expect(reopened.importedGuides[reopened.boundGuide(channel.id)], '节目源$id');
    }
  });

  test('desktop preview and recording resume recover a reused WAL without touching its directory', () async {
    final root = await Directory.systemTemp.createTemp('astra WAL #');
    addTearDown(() => root.delete(recursive: true));
    final folder = await Directory.fromUri(root.uri.resolve('UserData/')).create();
    final main = File.fromUri(folder.uri.resolve('pure_live.db'));
    final wal = File('${main.path}-wal');
    final original = File.fromUri(root.uri.resolve('writer.db'));
    final writer = sqlite3.open(original.path);
    try {
      // Keep old frames past the final commit, like a reused WAL at exit.
      writer.execute('''
        PRAGMA page_size=1024;
        PRAGMA user_version=4;
        PRAGMA journal_mode=WAL;
        PRAGMA wal_autocheckpoint=0;
        CREATE TABLE follows (identity TEXT, position INTEGER, room TEXT);
        CREATE TABLE history (identity TEXT, seq INTEGER, room TEXT);
        CREATE TABLE settings (key TEXT, value TEXT);
        CREATE TABLE meta (key TEXT, value TEXT);
        INSERT INTO follows VALUES ('douyu:23', 0,
          '{"platform":"douyu","roomId":"23","nick":"前一场","title":"直播间"}');
        PRAGMA wal_checkpoint(RESTART);
        INSERT INTO follows VALUES ('douyu:24', 1,
          '{"platform":"douyu","roomId":"24","nick":"最新场","title":"直播间"}');
        INSERT INTO meta VALUES ('recording.position.42','75000');
      ''');
      await original.copy(main.path);
      await File('${original.path}-wal').copy(wal.path);
    } finally {
      writer.close();
    }
    final store = RoomStore.open(':memory:');
    addTearDown(store.close);
    final data = await main.readAsBytes(), log = await wal.readAsBytes();
    final entry = (await LegacyDataFile.find(root)).single;
    expect(entry.totalBytes, data.length + log.length);
    expect(await entry.unchanged(), isTrue);
    final plan = await store.readLegacy(entry.file);
    expect(plan.favorites.map((room) => room.id.key), ['douyu:23', 'douyu:24']);
    const keys = {'recording.position.42': 0};
    expect(await RecordingImport.matchPositions(entry.file, keys), {0: 75000});
    expect(await entry.unchanged(), isTrue);
    expect(await main.readAsBytes(), data);
    expect(await wal.readAsBytes(), log);
    expect(folder.listSync().map((file) => file.path), unorderedEquals([main.path, wal.path]));

    // Even a healthy main database cannot attest to missing commits.
    const secondFrame = 32 + 1024 + 24;
    final damaged = log.toList();
    damaged[secondFrame + 8] ^= 1;
    for (final broken in [log.sublist(0, secondFrame + 10), damaged, List.filled(log.length, 0x42)]) {
      await wal.writeAsBytes(broken);
      await expectLater(store.readLegacy(entry.file), throwsFormatException);
      await expectLater(RecordingImport.matchPositions(entry.file, keys), throwsFormatException);
    }
    expect(store.favorites, isEmpty);
    expect(await main.readAsBytes(), data);
  });

  test(
    'import sees committed WAL rows and leaves a closed database alone',
    () async {
      final root = await Directory.systemTemp.createTemp('astra 旧库 #');
      addTearDown(() => root.delete(recursive: true));
      final file = File.fromUri(root.uri.resolve('pure_live.db'));
      final store = RoomStore.open(':memory:');
      addTearDown(store.close);

      expect(await PriorInstallation.find(root), isNull);
      final writer = sqlite3.open(file.path);
      try {
        writer.execute('''
        PRAGMA user_version=4;
        PRAGMA journal_mode=WAL;
        PRAGMA wal_autocheckpoint=0;
        CREATE TABLE follows (identity TEXT, position INTEGER, room TEXT);
        CREATE TABLE history (identity TEXT, seq INTEGER, room TEXT);
        CREATE TABLE settings (key TEXT, value TEXT);
        PRAGMA wal_checkpoint(TRUNCATE);
        INSERT INTO follows VALUES ('douyu:24', 0,
          '{"platform":"douyu","roomId":"24","nick":"主播","title":"直播间"}');
      ''');
        expect(File('${file.path}-wal').lengthSync(), greaterThan(0));
        await expectLater(
          store.readClosedLegacy(file),
          throwsA(isA<FormatException>()),
        );
        // After an upgrade the original WAL may be the only copy of the
        // latest commit. Rebuild its transient index outside the old folder.
        final installed = (await PriorInstallation.find(root))!;
        final wal = File('${file.path}-wal');
        final before = await file.readAsBytes();
        final log = await wal.readAsBytes();
        final preview = await installed.preview(store);
        expect(preview.favorites.single.id.key, 'douyu:24');
        expect(store.favorites, isEmpty);
        expect(await file.readAsBytes(), before);
        expect(await wal.readAsBytes(), log);
        final live = await store.readLegacy(file);
        expect(live.favorites.single.id.key, 'douyu:24');
      } finally {
        writer.close();
      }

      final before = await file.readAsBytes();
      final installed = (await PriorInstallation.find(root))!;
      final closed = await installed.preview(store);
      expect(closed.favorites.single.id.key, 'douyu:24');
      expect(await file.readAsBytes(), before);
      expect(root.listSync().map((item) => item.path), [file.path]);
      await File('${file.path}-journal').writeAsBytes([1]);
      await expectLater(installed.preview(store), throwsFormatException);
    },
  );
}
