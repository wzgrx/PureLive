import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart' show sha256;
import 'package:http/io_client.dart';
import 'routes.dart';
import 'dart:collection';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:http/http.dart' as http;

part 'cover_files.dart';

/// Delays short-lived cards for one scroll frame. A request belongs to
/// the set of mounted cards asking for it, not to the entire application.
final class CoverPool implements ManagedCovers,ReclaimableCovers {
  CoverPool({this.settings,this.parallel = 6,this.maxBytes = 12582912,Future<Directory> Function()? directory})
      : _disk=directory==null?null:_CoverFiles(directory),assert(parallel > 0),assert(maxBytes > 0);
  final _CoverFiles? _disk;
  @override
  Future<ImageStorage> usage({bool clear=false}) async {
    if (clear && !_closed) _retireImages();
    ({int bytes,int entries})? info;
    try {
      info=await _disk?.measure(clear);
    } catch (_) {
      info=null;
    } finally {
      if (clear && !_closed && _refreshes.hasListener) _refreshes.add(null);
    }
    return (memory:_used,count:_cache.length,bytes:info?.bytes??0,files:info?.entries??0,available:info!=null);
  }
  final int parallel, maxBytes;
  Timer? _pressure;
  int get _lanes=>_pressure!=null && parallel>2?2:parallel;
  @override
  void trimMemory() {
    if(_closed) return;
    _pressure?.cancel();
    _pressure=Timer(const Duration(seconds:45),() {
      _pressure=null;
      _pump();
    });
    _cache.clear();
    _used=0;
    for(final client in _idle) { client.close(); }
    _idle.clear();
    // Do not bump the cover revision, clear the disk cache, or cancel active
    // visible loads. A queued replacement must not blank the existing card.
  }
  final Library? settings;
  // One reusable connection pool per occupied lane. A cancelled connect
  // must be interruptible even before IOClient receives its HttpClientRequest.
  final _idle=<IOClient>[];
  final _active=<_Load,IOClient>{};
  final _jobs = <Uri,_Load>{};
  final _queue = ListQueue<_Load>();
  final _cache = <Uri,(DateTime,Uint8List)>{};
  int _used=0;
  bool _closed = false;
  final _refreshes=StreamController<void>.broadcast();
  @override Stream<void> get refreshes=>_refreshes.stream;
  int _revision=0;
  @override int get refreshRevision=>_revision;
  @override void refreshVisible({bool manual=false}) {
    if (_closed) return;
    if (manual) _retireImages();
    if (!_closed && _refreshes.hasListener) _refreshes.add(null);
  }

  void _retireImages() {
    _revision++;
    _cache.clear();
    _used=0;
    // Drop waiting work first. Cancelling one active request normally starts
    // the next item immediately, which would reconnect an obsolete page.
    _queue.clear();
    for(final load in _jobs.values.toList()) {
      _cancel(load);
    }
  }

  @override
  CoverRequest watch(Uri uri)=>_watch(uri,false);
  @override
  CoverRequest renew(Uri uri)=>_watch(uri,true);

  CoverRequest _watch(Uri uri,bool renew) {
    if (_closed || !{'https','http'}.contains(uri.scheme) || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.toString().length > 8192) {
      return (image:Future<Uint8List?>.value(),release:() {});
    }
    final old = _cache.remove(uri);
    if (old != null) {
      if (!renew && old.$1.isAfter(DateTime.now())) {
        _cache[uri] = old;
        return (image:Future<Uint8List?>.value(old.$2),release:() {});
      }
      _used -= old.$2.length;
    }
    final previous=_jobs[uri];
    if (previous!=null && previous.epoch!=_revision) _cancel(previous);
    final load = _jobs.putIfAbsent(uri,() {
      final job = _Load(uri,_revision);
      job.wait = Timer(const Duration(milliseconds:45),() {
        if (job.cancelled || _closed) return;
        _queue.addLast(job);
        _pump();
      });
      return job;
    });
    if (renew) load.force=true;
    load.watchers++;
    bool attached = true;
    return (image:load.result.future,release:() {
      if (!attached) return;
      attached = false;
      if (--load.watchers > 0 || load.result.isCompleted) return;
      // A replacement card can subscribe during the same layout pass.
      scheduleMicrotask(() {
        if(load.watchers==0 && !load.result.isCompleted) _cancel(load);
      });
    });
  }

  void _cancel(_Load load) {
    if(load.cancelled) return;
    if(identical(_jobs[load.uri],load)) _jobs.remove(load.uri);
    _queue.remove(load);
    load.cancel();
    _active.remove(load)?.close();
    _pump();
  }

  void _pump() {
    while (!_closed && _active.length<_lanes && _queue.isNotEmpty) {
      final job=_queue.removeFirst();
      if(job.cancelled) continue;
      if(job.watchers==0) {
        if(identical(_jobs[job.uri],job)) _jobs.remove(job.uri);
        job.cancel();
        continue;
      }
      final client=_idle.isEmpty ? IOClient(routed(settings)
          ..connectionTimeout=const Duration(seconds:7)
          ..idleTimeout=const Duration(seconds:12)) : _idle.removeLast();
      _active[job]=client;
      unawaited(_fetch(job,client));
    }
  }

  void _remember(_Load job,Uint8List image,DateTime expiry) {
    if (_pressure!=null || job.epoch!=_revision || image.length>maxBytes || job.cancelled || _closed) return;
    final old=_cache.remove(job.uri);
    if (old!=null) _used-=old.$2.length;
    while (_cache.isNotEmpty && (_cache.length>=140 || _used+image.length>maxBytes)) {
      _used-=_cache.remove(_cache.keys.first)!.$2.length;
    }
    final until=DateTime.now().add(const Duration(seconds:50));
    _cache[job.uri]=(expiry.isBefore(until)?expiry:until,image);
    _used+=image.length;
  }

  Duration? _lifetime(Map<String,String> headers) {
    final policy=headers['cache-control']?.toLowerCase()??'';
    if (RegExp(r'\b(no-store|private|no-cache)\b').hasMatch(policy) ||
        headers.containsKey('set-cookie') || headers.containsKey('vary') &&
        headers['vary']!.toLowerCase().trim()!='accept-encoding') return null;
    final age=int.tryParse(headers['age']??'0')??0;
    final maxAge=RegExp(r'(?:^|,)\s*max-age\s*=\s*"?(\d+)',caseSensitive:false).firstMatch(policy);
    if (maxAge==null) return null;
    final seconds=(int.tryParse(maxAge[1]!)??0)-age.clamp(0,2147483647);
    if (seconds<=0) return null;
    return Duration(seconds:seconds.clamp(1,43200).toInt());
  }

  Future<void> _fetch(_Load job,IOClient client) async {
    final uri=job.uri;
    final deadline=Timer(const Duration(seconds:10),()=>_cancel(job));
    Uint8List? image;
    try {
      if (!job.force && _disk!=null && _CoverFiles.eligible(uri)) {
        var expired=false;
        final saved=await _disk.read(uri,abandoned:()=>expired || job.cancelled ||
            job.force || job.epoch!=_revision).timeout(const Duration(milliseconds:140),onTimeout:(){
          expired=true;
          return null;
        });
        if (job.cancelled || _closed) return;
        if (saved!=null && !job.force && job.epoch==_revision) {
          image=saved.$1;
          _remember(job,image,saved.$2);
          return;
        }
      }
      final request = http.AbortableRequest('GET',uri,abortTrigger:job.abort.future);
      if (job.force) request.headers['Cache-Control']='no-cache';
      request.maxRedirects = 3;
      request.headers['Accept'] = 'image/webp,image/png,image/jpeg,image/*';
      final response=await client.send(request);
      if(job.cancelled || _closed) return;
      final type = response.headers['content-type']?.split(';').first.toLowerCase();
      if (response.statusCode != 200 || (response.contentLength ?? 0) > 4194304 ||
          type != null && !type.startsWith('image/') && type != 'application/octet-stream') {
        _cancel(job);
        return;
      }
      final buffer = BytesBuilder(copy:false);
      await for (final part in response.stream) {
        if (job.cancelled || buffer.length + part.length > 4194304) {
          _cancel(job);
          return;
        }
        buffer.add(part);
      }
      if (job.cancelled || _closed || buffer.length == 0) return;
      image = buffer.takeBytes();
      final lifetime=_lifetime(response.headers);
      final policy=response.headers['cache-control']?.toLowerCase()??'';
      final vary=response.headers['vary']?.trim().toLowerCase();
      if (lifetime!=null || policy.isEmpty && !response.headers.containsKey('set-cookie') &&
          (vary==null || vary=='accept-encoding')) {
        _remember(job,image,DateTime.now().add(lifetime??const Duration(seconds:50)));
      }
      if (job.epoch==_revision && lifetime!=null && type!=null &&
          const {'image/png','image/jpeg','image/webp','image/gif','image/avif'}.contains(type)) {
        if(_pressure==null) {
          _disk?.store(uri,image,lifetime);
        } else if(job.force) {
          _disk?.forget(uri);
        }
      } else if (job.force && _disk!=null && _CoverFiles.eligible(uri)) {
        // A once cacheable cover can switch to a private or no-store reply.
        _disk.forget(uri);
      }
    } catch (_) {
      image = null;
    } finally {
      deadline.cancel();
      if (identical(_jobs[uri],job)) _jobs.remove(uri);
      if (!job.result.isCompleted) job.result.complete(image);
      // A cancellation has already closed and retired its lane. A late
      // response cannot decrement or replace a successor's active request.
      if(_active.remove(job)!=null) {
        if(!_closed && _pressure==null && !job.cancelled && image!=null) {
          _idle.add(client);
        } else {
          client.close();
        }
        _pump();
      }
    }
  }

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    _pressure?.cancel();
    _pressure=null;
    _disk?.closed=true;
    unawaited(_refreshes.close());
    for(final job in _jobs.values.toList()) { _cancel(job); }
    for(final client in _idle) {client.close();}
    _idle.clear();
    _queue.clear();
    _cache.clear();
    _used=0;
  }
}

final class _Load {
  _Load(this.uri,this.epoch);
  final int epoch;
  bool force=false;
  final Uri uri;
  final abort = Completer<void>();
  final result = Completer<Uint8List?>();
  Timer? wait;
  int watchers = 0;
  bool get cancelled => abort.isCompleted;
  void cancel() {
    wait?.cancel();
    if (!abort.isCompleted) abort.complete();
    if (!result.isCompleted) result.complete(null);
  }
}
