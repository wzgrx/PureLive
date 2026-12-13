import 'dart:async';
import 'package:http/io_client.dart';
import 'routes.dart';
import 'dart:collection';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:http/http.dart' as http;

/// Delays short-lived cards for one scroll frame. A request belongs to
/// the set of mounted cards asking for it, not to the entire application.
final class CoverPool implements Covers {
  CoverPool({this.settings,this.parallel = 6, this.maxBytes = 12582912})
      : assert(parallel > 0), assert(maxBytes > 0);
  final int parallel, maxBytes;
  final Library? settings;
  late final _client = IOClient(routed(settings));
  final _jobs = <Uri,_Load>{};
  final _queue = ListQueue<_Load>();
  final _cache = <Uri,(DateTime,Uint8List)>{};
  int _used = 0, _active = 0;
  bool _closed = false;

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
      if (identical(_jobs[uri],load)) _jobs.remove(uri);
      _queue.remove(load);
      load.cancel();
    });
  }

  void _pump() {
    while (!_closed && _active < parallel && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      if (job.cancelled) continue;
      _active++;
      unawaited(_fetch(job));
    }
  }

  Future<void> _fetch(_Load job) async {
    final uri = job.uri;
    final deadline = Timer(const Duration(seconds:10),job.cancel);
    Uint8List? image;
    try {
      final request = http.AbortableRequest('GET',uri,abortTrigger:job.abort.future);
      request.maxRedirects = 3;
      request.headers['Accept'] = 'image/webp,image/png,image/jpeg,image/*';
      final response = await _client.send(request);
      final type = response.headers['content-type']?.split(';').first.toLowerCase();
      if (response.statusCode != 200 || (response.contentLength ?? 0) > 4194304 ||
          type != null && !type.startsWith('image/') && type != 'application/octet-stream') {
        job.cancel();
        return;
      }
      final buffer = BytesBuilder(copy:false);
      await for (final part in response.stream) {
        if (job.cancelled || buffer.length + part.length > 4194304) {
          job.cancel();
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
      _active--;
      _pump();
    }
  }

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    for (final job in _jobs.values) { job.cancel(); }
    _jobs.clear();
    _queue.clear();
    _cache.clear();
    _used = 0;
    _client.close();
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
