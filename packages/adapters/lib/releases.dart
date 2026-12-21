import 'dart:async';
import 'routes.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';
import 'release_feed.dart';

/// Only public release data is sent over this transport. Never attach a
/// broadcaster's cookies, referer or credentials to update requests.
final class GithubReleases implements ReleaseChannel {
  final Library? settings;
  GithubReleases(this.directory,{this.settings,this.preferPortable=false,required this.identify,required this.platform,
    required this.abi,required this.handle,required this.visit,
    required this.storage,required this.copyVerified});
  @override
  final ReleaseStorage storage;
  final Future<String?> Function(File,ReleaseAsset) copyVerified;
  final Directory directory;
  final Future<ReleaseNumber> Function() identify;
  final String platform,abi;
  final bool preferPortable;
  final Future<String?> Function(File,ReleaseAsset,bool Function()) handle;
  final Future<bool> Function(Uri) visit;
  static const _repo = ReleaseFeed.repository;
  static const _bad = ReleaseFeed.malformed;
  late final _feed = ReleaseFeed(platform, abi, preferPortable:preferPortable);
  static const _cancelled = Failure(Problem.cancelled,'下载已暂停，可继续下载');
  static const _corrupt = Failure(Problem.malformed,'安装包校验未通过，请重新下载');
  static const _network = Failure(Problem.transport,'连接 GitHub 失败，请检查网络后重试');

  ReleaseNumber? _local;
  ReleaseSnapshot? _known;
  List<PublishedRelease>? _past;
  Future<ReleaseSnapshot>? _reading;
  Future<List<PublishedRelease>>? _loading;
  _ReleaseTransfer? _transfer;
  @override
  Future<ReleaseNumber> installed() async => _local ??= await identify();

  HttpClient _client() => routed(settings)
    ..userAgent='PureLive-Astra-Updater'
    ..connectionTimeout=const Duration(seconds:9)
    ..autoUncompress=false;

  Future<Object?> _read(String file) async {
    final http = _client();
    final target = Uri.https('raw.githubusercontent.com','$_repo/master/assets/$file.json',
        {'ts':DateTime.now().millisecondsSinceEpoch.toString()});
    Future<Object?> fetch() async {
      final req = await http.getUrl(target);
      req.followRedirects = false;
      req.headers.set('Accept-Encoding','identity');
      req.headers.set('Cache-Control','no-cache');
      final res = await req.close();
      if (res.statusCode != 200) throw _network;
      final bytes = BytesBuilder(copy:false);
      final limit = file == 'version' ? 512*1024 : 12*1024*1024;
      await for (final chunk in res) {
        if (bytes.length + chunk.length > limit) throw _bad;
        bytes.add(chunk);
      }
      return jsonDecode(utf8.decode(bytes.takeBytes()));
    }
    try {
      return await fetch().timeout(const Duration(seconds:15));
    } on Failure {
      rethrow;
    } on FormatException {
      throw _bad;
    } catch (_) {
      throw _network;
    } finally {
      http.close(force:true);
    }
  }

  @override
  Future<bool> browse(Uri page) async {
    final history = _past?.any((r)=>r.resources.any((file)=>file.uri==page))==true;
    if (!history && !_feed.isReleasePage(page) &&
        page.toString()!='https://github.com$_repo/releases' &&
        page.toString()!='https://github.com$_repo') return false;
    return visit(page);
  }

  @override
  Future<List<PublishedRelease>> history({bool refresh=false}) async {
    if (!refresh && _past!=null) return _past!;
    return _loading ??= _releases().whenComplete(() { _loading=null; });
  }
  Future<List<PublishedRelease>> _releases() async {
    final reply = await _read('releases');
    return _past = _feed.history(reply);
  }

  @override
  Future<ReleaseSnapshot> check() => _reading ??= _latest().whenComplete(() { _reading=null; });

  Future<ReleaseSnapshot> _latest() async {
    settings?.recordEvent(SystemEvent.update);
    try {
      return await _query();
    } on Failure catch (problem) {
      settings?.recordEvent(SystemEvent.updateError);
      // Only display previous information; this cannot start an automatic
      // update or retain the install actions from a prior release snapshot.
      final prior=_known;
      if (prior!=null) {
        _known=prior.offline();
        if (problem.kind!=Problem.unsupported) return _known!;
      }
      rethrow;
    }
  }
  Future<ReleaseSnapshot> _query() async {
    final local = await installed();
    final data=await _read('version');
    final pointer = _feed.pointer(data);
    final current = pointer.current;
    final prior=_known;
    if (prior!=null && prior.remote.number.compareTo(current.number)>0) {
      throw const Failure(Problem.unavailable,'收到较旧的发布记录，保留上次检查结果');
    }
    final basic=ReleaseSnapshot(local,current);
    if (!basic.canInstall) return _known=basic;
    // Manifest and history are separate files. They can arrive in either
    // order. Require one matching release in the current repository.
    final List<PublishedRelease> historyRows;
    try {
      historyRows=await history(refresh:true);
    } on Failure catch (problem) {
      if (problem.kind!=Problem.transport && problem.kind!=Problem.malformed) rethrow;
      settings?.recordEvent(SystemEvent.updateError);
      return _known=ReleaseSnapshot(local,current,listingUnavailable:true);
    }
    final remote = pointer.match(historyRows);
    if (remote==null) return _known=ReleaseSnapshot(local,current,listingUnavailable:true);
    return _known=ReleaseSnapshot(local,remote);
  }

  void _allow(ReleaseAsset asset) {
    if (asset.historical) {
      if (_past?.any((row)=>row.resources.any((link)=>link.verified?.matches(asset)==true))==true) return;
    } else {
      final active=_known;
      if (active!=null && active.canInstall && active.remote.assets.any(asset.matches)) return;
    }
    throw const Failure(Problem.unavailable,'发布记录已更新，请重新检查版本');
  }
  File _target(ReleaseAsset asset) => File(directory.path+'/'+asset.digest+'/'+asset.name);
  Future<bool> _valid(File file,ReleaseAsset asset,[_ReleaseTransfer? job]) async {
    if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file) return false;
    final before=await file.stat();
    if (before.type!=FileSystemEntityType.file || before.size!=asset.bytes) return false;
    if (job?.paused==true) throw _cancelled;
    // A full APK/IPA can be hundreds of MB. Pass only the path to the
    // worker, and wait for it to release the file before resuming a transfer.
    final inbox=ReceivePort();
    Isolate? worker;
    try {
      final task=await Isolate.spawn<(SendPort,String,String)>(_hashPackage,
          (inbox.sendPort,file.path,asset.digest),debugName:'PureLive update SHA-256',
          onError:inbox.sendPort,onExit:inbox.sendPort);
      worker=task;
      job?.verifier=task;
      if(job?.paused==true) task.kill(priority:Isolate.immediate);
      bool? matches;
      await for(final event in inbox) {
        if(event==null) break;
        if(event is bool) matches=event;
      }
      if(job?.paused==true) throw _cancelled;
      if(matches==null) throw const FileSystemException('Update file not readable');
      final after=await file.stat();
      if(after.type!=FileSystemEntityType.file || after.size!=before.size ||
          after.modified!=before.modified || after.changed!=before.changed) {
        throw const FileSystemException('Update file changed');
      }
      return matches;
    } finally {
      if(job!=null && identical(job.verifier,worker)) job.verifier=null;
      inbox.close();
    }
  }

  static Future<void> _hashPackage((SendPort,String,String) input) async {
    final (reply,path,expected)=input;
    try {
      final hash=await sha256.bind(File(path).openRead()).first;
      reply.send(hash.toString()==expected);
    } on FileSystemException {
      // Exit without a verdict. A transient read error is not corruption.
    }
  }

  @override
  void cancel() {
    _transfer?.pause();
  }

  @override
  Future<bool> externalDownload(ReleaseAsset asset) {
    _allow(asset);
    return visit(asset.uri);
  }

  @override
  Future<String?> saveCopy(ReleaseAsset asset,{required bool Function() stillRequested}) async {
    final file=await _verified(asset);
    if (!stillRequested()) return null;
    return copyVerified(file,asset);
  }

  @override
  Future<String?> open(ReleaseAsset asset,{required bool Function() stillRequested}) async {
    final file=await _verified(asset);
    if (!stillRequested()) return null;
    return handle(file,asset,stillRequested);
  }

  Future<File> _verified(ReleaseAsset asset) async {
    _allow(asset);
    final file=_target(asset);
    if (!await _valid(file,asset)) {
      _allow(asset);
      // This is a reader. Only the transfer owns replacement of this path;
      // it may already have published a new verified file after our read.
      throw _corrupt;
    }
    _allow(asset);
    return file;
  }

  @override
  Future<void> download(ReleaseAsset asset,void Function(int bytes) progress) async {
    _allow(asset);
    final prior=_transfer;
    if (prior!=null && !prior.paused) throw const Failure(Problem.unavailable,'已有下载任务');
    final job=_ReleaseTransfer();
    _transfer=job;
    void current() {
      if (job.paused || !identical(_transfer,job)) throw _cancelled;
      _allow(asset);
    }
    try {
      if (prior!=null) await prior.done.future;
      current();
      final target=_target(asset);
      await target.parent.create(recursive:true);
      if (await target.exists() && await target.length()==asset.bytes) {
        current();
        progress(asset.bytes);
        if (await _valid(target,asset,job)) {
          current();
          return;
        }
        current();
        progress(0);
      }
      current();
      // The digest directory and full versioned name bind this partial to
      // one content identity. The entire prefix is hashed again on completion.
      final part=File(target.path+'.part');
      if (await part.exists() && await part.length()>asset.bytes) await part.delete();
      if (!await part.exists() || await part.length()<asset.bytes) {
        current();
        final http=_client();
        job.client=http;
        await _stream(http,asset,part,(bytes) {
          current();
          progress(bytes);
        },job);
      }
      current();
      progress(asset.bytes);
      if (!await _valid(part,asset,job)) {
        current();
        settings?.recordEvent(SystemEvent.invalid);
        if (await part.exists()) await part.delete();
        throw _corrupt;
      }
      current();
      // A pause arriving during the atomic rename can still leave a valid
      // complete file. The next resume will find and re-verify it.
      await part.rename(target.path);
      current();
      settings?.recordEvent(SystemEvent.verified);
    } on FileSystemException {
      if (job.paused) throw _cancelled;
      throw const Failure(Problem.unavailable,'写入更新目录失败，请检查本机剩余空间');
    } on Failure {
      if (job.paused) throw _cancelled;
      rethrow;
    } catch (_) {
      throw job.paused ? _cancelled : _network;
    } finally {
      job.client?.close(force:true);
      if (identical(_transfer,job)) _transfer=null;
      job.done.complete();
    }
  }

  Future<HttpClientResponse> _response(HttpClient http, Uri url,int offset,_ReleaseTransfer job) async {
    for (var i=0;i<5;i++) {
      if (job.paused) throw _cancelled;
      final req=await http.getUrl(url).timeout(const Duration(seconds:15));
      if (job.paused) throw _cancelled;
      req.followRedirects=false;
      req.headers.set('Accept-Encoding','identity');
      if (offset>0) req.headers.set('Range','bytes=$offset-');
      final res=await req.close().timeout(const Duration(seconds:20));
      if (![301,302,303,307,308].contains(res.statusCode)) return res;
      final location=res.headers.value('location');
      if (location==null) throw _bad;
      final next=url.resolve(location);
      if (next.scheme!='https' || next.port!=443 || next.userInfo.isNotEmpty ||
          !{'release-assets.githubusercontent.com','objects.githubusercontent.com',
            'github-releases.githubusercontent.com'}.contains(next.host)) throw _bad;
      await res.listen(null).cancel();
      url=next;
    }
    throw _network;
  }

  Future<void> _stream(HttpClient http,ReleaseAsset asset,File part,void Function(int) progress,_ReleaseTransfer job) async {
    var offset = await part.exists() ? await part.length() : 0;
    var res=await _response(http,asset.uri,offset,job);
    if (res.statusCode==416 && offset>0) {
      await res.listen(null).cancel();
      offset=0;
      res=await _response(http,asset.uri,0,job);
    }
    if (job.paused) throw _cancelled;
    final encoding=res.headers.value('content-encoding')?.trim().toLowerCase();
    if (encoding!=null && encoding!='identity') throw _bad;
    if (res.statusCode==200) {
      if (res.headers.value('content-range')!=null) throw _bad;
      offset=0;
    } else if (res.statusCode==206) {
      final range = 'bytes $offset-'+(asset.bytes-1).toString()+'/'+asset.bytes.toString();
      if (res.headers.value('content-range')!=range) throw _bad;
    } else {
      throw _network;
    }
    if (res.contentLength>=0 && res.contentLength!=asset.bytes-offset) throw _bad;
    if (job.paused) throw _cancelled;
    _allow(asset);
    final sink=await part.open(mode:offset==0?FileMode.write:FileMode.append);
    try {
      if (offset>0 && await sink.length()!=offset) throw _bad;
      progress(offset);
      final throttle=Stopwatch()..start();
      await for (final chunk in res.timeout(const Duration(seconds:25))) {
        if (job.paused) throw _cancelled;
        if (offset+chunk.length>asset.bytes) throw _bad;
        await sink.writeFrom(chunk);
        offset+=chunk.length;
        if (throttle.elapsedMilliseconds>=130 || offset==asset.bytes) {
          progress(offset);
          throttle.reset();
        }
      }
      if (offset!=asset.bytes) throw _network;
      await sink.flush();
    } finally {
      await sink.close();
    }
  }
}

/// Settle file operations in request order, even when a new page resumes a
/// task whose previous page has already cancelled its network request.
final class _ReleaseTransfer {
  final done = Completer<void>();
  bool paused = false;
  HttpClient? client;
  Isolate? verifier;
  void pause() {
    if (paused) return;
    paused = true;
    verifier?.kill(priority:Isolate.immediate);
    client?.close(force:true);
  }
}
