import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The live room's hold on Android's back (3.x
/// `AndroidPredictiveBackService`, F.1c): while a room page holds it,
/// `MainActivity` takes every back (Android 13+'s gesture at overlay
/// priority, and the key some vendor builds still deliver to
/// `onBackPressed`) and hands it here before Flutter could pop the room
/// (`pure_live/predictive_back`).
///
/// One holder at a time: a room page that opens over or instead of another
/// takes it, and the old page closing afterwards does not give it up (3.x
/// kept one set of callbacks, which the old page's `dispose` cleared). The
/// system's back animation is not shown (3.x ignored its progress too).
///
/// The overlay priority puts the room before the keyboard, which Android
/// otherwise closes first: a back while the keyboard is up only closes it
/// (A07.19; on the K90 one back closed the keyboard and the room switch
/// panel, and typing a local danmaku then back left the room).
final class RoomBackChannel {
  new _();

  /// The app's channel.
  static final RoomBackChannel instance = RoomBackChannel._();

  static const MethodChannel _channel = MethodChannel('pure_live/predictive_back');

  /// Guard window deduplicating a single hardware Back press that Android < 33
  /// devices (such as Android 9 TVs) can deliver through both `KeyEvent` and
  /// `onBackPressed` / `RoomBackChannel` (#357).
  static const Duration duplicateWindow = Duration(milliseconds: 150);

  static final Stopwatch _monotonic = Stopwatch()..start();

  static Duration _defaultClock() {
    try {
      final stamp = SchedulerBinding.instance.currentSystemFrameTimeStamp;
      if (stamp > Duration.zero) return stamp;
    } on Object {
      // Fallback when binding is not initialized in pure unit tests.
    }
    return _monotonic.elapsed;
  }

  /// Monotonic clock source; overridden in tests for deterministic timing.
  @visibleForTesting
  Duration Function() clock = _defaultClock;

  Object? _holder;
  Future<void> Function()? _onBack;
  bool _listening = false;
  Duration? _lastKeyBackAt;
  Duration? _lastNativeBackAt;

  /// Whether a room holds the back.
  bool get held => _holder != null;

  /// Claims a hardware Back key (`goBack` / `browserBack`) if a native
  /// `backInvoked` did not just handle the same press within [duplicateWindow].
  bool claimKeyBack() {
    final now = clock();
    final lastNative = _lastNativeBackAt;
    if (lastNative != null && now >= lastNative && now - lastNative < duplicateWindow) return false;
    _lastKeyBackAt = now;
    return true;
  }

  /// Claims a native `backInvoked` callback if neither a Flutter hardware Back
  /// key nor an earlier native `backInvoked` already consumed the same press.
  bool claimNativeBack() {
    final now = clock();
    final lastKey = _lastKeyBackAt;
    if (lastKey != null && now >= lastKey && now - lastKey < duplicateWindow) return false;
    final lastNative = _lastNativeBackAt;
    if (lastNative != null && now >= lastNative && now - lastNative < duplicateWindow) return false;
    _lastNativeBackAt = now;
    return true;
  }

  /// Handles Back keys (`goBack`, `browserBack`, `escape`) inside `onKeyEvent`:
  /// ignores `KeyUpEvent`, swallows `KeyRepeatEvent`, and deduplicates hardware
  /// Back keys against native `backInvoked` callbacks.
  KeyEventResult handleKeyBack(KeyEvent event, VoidCallback onBack) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final isHardwareBack = key == LogicalKeyboardKey.goBack || key == LogicalKeyboardKey.browserBack;
    if (!isHardwareBack && key != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    if (isHardwareBack && !claimKeyBack()) return KeyEventResult.handled;
    onBack();
    return KeyEventResult.handled;
  }

  /// [holder] takes the back: [onBack] runs for each one.
  Future<void> hold(Object holder, Future<void> Function() onBack) async {
    if (!identical(_holder, holder)) {
      _lastKeyBackAt = null;
      _lastNativeBackAt = null;
    }
    _holder = holder;
    _onBack = onBack;
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler(_handle);
    }
    await _setEnabled(enabled: true);
  }

  /// [holder] gives the back up; nothing happens when another holds it now.
  Future<void> release(Object holder) async {
    if (!identical(_holder, holder)) return;
    _holder = null;
    _onBack = null;
    await _setEnabled(enabled: false);
  }

  /// Forgets the holder and the handler (tests).
  @visibleForTesting
  void reset() {
    _holder = null;
    _onBack = null;
    _listening = false;
    _lastKeyBackAt = null;
    _lastNativeBackAt = null;
    clock = _defaultClock;
    _channel.setMethodCallHandler(null);
  }

  Future<void> _setEnabled({required bool enabled}) async {
    try {
      await _channel.invokeMethod<void>('setEnabled', {'enabled': enabled});
    } on PlatformException {
      // The route's PopScope stays the fallback.
    } on MissingPluginException {
      // Tests and other embeddings: the same.
    }
  }

  Future<void> _handle(MethodCall call) async {
    // backStarted, backProgress and backCancelled drive no animation (3.x).
    if (call.method != 'backInvoked') return;
    if (_keyboardUp()) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    if (!claimNativeBack()) return;
    await _onBack?.call();
  }

  static bool _keyboardUp() =>
      WidgetsBinding.instance.platformDispatcher.views.any((view) => view.viewInsets.bottom > 0) &&
      FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() != null;
}
