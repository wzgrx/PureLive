import 'dart:async';
import 'routes.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:pinyindart/pinyindart.dart' show getPinyin;

part 'record_storage.dart';
part 'record_parts.dart';

typedef PackageVideo = Future<void> Function(File source, File temporary);

final class DiskArchive implements ArchivePort,ArchiveStorage {
  DiskArchive(this.folder,{this.packager,this.settings,Future<Directory?> Function()? pick})
      :_folders=_ArchiveFolders(folder,settings,pick);
  final _ArchiveFolders _folders;
  @override
  bool get canChooseFolder=>_folders.picker!=null;
  @override
  String get folderPath=>_folders.current.path;
  @override
  Future<bool> changeFolder({required bool reset})=>_folders.select(reset:reset);
  int _lastKey=0;
  String allocateKey() {
    final now=DateTime.now().microsecondsSinceEpoch;
    _lastKey=now>_lastKey?now:_lastKey+1;
    return _lastKey.toString();
  }
  final Library? settings;
  final Directory folder;
  final PackageVideo? packager;
  final _active = <String>{};
  final _recovery=<String,Future<void>>{};
  final _scannedParts=<String>{};
  Future<void> _recover(String key,File file) async {
    final metadata=_side(key,'json');
    if(await FileSystemEntity.type(metadata.path,followLinks:false)!=FileSystemEntityType.file ||
        await metadata.length()>32768) return;
    final data=jsonDecode(await metadata.readAsString());
    if(data is! Map || data['archive']!='astra-1' || data['id']!=key) return;
    await _CaptureWriter.join(file);
    _scannedParts.add(key);
  }
  static final _valid = RegExp(
    r'^[0-9]+\.(?:flv|mp4|ts|mkv|aac|webm)(?:\.part)?$',
  );
  File _path(String id) {
    if (!_valid.hasMatch(id)) throw const FormatException('文件标识错误');
    return File(_under(_folders.paths[id.split('.').first]??folder,id));
  }

  File _side(String base, String ext) =>
      File(_under(_folders.paths[base]??folder,base+'.'+ext));
  @override
  CaptureHandle begin(
    Room room,
    Line line, {
    required int limit,
    Stream<ChatEvent>? messages,
    required bool gifts,
  }) {
    if (!['http', 'https'].contains(line.uri.scheme) ||
        line.uri.userInfo.isNotEmpty)
      throw const Failure(Problem.unsupported, '仅支持 HTTP 和 HTTPS 直播流录制');
    final id=allocateKey();
    _active.add(id);
    final job = _Capture(this, id, room, line, limit);
    job.result = job
        .run(messages, gifts)
        .whenComplete(() => _active.remove(id));
    return job;
  }

  Future<CapturedFile> info(String id) async {
    final f = _path(id);
    final key = id.split('.').first;
    String identity = '', name = '本地录制';
    try {
      final data = jsonDecode(await _side(key, 'json').readAsString());
      identity = data['key'] as String;
      name = data['host'] as String;
    } catch (_) {}
    final size = await f.length();
    return CapturedFile(
      id,
      identity,
      name,
      DateTime.fromMicrosecondsSinceEpoch(int.parse(key)),
      size,
      incomplete: id.endsWith('.part'),
    );
  }

  @override
  Future<List<CapturedFile>> list()=>_list(recover:true);

  Future<List<CapturedFile>> _list({required bool recover}) async {
    final files=<CapturedFile>[];
    await for(final f in _folders.scan()) {
      final name = f.uri.pathSegments.last;
      if (!_valid.hasMatch(name) || _active.contains(name.split('.').first))
        continue;
      try {
        final key=name.split('.').first;
        if(recover && name.endsWith('.part') && !_scannedParts.contains(key) &&
            f.parent.path!=folder.path) {
          try {
            await (_recovery[key]??=_recover(key,f).whenComplete(() {_recovery.remove(key);}));
          } catch (_) {
            // Keep the readable prefix available for export even when a
            // damaged or missing piece prevents full recovery.
          }
        }
        final clip = await info(name);
        if (clip.size > 0) files.add(clip);
      } catch (_) {}
    }
    return files..sort((a, b) => b.created.compareTo(a.created));
  }

  @override
  Room open(CapturedFile file) {
    final media = _path(file.id);
    if (FileSystemEntity.typeSync(media.path, followLinks: false) !=
        FileSystemEntityType.file)
      throw const Failure(Problem.unavailable, '录制文件已移动');
    return Room(
      RoomId('direct', 'clip-' + file.id),
      name: file.name,
      title: '本地录制',
      link: media.absolute.uri,
      status: Broadcast.replay,
    );
  }

  @override
  Future<void> remove(CapturedFile file) async {
    final key = file.id.split('.').first;
    if (_active.contains(key) || _recovery.containsKey(key)) return;
    final target = _path(file.id);
    if(file.incomplete) {
      await for(final item in target.parent.list(followLinks:false)) {
        if(item is File && item.path.startsWith(target.path+'.chunk-')) {
          throw const Failure(Problem.unavailable,'仍有分段等待合并，请保留原片');
        }
      }
    }
    if (await target.exists()) await target.delete();
    await for(final sibling in target.parent.list(followLinks:false)) {
      final name=sibling.uri.pathSegments.last;
      if(sibling is File && _valid.hasMatch(name) && name.split('.').first==key) return;
    }
    for (final ext in ['json', 'jsonl']) {
      final file = _side(key, ext);
      if (await file.exists()) await file.delete();
    }
  }

  @override
  Future<int> prune(int targetBytes,bool Function(String id) protect) async {
    if(targetBytes<=0) return 0;
    final preview=await _prepare(protect,ceiling:targetBytes);
    return preview.apply();
  }

  @override
  Future<ArchiveCleanup> previewCleanup(bool Function(String id) protect)=>
      _prepare(protect);

  /// A confirmation covers only the exact files enumerated in this visit.
  /// Never include previous roots, unfinished joins or unmarked imports.
  Future<ArchiveCleanup> _prepare(bool Function(String id) protect,{int? ceiling}) async {
    final root=_folders.current.absolute.path;
    final prefix=root.endsWith(Platform.pathSeparator)?root:root+Platform.pathSeparator;
    final groups=<String,List<CapturedFile>>{};
    var total=0;
    for(final file in await _list(recover:false)) {
      final key=file.id.split('.').first;
      if(_folders.paths[key]?.absolute.path.startsWith(prefix)!=true) continue;
      (groups[key]??=[]).add(file);
      total+=file.size;
    }
    bool current()=>_folders.current.absolute.path==root;
    bool busy(String key,List<CapturedFile> group)=>!current() || _active.contains(key) ||
        _recovery.containsKey(key) || group.any((f)=>f.incomplete || protect(f.id));
    Future<bool> intact(String key,List<CapturedFile> group) async {
      if(busy(key,group)) return false;
      try {
        final meta=_side(key,'json');
        if(await FileSystemEntity.type(meta.path,followLinks:false)!=FileSystemEntityType.file ||
            await meta.length()>32768) return false;
        final real=await meta.resolveSymbolicLinks();
        if(!real.startsWith(prefix) || real!=meta.absolute.path) return false;
        final tag=jsonDecode(await meta.readAsString());
        if(tag is! Map || tag['archive']!='astra-1' || tag['id']!=key) return false;
        final expected={for(final item in group) item.id};
        await for(final sibling in meta.parent.list(followLinks:false)) {
          final name=sibling.uri.pathSegments.last;
          if(!name.startsWith(key+'.')) continue;
          if(name.contains('.chunk-') || name.endsWith('.part')) return false;
          if(_valid.hasMatch(name) && (sibling is! File || !expected.remove(name))) return false;
        }
        return expected.isEmpty && !busy(key,group);
      } on FileSystemException {return false;}
      on FormatException {return false;}
    }
    final planned=<String,List<CapturedFile>>{};
    final timestamps=<String,DateTime>{};
    var bytes=0,count=0;
    // Automatic retention keeps the latest take, even if larger than the budget.
    final candidates=groups.entries.skip(ceiling==null?0:1).toList().reversed;
    for(final entry in candidates) {
      if(!current() || ceiling!=null && total-bytes<=ceiling) break;
      if(!await intact(entry.key,entry.value)) continue;
      var valid=true;
      for(final file in entry.value) {
        final stat=await _path(file.id).stat();
        if(stat.type!=FileSystemEntityType.file || stat.size!=file.size) { valid=false; break; }
        timestamps[file.id]=stat.modified;
      }
      if(!valid) continue;
      planned[entry.key]=entry.value;
      count+=entry.value.length;
      bytes+=entry.value.fold<int>(0,(n,f)=>n+f.size);
    }
    bool consumed=false;
    Future<int> apply() async {
      if(consumed || !current()) return 0;
      consumed=true;
      var removed=0;
      for(final entry in planned.entries) {
        if(!current()) break;
        if(!await intact(entry.key,entry.value)) continue;
        for(final file in entry.value) {
          try {
            final target=_path(file.id);
            if(await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.file) break;
            final stat=await target.stat();
            if(stat.size!=file.size || stat.modified!=timestamps[file.id] ||
                busy(entry.key,entry.value)) break;
            await remove(file);
            if(!await target.exists()) removed++;
          } on FileSystemException {break;}
          on FormatException {break;}
        }
      }
      return removed;
    }
    return ArchiveCleanup(root,count,bytes,apply);
  }

  @override
  Future<CapturedFile> remux(CapturedFile file) async {
    final key = file.id.split('.').first;
    final id = key + '.mp4';
    final target = _path(id);
    if(await target.exists()) {
      if(await _looksPlayable(target)) return info(id);
      throw const Failure(Problem.decoder,'同名 MP4 未通过完整性检查，已保留原文件');
    }
    final original = _path(file.id);
    if (await FileSystemEntity.type(original.path, followLinks: false) !=
        FileSystemEntityType.file)
      throw const Failure(Problem.unavailable, '原片已移动');
    final temp = _side(
      key,
      'repack-' + DateTime.now().microsecondsSinceEpoch.toString() + '.mp4',
    );
    try {
      if (packager != null) {
        await packager!(original, temp);
      } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        final process = await Process.start('ffmpeg', [
          '-nostdin',
          '-hide_banner',
          '-loglevel',
          'error',
          '-n',
          '-protocol_whitelist',
          'file,crypto',
          '-fflags',
          '+genpts',
          '-thread_queue_size',
          preferenceRules['recorder_thread_queue_size']!
              .normalize(settings?.preference('recorder_thread_queue_size')).toString(),
          '-i',
          original.absolute.path,
          '-map',
          '0:v:0',
          '-map',
          '0:a:0?',
          '-c',
          'copy',
          '-movflags',
          '+faststart',
          temp.absolute.path,
        ], runInShell: false);
        unawaited(process.stdout.drain<void>());
        unawaited(process.stderr.drain<void>());
        final code = await process.exitCode.timeout(
          const Duration(minutes: 15),
          onTimeout: () {
            process.kill();
            return -1;
          },
        );
        if (code != 0) throw const Failure(Problem.decoder, 'MP4 转封装未完成，已保留原片');
      } else {
        throw const Failure(Problem.unsupported, '当前系统暂未接入转封装，原片可继续使用');
      }
      if (!await _looksPlayable(temp))
        throw const Failure(Problem.decoder, 'MP4 文件不完整，原片仍保留');
      if(await target.exists()) throw const Failure(Problem.unavailable,'输出已存在，未覆盖');
      await temp.rename(target.path);
      return await info(id);
    } on ProcessException {
      throw const Failure(Problem.unavailable, '未找到 FFmpeg，原片已保留，可安装后重试');
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  static Future<bool> _looksPlayable(File file) async {
    final h = await file.open();
    try {
      final length = await h.length();
      var pos = 0;
      final types = <String>{};
      while (pos + 8 <= length) {
        await h.setPosition(pos);
        final header = await h.read(16);
        if (header.length < 8) break;
        final bytes = ByteData.sublistView(header);
        var size = bytes.getUint32(0);
        if (size == 1) {
          if (header.length < 16) return false;
          size = bytes.getUint64(8);
        }
        if (size == 0) size = length - pos;
        if (size < 8 || pos + size > length) return false;
        if (size > 8) types.add(String.fromCharCodes(header.sublist(4, 8)));
        pos += size;
      }
      return pos == length && types.containsAll({'ftyp', 'moov', 'mdat'});
    } finally {
      await h.close();
    }
  }
}

final class _Capture implements CaptureHandle,CaptureOutcome {
  _Capture(this.archive, this.key, this.room, this.input, this.limit);
  final DiskArchive archive;
  final String key;
  final Room room;
  final Line input;
  final int limit;
  late final timeout=Duration(seconds:preferenceRules['recorder_rw_timeout']!
      .normalize(archive.settings?.preference('recorder_rw_timeout')) as int);
  late final client=routed(archive.settings)..connectionTimeout=timeout;
  @override
  bool limited=false;
  @override
  bool unexpectedEnd=false;
  @override
  Failure? failure;
  final _stopped = Completer<void>();
  bool get stopped => _stopped.isCompleted;
  @override
  void stop() {
    if (stopped) return;
    _stopped.complete();
    client.close(force: true);
  }

  @override
  int bytes = 0;
  @override
  late final Future<CapturedFile> result;
  _CaptureWriter? _output;
  late final _span=Duration(seconds:preferenceRules['segmentTime']!
      .normalize(archive.settings?.preference('segmentTime')) as int);
  late final _packets=preferenceRules['recorder_thread_queue_size']!
      .normalize(archive.settings?.preference('recorder_thread_queue_size')) as int;
  String? _openId;
  Future<void> _write(List<int> chunk, String ext) async {
    if (chunk.isEmpty) return;
    if (_output == null) {
      _openId = key + '.' + ext + '.part';
      final path = archive._path(_openId!);
      _output=_CaptureWriter(path,_span,_packets);
    }
    await _output!.add(chunk);
    bytes += chunk.length;
    if(limit>0 && bytes>=limit) {
      limited=true;
      stop();
    }
  }

  Future<HttpClientResponse> get(Uri uri, {int redirects = 0}) async {
    if (redirects > 4 ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty)
      throw const Failure(Problem.malformed, '录制地址无效');
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    for (final e in input.headers.entries) {
      if ([
        'referer',
        'user-agent',
        'accept',
        'origin',
      ].contains(e.key.toLowerCase()))
        request.headers.set(e.key, e.value);
    }
    final response = await request.close().timeout(timeout);
    if (response.isRedirect && response.headers.value('location') != null) {
      final next = uri.resolve(response.headers.value('location')!);
      await response.drain<void>().timeout(const Duration(seconds: 4));
      return get(next, redirects: redirects + 1);
    }
    if(response.statusCode!=200) {
      unexpectedEnd=const {403,404,410}.contains(response.statusCode);
      throw Failure(
        Problem.transport,
        '录制返回 HTTP ' + response.statusCode.toString(),
      );
    }
    return response;
  }

  Future<String> _manifest(HttpClientResponse response) async {
    final data = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(timeout)) {
      if (data.length + chunk.length > 2097152)
        throw const FormatException('播放清单过大');
      data.add(chunk);
    }
    return utf8.decode(data.takeBytes());
  }

  Future<void> _segment(Uri uri, String ext) async {
    final response = await get(uri);
    await for (final chunk in response.timeout(timeout)) {
      if (stopped) break;
      await _write(chunk, ext);
    }
  }

  Future<void> hls(Uri url, String manifest, {int depth = 0}) async {
    if (depth > 3) throw const FormatException('重定向过多');
    int? last;
    String? init;
    int stalls = 0;
    while (!stopped) {
      var sequence = 0, interval = 2;
      final playlist = const LineSplitter()
          .convert(manifest)
          .map((v) => v.trim())
          .toList();
      if (playlist.any(
        (v) =>
            v.startsWith('#EXT-X-KEY:') && !v.contains('METHOD=NONE') ||
            v.startsWith('#EXT-X-BYTERANGE:'),
      )) {
        throw const Failure(Problem.unsupported, '此流使用加密或字节分段，暂不支持录制');
      }
      final segments = <(int, Uri)>[];
      bool master = false;
      for (final line in playlist) {
        if (line.startsWith('#EXT-X-STREAM-INF:')) master = true;
        if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:'))
          sequence = int.parse(line.split(':').last);
        if (line.startsWith('#EXT-X-TARGETDURATION:'))
          interval = ((int.tryParse(line.split(':').last) ?? 4) ~/ 2).clamp(
            1,
            10,
          );
        if (line.startsWith('#EXT-X-MAP:')) {
          final map = RegExp(r'URI="([^"]+)"').firstMatch(line)?[1];
          if (map == null) throw const FormatException('缺少初始化段');
          final address = url.resolve(map);
          if (init == null) {
            await _segment(address, 'mp4');
            init = address.path;
          } else if (init != address.path)
            throw const Failure(Problem.unavailable, '初始化段已改变，停止合并');
        }
        if (line.isEmpty || line.startsWith('#')) continue;
        final uri = url.resolve(line);
        if (master)
          return hls(uri, await _manifest(await get(uri)), depth: depth + 1);
        segments.add((sequence++, uri));
      }
      final finite = playlist.contains('#EXT-X-ENDLIST');
      final from = last == null && !finite && segments.length > 3
          ? segments.length - 3
          : 0;
      final before = bytes;
      for (final (n, uri) in segments.skip(from)) {
        if (stopped) return;
        if (last != null && n <= last) continue;
        await _segment(uri, init == null ? 'ts' : 'mp4');
        last = n;
      }
      if (finite || stopped) return;
      stalls = before == bytes ? stalls + 1 : 0;
      if (stalls >= 12) throw const Failure(Problem.transport, '分片没有继续更新');
      await Future.any([
        _stopped.future,
        Future<void>.delayed(Duration(seconds: interval)),
      ]);
      if (!stopped) manifest = await _manifest(await get(url));
    }
  }

  Future<void> copy() async {
    final response = await get(input.uri);
    final type = response.headers.contentType?.mimeType ?? '';
    if (input.uri.path.toLowerCase().endsWith('.m3u8') ||
        type.contains('mpegurl') ||
        ['ts', 'fmp4'].contains(input.label)) {
      await hls(input.uri, await _manifest(response));
      return;
    }
    final head = BytesBuilder(copy: false);
    String? ext;
    await for (final part in response.timeout(timeout)) {
      if (stopped) break;
      if (ext != null) {
        await _write(part, ext);
        continue;
      }
      head.add(part);
      if (head.length < 12) continue;
      final data = head.takeBytes();
      ext = String.fromCharCodes(data.take(3)) == 'FLV'
          ? 'flv'
          : data[0] == 0x47
          ? 'ts'
          : String.fromCharCodes(data.sublist(4, 8)) == 'ftyp'
          ? 'mp4'
          : data[0] == 0x1a && data[1] == 0x45
          ? 'mkv'
          : null;
      if (ext == null) throw const Failure(Problem.unsupported, '未识别到有效媒体流');
      await _write(data, ext);
    }
    unexpectedEnd=!stopped && response.contentLength<0 && room.status!=Broadcast.replay &&
        room.id.source!='direct' && room.timeshift==null;
  }

  Future<CapturedFile> run(Stream<ChatEvent>? messages, bool gifts) async {
    StreamSubscription<ChatEvent>? sub;
    IOSink? log;
    final started = DateTime.now();
    bool incomplete = false;
    Object? error;
    try {
      await archive._folders.allocate(key,room);
      final metadata=archive._side(key,'json');
      await metadata.create(exclusive:true);
      await metadata.writeAsString(jsonEncode({'key':room.id.key,'host':room.name,
          'archive':'astra-1','id':key}));
      if (messages != null) {
        log = archive._side(key, 'jsonl').openWrite();
        unawaited(log.done.catchError((Object _) {}));
        sub = messages.listen((event) {
          if (event.kind == ChatKind.text ||
              event.kind == ChatKind.highlight ||
              gifts && event.kind == ChatKind.gift) {
            log?.writeln(
              jsonEncode({
                'ms': DateTime.now().difference(started).inMilliseconds,
                'type': event.kind.name,
                'sender': event.author,
                'text': event.text,
                if (event.gift case final gift?) ...{
                  'quantity': gift.count,
                  if (gift.unitPrice != null) 'priceEach': gift.unitPrice,
                  if (gift.currency.isNotEmpty) 'unit': gift.currency,
                },
              }),
            );
          }
        }, onError: (Object _) {});
      }
      if (!stopped) await copy();
    } catch (e) {
      error=e;
      incomplete=!stopped || e is FileSystemException;
      if(incomplete) {
        failure=e is Failure?e:e is FileSystemException?
            const Failure(Problem.unsupported,'原片已保留，请检查目录权限与磁盘空间'):
            e is FormatException?const Failure(Problem.malformed,'来源清单格式不支持录制'):
            const Failure(Problem.transport,'直播流中断，已保留现有内容');
      }
    } finally {
      client.close(force: true);
      try {
        await sub?.cancel();
      } catch (_) {}
      try {
        await log?.close();
      } catch (_) {}
      try {
        await _output?.close();
      } on FileSystemException {
        throw const Failure(Problem.decoder,'分段合并未完成，已保留原片，请检查磁盘空间');
      }
    }
    final id = _openId;
    if (id == null || bytes == 0) {
      if(failure!=null) throw failure!;
      if (error is Failure) throw error;
      throw Failure(Problem.transport, stopped ? '录制在收到首帧前结束' : '没有收到视频数据');
    }
    if (incomplete) return archive.info(id);
    if(await archive._path(id).length()!=bytes) {
      throw const Failure(Problem.decoder,'原片长度发生变化，请检查录制目录');
    }
    final finalId = id.substring(0, id.length - 5);
    if(await archive._path(finalId).exists()) {
      throw const Failure(Problem.decoder,'同名原片已存在，当前录制已单独保留');
    }
    await archive._path(id).rename(archive._path(finalId).path);
    return archive.info(finalId);
  }
}
