import 'dart:async';

import 'package:flutter/services.dart';
import 'package:pure_live/app/app_log.dart';

/// An exact native owner/attempt pair, never an HWND chosen by Dart.
typedef NormalCloseToken = ({int generation, int ticket});

/// The runner's window-local close barrier. It has no database or player access.
/// A notification is an intent; only an explicit approval may destroy the host.
final class NormalClosePort {
  /// Uses a distinct channel so startup/uninstall handlers remain untouched.
  new({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('pure_live/window_close');

  final MethodChannel _channel;
  Future<void>? _initializing;
  Future<Object?>? _request;
  Future<bool>? _approving;
  Future<void> Function()? _onClose;
  NormalCloseToken? _pending;
  NormalCloseToken? _requestToken;
  NormalCloseToken? _approved;
  int? _generation;
  int _epoch = 0;
  bool _ready = false;
  bool _disposed = false;
  bool _hostEnded = false;
  final _hostClosed = Completer<void>();

  /// True only after the runner acknowledged readiness for this owner.
  bool get isReady => _ready && !_disposed && !_hostEnded;

  static int _positive(Object? value) {
    if (value is! int || value <= 0 || value > 0x7fffffffffffffff) {
      throw StateError('Invalid native close owner or ticket');
    }
    return value;
  }

  NormalCloseToken _token(Object? value) {
    if (value is! Map) throw StateError('Invalid native close token');
    final token = (generation: _positive(value['generation']), ticket: _positive(value['ticket']));
    if (token.generation != _generation) throw StateError('Stale native close owner');
    return token;
  }

  bool _current(int epoch) => !_disposed && !_hostEnded && epoch == _epoch;
  Map<String, int> _arguments(NormalCloseToken token) => {'generation': token.generation, 'ticket': token.ticket};

  /// Installs the complete Dart decision handler before arming native interception.
  /// Call only after the shell's closer is initialized and before playback begins.
  Future<void> initialize(Future<void> Function() onClose) {
    if (_disposed) return Future.error(StateError('Native close port is retired'));
    _onClose = onClose;
    if (_ready) return Future.value();
    return _initializing ??= _initialize().whenComplete(() => _initializing = null);
  }

  Future<void> _initialize() async {
    final epoch = ++_epoch;
    try {
      final owner = await _channel.invokeMethod<Object?>('getOwner');
      if (!_current(epoch) || owner is! Map) throw StateError('Native close owner unavailable');
      _generation = _positive(owner['generation']);
      _channel.setMethodCallHandler(_handle);
      final ready = await _channel.invokeMethod<bool>('ready', {'generation': _generation});
      if (!_current(epoch) || ready != true) throw StateError('Native close barrier was not armed');
      _ready = true;
    } on Object {
      if (_current(epoch)) {
        _channel.setMethodCallHandler(null);
        _generation = null;
        _ready = false;
        _epoch++;
      }
      rethrow;
    }
  }

  Future<Object?> _handle(MethodCall call) async {
    if (call.method != 'closeRequested') throw MissingPluginException();
    final epoch = _epoch;
    final initializing = _initializing;
    if (!_ready && initializing != null) await initializing;
    if (!_current(epoch) || !_ready) return false;
    final token = _token(call.arguments);
    final previous = _request;
    if (previous != null) {
      if (_requestToken != token) throw StateError('Overlapping native close attempts');
      return await previous;
    }
    _pending = token;
    _requestToken = token;
    _approved = null;
    final task = _decide(token, epoch);
    _request = task;
    return await task;
  }

  Future<Object?> _decide(NormalCloseToken token, int epoch) async {
    Object? failure;
    StackTrace? failureStack;
    try {
      final close = _onClose;
      if (close == null) throw StateError('Native close decision handler unavailable');
      await Future<void>.sync(close);
    } on Object catch (error, stack) {
      failure = error;
      failureStack = stack;
    }
    try {
      if (_current(epoch) && _pending == token && _approved != token) {
        await _channel.invokeMethod<bool>('release', _arguments(token));
      }
    } on Object catch (error, stack) {
      if (failure == null) {
        failure = error;
        failureStack = stack;
      } else {
        AppLog.instance.warning('desktop', 'close-release-failed type=${error.runtimeType}');
      }
    } finally {
      if (_current(epoch) && _pending == token) {
        _pending = null;
        _approved = null;
      }
      if (_current(epoch) && _requestToken == token) {
        _requestToken = null;
        _request = null;
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, failureStack!);
    return _current(epoch);
  }

  /// Approves only the current native owner and exactly one pending attempt.
  /// Tray/uninstall exits reserve a token after their existing cleanup succeeds.
  Future<bool> approveExit() {
    if (!isReady) return Future.error(StateError('Native close port is not ready'));
    if (_pending != null && _approved == _pending) return Future.syncValue(true);
    return _approving ??= _approve().whenComplete(() => _approving = null);
  }

  Future<bool> _approve() async {
    final epoch = _epoch;
    var token = _pending;
    final reservedHere = token == null;
    try {
      if (token == null) {
        final reserved = await _channel.invokeMethod<Object?>('reserveApprovedExit', {'generation': _generation});
        if (!_current(epoch)) throw StateError('Native close owner retired before approval');
        token = _token(reserved);
        if (_pending != null && _pending != token) throw StateError('Native close attempt replaced');
        _pending = token;
      }
      // Successful native destruction may end the engine without a reply.
      // Only an addressed WindowClosed observation can finish that branch;
      // neither a queued command nor a timeout counts as a successful close.
      final accepted = await Future.any<bool>([
        _channel.invokeMethod<bool>('approve', _arguments(token)).then<bool>((value) async {
          if (!(value ?? false)) return false;
          // Even a queued acknowledgement is not proof that the host ended.
          await _hostClosed.future;
          return true;
        }),
        _hostClosed.future.then((_) => true),
      ]);
      if (accepted) {
        if (_current(epoch)) _approved = token;
        return true;
      }
      if (!_current(epoch)) throw StateError('Native close owner retired during approval');
      if (reservedHere) await _releaseReserved(token, epoch);
      return false;
    } on Object catch (error, stack) {
      if (reservedHere && token != null) await _releaseReserved(token, epoch);
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> _releaseReserved(NormalCloseToken token, int epoch) async {
    if (!_current(epoch) || _pending != token) return;
    try {
      await _channel.invokeMethod<bool>('release', _arguments(token));
    } on Object catch (error) {
      AppLog.instance.warning('desktop', 'close-reservation-release-failed type=${error.runtimeType}');
    } finally {
      if (_current(epoch) && _pending == token) {
        _pending = null;
        _approved = null;
      }
    }
  }

  /// Confirms the addressed native host ended, not merely that approval queued.
  /// The window adapter calls this only for its matching WindowClosed event.
  void hostClosed() {
    if (_disposed || _hostEnded) return;
    _hostEnded = true;
    _ready = false;
    _hostClosed.complete();
  }

  /// Retires callbacks. Native host destruction owns its independent HWND state.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _ready = false;
    _epoch++;
    _channel.setMethodCallHandler(null);
    _onClose = null;
    _pending = null;
    _requestToken = null;
    _approved = null;
  }
}
