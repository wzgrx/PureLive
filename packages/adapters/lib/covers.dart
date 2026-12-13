import 'dart:async';
import 'package:http/io_client.dart';
import 'routes.dart';
import 'dart:collection';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:http/http.dart' as http;

/// Delays short-lived cards for one scroll frame. A request belongs to
/// the set of mounted cards asking for it, not to the entire application.
final class CoverPool implements RefreshableCovers {
  CoverPool({this.settings,this.parallel = 6, this.maxBytes = 12582912})
      : assert(parallel > 0), assert(maxBytes > 0);
  final int parallel, maxBytes;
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
    if (manual) {
      _cache.clear();
      _used=0;
      _revision++;
    }
    if (!_closed && _refreshes.hasListener) _refreshes.add(null);
  }

  @override
  CoverRequest watch(Uri uri) {
    if (_closed || !{'https','http'}.contains(uri.scheme) || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.toString().length > 8192) {
      return (image:Future<Uint8List?>.value(),release:() {});
    }
    final old = _cache.remove(uri);
    if (old != null) {
      if (DateTime.now().difference(old.$1) < const Duration(seconds:50)) {
        _cache[uri] = old;
        return (image:Future<Uint8List?>.value(old.$2),release:() {});
      }
      _used -= old.$2.length;
    }
    final load = _jobs.putIfAbsent(uri,() {
      final job = _Load(uri);
      job.wait = Timer(const Duration(milliseconds:45),() {
        if (job.cancelled || _closed) return;
        _queue.addLast(job);
        _pump();
      });
      return job;
    });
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
    while (!_closed && _active.length<parallel && _queue.isNotEmpty) {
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

  Future<void> _fetch(_Load job,IOClient client) async {
    final uri=job.uri;
    final deadline=Timer(const Duration(seconds:10),()=>_cancel(job));
    Uint8List? image;
    try {
      final request = http.AbortableRequest('GET',uri,abortTrigger:job.abort.future);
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
      if (image.length <= maxBytes) {
        while (_cache.isNotEmpty && (_cache.length >= 140 || _used + image.length > maxBytes)) {
          _used -= _cache.remove(_cache.keys.first)!.$2.length;
        }
        _cache[uri] = (DateTime.now(),image);
        _used += image.length;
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
        if(!_closed && !job.cancelled && image!=null) {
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
  _Load(this.uri);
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
