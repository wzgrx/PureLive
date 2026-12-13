import 'dart:async';
import 'routes.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';

/// Only public release data is sent over this transport. Never attach a
/// broadcaster's cookies, referer or credentials to update requests.
final class GithubReleases implements ReleaseChannel {
  final Library? settings;
  GithubReleases(this.directory,{this.settings,required this.identify,required this.platform,
    required this.abi,required this.handle,required this.visit,
    required this.storage,required this.copyVerified});
  @override
  final ReleaseStorage storage;
  final Future<String?> Function(File,ReleaseAsset) copyVerified;
  final Directory directory;
  final Future<ReleaseNumber> Function() identify;
  final String platform,abi;
  final Future<String?> Function(File,ReleaseAsset) handle;
  final Future<bool> Function(Uri) visit;
  static const _repo = '/wzgrx/PureLive';
  static const _bad = Failure(Problem.malformed,'更新数据格式异常，请稍后重试');
  static const _cancelled = Failure(Problem.cancelled,'下载已暂停，可继续下载');
  static const _corrupt = Failure(Problem.malformed,'安装包校验未通过，已丢弃，请重新下载');
  static const _network = Failure(Problem.transport,'连接 GitHub 失败，请检查网络后重试');

  ReleaseNumber? _local;
  ReleaseSnapshot? _known;
  List<PublishedRelease>? _past;
  Future<ReleaseSnapshot>? _reading;
  Future<List<PublishedRelease>>? _loading;
  HttpClient? _transfer;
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

  bool _official(Uri? page) => page != null && page.scheme=='https' &&
      page.host=='github.com' && page.port==443 && page.userInfo.isEmpty &&
      !page.hasQuery && !page.hasFragment && !page.path.contains('%2F');
  String? _tag(Uri? page) {
    if (!_official(page)) return null;
    final parts = page!.pathSegments;
    return parts.length == 5 && parts.take(4).join('/')=='wzgrx/PureLive/releases/tag' &&
        RegExp(r'^[0-9a-zA-Z][0-9a-zA-Z.+_-]{0,79}$').hasMatch(parts.last) ? parts.last : null;
  }
  @override
  Future<bool> browse(Uri page) async => (_tag(page)!=null ||
      page.toString()=='https://github.com$_repo/releases') && await visit(page);

  PackageAction? _action(String name) {
    final lower = name.toLowerCase();
    if (platform=='android' && lower.contains('-android-') && lower.endsWith('.apk') &&
        (lower.contains('-$abi-') || lower.endsWith('-$abi.apk') || lower.contains('-universal-'))) {
      return PackageAction.android;
    }
    if (platform=='windows' && lower.contains('-windows-$abi-')) {
      if (lower.endsWith('-setup.exe')) return PackageAction.setup;
      if (lower.endsWith('.zip')) return PackageAction.reveal;
    }
    if (platform=='macos' && lower.contains('-macos-') &&
        (lower.contains('-universal.') || lower.contains('-$abi.')) &&
        (lower.endsWith('.dmg') || lower.endsWith('.zip'))) return PackageAction.reveal;
    if (platform=='linux' && lower.contains('-linux-$abi.') &&
        (lower.endsWith('.tar.gz') || lower.endsWith('.deb') ||
          lower.endsWith('.appimage'))) return PackageAction.reveal;
    if (platform=='ios' && lower.contains('-ios-') && lower.endsWith('.ipa')) return PackageAction.export;
    return null;
  }

  ReleaseAsset? _asset(Object? item,String tag,ReleaseNumber number) {
    if (item is! Map) return null;
    final name = item['name'], bytes = item['size_bytes'], digest = item['sha256'];
    if (name is! String || !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,179}$').hasMatch(name) ||
        !name.contains('-'+number.version+'-'+number.build.toString()+'-') ||
        bytes is! int || bytes < 1 || bytes > 2147483648 || digest is! String ||
        !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(digest)) return null;
    final url = Uri.tryParse(item['url'].toString());
    if (url==null || !_official(url) || url.pathSegments.length != 6 ||
        url.pathSegments.take(4).join('/')!='wzgrx/PureLive/releases/download' ||
        url.pathSegments[4]!=tag || url.pathSegments.last!=name) return null;
    final action = _action(name);
    return action == null ? null : ReleaseAsset(name,url,bytes,digest.toLowerCase(),action);
  }

  PublishedRelease? _parse(Object? data,{bool latest=false}) {
    if (data is! Map || data['prerelease']==true || data['draft']==true) return null;
    final number=ReleaseNumber.read(data['version'].toString(),data['build_number']);
    if (number == null || (latest && number.build==0)) return null;
    final page=Uri.tryParse(data[latest?'download_url':'github'].toString());
    final tag = _tag(page);
    if (latest && tag == null) return null;
    final files = <ReleaseAsset>[];
    if (tag!=null && data['files'] is List && number.build>0) {
      for (final item in (data['files'] as List).take(80)) {
        final asset = _asset(item,tag,number);
        if (asset!=null && !files.any((f)=>f.name==asset.name)) files.add(asset);
      }
      files.sort((a,b) => a.action.index.compareTo(b.action.index));
    }
    final text = data[latest?'version_desc':'changelog'];
    return PublishedRelease(number,tag==null ? Uri.parse('https://github.com$_repo/releases') : page!,
        text is String ? text.trim() : '',date:data['date']?.toString() ?? '',
        assets:List.unmodifiable(files));
  }

  @override
  Future<List<PublishedRelease>> history({bool refresh=false}) async {
    if (!refresh && _past!=null) return _past!;
    return _loading ??= _releases().whenComplete(() { _loading=null; });
  }
  Future<List<PublishedRelease>> _releases() async {
    final data = await _read('releases');
    if (data is! List) throw _bad;
    final rows=<String,PublishedRelease>{};
    for (final item in data) {
      final r=_parse(item);
      if (r!=null) rows.putIfAbsent(r.number.id,()=>r);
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
    } catch (_) {
      settings?.recordEvent(SystemEvent.updateError);
      rethrow;
    }
  }
  Future<ReleaseSnapshot> _query() async {
    final local = await installed();
    final data=await _read('version');
    if (data is! Map || data['prerelease']==true) throw _bad;
    final platforms=data['platforms'];
    if (platforms is Map && !platforms.containsKey(platform)) {
      throw const Failure(Problem.unsupported,'正式版尚未提供当前平台的更新');
    }
    var remote = _parse(platforms is Map ? platforms[platform] : data,latest:true);
    if (remote==null) throw _bad;
    if (_known!=null && _known!.remote.number.compareTo(remote.number)>0) {
      throw const Failure(Problem.unavailable,'收到较旧的发布记录，保留上次检查结果');
    }
    if (remote.number.compareTo(local)>0) {
      final historyRows=await history(refresh:true);
      final current=remote;
      final release=historyRows.where((r)=>r.number.compareTo(current.number)==0 &&
          _tag(r.page)==_tag(current.page)).firstOrNull;
      if (release!=null) {
        remote=PublishedRelease(current.number,current.page,
            current.notes.isEmpty ? release.notes : current.notes,
            date:release.date,assets:release.assets);
      }
    }
    return _known=ReleaseSnapshot(local,remote);
  }

  void _allow(ReleaseAsset asset) {
    final active=_known;
    if (active==null || !active.newer || !active.remote.assets.any((item)=>
        item.uri==asset.uri && item.name==asset.name && item.digest==asset.digest &&
        item.bytes==asset.bytes && item.action==asset.action)) {
      throw const Failure(Problem.unavailable,'发布记录已更新，请重新检查版本');
    }
  }
  File _target(ReleaseAsset asset) => File(directory.path+'/'+asset.digest+'/'+asset.name);
  Future<bool> _valid(File file,ReleaseAsset asset) async =>
      await file.exists() && await file.length()==asset.bytes &&
      (await sha256.bind(file.openRead()).first).toString()==asset.digest;

  @override
  void cancel() {
    _paused=true;
    _transfer?.close(force:true);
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
      if (await file.exists()) await file.delete();
      throw _corrupt;
    }
    _allow(asset);
    return file;
  }

  @override
  Future<void> download(ReleaseAsset asset,void Function(int bytes) progress) async {
    _allow(asset);
    if (_transfer!=null) throw const Failure(Problem.unavailable,'已有下载任务');
    final http = _transfer = _client();
    _paused = false;
    try {
      final target=_target(asset);
      await target.parent.create(recursive:true);
      if (await _valid(target,asset)) {
        if (_paused) throw _cancelled;
        _allow(asset);
        progress(asset.bytes);
        return;
      }
      final part=File(target.path+'.part');
      if (await part.exists() && await part.length()>asset.bytes) await part.delete();
      if (!await part.exists() || await part.length()<asset.bytes) {
        await _stream(http,asset,part,progress);
      }
      if (_paused) throw _cancelled;
      if (!await _valid(part,asset)) {
        settings?.recordEvent(SystemEvent.invalid);
        if (await part.exists()) await part.delete();
        throw _corrupt;
      }
      _allow(asset);
      if (_paused) throw _cancelled;
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      settings?.recordEvent(SystemEvent.verified);
    } on FileSystemException {
      throw const Failure(Problem.unavailable,'写入更新目录失败，请检查本机剩余空间');
    } on Failure {
      if (_paused) throw _cancelled;
      rethrow;
    } catch (_) {
      throw _paused ? _cancelled : _network;
    } finally {
      http.close(force:true);
      _transfer=null;
    }
  }
  bool _paused=false;

  Future<HttpClientResponse> _response(HttpClient http, Uri url,int offset) async {
    for (var i=0;i<5;i++) {
      if (_paused) throw _cancelled;
      final req=await http.getUrl(url).timeout(const Duration(seconds:15));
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

  Future<void> _stream(HttpClient http,ReleaseAsset asset,File part,void Function(int) progress) async {
    var offset = await part.exists() ? await part.length() : 0;
    var res=await _response(http,asset.uri,offset);
    if (res.statusCode==416 && offset>0) {
      await res.listen(null).cancel();
      offset=0;
      res=await _response(http,asset.uri,0);
    }
    if (res.statusCode==200) {
      offset=0;
    } else if (res.statusCode==206) {
      final range = 'bytes $offset-'+(asset.bytes-1).toString()+'/'+asset.bytes.toString();
      if (res.headers.value('content-range')!=range) throw _bad;
    } else {
      throw _network;
    }
    if (res.contentLength>=0 && res.contentLength!=asset.bytes-offset) throw _bad;
    final sink=await part.open(mode:offset==0?FileMode.write:FileMode.append);
    try {
      progress(offset);
      final throttle=Stopwatch()..start();
      await for (final chunk in res.timeout(const Duration(seconds:25))) {
        if (_paused) throw _cancelled;
        if (offset+chunk.length>asset.bytes) throw _bad;
        await sink.writeFrom(chunk);
        offset+=chunk.length;
        if (throttle.elapsedMilliseconds>=130 || offset==asset.bytes) {
          progress(offset);
          throttle.reset();
        }
      }
      if (offset!=asset.bytes) throw _network;
    } finally {
      await sink.close();
    }
  }
}
