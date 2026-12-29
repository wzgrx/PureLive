import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'zone_engine_64.dart';

@JS('window')
external JSObject get _window;

@JS('localStorage')
external JSObject? get _localStorage;

/// Real browser `localStorage`-backed persistence store for Flutter Web Studio.
class _WebLocalStorageZoneStore64 implements ZonePersistenceStore64 {
  static const _prefix = 'purelive64.zone.';

  @override
  String? read(String surfaceId) {
    try {
      final ls = _localStorage;
      if (ls == null) return null;
      final res =
          ls.callMethod<JSAny?>('getItem'.toJS, '$_prefix$surfaceId'.toJS);
      if (res == null) return null;
      return (res as JSString).toDart;
    } catch (_) {
      return null;
    }
  }

  @override
  bool write(String surfaceId, String jsonPayload) {
    try {
      final ls = _localStorage;
      if (ls == null) return false;
      final key = '$_prefix$surfaceId';
      ls.callMethod<JSAny?>('setItem'.toJS, key.toJS, jsonPayload.toJS);
      final verify = ls.callMethod<JSAny?>('getItem'.toJS, key.toJS);
      if (verify == null || !verify.isA<JSString>()) return false;
      return (verify as JSString).toDart == jsonPayload;
    } catch (_) {
      return false;
    }
  }

  @override
  void clear(String surfaceId) {
    try {
      final ls = _localStorage;
      if (ls == null) return;
      ls.callMethod<JSAny?>('removeItem'.toJS, '$_prefix$surfaceId'.toJS);
    } catch (_) {}
  }
}

ZonePersistenceStore64 createPlatformZoneStore64Impl() =>
    _WebLocalStorageZoneStore64();

String _currentOrigin() {
  try {
    final loc = _window.getProperty<JSObject?>('location'.toJS);
    final orig = loc?.getProperty<JSAny?>('origin'.toJS);
    if (orig != null && orig.isA<JSString>()) {
      return (orig as JSString).toDart;
    }
  } catch (_) {}
  return '';
}

void _postToParent(Map<String, Object?> payload) {
  try {
    final parent = _window.getProperty<JSObject?>('parent'.toJS);
    if (parent == null) return;
    final origin = _currentOrigin();
    final targetOrigin =
        (origin.isNotEmpty && origin != 'null') ? origin : '*';
    parent.callMethod<JSAny?>(
      'postMessage'.toJS,
      jsonEncode(payload).toJS,
      targetOrigin.toJS,
    );
  } catch (_) {}
}

void notifyStudioLayoutUpdated64Impl(String surfaceId, String jsonStr) {
  _postToParent({
    'channel': 'purelive64-layout',
    'type': 'layout_state',
    'surface': surfaceId,
    'json': jsonStr,
  });
}

void Function() registerStudioLayoutBridge64Impl({
  required String? Function(String surfaceId) onExportRequested,
  required ZoneMoveResult64 Function(String surfaceId, String jsonStr)
      onImportRequested,
  required ZoneMoveResult64 Function(String surfaceId) onResetRequested,
}) {
  final listener = ((JSObject event) {
    try {
      // Strictly validate message origin against same-origin Studio shell!
      final expectedOrigin = _currentOrigin();
      final evOriginAny = event.getProperty<JSAny?>('origin'.toJS);
      final evOrigin = (evOriginAny != null && evOriginAny.isA<JSString>())
          ? (evOriginAny as JSString).toDart
          : '';
      if (expectedOrigin.isNotEmpty &&
          expectedOrigin != 'null' &&
          evOrigin != expectedOrigin) {
        return;
      }

      final dataAny = event.getProperty<JSAny?>('data'.toJS);
      if (dataAny == null || !dataAny.isA<JSString>()) return;
      final raw = (dataAny as JSString).toDart;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['channel'] != 'purelive64-layout') return;
      final type = decoded['type'] as String?;
      final surface = (decoded['surface'] as String?)?.trim() ?? '';

      // NEVER fall back an empty/unknown surface to room.portrait!
      if (surface.isEmpty) {
        _postToParent({
          'channel': 'purelive64-layout',
          'type': 'import_result',
          'surface': surface,
          'applied': false,
          'message': '缺少布局目标标识 (surface)，已拒绝操作',
          'json': '',
        });
        return;
      }

      if (type == 'request_export') {
        final exported = onExportRequested(surface);
        if (exported == null) {
          _postToParent({
            'channel': 'purelive64-layout',
            'type': 'import_result',
            'surface': surface,
            'applied': false,
            'message': '未知布局目标：$surface，未读取任何页面配置',
            'json': '',
          });
          return;
        }
        _postToParent({
          'channel': 'purelive64-layout',
          'type': 'layout_state',
          'surface': surface,
          'json': exported,
        });
      } else if (type == 'apply_import') {
        final jsonStr = (decoded['json'] as String?) ?? '';
        final res = onImportRequested(surface, jsonStr);
        final latest = onExportRequested(surface) ?? '';
        _postToParent({
          'channel': 'purelive64-layout',
          'type': 'import_result',
          'surface': surface,
          'applied': res.applied,
          'message': res.message,
          'json': latest,
        });
      } else if (type == 'reset_layout') {
        final res = onResetRequested(surface);
        final latest = onExportRequested(surface) ?? '';
        _postToParent({
          'channel': 'purelive64-layout',
          'type': 'import_result',
          'surface': surface,
          'applied': res.applied,
          'message': res.message,
          'json': latest,
        });
      }
    } catch (_) {}
  }).toJS;

  try {
    _window.callMethod<JSAny?>('addEventListener'.toJS, 'message'.toJS, listener);
  } catch (_) {}

  return () {
    try {
      _window.callMethod<JSAny?>(
        'removeEventListener'.toJS,
        'message'.toJS,
        listener,
      );
    } catch (_) {}
  };
}
