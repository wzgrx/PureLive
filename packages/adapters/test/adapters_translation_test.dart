import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_adapters/local_exchange.dart';
import 'package:astra_adapters/playlist_relay.dart';
import 'package:astra_adapters/recordings.dart' show DiskArchive, LiveFragment, matchesRecordedText, pipeLiveFlv, recordingMovieDurationUs;
import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';

// Keep provider URI checks in the relay. Only the final socket connection
// is mapped to the loopback fixture, including unexpected destinations.
final class _EdgeClient implements HttpClient {
  _EdgeClient(this.client, this.port);
  final HttpClient client;
  final int port;
  @override
  Future<HttpClientRequest> getUrl(Uri url) =>
      client.getUrl(Uri.http('127.0.0.1:$port', '/${url.host}${url.path}'));
  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isSetter) return null;
    return super.noSuchMethod(invocation);
  }
}

final class _InMemorySecretBox implements SecretBoxStore {
  final Map<String, String> _secrets = {};

  @override
  Future<Uint8List> seal(String purpose, String value) async {
    _secrets[purpose] = value;
    return Uint8List.fromList(utf8.encode('sealed::$purpose::$value'));
  }

  @override
  Future<String> open(String purpose, Uint8List envelope) async {
    final decoded = utf8.decode(envelope);
    final prefix = 'sealed::$purpose::';
    if (!decoded.startsWith(prefix)) {
      throw const FormatException('invalid envelope');
    }
    return decoded.substring(prefix.length);
  }
}

final class _MockResourcePermit implements SubtitleResourcePermit {
  _MockResourcePermit(this._onPreempt, this._onRelease);

  final void Function(String reason) _onPreempt;
  final void Function() _onRelease;
  bool _active = true;

  @override
  bool get isActive => _active;

  void preempt(String reason) {
    if (!_active) return;
    _active = false;
    _onPreempt(reason);
  }

  @override
  void release() {
    if (!_active) return;
    _active = false;
    _onRelease();
  }
}

final class _MockResourceGate implements SubtitleResourceGate {
  bool _recordingActive = false;
  _MockResourcePermit? _currentPermit;

  @override
  bool get hasActiveRecording => _recordingActive;

  void startLiveRecording(String recordingId) {
    _recordingActive = true;
    final current = _currentPermit;
    _currentPermit = null;
    current?.preempt('recording_preempted:$recordingId');
  }

  void finishLiveRecording() {
    _recordingActive = false;
  }

  @override
  SubtitleResourcePermit? acquirePostProcess({
    required String jobId,
    required void Function(String reason) onPreempt,
  }) {
    if (_recordingActive) return null;
    late final _MockResourcePermit permit;
    permit = _MockResourcePermit(onPreempt, () {
      if (identical(_currentPermit, permit)) _currentPermit = null;
    });
    _currentPermit = permit;
    return permit;
  }
}

void main() {
  group(
    'SealedTranslationSecretStore & centralized diagnostic redaction (P1-54)',
    () {
      test('stores credentials strictly in device_secrets and redacts with preserved prefixes before truncation', () async {
        final store = RoomStore.open(':memory:');
        addTearDown(store.close);
        final vault = SealedStore(store, _InMemorySecretBox());
        final secrets = SealedTranslationSecretStore(vault);

        await secrets.writeApiKey('openai', 'sk-proj-test1234567890abcd');
        await secrets.writeCustomEndpoint(
          'openai',
          'https://relay.example.com/v1',
        );
        await secrets.writeCompanionCredentials(
          host: 'https://192.168.1.42:8443',
          token: 'comp-token-xyz987654',
          tlsFingerprint: 'sha256:abcdef0123456789',
        );

        expect(
          await secrets.readApiKey('openai'),
          'sk-proj-test1234567890abcd',
        );
        expect(secrets.maskSecret('sk-proj-test1234567890abcd'), 'sk-••••abcd');

        // P1-54: must preserve `Bearer ` and `tls_fingerprint=` (NEVER literal `$1`),
        // AND must redact BEFORE truncation!
        const rawLog =
            'Authorization: Bearer secret-jwt-token '
            'key=sk-proj-test1234567890abcd '
            'tls_fingerprint=sha256:abcdef0123456789 '
            'url=https://user:pass123@relay.example/v1';
        final redacted = secrets.redactDiagnostics(
          rawLog,
          extraSecrets: const ['comp-token-xyz987654'],
        );
        expect(redacted, contains('Authorization: [REDACTED]'));
        expect(redacted, isNot(contains(r'$1')));
        expect(redacted, isNot(contains('secret-jwt-token')));
        expect(redacted, isNot(contains('sk-proj-test1234567890abcd')));
        expect(redacted, isNot(contains('sha256:abcdef0123456789')));
        expect(redacted, isNot(contains('pass123')));
        expect(redacted, contains('https://[REDACTED]@relay.example/v1'));

        // Truncation AFTER redaction never leaks a prefix of a secret
        final truncated = store.redactDiagnosticText(
          'Bearer superSecretTokenValue1234567890',
          maxLength: 20,
        );
        expect(truncated, isNot(contains('superSecret')));
        expect(truncated, startsWith('Bearer [REDACTED]'));
      });
    },
  );

  group('7-Class Bidirectional Isolation (P0-5) & Legacy Flat Object Backup (P1-53)', () {
    test('a local archive captures account slots before compression starts', () async {
      final store = RoomStore.open(':memory:');
      addTearDown(store.close);
      final vault = SealedStore(store, _InMemorySecretBox());
      final backups = DavBackups(DavProfiles(store, vault));
      addTearDown(backups.dispose);
      final first = SignInSite.supported.first.id, later = SignInSite.supported.last.id;
      await vault.put('account/1/$first', 'fixture A');
      store.favorite(Room(RoomId('douyu', '777'), name: 'A', title: ''), true);
      const phrase = 'offline fixture for archive tests';
      final lock = await BackupLock.create(phrase);
      addTearDown(lock.dispose);
      final pending = backups.localArchive(lock, includeSettings: true, includeTv: false);
      // Account B did not exist when the user started the backup.
      await vault.put('account/1/$later', 'fixture B');
      final opened = await BackupLock.open(await pending, phrase);
      expect(opened.sites.map((site) => site.id), [first]);
      final text = utf8.decode(WebTransport.unpack(opened.profile));
      expect(store.previewBackup(text).favorites.single.id.key, 'douyu:777');
      expect(text, isNot(contains('fixture')));
    });

    test('recursively strips secrets & blocked translation items inside nested Lists and non-translation maps in both directions (P0-5)', () {
      final hostileNested = <String, Object?>{
        'backupVersion': 4,
        'settingsIncluded': true,
        'sensitiveDataIncluded': true,
        'danmaku': {
          'shieldList': [
            '正常屏蔽词',
            'Bearer leaked-list-token-xyz',
            'sk-leaked-in-list-99999999999',
            '/local/model/zipformer.onnx',
            '/tmp/cache.jsonl',
            '/tmp/out.partial',
          ],
          'nestedListOfMaps': [
            {
              'ok': 'keep-me',
              'translationApiKey': 'sk-nested-map-in-list-123456',
              'translationCompanionToken': 'nested-comp-tok',
            },
          ],
        },
        'translation': {
          'translationTargetLanguage': 'zh-CN',
          'translationApiKey': 'sk-top-translation-secret',
          'arbitraryUnknownKey': 'must-be-dropped-by-typed-allowlist',
          'translationGlossary': {
            'revision': 2,
            'entries': [
              {
                'id': 'ok1',
                'sourceTerm': '草',
                'targetTerm': '哈哈',
                'sourceLanguage': 'ja',
                'targetLanguage': 'zh-CN',
                'scope': 'global',
              },
              {
                'id': 'bad1',
                'sourceTerm': 'sk-evil-glossary-term123456',
                'targetTerm': 'https://evil.host/leak',
                'sourceLanguage': 'en',
                'targetLanguage': 'zh-CN',
                'scope': 'global',
              },
            ],
          },
        },
      };

      final rawDevice = DeviceData(hostileNested);
      for (final clean in [
        rawDevice.sanitizedForExport(includeSensitiveBackup: true),
        rawDevice.sanitizedForImport(),
      ]) {
        final encoded = jsonEncode(clean.data);
        expect(encoded, isNot(contains('leaked-list-token')));
        expect(encoded, isNot(contains('sk-leaked-in-list')));
        expect(encoded, isNot(contains('zipformer.onnx')));
        expect(encoded, isNot(contains('cache.jsonl')));
        expect(encoded, isNot(contains('out.partial')));
        expect(encoded, isNot(contains('sk-nested-map-in-list')));
        expect(encoded, isNot(contains('nested-comp-tok')));
        expect(encoded, isNot(contains('sk-top-translation-secret')));
        expect(encoded, isNot(contains('arbitraryUnknownKey')));
        expect(encoded, isNot(contains('must-be-dropped-by-typed-allowlist')));
        expect(encoded, isNot(contains('sk-evil-glossary-term')));
        expect(encoded, contains('正常屏蔽词'));
        expect(encoded, contains('keep-me'));
        expect(encoded, contains('哈哈'));
      }
    });

    test('preserves legacy v3/v4 flat top-level object preferences including glossary and anchors while stripping blocked keys (P1-53)', () {
      final store = RoomStore.open(':memory:');
      addTearDown(store.close);

      final legacyFlatBackup = jsonEncode({
        'backupVersion': 3,
        'settingsIncluded': true,
        'themeColorSwitch': 'FF2196F3',
        'detailedLines': true,
        // Flat top-level object preferences (NOT inside a `settings` section!)
        'autoSwitchFallback': {'mode': 'stop'},
        'translationTargetLanguage': 'ja',
        'translationGlossary': {
          'revision': 5,
          'entries': [
            {
              'id': 'flat-1',
              'sourceTerm': 'GG',
              'targetTerm': '好局',
              'sourceLanguage': 'en',
              'targetLanguage': 'ja',
              'scope': 'global',
            },
          ],
        },
        'translationCaptionAnchors': {
          'phonePortrait': {'x': 0.5, 'y': 0.8},
        },
        // Blocked flat keys that MUST still be stripped
        'translationApiKey': 'sk-flat-blocked-1234567890',
        'translationOfflineModelPaths': {'asr': '/data/model.onnx'},
        'favorite': {
          'favoriteRooms': [
            {
              'platform': 'douyu',
              'roomId': '8888',
              'nick': 'OldHost',
              'title': 'OldLive',
            },
          ],
        },
      });

      final plan = store.previewBackup(legacyFlatBackup);
      expect(plan.settings['autoSwitchFallback'], {'mode': 'stop'});
      expect(plan.settings['translationTargetLanguage'], 'ja');
      expect(plan.settings['translationGlossary'], isA<Json>());
      expect(plan.settings['translationCaptionAnchors'], isA<Json>());
      expect(plan.settings.containsKey('translationApiKey'), isFalse);
      expect(
        plan.settings.containsKey('translationOfflineModelPaths'),
        isFalse,
      );

      expect(store.merge(plan), isTrue);
      expect(store.preference('autoSwitchFallback'), {'mode': 'stop'});
      expect(store.preference('themeColorSwitch'), 'FF2E6FE0');
      final loaded = TranslationPreferences.fromLibrary(store);
      expect(loaded.targetLanguage, 'ja');
      expect(loaded.glossary.single.targetTerm, '好局');
      expect(loaded.captionAnchors['phonePortrait']?.anchorY, 0.8);
    });
  });

  group('Recording Bilingual .srt Atomic Writer, Preemption & Checkpoints (P0-6, P1-47..50, P2-12)', () {
    test('movie duration skips payloads and rejects missing or fragment clocks', () async {
      final dir = await Directory.systemTemp.createTemp('astra-clock-');
      addTearDown(() => dir.delete(recursive: true));
      final input = File('${dir.path}/clip.mp4');
      List<int> box(String type, List<int> data) => [
        ...(ByteData(4)..setUint32(0, 8 + data.length)).buffer.asUint8List(),
        ...ascii.encode(type), ...data,
      ];
      Future<int?> readClock({bool wide = false, bool fragment = false, int scale = 1000}) async {
        final header = ByteData(wide ? 112 : 100);
        header.setUint8(0, wide ? 1 : 0);
        header.setUint32(wide ? 20 : 12, scale);
        if (wide) {
          header.setUint64(24, 5400000000);
        } else {
          header.setUint32(16, 123456);
        }
        await input.writeAsBytes([
          ...box('ftyp', ascii.encode('isom0000')),
          ...box('mdat', List.filled(256, 9)),
          ...box('moov', [
            ...box('mvhd', header.buffer.asUint8List()),
            if (fragment) ...box('mvex', const []),
          ]),
        ]);
        return recordingMovieDurationUs(input);
      }
      expect(await readClock(), 123456000);
      expect(await readClock(wide: true, scale: 90000), 60000000000);
      expect(await recordingMovieDurationUs(input, cancelled: () => true), isNull);
      expect(await readClock(scale: 0), isNull);
      expect(await readClock(fragment: true), isNull);
      await input.writeAsBytes([0, 0, 1, 10, ...ascii.encode('moov')]);
      expect(await recordingMovieDurationUs(input), isNull);
    });

    test('live FLV converts Annex B HEVC and emits dependent frames without waiting for another key', () async {
      // Three locally encoded 96x64 solid frames, 2 fps, no B-frames.
      final bytes = base64Decode(
        'AAAAAUABDAH//wFgAAADAJAAAAMAAAMAHroCQAAAAAFCAQEBYAAAAwCQAAADAAADAB6gMIEFlukpMLwFoCAAAAMAIAAA'
        'AwBBAAAAAUQBwHPBiQAAASgBrdEyxaf/9/34jo5f6hZ/vRLEeZgAAAABAgHQCXiOk6C8GrAAAAABAgHQEf4jJMCgvBqw',
      );
      List<int> tag(int stamp, int frame, int packet, int start, int end) => [
        9, 0, 0, 5 + end - start, 0, stamp >> 8, stamp & 255, 0, 0, 0, 0,
        frame, packet, 0, 0, 0, ...bytes.sublist(start, end),
        0, 0, 0, 16 + end - start,
      ];
      final data = Uint8List.fromList([
        ...ascii.encode('FLV'), 1, 1, 0, 0, 0, 9, 0, 0, 0, 0,
        ...tag(0, 28, 0, 0, 82),
        ...tag(0, 28, 1, 82, 107),
        ...tag(500, 44, 1, 107, 122),
        ...tag(1000, 44, 1, 122, 138),
      ]);
      final inbox = ReceivePort();
      final worker = await Isolate.spawn(pipeLiveFlv, inbox.sendPort);
      final events = StreamIterator(inbox);
      try {
        expect(await events.moveNext(), isTrue);
        final port = events.current as SendPort;
        final fragments = <LiveFragment>[];
        for (final chunk in [data.sublist(0, 42), data.sublist(42)]) {
          port.send(TransferableTypedData.fromList([chunk]));
          expect(await events.moveNext(), isTrue);
          fragments.addAll(events.current as List<LiveFragment>);
        }
        expect(fragments.map((part) => part.durationMs), [500, 500]);
        final init = fragments.first.init!.materialize().asUint8List();
        expect(latin1.decode(init), contains('hvcC'));
        expect(fragments.last.init, isNull);
        final frame = fragments.last.data.materialize().asUint8List();
        expect(frame.sublist(frame.length - 15), [0, 0, 0, 11, ...bytes.sublist(111, 122)]);
      } finally {
        worker.kill(priority: Isolate.immediate);
        inbox.close();
        await events.cancel();
      }
    });

    List<int> textMovie() {
      const base = 20000;
      List<int> tag(int type, int stamp, List<int> data) => [
        type, 0, 0, data.length, 0, stamp >> 8, stamp & 255, 0, 0, 0, 0,
        ...data, 0, 0, 0, 11 + data.length,
      ];
      List<int> text(int t, String value) => tag(18, t, [
        2, 0, 10, ...ascii.encode('onTextData'), 3, 0, 4, ...ascii.encode('text'),
        2, 0, utf8.encode(value).length, ...utf8.encode(value), 0, 0, 9,
      ]);
      return [
        ...ascii.encode('FLV'), 1, 4, 0, 0, 0, 9, 0, 0, 0, 0,
        ...tag(8, base, [0xaf, 0, 0x12, 0x10]),
        ...tag(8, base, [0xaf, 1, 1, 2, 3]),
        ...text(base + 10, '原文'),
        ...text(base + 40, ''),
        ...tag(8, base + 46, [0xaf, 1, 1, 2, 3]),
      ];
    }

    test('local FLV text follows the movie origin and only owned logs retire', () async {
      final dir = await Directory.systemTemp.createTemp('astra-text-');
      addTearDown(() => dir.delete(recursive: true));
      final archive = DiskArchive(dir, packager: (_, _) async => throw const FormatException());
      final bytes = textMovie();
      for (final key in ['1710000000000001', '1710000000000002']) {
        final path = '${dir.path}/$key';
        await File('$path.flv').writeAsBytes(bytes);
        final log = File('$path.captions.jsonl');
        final manifest = File('$path.timeline.json');
        final owned = key.endsWith('1');
        if (!owned) await log.writeAsString('user data');
        final movie = await archive.remux(await archive.info('$key.flv'));
        if (owned) {
          final row = jsonDecode(await manifest.readAsString()) as Map<String, dynamic>;
          expect(await matchesRecordedText(File('$path.mp4'), log, row), isTrue);
          final cue = jsonDecode(await log.readAsString()) as Map<String, dynamic>;
          expect(cue['attemptId'], row['attemptId']);
          expect(cue['startUs'], 10000);
          expect(cue['endUs'], 40000);
          expect(cue['sourceText'], '原文');
        }
        await archive.remove(movie);
        expect(await manifest.exists(), isFalse);
        expect(await log.exists(), !owned);
        if (!owned) expect(await log.readAsString(), 'user data');
      }
    });

    Future<Directory> archiveRoot() async {
      final tmp = await Directory.systemTemp.createTemp('astra-flv-restart-');
      addTearDown(() => tmp.delete(recursive: true));
      return Directory(await tmp.resolveSymbolicLinks());
    }

    test('resume caption publication before and after MP4 and log renames', () async {
      final root = await archiveRoot();
      final dir = await Directory('${root.path}/a/b/c/d').create(recursive: true);
      for (var step = 0; step < 5; step++) {
        final key = '171000000000000$step';
        final base = '${dir.path}/$key';
        await File('$base.flv').writeAsBytes(textMovie());
        final first = DiskArchive(dir);
        await first.remux(await first.info('$key.flv'));
        final receipt = File('${dir.path}/.paired-$key.mp4.json');
        final row = jsonDecode(await receipt.readAsString()) as Map<String, dynamic>;
        expect(row['text'], isA<Map>());
        final staged = '${dir.path}/${row['staged']}';
        final video = File('$base.mp4');
        final log = File('$base.captions.jsonl');
        final manifest = File('$base.timeline.json');
        await manifest.delete();
        if (step != 2) await log.rename('$staged.captions');
        if (step == 0) await video.rename(staged);
        if (step == 3) await log.writeAsString('user text');
        if (step == 4) {
          final pending = File('$staged.captions');
          final bytes = await pending.readAsBytes();
          bytes[0] ^= 1;
          await pending.writeAsBytes(bytes);
        }
        final next = DiskArchive(dir);
        if (step == 0) await next.remux(await next.info('$key.flv'));
        await next.list();
        if (step < 3) {
          final meta = jsonDecode(await manifest.readAsString()) as Map<String, dynamic>;
          expect(await matchesRecordedText(video, log, meta), isTrue);
          expect(await File('$staged.captions').exists(), isFalse);
        } else {
          expect(await manifest.exists(), isFalse);
          expect(await File('$staged.captions').exists(), isTrue);
          if (step == 3) expect(await log.readAsString(), 'user text');
          if (step == 4) expect(await log.exists(), isFalse);
        }
      }
    });

    test('split FLV restores only the checkpoint prefix and preserves the raw tail', () async {
      final root = await archiveRoot();
      final dir = await Directory('${root.path}/huya/anchor/2026-12-20/20-00-00-000004')
          .create(recursive: true);
      const key = '1710000000000009';
      const id = '$key.flv.part';
      await File('${dir.path}/$key.json').writeAsString(jsonEncode({
        'archive': 'astra-1', 'id': key, 'key': 'huya:1', 'host': 'anchor',
      }));
      final bytes = textMovie();
      final n = bytes.length, cut = bytes.length ~/ 2;
      const tail = [18, 0, 0, 4];
      final raw = File('${dir.path}/$id');
      final chunk = File('${raw.path}.chunk-$cut');
      await raw.writeAsBytes(bytes.sublist(0, cut));
      await chunk.writeAsBytes([...bytes.skip(cut), ...tail]);
      final parts = dir.uri.pathSegments.where((p) => p.isNotEmpty).toList();
      final sample = sha256.convert([
        ...utf8.encode(jsonEncode([id, parts.sublist(parts.length - 4), n, cut, n - cut])),
        ...bytes,
      ]);
      await File('${root.path}/.capture-$id.1.json').writeAsString(jsonEncode({
        'format': 'astra-capture-1', 'file': id, 'revision': 1, 'length': n,
        'head': cut, 'tail': n - cut, 'sample': sample.toString(),
      }));
      final archive = DiskArchive(root);
      final item = (await archive.list()).single;
      expect(item.recoveryBytes, n);
      final movie = await archive.remux(item);
      expect(movie.recovered, isTrue);
      expect(await raw.readAsBytes(), [...bytes, ...tail]);
      expect(await chunk.exists(), isFalse);
      final text = await File('${dir.path}/$key.captions.jsonl').readAsString();
      final cue = jsonDecode(text) as Map<String, dynamic>;
      expect(cue['startUs'], 10000);
      expect(cue['endUs'], 40000);
      expect(cue['sourceText'], '原文');
    });

    test('local-only export never starts audio processing on a missing log', () async {
      final dir = await Directory.systemTemp.createTemp('astra-log-only-');
      addTearDown(() => dir.delete(recursive: true));
      final media = await File('${dir.path}/clip.mp4').writeAsBytes([1, 2, 3]);
      var invoked = false;
      final result = await RecordingSubtitleExporter().export(
        jobId: 'log', recordingId: 'clip.mp4', directory: dir, baseName: 'clip',
        mediaFile: media, logOnly: true, variants: const {SubtitleExportVariant.sourceOnly},
        postProcessor: ({
          required mediaFile, required resumeFrom, required isInterrupted,
          required registerCancel, required onCheckpoint,
        }) async {
          invoked = true;
          return const <RecordingSubtitleCue>[];
        },
      );
      expect(invoked, isFalse);
      expect(result.phase, RecordingSubtitlePhase.failed);
      expect(result.fastModeFallbackReason, 'local_log_only');
    });

    test('a partial retry reuses the final cues and writes only the missing format', () async {
      final dir = await Directory.systemTemp.createTemp('astra-srt-retry-');
      addTearDown(() => dir.delete(recursive: true));
      final input = await File('${dir.path}/source.mp4').writeAsBytes([1, 2, 3]);
      final exporter = RecordingSubtitleExporter();
      var runs = 0;
      final writes = <SubtitleExportVariant>[];
      Future<RecordingSubtitleJobState> attempt(String id) => exporter.export(
        jobId: id, recordingId: 'source', directory: dir, baseName: 'source',
        mediaFile: input, engineId: 'example-v1', sourceLanguage: 'ja',
        variants: const {SubtitleExportVariant.sourceOnly, SubtitleExportVariant.bilingual},
        beforeCommitHook: (partial, variant) async {
          writes.add(variant);
          if (id == 'first' && variant == SubtitleExportVariant.bilingual) {
            throw const FileSystemException('simulated write error');
          }
        },
        postProcessor: ({
          required mediaFile, required resumeFrom, required isInterrupted,
          required registerCancel, required onCheckpoint,
        }) async {
          runs++;
          return const [
            RecordingSubtitleCue(startUs: RecordTimeUs(0), endUs: RecordTimeUs(1200000),
              sourceText: 'こんにちは', translatedText: '你好'),
          ];
        },
      );
      final partial = await attempt('first');
      expect(partial.phase, RecordingSubtitlePhase.partialCompleted);
      final saved = (await exporter.loadCheckpointEnvelope(dir, 'source'))!;
      expect(saved.readyForExport, isTrue);
      expect(saved.checkpoint.completedCues.single['sourceText'], 'こんにちは');
      expect(saved.matches(recordingId: 'source', mediaSizeBytes: saved.mediaSizeBytes,
        mediaModifiedMs: saved.mediaModifiedMs, sourceLanguage: 'ja', targetLanguage: 'zh-CN',
        engineId: 'example-v2', variants: const {SubtitleExportVariant.sourceOnly,
          SubtitleExportVariant.bilingual}), isFalse);
      writes.clear();
      final complete = await attempt('retry');
      expect(complete.phase, RecordingSubtitlePhase.completed);
      expect(complete.fileResults.where((f) => f.succeeded), hasLength(2));
      expect(runs, 1);
      expect(writes, [SubtitleExportVariant.bilingual]);
      expect(await exporter.loadCheckpoint(dir, 'source'), isNull);
    });

    for (final replaceInput in [false, true]) {
      test('stop before subtitle rename when ${replaceInput ? "input changes" : "user cancels"}', () async {
        final dir = await Directory.systemTemp.createTemp('astra-srt-stop-');
        addTearDown(() => dir.delete(recursive: true));
        final input = await File('${dir.path}/film.mp4').writeAsBytes([1, 2, 3]);
        final output = await File('${dir.path}/film.original.srt').writeAsString('previous');
        var cancelled = false;
        final result = await RecordingSubtitleExporter().export(
          jobId: 'stop', recordingId: 'film', directory: dir, baseName: 'film',
          mediaFile: input, variants: const {SubtitleExportVariant.sourceOnly},
          isCancelled: () => cancelled,
          beforeCommitHook: (_, variant) async {
            if (replaceInput) {
              await input.writeAsBytes([4, 5]);
            } else {
              cancelled = true;
            }
          },
          postProcessor: ({
            required mediaFile, required resumeFrom, required isInterrupted,
            required registerCancel, required onCheckpoint,
          }) async => const [
            RecordingSubtitleCue(startUs: RecordTimeUs(0), endUs: RecordTimeUs(1000000),
                sourceText: 'new'),
          ],
        );
        expect(result.phase, replaceInput ? RecordingSubtitlePhase.failed : RecordingSubtitlePhase.cancelled);
        expect(await output.readAsString(), 'previous');
        expect(dir.listSync().where((f) => f.path.endsWith('.partial')), isEmpty);
      });
    }

    test('aborts atomic rename if live recording preempts during beforeCommitHook, deletes .partial, and preserves already-committed variants (P0-6)', () async {
      final dir = await Directory.systemTemp.createTemp('purelive-srt-p06-');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final mediaFile = File('${dir.path}${Platform.pathSeparator}rec006.mp4');
      await mediaFile.writeAsBytes([1, 2, 3, 4, 5, 6]);

      final gate = _MockResourceGate();
      final exporter = RecordingSubtitleExporter(resourceGate: gate);

      final result = await exporter.export(
        jobId: 'job-p06',
        recordingId: 'rec006',
        directory: dir,
        baseName: 'rec006',
        mediaFile: mediaFile,
        variants: const {
          SubtitleExportVariant.sourceOnly,
          SubtitleExportVariant.bilingual,
        },
        beforeCommitHook: (partial, variant) async {
          if (variant == SubtitleExportVariant.bilingual) {
            // Live recording starts AFTER write/flush and IMMEDIATELY before rename!
            gate.startLiveRecording('live-rec-urgent');
          }
        },
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async {
              const cue = RecordingSubtitleCue(
                startUs: RecordTimeUs(1000000),
                endUs: RecordTimeUs(3000000),
                sourceText: 'Hello',
                translatedText: '你好',
              );
              await onCheckpoint(
                const RecordingSubtitleCheckpoint(
                  recordingId: 'rec006',
                  completedUpToUs: RecordTimeUs(5000000),
                  completedCueCount: 1,
                ),
                0.8,
                completedCues: const [cue],
              );
              return const [cue];
            },
      );

      // Must report preempted (NOT completed!), keep sourceOnly result, abort bilingual rename,
      // delete bilingual .partial, and keep checkpoint intact!
      expect(result.phase, RecordingSubtitlePhase.preempted);
      expect(result.sourceMediaIntact, isTrue);
      expect(result.fileResults.length, 1);
      expect(
        result.fileResults.single.variant,
        SubtitleExportVariant.sourceOnly,
      );
      expect(result.fileResults.single.succeeded, isTrue);
      expect(await File(result.fileResults.single.outputPath).exists(), isTrue);

      final bilingualPath = RecordingSrtWriter.outputPathFor(
        directory: dir,
        baseName: 'rec006',
        variant: SubtitleExportVariant.bilingual,
      );
      expect(await File(bilingualPath).exists(), isFalse);
      final partials = await dir
          .list()
          .where((e) => e.path.endsWith('.partial'))
          .toList();
      expect(partials, isEmpty);
      expect(await exporter.loadCheckpoint(dir, 'rec006'), isNotNull);
    });

    test('binds checkpoint to recording/media/language, persists completed cues, rejects mismatched checkpoint, and rejects <1ms SRT cue (P1-48, P1-49, P2-12)', () async {
      final dir = await Directory.systemTemp.createTemp('purelive-srt-cp-');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final mediaFile = File('${dir.path}${Platform.pathSeparator}rec007.mp4');
      await mediaFile.writeAsBytes([10, 20, 30, 40]);
      final stat = await mediaFile.stat();

      final exporter = RecordingSubtitleExporter();
      const savedCue = RecordingSubtitleCue(
        startUs: RecordTimeUs(1000000),
        endUs: RecordTimeUs(2500000),
        sourceText: 'Earlier segment',
        translatedText: '前面片段',
      );
      await exporter.saveCheckpointEnvelope(
        dir,
        'rec007',
        RecordingSubtitleCheckpointEnvelope(
          checkpoint: RecordingSubtitleCheckpoint(
            recordingId: 'rec007',
            completedUpToUs: const RecordTimeUs(2500000),
            completedCueCount: 1,
            engineId: 'openai',
            sourceLanguage: 'en',
            targetLanguage: 'zh-CN',
            mediaRevision:
                '${stat.size}:${stat.modified.millisecondsSinceEpoch}',
            completedCues: [savedCue.toJson()],
          ),
          mediaSizeBytes: stat.size,
          mediaModifiedMs: stat.modified.millisecondsSinceEpoch,
          sourceLanguage: 'en',
          targetLanguage: 'zh-CN',
          variants: const ['bilingual'],
          completedCues: const [savedCue],
        ),
      );

      // 1. Mismatched target language ('ja' != 'zh-CN') MUST reject checkpoint!
      RecordingSubtitleCheckpoint? mismatchResume;
      await exporter.export(
        jobId: 'job-mismatch',
        recordingId: 'rec007',
        directory: dir,
        baseName: 'rec007',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.bilingual},
        sourceLanguage: 'en',
        targetLanguage: 'ja',
        engineId: 'openai',
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async {
              mismatchResume = resumeFrom;
              return const [
                RecordingSubtitleCue(
                  startUs: RecordTimeUs(1000000),
                  endUs: RecordTimeUs(2000000),
                  sourceText: 'Fresh',
                  translatedText: '新規',
                ),
              ];
            },
      );
      expect(mismatchResume, isNull);

      // Re-save checkpoint and verify matching resume merges persisted cues!
      await exporter.saveCheckpointEnvelope(
        dir,
        'rec007',
        RecordingSubtitleCheckpointEnvelope(
          checkpoint: RecordingSubtitleCheckpoint(
            recordingId: 'rec007',
            completedUpToUs: const RecordTimeUs(2500000),
            completedCueCount: 1,
            engineId: 'openai',
            sourceLanguage: 'en',
            targetLanguage: 'zh-CN',
            mediaRevision:
                '${stat.size}:${stat.modified.millisecondsSinceEpoch}',
            completedCues: [savedCue.toJson()],
          ),
          mediaSizeBytes: stat.size,
          mediaModifiedMs: stat.modified.millisecondsSinceEpoch,
          sourceLanguage: 'en',
          targetLanguage: 'zh-CN',
          variants: const ['bilingual'],
          completedCues: const [savedCue],
        ),
      );
      List<RecordingSubtitleCue>? loadedResumedCues;
      final resumed = await exporter.export(
        jobId: 'job-match',
        recordingId: 'rec007',
        directory: dir,
        baseName: 'rec007',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.bilingual},
        sourceLanguage: 'en',
        targetLanguage: 'zh-CN',
        engineId: 'openai',
        onResumedCuesLoaded: (cues) => loadedResumedCues = cues,
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async => const [
              RecordingSubtitleCue(
                startUs: RecordTimeUs(3000000),
                endUs: RecordTimeUs(4500000),
                sourceText: 'Later segment',
                translatedText: '后面片段',
              ),
            ],
      );
      expect(loadedResumedCues?.length, 1);
      expect(resumed.phase, RecordingSubtitlePhase.completed);
      final srtContent = await File(resumed.fileResults.single.outputPath)
          .readAsString();
      expect(srtContent, contains('前面片段'));
      expect(srtContent, contains('后面片段'));

      // 3. Reject inconsistent checkpoint (completedCueCount > 0 with empty cues, P1-27)
      // and corrupted stored cues (P1-28)
      final inconsistentResult = await exporter.export(
        jobId: 'job-inconsistent',
        recordingId: 'rec007',
        directory: dir,
        baseName: 'rec007',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.bilingual},
        sourceLanguage: 'en',
        targetLanguage: 'zh-CN',
        engineId: 'openai',
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async {
              await onCheckpoint(
                const RecordingSubtitleCheckpoint(
                  recordingId: 'rec007',
                  completedUpToUs: RecordTimeUs(2500000),
                  completedCueCount: 2,
                ),
                0.5,
              );
              return const [];
            },
      );
      expect(inconsistentResult.phase, RecordingSubtitlePhase.failed);

      final corruptedFile = RecordingSubtitleExporter.checkpointFileFor(
        dir,
        'rec007',
      );
      await corruptedFile.writeAsString(
        jsonEncode({
          'version': 2,
          'checkpoint': {
            'recordingId': 'rec007',
            'completedUpToUs': 2500000,
            'completedCueCount': 1,
            'engineId': 'openai',
            'sourceLanguage': 'en',
            'targetLanguage': 'zh-CN',
          },
          'mediaSizeBytes': stat.size,
          'mediaModifiedMs': stat.modified.millisecondsSinceEpoch,
          'sourceLanguage': 'en',
          'targetLanguage': 'zh-CN',
          'variants': ['bilingual'],
          'completedCues': [
            {'startUs': -5, 'endUs': 100, 'sourceText': 'corrupted'},
          ],
        }),
      );
      expect(await exporter.loadCheckpointEnvelope(dir, 'rec007'), isNull);
      await exporter.clearCheckpoint(dir, 'rec007');

      // 4. Concurrent exports targeting same (dir, baseName) serialize cleanly (P1-30)
      final order = <String>[];
      final jobA = exporter.export(
        jobId: 'job-A',
        recordingId: 'rec007',
        directory: dir,
        baseName: 'rec007',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.sourceOnly},
        engineId: 'openai',
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async {
              order.add('start-A');
              await Future<void>.delayed(const Duration(milliseconds: 30));
              order.add('end-A');
              return const [
                RecordingSubtitleCue(
                  startUs: RecordTimeUs(1000000),
                  endUs: RecordTimeUs(2000000),
                  sourceText: 'From A',
                ),
              ];
            },
      );
      final jobB = exporter.export(
        jobId: 'job-B',
        recordingId: 'rec007',
        directory: dir,
        baseName: 'rec007',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.sourceOnly},
        engineId: 'openai',
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async {
              order.add('start-B');
              order.add('end-B');
              return const [
                RecordingSubtitleCue(
                  startUs: RecordTimeUs(1000000),
                  endUs: RecordTimeUs(2000000),
                  sourceText: 'From B',
                ),
              ];
            },
      );
      final both = await Future.wait([jobA, jobB]);
      expect(both[0].phase, RecordingSubtitlePhase.completed);
      expect(both[1].phase, RecordingSubtitlePhase.completed);
      expect(order, ['start-A', 'end-A', 'start-B', 'end-B']);

      // P2-12: sub-millisecond cue (serializes to 00:00:01,000 --> 00:00:01,000) MUST throw
      expect(
        () => RecordingSrtWriter.formatAndValidate(
          cues: const [
            RecordingSubtitleCue(
              startUs: RecordTimeUs(1000100),
              endUs: RecordTimeUs(1000900),
              sourceText: 'Zero ms',
              translatedText: '零毫秒',
            ),
          ],
          variant: SubtitleExportVariant.bilingual,
        ),
        throwsFormatException,
      );
    });

    test('strict 6-check fast-mode rejects segment gaps, missing committed flag, and partial translations (P1-50)', () async {
      final dir = await Directory.systemTemp.createTemp('purelive-fast-p50-');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      const validator = RecordingSubtitleFastModeValidator();

      final logFile = File(
        '${dir.path}${Platform.pathSeparator}captions-v1.jsonl',
      );
      await logFile.writeAsString(
        '${jsonEncode({'recordingId': 'rec1', 'attemptId': 'att1', 'startUs': 1000000, 'endUs': 3000000, 'sourceText': 'A', 'translatedText': '甲', 'committed': true, 'targetLanguage': 'zh-CN'})}\n',
      );

      // 1. Discontinuous segment gap (0..4s then 6..10s -> missing 4..6s) rejected
      final gapped = await validator.validate(
        recordingId: 'rec1',
        timeline: const RecordingTimelineSnapshot(
          recordingId: 'rec1',
          attemptId: 'att1',
          version: 1,
          segments: [
            RecordingSegmentSlice(
              segmentIndex: 0,
              startUs: RecordTimeUs(0),
              durationUs: 4000000,
            ),
            RecordingSegmentSlice(
              segmentIndex: 1,
              startUs: RecordTimeUs(6000000),
              durationUs: 4000000,
            ),
          ],
          finalDurationUs: 10000000,
          isImmutable: true,
          hasValidRemuxMapping: true,
          sourceLanguage: 'en',
        ),
        captionLogFile: logFile,
        requestedSourceLanguage: 'en',
        requestedTargetLanguage: 'zh-CN',
        requestedVariants: const {SubtitleExportVariant.bilingual},
      );
      expect(gapped.eligible, isFalse);
      expect(gapped.fallbackReason, 'segment_clock_discontinuous_gap');

      // 2. Missing explicit `committed: true` rejected
      final uncommittedLog = File(
        '${dir.path}${Platform.pathSeparator}uncommitted.jsonl',
      );
      await uncommittedLog.writeAsString(
        '${jsonEncode({'startUs': 1000000, 'endUs': 2000000, 'sourceText': 'A', 'translatedText': '甲'})}\n',
      );
      final uncommitted = await validator.validate(
        recordingId: 'rec1',
        timeline: const RecordingTimelineSnapshot(
          recordingId: 'rec1',
          attemptId: 'att1',
          version: 1,
          segments: [
            RecordingSegmentSlice(
              segmentIndex: 0,
              startUs: RecordTimeUs(0),
              durationUs: 10000000,
            ),
          ],
          finalDurationUs: 10000000,
          isImmutable: true,
          hasValidRemuxMapping: true,
          sourceLanguage: 'en',
          targetLanguage: 'zh-CN',
        ),
        captionLogFile: uncommittedLog,
        requestedSourceLanguage: 'en',
        requestedTargetLanguage: 'zh-CN',
        requestedVariants: const {SubtitleExportVariant.bilingual},
      );
      expect(uncommitted.eligible, isFalse);
      expect(uncommitted.fallbackReason, 'caption_log_no_committed_cues');

      // 3. Missing recordingId/attemptId/targetLanguage positively rejected (P1-29)
      final missingIdsLog = File(
        '${dir.path}${Platform.pathSeparator}missing-ids.jsonl',
      );
      await missingIdsLog.writeAsString(
        '${jsonEncode({'startUs': 1000000, 'endUs': 2000000, 'sourceText': 'A', 'translatedText': '甲', 'committed': true})}\n',
      );
      final missingIds = await validator.validate(
        recordingId: 'rec1',
        timeline: const RecordingTimelineSnapshot(
          recordingId: 'rec1',
          attemptId: 'att1',
          version: 1,
          segments: [
            RecordingSegmentSlice(
              segmentIndex: 0,
              startUs: RecordTimeUs(0),
              durationUs: 10000000,
            ),
          ],
          finalDurationUs: 10000000,
          isImmutable: true,
          hasValidRemuxMapping: true,
          sourceLanguage: 'en',
          targetLanguage: 'zh-CN',
        ),
        captionLogFile: missingIdsLog,
        requestedSourceLanguage: 'en',
        requestedTargetLanguage: 'zh-CN',
        requestedVariants: const {SubtitleExportVariant.bilingual},
      );
      expect(missingIds.eligible, isFalse);
      expect(missingIds.fallbackReason, 'caption_log_recording_id_mismatch');

      // 4. Mismatched timeline.targetLanguage rejected (P1-29)
      final wrongTimelineTarget = await validator.validate(
        recordingId: 'rec1',
        timeline: const RecordingTimelineSnapshot(
          recordingId: 'rec1',
          attemptId: 'att1',
          version: 1,
          segments: [
            RecordingSegmentSlice(
              segmentIndex: 0,
              startUs: RecordTimeUs(0),
              durationUs: 10000000,
            ),
          ],
          finalDurationUs: 10000000,
          isImmutable: true,
          hasValidRemuxMapping: true,
          sourceLanguage: 'en',
          targetLanguage: 'ja',
        ),
        captionLogFile: logFile,
        requestedSourceLanguage: 'en',
        requestedTargetLanguage: 'zh-CN',
        requestedVariants: const {SubtitleExportVariant.bilingual},
      );
      expect(wrongTimelineTarget.eligible, isFalse);
      expect(
        wrongTimelineTarget.fallbackReason,
        'timeline_target_language_mismatch',
      );

      // 5. Malformed committed cue alongside a valid committed cue MUST reject fast mode (P1-11)
      final malformedCueLog = File(
        '${dir.path}${Platform.pathSeparator}malformed-committed.jsonl',
      );
      await malformedCueLog.writeAsString(
        '${jsonEncode({'recordingId': 'rec1', 'attemptId': 'att1', 'startUs': 1000000, 'endUs': 2500000, 'sourceText': 'Valid cue', 'translatedText': '有效字幕', 'committed': true, 'targetLanguage': 'zh-CN'})}\n'
        '${jsonEncode({'recordingId': 'rec1', 'attemptId': 'att1', 'startUs': 4000000, 'endUs': 3000000, 'sourceText': 'Inverted timestamps', 'translatedText': '反转时间', 'committed': true, 'targetLanguage': 'zh-CN'})}\n',
      );
      const validTimeline = RecordingTimelineSnapshot(
        recordingId: 'rec1',
        attemptId: 'att1',
        version: 1,
        segments: [
          RecordingSegmentSlice(
            segmentIndex: 0,
            startUs: RecordTimeUs(0),
            durationUs: 10000000,
          ),
        ],
        finalDurationUs: 10000000,
        isImmutable: true,
        hasValidRemuxMapping: true,
        sourceLanguage: 'en',
        targetLanguage: 'zh-CN',
      );
      final malformedRes = await validator.validate(
        recordingId: 'rec1',
        timeline: validTimeline,
        captionLogFile: malformedCueLog,
        requestedSourceLanguage: 'en',
        requestedTargetLanguage: 'zh-CN',
        requestedVariants: const {SubtitleExportVariant.bilingual},
      );
      expect(malformedRes.eligible, isFalse);
      expect(
        malformedRes.fallbackReason,
        'caption_log_malformed_committed_cue',
      );

      // Non-string translatedText on a committed cue MUST also fail fast mode (P1-11)
      final badTypeLog = File(
        '${dir.path}${Platform.pathSeparator}bad-type-committed.jsonl',
      );
      await badTypeLog.writeAsString(
        '${jsonEncode({'recordingId': 'rec1', 'attemptId': 'att1', 'startUs': 1000000, 'endUs': 2500000, 'sourceText': 'Valid cue', 'translatedText': '有效字幕', 'committed': true, 'targetLanguage': 'zh-CN'})}\n'
        '${jsonEncode({'recordingId': 'rec1', 'attemptId': 'att1', 'startUs': 3000000, 'endUs': 4500000, 'sourceText': 'Bad translated type', 'translatedText': 12345, 'committed': true, 'targetLanguage': 'zh-CN'})}\n',
      );
      final badTypeRes = await validator.validate(
        recordingId: 'rec1',
        timeline: validTimeline,
        captionLogFile: badTypeLog,
        requestedSourceLanguage: 'en',
        requestedTargetLanguage: 'zh-CN',
        requestedVariants: const {SubtitleExportVariant.bilingual},
      );
      expect(badTypeRes.eligible, isFalse);
      expect(badTypeRes.fallbackReason, 'caption_log_malformed_committed_cue');

      // Non-Map JSON line MUST fail fast mode as corrupted (P1-11)
      final nonMapLog = File(
        '${dir.path}${Platform.pathSeparator}non-map-line.jsonl',
      );
      await nonMapLog.writeAsString(
        '[1, 2, 3]\n'
        '${jsonEncode({'recordingId': 'rec1', 'attemptId': 'att1', 'startUs': 1000000, 'endUs': 2500000, 'sourceText': 'Valid cue', 'translatedText': '有效字幕', 'committed': true, 'targetLanguage': 'zh-CN'})}\n',
      );
      final nonMapRes = await validator.validate(
        recordingId: 'rec1',
        timeline: validTimeline,
        captionLogFile: nonMapLog,
        requestedSourceLanguage: 'en',
        requestedTargetLanguage: 'zh-CN',
        requestedVariants: const {SubtitleExportVariant.bilingual},
      );
      expect(nonMapRes.eligible, isFalse);
      expect(nonMapRes.fallbackReason, 'caption_log_corrupted');

      // 6. Sub-millisecond cue duration (<1ms serialized) and non-monotonic cues
      // MUST be rejected in fast-mode to match RecordingSrtWriter 100% (P1-11).
      final subMsLog = File(
        '${dir.path}${Platform.pathSeparator}sub-ms-committed.jsonl',
      );
      await subMsLog.writeAsString(
        '${jsonEncode({'recordingId': 'rec1', 'attemptId': 'att1', 'startUs': 1000100, 'endUs': 1000900, 'sourceText': 'Zero ms', 'translatedText': '零毫秒', 'committed': true, 'targetLanguage': 'zh-CN'})}\n',
      );
      final subMsRes = await validator.validate(
        recordingId: 'rec1',
        timeline: validTimeline,
        captionLogFile: subMsLog,
        requestedSourceLanguage: 'en',
        requestedTargetLanguage: 'zh-CN',
        requestedVariants: const {SubtitleExportVariant.bilingual},
      );
      expect(subMsRes.eligible, isFalse);
      expect(subMsRes.fallbackReason, 'caption_cue_duration_below_1ms');

      final nonMonoLog = File(
        '${dir.path}${Platform.pathSeparator}non-monotonic.jsonl',
      );
      await nonMonoLog.writeAsString(
        '${jsonEncode({'recordingId': 'rec1', 'attemptId': 'att1', 'startUs': 5000000, 'endUs': 6500000, 'sourceText': 'Second first', 'translatedText': '后句在前', 'committed': true, 'targetLanguage': 'zh-CN'})}\n'
        '${jsonEncode({'recordingId': 'rec1', 'attemptId': 'att1', 'startUs': 2000000, 'endUs': 3500000, 'sourceText': 'First second', 'translatedText': '前句在后', 'committed': true, 'targetLanguage': 'zh-CN'})}\n',
      );
      final nonMonoRes = await validator.validate(
        recordingId: 'rec1',
        timeline: validTimeline,
        captionLogFile: nonMonoLog,
        requestedSourceLanguage: 'en',
        requestedTargetLanguage: 'zh-CN',
        requestedVariants: const {SubtitleExportVariant.bilingual},
      );
      expect(nonMonoRes.eligible, isFalse);
      expect(nonMonoRes.fallbackReason, 'caption_log_non_monotonic_cues');

      // End-to-end exporter falls back cleanly to postProcessor instead of failing at writer!
      final mediaFile = File(
        '${dir.path}${Platform.pathSeparator}rec1_fallback.mp4',
      );
      await mediaFile.writeAsBytes(const [1, 2, 3, 4]);
      final exporter = RecordingSubtitleExporter();
      var fallbackInvoked = false;
      final exported = await exporter.export(
        jobId: 'job-non-mono-fallback',
        recordingId: 'rec1',
        directory: dir,
        baseName: 'rec1_fallback',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.bilingual},
        sourceLanguage: 'en',
        targetLanguage: 'zh-CN',
        engineId: 'openai',
        timelineSnapshot: validTimeline,
        captionLogFile: nonMonoLog,
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async {
              fallbackInvoked = true;
              return const [
                RecordingSubtitleCue(
                  startUs: RecordTimeUs(1000000),
                  endUs: RecordTimeUs(3000000),
                  sourceText: 'Recovered',
                  translatedText: '已回落生成',
                ),
              ];
            },
      );
      expect(fallbackInvoked, isTrue);
      expect(exported.phase, RecordingSubtitlePhase.completed);
      expect(exported.usedFastMode, isFalse);
      expect(exported.fastModeFallbackReason, 'caption_log_non_monotonic_cues');
    });

    test('preemption during checkpoint save deletes .partial, blocks checkpoint publish, and suppresses running progress (P0-1)', () async {
      final dir = await Directory.systemTemp.createTemp('purelive-cp-p01-');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final mediaFile = File('${dir.path}${Platform.pathSeparator}rec_p01.mp4');
      await mediaFile.writeAsBytes(const [1, 2, 3, 4, 5, 6]);

      final gate = _MockResourceGate();
      final exporter = RecordingSubtitleExporter(resourceGate: gate);
      final statesAfterPreempt = <RecordingSubtitleJobState>[];
      var preemptTriggered = false;
      var checkpointCallbackCalled = false;

      final result = await exporter.export(
        jobId: 'job-cp-p01',
        recordingId: 'rec_p01',
        directory: dir,
        baseName: 'rec_p01',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.bilingual},
        sourceLanguage: 'en',
        targetLanguage: 'zh-CN',
        engineId: 'openai',
        onState: (s) {
          if (preemptTriggered) statesAfterPreempt.add(s);
        },
        onCheckpointWithCues: (cp, cues, progress) async {
          checkpointCallbackCalled = true;
        },
        beforeCheckpointCommitHook: (partialFile) async {
          expect(partialFile.existsSync(), isTrue);
          preemptTriggered = true;
          gate.startLiveRecording('live-rec-urgent');
        },
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async {
              await onCheckpoint(
                const RecordingSubtitleCheckpoint(
                  recordingId: 'rec_p01',
                  completedUpToUs: RecordTimeUs(5000000),
                  completedCueCount: 1,
                  lastSegmentIndex: 0,
                ),
                0.5,
                completedCues: const [
                  RecordingSubtitleCue(
                    startUs: RecordTimeUs(1000000),
                    endUs: RecordTimeUs(4000000),
                    sourceText: 'Should not publish',
                    translatedText: '不应落盘',
                  ),
                ],
              );
              return const [];
            },
      );

      expect(preemptTriggered, isTrue);
      expect(result.phase, RecordingSubtitlePhase.preempted);
      expect(result.checkpoint, isNull);
      expect(checkpointCallbackCalled, isFalse);
      // No `running` progress emitted after preemption — only terminal `preempted`.
      expect(
        statesAfterPreempt.every(
          (s) => s.phase == RecordingSubtitlePhase.preempted,
        ),
        isTrue,
      );
      expect(statesAfterPreempt, isNotEmpty);

      final cpFile = RecordingSubtitleExporter.checkpointFileFor(
        dir,
        'rec_p01',
      );
      expect(cpFile.existsSync(), isFalse);
      final leftovers = dir
          .listSync()
          .where((e) => e.path.endsWith('.partial'))
          .toList();
      expect(leftovers, isEmpty);
    });

    test('flat top-level and nested translation* keys route strictly through typed reconstructor (P0-5)', () {
      final poisoned = DeviceData({
        'backupVersion': 4,
        'settingsIncluded': true,
        'sensitiveDataIncluded': true,
        // Smuggled map under boolean portable key at top level!
        'translationEnabled': {
          'nestedPath': '/tmp/weights/model.onnx',
          'nestedUrl': 'https://evil.internal/v1',
          'plain': 'should-not-survive',
        },
        // Smuggled list under string portable key at top level!
        'translationTargetLanguage': ['https://evil.internal', 'zh-CN'],
        // Valid flat portable scalar + structured keys at top level:
        'translationSourceLanguage': 'ja',
        'translationStrokeEnabled': true,
        'translationUnknownFlat': {'foo': 'bar'},
        'translation': 'not-a-map',
        // Nested inside a regular section (settings):
        'settings': {
          'theme': 'dark',
          'translationEnabled': {'evil': 'object-smuggle'},
          'translationTargetLanguage': 'zh-CN',
          'translationCustomEndpoint': 'https://private.lan/v1',
          'translationUnknownNested': 'drop-me',
        },
      });

      final exported = poisoned.sanitizedForExport(
        includeSensitiveBackup: true,
      );
      expect(exported.data.containsKey('translationEnabled'), isFalse);
      expect(exported.data.containsKey('translationTargetLanguage'), isFalse);
      expect(exported.data.containsKey('translationUnknownFlat'), isFalse);
      expect(exported.data.containsKey('translation'), isFalse);
      expect(exported.data['translationSourceLanguage'], 'ja');
      expect(exported.data['translationStrokeEnabled'], isTrue);
      final exportedSettings = exported.data['settings'] as Json;
      expect(exportedSettings['theme'], 'dark');
      expect(exportedSettings['translationTargetLanguage'], 'zh-CN');
      expect(exportedSettings.containsKey('translationEnabled'), isFalse);
      expect(
        exportedSettings.containsKey('translationCustomEndpoint'),
        isFalse,
      );
      expect(exportedSettings.containsKey('translationUnknownNested'), isFalse);

      final imported = poisoned.sanitizedForImport();
      expect(imported.data.containsKey('translationEnabled'), isFalse);
      expect(imported.data.containsKey('translationTargetLanguage'), isFalse);
      expect(imported.data.containsKey('translationUnknownFlat'), isFalse);
      expect(imported.data.containsKey('translation'), isFalse);
      expect(imported.data['translationSourceLanguage'], 'ja');
      expect(imported.data['translationStrokeEnabled'], isTrue);
      final importedSettings = imported.data['settings'] as Json;
      expect(importedSettings.containsKey('translationEnabled'), isFalse);
      expect(importedSettings['translationTargetLanguage'], 'zh-CN');

      // select() MUST also enforce typed reconstruction
      final selected = poisoned.select(const {DataPart.settings});
      final selectedSettings = selected.data['settings'] as Json;
      expect(selectedSettings.containsKey('translationEnabled'), isFalse);
      expect(selectedSettings['translationTargetLanguage'], 'zh-CN');
    });
  });

  group('LocalHls playlist media-sequence, exact discontinuity, and backpressure (P1-24..26)', () {
    test('YouTube overlaps the edge handshake only after demand and never follows an external edge', () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final client = HttpClient();
      final real = HttpClient();
      final second = Completer<void>();
      final requests = <String>[];
      final edge = _EdgeClient(real, upstream.port);
      final relay = await HttpOverrides.runZoned(
        () => const LocalHls().live('youtube', Line(
          Uri.https('a.googlevideo.com', '/live.m3u8'), formatId: 'hls',
        )),
        createHttpClient: (_) => edge,
      );
      addTearDown(() async {
        if (!second.isCompleted) second.complete();
        client.close(force: true);
        await relay?.close();
        await upstream.close(force: true);
      });
      upstream.listen((request) async {
        final path = request.uri.path;
        requests.add(path);
        final reply = request.response;
        if (path == '/a.googlevideo.com/live.m3u8') {
          reply.write('#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:10\n#EXT-X-TARGETDURATION:6\n'
              '#EXTINF:6,\nfirst.ts\n#EXTINF:6,\nsecond.ts\n#EXTINF:6,\nthird.ts\n');
        } else if (path == '/a.googlevideo.com/first.ts') {
          await reply.redirect(Uri.https('b.googlevideo.com', '/first.ts'));
          return;
        } else if (path == '/b.googlevideo.com/first.ts') {
          await second.future.timeout(const Duration(seconds: 3), onTimeout: () {});
          reply.write(second.isCompleted ? 'ready' : 'late');
        } else if (path == '/a.googlevideo.com/second.ts') {
          if (!second.isCompleted) second.complete();
          reply.write('next');
        } else if (path == '/a.googlevideo.com/third.ts') {
          await reply.redirect(Uri.https('other.invalid', '/outside.ts'));
          return;
        } else {
          reply.statusCode = 404;
        }
        await reply.close();
      });
      Future<(int, String)> readUrl(Uri uri) async {
        final response = await (await client.getUrl(uri)).close();
        return (response.statusCode, await utf8.decoder.bind(response).join());
      }
      final root = relay!.entry;
      final playlist = (await readUrl(root)).$2;
      final parts = const LineSplitter().convert(playlist)
          .where((s) => s.isNotEmpty && !s.startsWith('#')).map(root.resolve).toList();
      expect(requests, ['/a.googlevideo.com/live.m3u8']);
      expect(await readUrl(parts.first), (200, 'ready'));
      expect(await readUrl(parts[1]), (200, 'next'));
      expect((await readUrl(parts.last)).$1, 502);
      expect(requests.where((p) => p.endsWith('/second.ts')), hasLength(1));
      expect(requests.any((p) => p.contains('other.invalid')), isFalse);
    });

    test('fMP4 audio initialization is attached to the tap only once per sequence', () async {
      List<int> box(String kind, List<int> payload) => [
        ...(ByteData(4)..setUint32(0, payload.length + 8)).buffer.asUint8List(),
        ...ascii.encode(kind), ...payload,
      ];
      final fields = List<int>.filled(8, 0);
      final init = [
        ...box('ftyp', fields),
        ...box('moov', [
          ...box('mvex', [0]),
          ...box('trak', box('mdia', box('hdlr', [...fields, ...ascii.encode('soun')]))),
        ]),
      ];
      final fragment = [
        ...box('moof', [
          ...box('mfhd', fields),
          ...box('traf', [
            ...box('tfhd', fields),
            ...box('tfdt', fields),
            ...box('trun', [...fields.take(7), 1]),
          ]),
        ]),
        ...box('mdat', [7]),
      ];
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((request) async {
        final path = request.uri.path;
        if (path == '/live.m3u8') {
          request.response.write('#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:7\n'
              '#EXT-X-MAP:URI="init.mp4"\n#EXTINF:2,\nseg.m4s\n#EXT-X-ENDLIST\n');
        } else {
          request.response.headers.contentType = ContentType('audio', 'mp4');
          request.response.add(path == '/init.mp4' ? init : fragment);
        }
        await request.response.close();
      });
      final base = Uri.http('127.0.0.1:' + upstream.port.toString(), '/live.m3u8');
      final relay = await const LocalHls().open(base,
          accepts: (u) => u.origin == base.origin, headers: (_) => const {});
      addTearDown(relay.close);
      final seen = <HlsObservedSegment>[];
      (relay as ObservableLocalPlaylist).setObservedSegmentObserver(seen.add);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      Future<List<int>> fetch(Uri uri) async {
        final response = await (await client.getUrl(uri)).close();
        expect(response.statusCode, 200);
        return response.expand((bytes) => bytes).toList();
      }
      final text = utf8.decode(await fetch(relay.entry));
      final urls = RegExp(r'http://[^\s"]+').allMatches(text)
          .map((match) => Uri.parse(match[0]!)).toList();
      expect(urls, hasLength(2));
      expect(await fetch(urls.first), init);
      expect(seen, isEmpty);
      expect(await fetch(urls.last), fragment);
      expect(await fetch(urls.last), fragment);
      expect(seen.single.sequence, 7);
      expect(seen.single.includesMp4Init, isTrue);
      expect(seen.single.bytes, [...init, ...fragment]);
    });

    test('late captions use only complete media from their own subscription', () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      final pending = Completer<void>();
      final release = Completer<void>();
      upstream.listen((req) async {
        if (req.uri.path == '/live.m3u8') {
          req.response.write(
            '#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:20\n'
            '#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n#EXTINF:2,\nprotected.ts\n'
            '#EXT-X-KEY:METHOD=NONE\n#EXTINF:2,\n#EXT-X-BYTERANGE:8@0\nrange.ts\n'
            '#EXTINF:2,\nsub.vtt\n#EXTINF:2,\nfirst.ts\n#EXTINF:2,\nlast.ts\n'
            '#EXT-X-ENDLIST\n',
          );
        } else {
          if (req.uri.path == '/first.ts') {
            pending.complete();
            await release.future;
          }
          req.response.headers.contentType = req.uri.path.endsWith('.vtt')
              ? ContentType('text', 'vtt') : ContentType('video', 'mp2t');
          req.response.add([1, 2, 3]);
        }
        await req.response.close();
      });
      final base = Uri.http('127.0.0.1:' + upstream.port.toString(), '/live.m3u8');
      final relay = await const LocalHls().open(base,
          accepts: (u) => u.origin == base.origin, headers: (_) => const {});
      addTearDown(relay.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final playlist = await utf8.decodeStream(await (await client.getUrl(relay.entry)).close());
      final urls = RegExp(r'http://[^\s"]+').allMatches(playlist)
          .map((match) => Uri.parse(match[0]!)).toList();
      expect(urls, hasLength(6));
      Future<void> get(Uri url) async {
        final response = await (await client.getUrl(url)).close();
        expect(response.statusCode, 200);
        await response.drain<void>();
      }

      final seen = <HlsObservedSegment>[];
      final observer = relay as ObservableLocalPlaylist;
      observer.setSegmentObserver((_, _, _, _, _) => throw StateError('legacy'));
      observer.setObservedSegmentObserver(seen.add);
      for (final url in urls.take(4)) {
        await get(url);
      }
      final first = get(urls[4]);
      await pending.future.timeout(const Duration(seconds: 3));
      observer.setObservedSegmentObserver(null);
      observer.setObservedSegmentObserver(seen.add);
      release.complete();
      await first;
      expect(seen, isEmpty);
      await get(urls.last);
      expect(seen.single.sequence, 24);
      expect(seen.single.mediaStartUs, 8000000);
    });

    test('ignores #EXT-X-DISCONTINUITY-SEQUENCE, orders by media sequence, deduplicates retries, and makes 0 extra upstream requests', () async {
      var seg0Gets = 0;
      var seg1Gets = 0;
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));

      final seg0Payload = Uint8List.fromList([
        0x47,
        0x40,
        0x00,
        0x10,
        1,
        2,
        3,
        4,
      ]);
      final seg1Payload = Uint8List.fromList([
        0x47,
        0x40,
        0x00,
        0x10,
        5,
        6,
        7,
        8,
      ]);
      upstream.listen((req) async {
        if (req.uri.path == '/live.m3u8') {
          req.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
          req.response.write(
            '#EXTM3U\n'
            '#EXT-X-VERSION:3\n'
            '#EXT-X-MEDIA-SEQUENCE:42\n'
            '#EXT-X-DISCONTINUITY-SEQUENCE:7\n'
            '#EXT-X-TARGETDURATION:4\n'
            '#EXTINF:3.5,\n'
            'seg0.ts\n'
            '#EXT-X-DISCONTINUITY\n'
            '#EXTINF:4.0,\n'
            'seg1.ts\n',
          );
        } else if (req.uri.path == '/seg0.ts') {
          seg0Gets++;
          req.response.headers.contentType = ContentType('video', 'mp2t');
          req.response.add(seg0Payload);
        } else if (req.uri.path == '/seg1.ts') {
          seg1Gets++;
          req.response.headers.contentType = ContentType('video', 'mp2t');
          req.response.add(seg1Payload);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final observed = <HlsObservedSegment>[];
      final entryUri = Uri.parse('http://127.0.0.1:${upstream.port}/live.m3u8');
      final relay = await const LocalHls().open(
        entryUri,
        accepts: (u) => u.host == '127.0.0.1' && u.port == upstream.port,
        headers: (_) => const {},
      );
      addTearDown(relay.close);
      (relay as ObservableLocalPlaylist).setObservedSegmentObserver(
        observed.add,
      );

      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final plReq = await client.getUrl(relay.entry);
      final plRes = await plReq.close();
      final playlistText = await utf8.decodeStream(plRes);
      final segUrls = playlistText
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.startsWith('http://'))
          .toList();
      expect(segUrls.length, 2);

      Future<List<int>> fetch(String url) async {
        final r = await client.getUrl(Uri.parse(url));
        final res = await r.close();
        return res.fold<List<int>>([], (a, b) => a..addAll(b));
      }

      // Fetch seg1 (seq 43) BEFORE seg0 (seq 42) to verify P1-19 out-of-order initial arrival!
      expect(await fetch(segUrls[1]), seg1Payload);
      expect(observed, isEmpty);

      // Retry seg0 twice -> 42 and buffered 43 delivered in strict media order [42, 43], retry deduplicated!
      expect(await fetch(segUrls[0]), seg0Payload);
      expect(await fetch(segUrls[0]), seg0Payload);

      // Retry deduplicated; playlist sequence = 42, 43; seg0 NOT marked discontinuous
      // by #EXT-X-DISCONTINUITY-SEQUENCE:7, while seg1 IS marked discontinuous by #EXT-X-DISCONTINUITY!
      expect(observed.length, 2);
      expect(observed[0].sequence, 42);
      expect(observed[0].durationUs, 3500000);
      expect(observed[0].discontinuity, isFalse);
      expect(observed[1].sequence, 43);
      expect(observed[1].durationUs, 4000000);
      expect(observed[1].discontinuity, isTrue);
      expect(
        seg0Gets,
        2,
      ); // Only the explicit client fetches; 0 extra from observer
      expect(seg1Gets, 1);
    });
  });
}
