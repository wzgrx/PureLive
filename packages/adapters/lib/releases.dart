import 'dart:async';
import 'routes.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';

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
  final Future<String?> Function(File,ReleaseAsset) handle;
  final Future<bool> Function(Uri) visit;
  static const _repo = '/wzgrx/PureLive';
  static const _bad = Failure(Problem.malformed,'更新数据格式异常，请稍后重试');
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

  static const _historyRepositories = {
    'wzgrx/PureLive', 'wzgrx/pure_live', 'liuchuancong/pure_live',
  };
  static final _filename = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._+-]{0,179}$');

  bool _official(Uri? page) => page != null && page.scheme=='https' &&
      page.host=='github.com' && page.port==443 && page.userInfo.isEmpty &&
      !page.hasQuery && !page.hasFragment &&
      // Some archived asset names contain a literal '+' escaped by GitHub.
      // Compare decoded components below. Encoded slashes remain invalid.
      !page.path.replaceAll(RegExp('%2b',caseSensitive:false),'+').contains('%');

  String? _tag(Uri? page,{bool historical=false}) {
    if (!_official(page)) return null;
    final parts = page!.pathSegments;
    if (parts.length != 5 || parts[2]!='releases' || parts[3]!='tag' ||
        !_historyRepositories.contains(parts.take(2).join('/')) ||
        !historical && '/'+parts.take(2).join('/')!=_repo) return null;
    return ReleaseNumber.read(parts.last,null)==null ? null : parts.last;
  }

  @override
  Future<bool> browse(Uri page) async {
    final history = _past?.any((r)=>r.resources.any((file)=>file.uri==page))==true;
    if (!history && _tag(page,historical:true)==null &&
        page.toString()!='https://github.com$_repo/releases' &&
        page.toString()!='https://github.com$_repo') return false;
    return visit(page);
  }

  PackageAction? _action(String name) {
    final lower = name.toLowerCase();
    if (platform=='android' && RegExp(r'-android-(?:arm64-v8a|armeabi-v7a|x86_64|universal)(?:-release)?\.apk$').hasMatch(lower) &&
        (lower.contains('-android-$abi-') || lower.endsWith('-android-$abi.apk') ||
        lower.contains('-android-universal-') || lower.endsWith('-android-universal.apk'))) {
      return PackageAction.android;
    }
    if (platform=='windows') {
      if (lower.endsWith('-windows-$abi-setup.exe')) return PackageAction.setup;
      if (lower.endsWith('-windows-$abi-portable.zip') ||
          lower.endsWith('-windows-$abi.msix')) return PackageAction.reveal;
    }
    if (platform=='macos' &&
        (lower.contains('-macos-universal.') || lower.contains('-macos-$abi.')) &&
        (lower.endsWith('.dmg') || lower.endsWith('.zip'))) return PackageAction.reveal;
    if (platform=='linux' && lower.contains('-linux-$abi.') &&
        (lower.endsWith('.tar.gz') || lower.endsWith('.deb') ||
          lower.endsWith('.appimage'))) return PackageAction.reveal;
    if (platform=='ios' && lower.contains('-ios-') && lower.endsWith('.ipa')) return PackageAction.export;
    return null;
  }

  // A history link stays attached to the repository and tag that originally
  // published it. Never turn an archived project URL into a current installer.
  Uri? _resourceUrl(Map item, Uri page) {
    final raw = item['url'], name = item['name'];
    if (raw is! String || name is! String || !_filename.hasMatch(name)) return null;
    final url = Uri.tryParse(raw);
    if (url==null || !_official(url)) return null;
    final release = page.pathSegments, parts = url.pathSegments;
    if (parts.length!=6 || parts.take(3).join('/')!=release.take(3).join('/') ||
        parts[3]!='download' || parts[4]!=release.last || parts.last!=name) return null;
    return url;
  }

  ReleaseAsset? _asset(Map item,Uri url,ReleaseNumber number) {
    final name = item['name'] as String;
    final bytes = item['size_bytes'], digest = item['sha256'];
    if (!name.startsWith('PureLive-'+number.version+'-'+number.build.toString()+'-') ||
        bytes is! int || bytes<1 || bytes>2147483648 || digest is! String ||
        !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(digest)) return null;
    final action = _action(name);
    return action==null ? null : ReleaseAsset(name,url,bytes,digest.toLowerCase(),action);
  }

  bool _published(Map data) =>
      (!data.containsKey('prerelease') || data['prerelease']==false) &&
      (!data.containsKey('draft') || data['draft']==false);

  PublishedRelease? _parse(Object? data,{bool latest=false}) {
    if (data is! Map || !_published(data)) return null;
    final build = data['build_number'];
    if (data.containsKey('build_number') &&
        (build is! int && build is! String || !RegExp(r'^[1-9]\d{0,9}$').hasMatch(build.toString()))) return null;
    final declared = ReleaseNumber.read(data['version'].toString(),build);
    if (declared==null || latest && (build==null || declared.build<1)) return null;
    final page = Uri.tryParse(data[latest?'download_url':'github'].toString());
    final tag = _tag(page,historical:!latest);
    final named = tag==null ? null : ReleaseNumber.read(tag,null);
    if (named==null || page==null || named.version!=declared.version ||
        named.build!=0 && declared.build!=0 && named.build!=declared.build) return null;

    final items = data['files'];
    final Iterable<Map> records = !latest && items is List ? items.whereType<Map>().take(100) : const <Map>[];
    final links = <String,({Map row,Uri url})>{};
    final repeated = <String>{};
    final builds = <int>{};
    final stamp = RegExp('^PureLive-'+RegExp.escape(declared.version)+r'-([1-9]\d{0,9})-');
    for (final item in records) {
      final url = _resourceUrl(item,page);
      if (url==null) continue;
      final name = item['name'] as String;
      if (links.containsKey(name)) repeated.add(name);
      links[name] = (row:item,url:url);
      final n = int.tryParse(stamp.firstMatch(name)?.group(1)??'');
      if (n!=null && n<=0x7fffffff) builds.add(n);
    }
    final number = declared.build>0 ? declared : named.build>0 ? named :
        builds.length==1 ? ReleaseNumber(declared.major,declared.minor,declared.patch,builds.single) : declared;
    final files = <ReleaseAsset>[];
    final resources = <ReleaseResource>[];
    for (final entry in links.entries) {
      if (repeated.contains(entry.key)) continue;
      final item=entry.value;
      final file=number.build>0 && _tag(page)!=null
          ? _asset(item.row,item.url,number) : null;
      if (file!=null) files.add(file);
      resources.add(ReleaseResource(entry.key,item.url,verified:file?.fromHistory));
    }
    files.sort((a,b) {
      if (platform=='windows' && preferPortable) {
        final zipA=a.name.toLowerCase().endsWith('-portable.zip');
        final zipB=b.name.toLowerCase().endsWith('-portable.zip');
        if (zipA!=zipB) return zipA?-1:1;
      }
      final action=a.action.index.compareTo(b.action.index);
      if (action!=0) return action;
      final universal=a.name.contains('universal') ? 1 : 0;
      final other=b.name.contains('universal') ? 1 : 0;
      return universal!=other ? universal.compareTo(other) : a.name.compareTo(b.name);
    });
    resources.sort((a,b) {
      if ((a.verified==null)!=(b.verified==null)) return a.verified==null?1:-1;
      return a.name.compareTo(b.name);
    });
    final text = data[latest?'version_desc':'changelog'];
    return PublishedRelease(number,page,text is String ? text.trim() : '',
        date:data['date']?.toString()??'',assets:List.unmodifiable(files),
        resources:List.unmodifiable(resources));
  }

  bool _offered(ReleaseAsset file,Map manifest) {
    if (platform=='android') {
      final abis=manifest['android_abis'];
      if (abis!=null && abis is! List) return false;
      final available=abis is List ? abis : const ['arm64-v8a'];
      if (file.name.toLowerCase().contains('-android-universal')) return true;
      return available.contains(abi);
    }
    if (file.name.toLowerCase().endsWith('.msix')) return manifest['windows_msix_available']==true;
    return true;
  }

  @override
  Future<List<PublishedRelease>> history({bool refresh=false}) async {
    if (!refresh && _past!=null) return _past!;
    return _loading ??= _releases().whenComplete(() { _loading=null; });
  }
  Future<List<PublishedRelease>> _releases() async {
    final reply = await _read('releases');
    final data = reply is Map ? reply['releases'] : reply;
    if (data is! List || data.length>10000) throw _bad;
    final rows=<String,PublishedRelease>{};
    for (final item in data) {
      final r=_parse(item);
      if (r==null) continue;
      final key=r.number.id, old=rows[key];
      if (old==null) {
        rows[key]=r;
      } else {
        // A repeated build identity is not evidence that either set of
        // packages is current. Preserve its notes and page, skip downloads.
        rows[key]=PublishedRelease(old.number,old.page,old.notes,date:old.date);
      }
    }
    if (rows.isEmpty) throw _bad;
    final sorted = rows.values.toList()..sort((a,b)=>b.number.compareTo(a.number));
    return _past=List.unmodifiable(sorted);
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
    if (data is! Map || !_published(data)) throw _bad;
    final platforms=data['platforms'];
    if (platforms!=null && platforms is! Map) throw _bad;
    final own=platforms is Map ? platforms[platform] : null;
    if (platforms is Map && !platforms.containsKey(platform)) {
      throw const Failure(Problem.unsupported,'正式版尚未提供当前平台的更新');
    }
    if (platforms is Map && own is! Map) throw _bad;
    final manifest={...data,if (own is Map) ...own};
    final current=_parse(manifest,latest:true);
    if (current==null) throw _bad;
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
    final release=historyRows.where((r)=>r.number.compareTo(current.number)==0 &&
        _tag(r.page)==_tag(current.page)).firstOrNull;
    if (release==null) return _known=ReleaseSnapshot(local,current,listingUnavailable:true);
    final remote=PublishedRelease(current.number,current.page,
        current.notes.isEmpty ? release.notes : current.notes,
        date:release.date,assets:List.unmodifiable(release.assets.where((item)=>_offered(item,manifest))));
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
  Future<String?> saveCopy(ReleaseAsset asset) async {
    final file=await _verified(asset);
    return copyVerified(file,asset);
  }

  @override
  Future<String?> open(ReleaseAsset asset) async => handle(await _verified(asset),asset);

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
