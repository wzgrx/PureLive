part of 'playlist_relay.dart';

typedef _Replacement = ({Line line, bool Function() current});

/// A single ready address, usable only by the stream that created the local
/// endpoint. Never forward new headers or accept a different upstream origin.
final class _RelayRefresh {
  _RelayRefresh(this.original);
  final Line original;
  _Replacement? _pending;
  Uri? active;
  LiveSequence? last;
  Future<Uint8List?>? reading;

  void offer(Line line, bool Function() current) {
    if (!line.canContinue(original) || line.uri == (active ?? original.uri)) return;
    _pending = (line:line, current:current);
  }

  bool available(_Replacement entry) =>
      entry.current() && entry.line.validity?.expired(DateTime.now()) != true;

  _Replacement? take() {
    final item = _pending;
    _pending = null;
    return item != null && available(item) ? item : null;
  }

  /// Polling players can request the root at nearly the same time. A switch
  /// reads and validates the replacement once, then shares that exact reply.
  Future<Uint8List?>? roll(_LocalHls owner) {
    if (reading != null) return reading;
    final previous = last;
    if (previous == null) return null;
    final item = take();
    if (item == null) return null;
    var pending = true;
    return reading = _read(owner,item,previous,()=>pending)
        .timeout(const Duration(seconds: 3), onTimeout:()=>null)
        .whenComplete(() { pending = false; reading = null; });
  }

  Future<Uint8List?> _read(_LocalHls owner, _Replacement item, LiveSequence previous,
      bool Function() pending) async {
    try {
      final response = await owner._request(item.line.uri);
      if (response.statusCode != 200 || response.contentLength > 262144 || owner._closed || !pending()) {
        await response.listen((_) {},onError:(Object _) {}).cancel();
        return null;
      }
      final buffer = BytesBuilder(copy:false);
      await for (final chunk in response.timeout(const Duration(seconds: 5))) {
        if (!pending() || owner._closed || buffer.length + chunk.length > 262144) return null;
        buffer.add(chunk);
      }
      final raw = utf8.decode(buffer.takeBytes());
      final next = LiveSequence.read(raw,item.line.uri,owner._accepts);
      if (!pending() || owner._closed || !identical(last,previous) || next == null ||
          !next.continues(previous) || !available(item)) return null;
      final body = utf8.encode(owner._rewrite(item.line.uri,raw,identity:owner._master,sequence:next));
      last = next;
      active = item.line.uri;
      return body;
    } catch (_) {
      // A failed handoff leaves the original playlist in use.
      return null;
    }
  }
}
