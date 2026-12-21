import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_adapters/local_exchange.dart' show DataPart, DeviceData;
import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';

// Test-only native storage stand-in. An envelope contains just a fixture index.
class _FixtureEnvelopes implements SecretBoxStore {
  final entries=<(String,String)>[];
  @override
  Future<Uint8List> seal(String purpose,String value) async {
    entries.add((purpose,value));
    return Uint8List.fromList([entries.length-1]);
  }
  @override
  Future<String> open(String purpose,Uint8List bytes) async {
    final entry=entries[bytes.single];
    expect(entry.$1,purpose);
    return entry.$2;
  }
}

void main() {
  group('automatic WebDAV backup policy', () {
    late RoomStore store;
    late DavProfiles profiles;
    late DavBackups scheduler;
    late Directory root;
    final endpoint=DavEndpoint.create('媒体','https://example.invalid/dav/');
    final envelopes=_FixtureEnvelopes();
    const anonymous=DavLogin('','');
    setUp(() async {
      root=Directory.systemTemp.createTempSync('astra-dav-');
      store=RoomStore.open('${root.path}/client.sqlite');
      profiles=DavProfiles(store,SealedStore(store,envelopes));
      scheduler=DavBackups(profiles);
      await profiles.save(endpoint,anonymous);
    });
    tearDown(() {
      scheduler.dispose();
      store.close();
      root.deleteSync(recursive:true);
    });

    test('a stale editor leaves a newer plan and its envelope intact', () async {
      final version=profiles.policyVersion;
      final other=RoomStore.open('${root.path}/client.sqlite');
      try {
        final vault=SealedStore(other,envelopes);
        final newer=DavBackups(DavProfiles(other,vault));
        newer.change(directory:'new',enable:true,hours:6,keep:2,follows:true);
        newer.dispose();
        const purpose='dav-backup/v1/schedule';
        await vault.put(purpose,'fixture');
        expect(()=>scheduler.change(directory:'old',enable:false,hours:24,keep:5,
            follows:false,server:endpoint,expectedPolicy:version),
            throwsA(isA<Failure>()));
        expect(scheduler.active,isTrue);
        expect(scheduler.directory,'new');
        expect(scheduler.hours,6);
        expect(await vault.read(purpose),'fixture');
      } finally {
        other.close();
      }
    });

    test('a cancelled upload stops after opening the socket and before sending bytes', () async {
      final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
      final received=<String>[];
      server.listen((request) async {
        received.add(request.method);
        await request.drain<void>();
        request.response.statusCode=HttpStatus.created;
        await request.response.close();
      });
      try {
        final local=DavEndpoint.create('本地','http://127.0.0.1:${server.port}/');
        final remote=DavRemote(local,anonymous);
        var checks=0;
        await expectLater(remote.save(const [],'sample.json.gz',Uint8List(1),
            current:()=>++checks==1),throwsA(isA<Failure>().having(
                (error)=>error.kind,'kind',Problem.cancelled)));
        expect(checks,2);
      } finally {
        await server.close(force:true);
      }
      expect(received,isEmpty);
    });

    test('switching preserves receipts but replacing a login starts a fresh schedule', () async {
      void start()=>scheduler.change(directory:'home',enable:true,hours:1,keep:4,
          follows:true,server:endpoint,expectedPolicy:profiles.policyVersion);
      start();
      final revision=store.preference('dav.destination.'+endpoint.id);
      final slot='dav.backup.'+sha256.convert(utf8.encode(
          jsonEncode([endpoint.id,'home',true,revision]))).toString();
      final at=DateTime.fromMillisecondsSinceEpoch(1700000000000);
      store.setPreference(slot+'.last',at.millisecondsSinceEpoch);
      store.setPreference(slot+'.failures',1);
      expect(scheduler.last(endpoint),at);
      await profiles.save(DavEndpoint.create('备用','https://second.invalid/'),anonymous);
      profiles.select(endpoint);
      start();
      expect(scheduler.last(endpoint),at);
      await profiles.save(endpoint,const DavLogin('other',''));
      expect(scheduler.active,isFalse);
      start();
      expect(scheduler.last(endpoint),isNull);
      expect(scheduler.retryAt(endpoint),isNull);
      expect(store.preference(slot+'.last'),at.millisecondsSinceEpoch);
    });
  });

  test('device transfer requires explicit text selection and timed records outrank old lines', () async {
    final sender=RoomStore.open(':memory:'), receiver=RoomStore.open(':memory:');
    addTearDown(sender.close);
    addTearDown(receiver.close);
    sender.commitInteraction(const {},[
      InteractionRecord('dated',DateTime.utc(2020),InteractionType.chat,text:'private message'),
    ]);
    final packet=sender.deviceSnapshot();
    final regular=packet.counts.keys.toSet()..remove(DataPart.localEvents);
    expect(jsonEncode(packet.select(regular).data),isNot(contains('private message')));
    expect(sender.exportProfile(),isNot(contains('private message')));
    final selected=packet.select({DataPart.localEvents});
    final incoming=await receiver.readTransfer(selected.data);
    expect(incoming.interactions.single.text,'private message');
    expect(receiver.merge(incoming),isFalse);
    expect(receiver.records(),isEmpty);

    final old=await receiver.readTransfer({
      'backupVersion':4,'settingsIncluded':false,
      'localInteraction':{'history':List.generate(2000,(i)=>'legacy-$i')},
    });
    expect(receiver.merge(old,withInteractions:true),isTrue);
    final preview=receiver.reviewTransfer(incoming);
    expect(preview.addedInteractions,1);
    expect(preview.displacedInteractions,1);
    expect(receiver.records().last.text,'legacy-1999');
    // A second window adds a line while the first still shows its preview.
    // The count stays the same but the oldest record is now different.
    receiver.commitInteraction(const {},[
      InteractionRecord('other',DateTime.now(),InteractionType.chat,text:'other window'),
    ]);
    expect(()=>receiver.merge(incoming,withInteractions:true,reviewed:preview),
        throwsA(isA<TransferChanged>()));
    expect(receiver.records().any((row)=>row.key=='dated'),isFalse);
    final latest=receiver.reviewTransfer(incoming);
    expect(latest.addedInteractions,1);
    expect(latest.displacedInteractions,1);
    expect(receiver.merge(incoming,withInteractions:true,reviewed:latest),isTrue);
    final rows=receiver.records();
    expect(rows.length,2000);
    expect(rows.first.key,'other');
    expect(rows[1].key,'dated');
    expect(rows[2].text,'legacy-0');
    expect(rows.last.text,'legacy-1997');
    final repeat=receiver.reviewTransfer(incoming);
    expect(repeat.addedInteractions,0);
    expect(repeat.displacedInteractions,0);
    expect(receiver.merge(incoming,withInteractions:true),isFalse);
  });

  test('compressed profile restores durable data, respects local notes, and excludes local paths and subscriptions', () {
    final old = RoomStore.open(':memory:'), db = RoomStore.open(':memory:');
    addTearDown(old.close);
    addTearDown(db.close);
    final a = Room(
      RoomId('bilibili', '23'),
      name: 'A',
      title: 'T',
      userId: '1',
      link: Uri.parse('https://example.org/secretPath'),
    );
    final b = Room(RoomId('douyu', '24'), name: 'B', title: 'T2');
    final c = Room(RoomId('huya', 'a'), name: 'C', title: 'T3');
    final direct = Room(
      RoomId('direct', '33'),
      name: 'privateFile',
      title: 'local',
      link: Uri.file('/privateFile'),
    );
    old.favorite(a, true);
    old.favorite(direct, true);
    old.setPreference('feed.a', 'secretPath');
    old.setPreference('detailedLines', true);
    old.setTags([a.id.key], '阅读', remove: false);
    old.annotate(a, '原备注', expected: '');
    old.annotate(b, '另一条', expected: '');
    old.connectRooms(RelatedChange.preview(old,a,b));
    old.watched(a, DateTime.utc(2026));
    old.watched(a, DateTime.utc(2026, 2));
    final text = old.exportProfile();
    expect(text, isNot(contains('secretPath')));
    expect(text, isNot(contains('privateFile')));
    final plan = db.previewBytes(
      Uint8List.fromList(gzip.encode(utf8.encode(text))),
    );
    db.favorite(c, true);
    db.annotate(a, '新备注', expected: '');
    expect(db.merge(plan), isTrue);
    expect(db.merge(plan), isFalse);
    expect(db.favorites.length, 2);
    expect(db.history.single.userId, '1');
    expect(db.note(a.id), '新备注');
    expect(db.note(b.id), '另一条');
    expect(db.related(b.id).single.id, a.id);
    expect(db.tagsFor(a.id), ['阅读']);
    expect(db.visits(a.id).visits, 2);
    expect(db.preference('detailedLines'), true);
    db.merge(plan, reviewed: db.reviewTransfer(plan), replaceFollows: true);
    expect(db.favorites.single.id, a.id);
    db.disconnect(a.id,expected:RelatedChange.members(db,a.id));
    expect(db.related(b.id), isEmpty);
    db.clearHistory();
    expect(db.visits(a.id).visits, 0);
  });

  test('selected restore checks the reviewed rows and preserves unselected data', () async {
    final store=RoomStore.open(':memory:');
    addTearDown(store.close);
    final local=Room(RoomId('huya','1'),name:'本机',title:'');
    final extra=Room(RoomId('douyu','2'),name:'备份',title:'');
    store.favorite(local,true);
    store.annotate(local,'旧备注',expected:'');
    final body={
      'backupVersion':4,
      'favorite':{'favoriteRooms':[extra.toJson()]},
      'roomNotes':{'version':1,'items':[
        {'room':local.toJson(),'text':'备份内容','at':1735776000000},
      ]},
    };
    final plan=await store.readBackup(Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(body)))));
    final only=plan.selecting({DataPart.roomNotes});
    final before=store.reviewTransfer(only,replacing:true);
    store.annotate(local,'后写入',expected:'旧备注');
    expect(()=>store.merge(only,reviewed:before,replaceSelected:true),throwsA(isA<TransferChanged>()));
    expect(store.note(local.id),'后写入');
    expect(store.merge(only,reviewed:store.reviewTransfer(only,replacing:true),replaceSelected:true),isTrue);
    expect(store.note(local.id),'备份内容');
    expect(store.favorites.single.id,local.id);
    store.merge(plan.followsOnly());
    expect(store.favorites.map((r)=>r.id),[local.id,extra.id]);
  });

  test('an empty local alert scope does not inherit an unrelated enabled switch', () {
    final store = RoomStore.open(':memory:');
    addTearDown(store.close);
    final plan = store.previewBackup(jsonEncode({
      'backupVersion': 4,
      'settingsIncluded': true,
      'settings': {
        'liveAlertEnabled': true,
        'liveAlertRoomKeys': ['douyu:23'],
        'liveAlertTagIds': <String>[],
        'detailedLines': true,
      },
    }));
    final clean = store.reviewTransfer(plan);
    expect(clean.keepsAlertScope, isFalse);
    store.setPreference('liveAlertRoomKeys', <String>[]);
    expect(() => store.merge(plan, reviewed: clean), throwsA(isA<TransferChanged>()));
    expect(store.preference('detailedLines'), isNull);
    final local = store.reviewTransfer(plan);
    expect(local.keepsAlertScope, isTrue);
    expect(store.merge(plan, reviewed: local), isTrue);
    expect(store.preference('detailedLines'), isTrue);
    expect(store.preference('liveAlertRoomKeys'), isEmpty);
    expect(store.preference('liveAlertEnabled'), isNull);
    final overwrite = store.reviewTransfer(plan, replacing: true);
    expect(overwrite.keepsAlertScope, isFalse);
    expect(store.merge(plan, reviewed: overwrite, replaceSelected: true), isTrue);
    expect(store.preference('liveAlertEnabled'), isTrue);
    expect(store.preference('liveAlertRoomKeys'), ['douyu:23']);
  });

  test('follow replacement checks alert edits made after preview before pruning', () {
    final store = RoomStore.open(':memory:');
    addTearDown(store.close);
    final original = Room(RoomId('huya', '120'), name: '原房间', title: '');
    final incoming = Room(RoomId('douyu', '230'), name: '新房间', title: '');
    store.favorite(original, true);
    final plan = store.previewBackup(jsonEncode({
      'backupVersion': 4,
      'favorite': {'favoriteRooms': [incoming.toJson()]},
    }));
    final before = store.reviewTransfer(plan);
    final whole = store.reviewTransfer(plan, replacing: true);
    store.setPreferences({
      'liveAlertEnabled': true,
      'liveAlertRoomKeys': [original.id.key],
    });
    expect(() => store.merge(plan, replaceFollows: true), throwsA(isA<TransferChanged>()));
    expect(() => store.merge(plan, reviewed: before, replaceFollows: true),
        throwsA(isA<TransferChanged>()));
    expect(() => store.merge(plan, reviewed: whole, replaceSelected: true),
        throwsA(isA<TransferChanged>()));
    expect(store.favorites.single.id, original.id);
    expect(store.preference('liveAlertRoomKeys'), [original.id.key]);
    final reviewed = store.reviewTransfer(plan);
    expect(reviewed.alertImpact, (removed: 1, pauses: true));
    store.setPreference('detailedLines', true);
    store.merge(plan, reviewed: reviewed, replaceFollows: true);
    expect(store.favorites.single.id, incoming.id);
    expect(store.preference('liveAlertEnabled'), isFalse);
    expect(store.preference('liveAlertRoomKeys'), isEmpty);
  });

  group('Red broadcast identity in restores', () {
    const alice='aaaaaaaaaaaaaaaaaaaaaaaa', bob='bbbbbbbbbbbbbbbbbbbbbbbb';
    late RoomStore store;
    setUp(() { store=RoomStore.open(':memory:'); });
    tearDown(() { store.close(); });
    Room red(String number,String host,{String next=''})=>Room(
      RoomId('xiaohongshu',number),name:'同名主播',title:'',userId:host,
      broadcastId:next,redHostVerified:true,
    );
    TransferPlan backup(List<Room> rooms)=>store.previewBackup(jsonEncode({
      'backupVersion':4,
      'favorite':{'favoriteRooms':[for (final r in rooms) r.toJson()]},
      'settingsIncluded':true,
      'settings':{
        'liveAlertEnabled':true,'liveAlertRoomKeys':[rooms.first.id.key],
        'liveAlertTagIds':<String>[],'detailedLines':true,
      },
    }));

    test('history restores keep visits and room cards with the same presenter', () {
      final peer=RoomStore.open(':memory:');
      addTearDown(peer.close);
      final local=red('123',alice), other=red('123',bob), stable=red('456',bob);
      final start=DateTime.utc(2026,1,1);
      store.watched(local,start);
      peer.watched(other,start.add(const Duration(hours:1)));
      peer.watched(stable,start.add(const Duration(hours:2)));
      final plan=store.previewBackup(peer.exportProfile()).selecting({DataPart.history});
      expect(plan.visits,hasLength(2));
      final review=store.reviewTransfer(plan);
      expect(review.historyConflicts,1);
      expect(store.merge(plan,reviewed:review),isTrue);
      expect(store.visits(local.id).visits,1);
      expect(store.visits(local.id).last!.isAtSameMomentAs(start),isTrue);
      expect(store.recentVisits().last.room.userId,alice);
      expect(store.visits(stable.id).visits,1);
      expect(store.merge(plan),isFalse);
      final replace=store.reviewTransfer(plan,replacing:true);
      expect(()=>store.merge(plan,reviewed:replace,replaceSelected:true),
          throwsA(isA<TransferChanged>()));
      expect(store.recentVisits().last.room.userId,alice);
    });

    test('a changed conflict invalidates a journal-only preview before writes', () {
      final first=red('123',alice), second=red('456',bob);
      final at=DateTime.utc(2026,1,1);
      store.watched(first,at);
      store.watched(second,at);
      final plan=store.previewBackup(jsonEncode({
        'backupVersion':4,
        'favoriteRooms':[red('123',bob).toJson(),second.toJson()],
        'astraVisits':{'version':1,'items':[
          for (final room in [first,second])
            {'key':room.id.key,'at':at.millisecondsSinceEpoch+1000},
        ]},
      })).selecting({DataPart.history});
      expect(plan.favorites,isEmpty);
      expect(plan.history,isEmpty);
      final review=store.reviewTransfer(plan);
      expect(review.historyConflicts,1);
      store.clearHistory();
      store.watched(red('123',bob),at);
      store.watched(red('456',alice),at);
      final next=store.reviewTransfer(plan);
      expect(next.historyConflicts,1);
      expect(()=>store.merge(plan,reviewed:review),throwsA(isA<TransferChanged>()));
      expect(store.visits(first.id).visits,1);
      expect(store.merge(plan,reviewed:next),isTrue);
      expect(store.visits(first.id).visits,2);
      expect(store.visits(second.id).visits,1);
    });

    test('same number with a different presenter cannot inherit notifications', () {
      store.favorite(red('123',alice),true);
      final plan=backup([red('123',bob)]);
      final merge=store.reviewTransfer(plan);
      expect(merge.sameIdConflicts,1);
      expect(merge.hasAlertConflicts,isTrue);
      expect(()=>store.merge(plan,reviewed:merge,replaceFollows:true),
          throwsA(isA<TransferChanged>()));
      final replace=store.reviewTransfer(plan,replacing:true);
      expect(()=>store.merge(plan,reviewed:replace,replaceSelected:true),
          throwsA(isA<TransferChanged>()));
      expect(store.preference('detailedLines'),isNull);
      expect(store.merge(plan,reviewed:merge),isTrue);
      expect(store.preference('detailedLines'),isTrue);
      expect(store.preference('liveAlertEnabled'),isNull);
      expect(store.preference('liveAlertRoomKeys'),isNull);
      expect(store.favorites.single.userId,alice);
    });

    test('settings alone use the verified successor and recheck its owner', () {
      final original=red('123',alice,next:'456');
      store.favorite(original,true);
      final plan=backup([red('456',alice)]).selecting({DataPart.settings});
      expect(plan.favorites,isEmpty);
      final review=store.reviewTransfer(plan);
      expect(review.hasAlertConflicts,isFalse);
      store.favorite(original,false);
      store.favorite(red('456',bob),true);
      expect(()=>store.merge(plan,reviewed:review),throwsA(isA<TransferChanged>()));
      expect(store.preference('detailedLines'),isNull);
      final replace=store.reviewTransfer(plan,replacing:true);
      expect(replace.hasAlertConflicts,isTrue);
      expect(()=>store.merge(plan,reviewed:replace,replaceSelected:true),
          throwsA(isA<TransferChanged>()));
      store.favorite(red('456',bob),false);
      store.favorite(original,true);
      store.merge(plan,reviewed:store.reviewTransfer(plan));
      expect(store.preference('liveAlertRoomKeys'),[original.id.key]);
      expect(store.preference('liveAlertEnabled'),isTrue);
      expect(store.favorites.single.id,original.id);
    });

    test('device section choices retain presenter checks without sending unrelated cards', () async {
      final peer=RoomStore.open(':memory:');
      addTearDown(peer.close);
      final incoming=red('123',alice), local=red('123',bob);
      final at=DateTime.utc(2026,1,1);
      store.favorite(local,true);
      store.watched(local,at);
      peer.favorite(incoming,true);
      peer.favorite(red('987',bob),true);
      peer.setTags([incoming.id.key],'舞蹈',remove:false);
      peer.setPreference('liveAlertRoomKeys',[incoming.id.key]);
      peer.setPreference('liveAlertEnabled',true);
      peer.merge(peer.previewBackup(jsonEncode({
        'backupVersion':4,
        'astraVisits':{'version':1,'items':[
          {'key':incoming.id.key,'at':at.millisecondsSinceEpoch+1000},
        ]},
      })));
      final snapshot=peer.deviceSnapshot();
      const parts={DataPart.tags,DataPart.settings,DataPart.history};
      final sent=snapshot.select(parts).sanitizedForExport();
      final wire=jsonEncode(sent.data);
      expect(wire,isNot(contains('同名主播')));
      expect(wire,isNot(contains(alice)));
      expect(wire,isNot(contains(bob)));
      expect(wire,isNot(contains('xiaohongshu:987')));
      final received=DeviceData(jsonDecode(wire) as Json).sanitizedForImport();
      final conflicts=<DataPart,bool>{};
      for (final part in parts) {
        final selection=received.select({part});
        expect(selection.counts.keys,[part]);
        final plan=await store.readTransfer(selection.data);
        final check=store.reviewTransfer(plan);
        conflicts[part]=check.hasTagConflicts || check.hasAlertConflicts || check.historyConflicts>0;
        store.merge(plan,reviewed:check);
      }
      expect(conflicts,{for (final part in parts) part:true});
      expect(store.tagsFor(local.id),isEmpty);
      expect(store.preference('liveAlertRoomKeys'),isNull);
      expect(store.visits(local.id).visits,1);

      store.favorite(local,false);
      final original=red('456',alice,next:'123');
      store.favorite(original,true);
      final valid=await store.readTransfer(snapshot.select({DataPart.follows,...parts})
          .select({DataPart.tags,DataPart.settings}).data);
      final review=store.reviewTransfer(valid);
      expect(review.hasTagConflicts || review.hasAlertConflicts,isFalse);
      store.merge(valid,reviewed:review);
      expect(store.tagsFor(original.id),['舞蹈']);
      expect(store.preference('liveAlertRoomKeys'),[original.id.key]);
    });

    test('older peers cannot attach unowned room references to another presenter', () async {
      final local=red('123',bob);
      final now=DateTime.utc(2026,1,1);
      store.favorite(local,true);
      store.watched(local,now);
      final old=DeviceData({
        'backupVersion':4,'settingsIncluded':true,
        'settings':{'liveAlertEnabled':true,'liveAlertRoomKeys':[local.id.key],'detailedLines':true},
        'tags':{
          'tags':[{'id':'t','name':'dance'}],
          'roomTagsMap':{local.id.key:['t'],'douyu:77':['t']},
        },
        'astraVisits':{'version':1,'items':[
          {'key':local.id.key,'at':now.millisecondsSinceEpoch+1000},
        ]},
      });
      final affected={DataPart.settings,DataPart.tags,DataPart.history};
      expect(old.needsPresenterChecks,affected);
      final plan=await store.readTransfer(old.select(affected).data);
      final review=store.reviewTransfer(plan);
      expect(review.replacementConflicts,affected);
      store.merge(plan,reviewed:review);
      expect(store.tagsFor(local.id),isEmpty);
      expect(store.visits(local.id).visits,1);
      expect(store.preference('liveAlertRoomKeys'),isNull);
      expect(store.tagsFor(RoomId('douyu','77')),['dance']);
      expect(store.preference('detailedLines'),isTrue);
      // A complete history card stays in the same section as its own visits.
      final history=store.deviceSnapshot().select({DataPart.history});
      expect(history.needsPresenterChecks,isEmpty);

      final fresh=RoomStore.open(':memory:');
      addTearDown(fresh.close);
      final journal=await fresh.readTransfer(old.select({DataPart.history}).data);
      expect(fresh.merge(journal),isFalse);
      fresh.watched(local,now);
      expect(fresh.visits(local.id).visits,1);
      final unknown=red('456','');
      fresh.watched(unknown,now);
      final card=await store.readTransfer(fresh.deviceSnapshot().select({DataPart.history}).data);
      expect(store.merge(card),isTrue);
      expect(store.visits(unknown.id).visits,1);
    });

    test('contradictory cards still block tag replacement after both cards are deselected', () async {
      final one=red('123',alice), other=red('123',bob);
      final source=RoomStore.open(':memory:');
      addTearDown(source.close);
      source.favorite(one,true);
      source.watched(other,DateTime.utc(2026,1,1));
      source.setTags([one.id.key],'incoming',remove:false);
      store.setTags([one.id.key],'local',remove:false);
      final packet=source.deviceSnapshot().select({DataPart.history,DataPart.tags})
          .sanitizedForExport().sanitizedForImport().select({DataPart.tags});
      final plan=await store.readTransfer(packet.data);
      final preview=store.reviewTransfer(plan,replacing:true);
      expect(preview.hasTagConflicts,isTrue);
      expect(()=>store.merge(plan,reviewed:preview,replaceSelected:true),throwsA(isA<TransferChanged>()));
      store.merge(plan);
      expect(store.tagsFor(one.id),['local']);
    });

    test('conflicting rows survive de-duplication and section filtering', () {
      final plan=backup([red('123',alice),red('123',bob),red('123',alice)])
          .selecting({DataPart.settings});
      final review=store.reviewTransfer(plan);
      expect(review.hasAlertConflicts,isTrue);
      store.merge(plan,reviewed:review);
      expect(store.preference('detailedLines'),isTrue);
      expect(store.preference('liveAlertEnabled'),isNull);
      expect(store.favorites,isEmpty);
    });
  });

  test('invalid alert switch rejects its scope but keeps unrelated preferences', () {
    final store = RoomStore.open(':memory:');
    addTearDown(store.close);
    final plan = store.previewBackup(jsonEncode({
      'backupVersion': 4,
      'settingsIncluded': true,
      'settings': {
        'liveAlertEnabled': 'invalid',
        'liveAlertRoomKeys': ['douyu:23'],
        'detailedLines': true,
      },
    }));
    expect(plan.incomplete, contains(DataPart.settings));
    expect(plan.settings.keys.where(PortablePreferences.alertScopeKeys.contains), isEmpty);
    expect(store.merge(plan), isTrue);
    expect(store.preference('detailedLines'), isTrue);
    expect(store.preference('liveAlertRoomKeys'), isNull);
  });

  group('replay history transfers', () {
    late RoomStore source, target;
    final at=DateTime.utc(2026,1,2);
    Room video({bool archive=true,String author='91',int page=2})=>Room(
      RoomId('replay','bilibili:BV1ab411c7mD~p$page'),name:'作者',title:'分集 $page',
      userId:author,fromArchive:archive,status:Broadcast.replay,
      link:Uri.https('example.invalid','/media'),cover:Uri.https('example.invalid','/poster'),
    );
    setUp(() {
      source=RoomStore.open(':memory:');
      target=RoomStore.open(':memory:');
    });
    tearDown(() { source.close(); target.close(); });

    test('profile and device copies preserve archive origin without promoting uploads', () async {
      source.watched(video(),at);
      source.watched(video(page:3,archive:false),at.add(const Duration(minutes:1)));
      final file=source.exportProfile();
      expect(file,isNot(contains('example.invalid')));
      final packet=source.deviceSnapshot().select({DataPart.history});
      for (final plan in [
        target.previewBackup(file).selecting({DataPart.history}),
        await target.readTransfer(packet.data),
      ]) {
        final review=target.reviewTransfer(plan,replacing:true);
        expect(target.merge(plan,reviewed:review,replaceSelected:true),isTrue);
        final cards=target.history;
        expect(cards.map((r)=>r.id),[video(page:3).id,video().id]);
        expect(cards.map((r)=>[r.fromArchive,r.status,r.userId]),[
          [false,Broadcast.replay,'91'],[true,Broadcast.replay,'91'],
        ]);
        expect(target.visits(video().id).visits,1);
      }
    });

    test('visits change display order but never redate an older programme on later transfers', () async {
      final original=video(archive:false);
      final next=video(page:3);
      final last=at.add(const Duration(minutes:3));
      target.watched(original,at);
      target.watched(next,at.add(const Duration(minutes:2)));
      final log=target.previewBackup(jsonEncode({
        'backupVersion':4,
        'astraVisits':{'version':1,'items':[{'key':original.id.key,'at':last.millisecondsSinceEpoch}]},
      }));
      expect(target.merge(log),isTrue);
      expect(target.recentVisits().first.room.id,original.id);
      expect(target.recentVisits().first.seen,last.toLocal());
      expect(target.merge(log),isFalse);
      final updated=at.add(const Duration(minutes:1));
      source.watched(video(),updated);
      final correct=source.exportProfile();
      final portable=target.exportProfile();
      final packet=target.deviceSnapshot().select({DataPart.history});
      for (final copy in [
        source.previewBackup(portable).selecting({DataPart.history}),
        await source.readTransfer(packet.data),
      ]) {
        expect(copy.historyDates[original.id.key],at.millisecondsSinceEpoch);
        final peer=RoomStore.open(':memory:');
        try {
          peer.merge(copy);
          peer.merge(peer.previewBackup(correct));
          expect(peer.history.first.fromArchive,isTrue);
          expect(peer.recentVisits().first.seen,last.toLocal());
          expect(peer.visits(original.id).visits,3);
          expect(peer.merge(copy),isFalse);
        } finally {
          peer.close();
        }
      }
      target.merge(target.previewBackup(correct));
      expect(target.history.first.fromArchive,isTrue);
      expect(target.recentVisits().first.seen,last.toLocal());
    });

    test('only a newer dated replay with the same author can change archive context', () {
      target.watched(video(archive:false),at.subtract(const Duration(minutes:1)));
      TransferPlan incoming(Room room,DateTime time) {
        source.watched(room,time);
        return target.previewBackup(source.exportProfile()).selecting({DataPart.history});
      }
      final archive=incoming(video(),at);
      expect(target.merge(archive),isTrue);
      expect(target.history.single.fromArchive,isTrue);
      expect(target.merge(archive),isFalse);
      final newer=at.add(const Duration(minutes:2));
      final other=incoming(video(archive:false,author:'42'),newer);
      expect(target.reviewTransfer(other).historyConflicts,1);
      expect(target.merge(other),isFalse);
      expect(target.history.single.fromArchive,isTrue);
      // A legacy "recording" flag alone does not identify uploads vs archives.
      for (final recorded in [false,true]) {
        final legacy=target.previewBackup(jsonEncode({'historyRooms':[{
          'platform':'replay','roomId':video().id.value,if (recorded) 'isRecord':true,
          'lastWatchedAt':at.millisecondsSinceEpoch+(recorded?2:1),
        }]}));
        expect(target.merge(legacy),isTrue);
        expect(target.history.single.fromArchive,isTrue);
      }
      final duplicate=target.previewBackup(jsonEncode({
        'backupVersion':4,
        'historyRooms':[
          {...video().toJson(),'fromArchive':false,'lastWatchedAt':at.millisecondsSinceEpoch+3},
          {...video(archive:false).toJson(),'lastWatchedAt':at.millisecondsSinceEpoch+4},
        ],
      }));
      expect(target.merge(duplicate),isTrue);
      expect(target.history.single.fromArchive,isTrue);
      expect(target.merge(incoming(video(archive:false),newer)),isTrue);
      expect(target.history.single.fromArchive,isFalse);
      target.merge(archive);
      expect(target.history.single.fromArchive,isFalse);
    });
  });

  test('Neon dates do not mint visits and overlapping links need an explicit union', () {
    final store=RoomStore.open(':memory:');
    addTearDown(store.close);
    Room item(String id)=>Room(RoomId('douyu',id),name:'房间 '+id,title:'');
    final a=item('12'),b=item('13'),c=item('14'),d=item('15');
    store.connectRooms(RelatedChange.preview(store,b,c));
    final plan=store.previewBackup(jsonEncode({
      'history':{'historyRooms':[{...a.toJson(),'lastWatchedAt':1735776000000}]},
      'roomAssociations':{'version':1,'items':[
        {'id':'left','rooms':[a.toJson(),b.toJson()]},
        {'id':'right','rooms':[c.toJson(),d.toJson()]},
      ]},
    }));
    final before=store.reviewTransfer(plan);
    expect(before.associations.single.count,4);
    store.merge(plan,reviewed:before);
    expect(store.related(b.id).single.id,c.id);
    expect(store.visits(a.id).visits,0);
    expect(store.recentVisits().single.seen?.millisecondsSinceEpoch,1735776000000);
    store.merge(plan,reviewed:store.reviewTransfer(plan),joinGroups:{0});
    expect(store.related(d.id).map((r)=>r.id),[b.id,c.id,a.id]);
    expect(store.previewBackup(store.exportProfile()).historyDates[a.id.key],1735776000000);
  });
}
