import 'dart:convert';
import 'dart:js_interop';

@JS('localStorage.getItem')
external JSString? _readStorage(JSString key);

@JS('localStorage.setItem')
external void _writeStorage(JSString key, JSString value);

@JS('fetch')
external JSPromise<_JsResponse> _jsFetch(JSString url);

extension type _JsResponse(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSString> text();
}

const _storageKey = 'purelive.studio64.v2';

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

void saveDeskStorage(Map<String, dynamic> value) {
  try {
    _writeStorage(_storageKey.toJS, jsonEncode(value).toJS);
  } catch (_) {}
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

String? initialFragmentKey() {
  final frag = Uri.base.fragment;
  return frag.isEmpty ? null : frag;
}

String? initialQueryParam(String name) => Uri.base.queryParameters[name];
