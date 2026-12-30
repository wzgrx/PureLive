import 'dart:convert';
import 'dart:js_interop';

@JS('localStorage.getItem')
external JSString? _readStorage(JSString key);

@JS('localStorage.setItem')
external void _writeStorage(JSString key, JSString value);

@JS('fetch')
external JSPromise<_JsResponse> _jsFetch(JSString url, [JSAny? init]);

extension type _JsResponse(JSObject _) implements JSObject {
  external bool get ok;
  external int get status;
  external JSPromise<JSString> text();
}

const _storageKey = 'purelive.studio64.v2';

typedef ServerReviewsPayload = ({
  int revision,
  Map<String, String> reviews,
  Map<String, String> notes,
});

typedef ServerReviewSaveResult = ({
  bool ok,
  bool conflict,
  int? revision,
  Map<String, String>? serverReviews,
  Map<String, String>? serverNotes,
});

Map<String, dynamic> loadDeskStorage() {
  try {
    final raw = _readStorage(_storageKey.toJS)?.toDart;
    if (raw == null || raw.isEmpty) {
      final legacy = _readStorage('purelive.studio64.v1'.toJS)?.toDart;
      if (legacy != null && legacy.isNotEmpty) {
        return Map<String, dynamic>.from(jsonDecode(legacy) as Map);
      }
      return <String, dynamic>{};
    }
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  } catch (_) {
    return <String, dynamic>{};
  }
}

bool saveDeskStorage(Map<String, dynamic> value) {
  try {
    _writeStorage(_storageKey.toJS, jsonEncode(value).toJS);
    return true;
  } catch (_) {
    return false;
  }
}

Future<({int rendered, int total})?> fetchFramesStatus() async {
  try {
    final url = Uri.base.resolve('/api/frames-status').toString();
    final res = await _jsFetch(url.toJS).toDart;
    if (!res.ok) return null;
    final body = (await res.text().toDart).toDart;
    final map = jsonDecode(body) as Map;
    final rendered = map['rendered'];
    final total = map['total'];
    if (rendered is int && total is int) {
      return (rendered: rendered, total: total);
    }
  } catch (_) {}
  return null;
}

Map<String, String> _asStringMap(Object? raw) => raw is Map
    ? {for (final e in raw.entries) e.key.toString(): e.value.toString()}
    : <String, String>{};

Future<ServerReviewsPayload?> fetchServerReviews() async {
  try {
    final url = Uri.base.resolve('/api/reviews').toString();
    final res = await _jsFetch(url.toJS).toDart;
    if (!res.ok) return null;
    final body = (await res.text().toDart).toDart;
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final rev = decoded['revision'];
    return (
      revision: rev is int ? rev : 0,
      reviews: _asStringMap(decoded['reviews']),
      notes: _asStringMap(decoded['notes']),
    );
  } catch (_) {
    return null;
  }
}

Future<ServerReviewSaveResult> saveServerReviews(
  Map<String, String> reviews,
  Map<String, String> notes, {
  required int baseRevision,
}) async {
  try {
    final url = Uri.base.resolve('/api/reviews').toString();
    final payload = jsonEncode({
      'reviews': reviews,
      'notes': notes,
      'base_revision': baseRevision,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    final init = {
      'method': 'POST',
      'headers': {'Content-Type': 'application/json; charset=utf-8'},
      'body': payload,
    }.jsify();
    final res = await _jsFetch(url.toJS, init).toDart;
    final body = (await res.text().toDart).toDart;
    final decoded = body.isNotEmpty ? jsonDecode(body) : const <String, dynamic>{};
    if (res.ok && decoded is Map) {
      final rev = decoded['revision'];
      return (
        ok: true,
        conflict: false,
        revision: rev is int ? rev : null,
        serverReviews: null,
        serverNotes: null,
      );
    }
    if (res.status == 409 && decoded is Map) {
      final rev = decoded['revision'];
      return (
        ok: false,
        conflict: true,
        revision: rev is int ? rev : null,
        serverReviews: _asStringMap(decoded['reviews']),
        serverNotes: _asStringMap(decoded['notes']),
      );
    }
    return (
      ok: false,
      conflict: false,
      revision: null,
      serverReviews: null,
      serverNotes: null,
    );
  } catch (_) {
    return (
      ok: false,
      conflict: false,
      revision: null,
      serverReviews: null,
      serverNotes: null,
    );
  }
}

String? initialFragmentKey() {
  final frag = Uri.base.fragment;
  return frag.isEmpty ? null : frag;
}

String? initialQueryParam(String name) => Uri.base.queryParameters[name];
