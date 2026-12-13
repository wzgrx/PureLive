import 'dart:async';
import 'routes.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';

typedef PackageVideo = Future<void> Function(File source, File temporary);

final class DiskArchive implements ArchivePort {
  DiskArchive(this.folder, {this.packager,this.settings});
  final Library? settings;
  final Directory folder;
  final PackageVideo? packager;
  final _active = <String>{};
  static final _valid = RegExp(
    r'^[0-9]+\.(?:flv|mp4|ts|mkv|aac|webm)(?:\.part)?$',
  );
  File _path(String id) {
    if (!_valid.hasMatch(id)) throw const FormatException('文件标识错误');
    return File(folder.path + Platform.pathSeparator + id);
  }

  File _side(String base, String ext) =>
      File(folder.path + Platform.pathSeparator + base + '.' + ext);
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
    final id = DateTime.now().microsecondsSinceEpoch.toString();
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
  Future<List<CapturedFile>> list() async {
    if (!await folder.exists()) return [];
    final files = <CapturedFile>[];
    await for (final f in folder.list(followLinks: false)) {
      if (f is! File) continue;
      final name = f.uri.pathSegments.last;
      if (!_valid.hasMatch(name) || _active.contains(name.split('.').first))
        continue;
      try {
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
    if (_active.contains(key)) return;
    final target = _path(file.id);
    if (await target.exists()) await target.delete();
    if ((await list()).any((f) => f.id.split('.').first == key)) return;
    for (final ext in ['json', 'jsonl']) {
      final file = _side(key, ext);
      if (await file.exists()) await file.delete();
    }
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
  RandomAccessFile? _output;
  String? _openId;
  Future<void> _write(List<int> chunk, String ext) async {
    if (chunk.isEmpty) return;
    if (_output == null) {
      _openId = key + '.' + ext + '.part';
      final path = archive._path(_openId!);
      await path.create(exclusive: true);
      _output = await path.open(mode: FileMode.write);
    }
    await _output!.writeFrom(chunk);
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
      await archive.folder.create(recursive: true);
      await archive
          ._side(key, 'json')
          .writeAsString(jsonEncode({'key': room.id.key, 'host': room.name}));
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
      incomplete=!stopped;
      if(incomplete) {
        failure=e is Failure?e:e is FileSystemException?
            const Failure(Problem.unsupported,'原片已保留，请检查目录权限与磁盘空间'):
            e is FormatException?const Failure(Problem.malformed,'来源清单格式不支持录制'):
            const Failure(Problem.transport,'直播流中断，已保留现有内容');
      }
    } finally {
      client.close(force: true);
      try {
        await _output?.flush();
      } finally {
        await _output?.close();
      }
      try {
        await sub?.cancel();
      } catch (_) {}
      try {
        await log?.close();
      } catch (_) {}
    }
    final id = _openId;
    if (id == null || bytes == 0) {
      if(failure!=null) throw failure!;
      if (error is Failure) throw error;
      throw Failure(Problem.transport, stopped ? '录制在收到首帧前结束' : '没有收到视频数据');
    }
    if (incomplete) return archive.info(id);
    final finalId = id.substring(0, id.length - 5);
    await archive._path(id).rename(archive._path(finalId).path);
    return archive.info(finalId);
  }
}
