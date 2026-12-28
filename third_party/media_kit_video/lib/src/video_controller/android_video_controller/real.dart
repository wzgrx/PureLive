// This file is a part of media_kit (https://github.com/media-kit/media-kit).
//
// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
// All rights reserved.
// Use of this source code is governed by MIT license that can be found in the LICENSE file.
import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/src/utils/query_decoders.dart';
import 'package:media_kit_video/src/video_controller/platform_video_controller.dart';
import 'package:media_kit_video/src/video_controller/video_output_policy.dart';
import 'package:media_kit_video/src/video_controller/video_params_geometry.dart';
import 'package:synchronized/synchronized.dart';

/// {@template android_video_controller}
///
/// AndroidVideoController
/// ----------------------
///
/// The [PlatformVideoController] implementation based on native JNI & C/C++ used on Android.
///
/// {@endtemplate}
class AndroidVideoController extends PlatformVideoController {
  /// Whether [AndroidVideoController] is supported on the current platform or not.
  static bool get supported => Platform.isAndroid;

  /// Pointer address to the global object reference of `android.view.Surface` i.e. `(intptr_t)(*android.view.Surface)`.
  final ValueNotifier<int?> wid = ValueNotifier<int?>(null);

  /// [Lock] used to synchronize [onLoadHooks], [onUnloadHooks] & [subscription].
  final lock = Lock();

  /// Requested application state. Surface lifecycle and track selection must
  /// share this single owner; otherwise rotation/PiP can overwrite `vid=no`
  /// with `vid=auto` while another asynchronous mpv command is still pending.
  bool _videoOutputEnabled = true;

  // A platform channel may publish its first Surface before Create returns.
  // Keep those values, but do not apply them ahead of the initial mpv options.
  bool _initialized = false;
  bool _retiring = false;
  Future<void>? _retirement;

  /// Active mpv `vo` driver; may switch from `mediacodec_embed` to `gpu` when
  /// playback falls back to software decoding.
  late String _configuredVo = configuration.vo!;

  /// Whether the native plugin created a genuine `SurfaceView` underlay for
  /// this controller instead of a `SurfaceProducer`/`SurfaceTexture`.
  bool _usingSurfaceView = false;

  /// Whether `VideoOutputManager.Create` has returned so [_usingSurfaceView]
  /// is authoritative.
  bool _createCompleted = false;

  /// An early `VideoOutput.Resize` with `id == 0` that arrived before
  /// `VideoOutputManager.Create` resolved while `useAndroidSurfaceView` was
  /// requested; reconciled once the create reply arrives.
  ({int id, int wid, Rect rect})? _pendingEarlyResize;

  /// Physical size of the native `SurfaceView` when [_usingSurfaceView] is true.
  /// Kept distinct from [rect] (decoded video display size) so aspect ratio
  /// is preserved for `BoxFit`.
  Size? _surfacePhysicalSize;

  @override
  bool get usesAndroidSurfaceView => _usingSurfaceView;

  NativePlayer get platform => player.platform as NativePlayer;

  /// Pure Live: asynchronous, so the UI isolate keeps drawing while mpv
  /// rebuilds the output for a new Surface (the synchronous call held the
  /// room's first frame for about 0.3 s on the K90). The requests still run
  /// one after another in the order they are awaited.
  Future<void> setProperty(String key, String value) async {
    await platform.setPropertyAsync(key, value);
  }

  Future<void> setProperties(Map<String, String> properties) async {
    for (final entry in properties.entries) {
      if (_retiring) return;
      await setProperty(entry.key, entry.value);
    }
  }

  /// Listener for updating the --wid property.
  Future<void> widListener() async {
    if (!_initialized || _videoParamsDisposed) return;
    await lock.synchronized(() async {
      if (!_initialized || _videoParamsDisposed) return;
      await _applySurface();
    });
  }

  /// Applies the latest binding while [lock] is held. Initialization also
  /// reconciles it: an early callback will not necessarily be emitted again.
  Future<void> _applySurface() async {
    if (_retiring) return;
    final surfaceWidth = _usingSurfaceView
        ? (_surfacePhysicalSize?.width.toInt() ??
              rect.value?.width.toInt() ??
              1)
        : (rect.value?.width.toInt() ?? 1);
    final surfaceHeight = _usingSurfaceView
        ? (_surfacePhysicalSize?.height.toInt() ??
              rect.value?.height.toInt() ??
              1)
        : (rect.value?.height.toInt() ?? 1);
    final properties = resolveAndroidSurfaceProperties(
      width: surfaceWidth,
      height: surfaceHeight,
      wid: wid.value,
      configuredVo: _configuredVo,
      videoOutputEnabled: _videoOutputEnabled,
    );
    await setProperty('vo', 'null');
    if (_retiring) return;
    await setProperties(properties);
  }

  @override
  Future<void> setVideoOutputDriver(String vo) {
    return lock.synchronized(() async {
      if (_retiring || _configuredVo == vo) return;
      _configuredVo = vo;
      if (!_initialized || _videoParamsDisposed) return;
      await _applySurface();
    });
  }

  @override
  Future<void> setSurfaceViewport({
    required int left,
    required int top,
    required int width,
    required int height,
    bool visible = true,
    bool mirrored = false,
    Object? owner,
  }) async {
    if (!_usingSurfaceView || _retiring || !ownsSurfaceViewport(owner)) return;
    try {
      final handle = await player.handle;
      if (_retiring || !ownsSurfaceViewport(owner)) return;
      await _channel.invokeMethod('VideoOutputManager.SetSurfaceViewport', {
        'handle': handle.toString(),
        'left': left.toString(),
        'top': top.toString(),
        'width': width.toString(),
        'height': height.toString(),
        'visible': visible,
        'mirrored': mirrored,
      });
    } catch (error, stackTrace) {
      debugPrint('media_kit: SurfaceView viewport update failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  /// Updates dimensions without resetting the output driver when Flutter kept
  /// the same Surface/WID. Resetting `vo` for a geometry-only notification
  /// creates a visible pause and may force a live decoder to reconnect.
  Future<void> _updateSurfaceGeometry(Rect nextRect) {
    return lock.synchronized(() async {
      if (!_initialized || _videoParamsDisposed) return;
      await setProperty(
        'android-surface-size',
        '${nextRect.width.toInt()}x${nextRect.height.toInt()}',
      );
    });
  }

  @override
  Future<void> setVideoOutputEnabled(bool enabled) {
    // Record intent before waiting for an in-flight Surface update. Even if a
    // WID callback captured the previous value, this queued reconciliation is
    // guaranteed to write the latest value last.
    _videoOutputEnabled = enabled;
    return lock.synchronized(() async {
      if (_retiring) return;
      final value = resolveVideoTrackForSurface(
        videoOutputEnabled: _videoOutputEnabled,
        surfaceAttached: (wid.value ?? 0) != 0,
      );

      // Do not use NativePlayer.setProperty here. Its synchronous FFI call can
      // block Flutter's isolate while a live demuxer is busy; the timeout and
      // audio-only presentation then cannot even paint, which looks like an
      // endless spinner. media_kit's asynchronous property request keeps the
      // isolate responsive. This controller lock remains the single ordering
      // owner relative to WID/Surface updates, and the adapter's latest-value
      // queue reconciles a superseded request after the async reply arrives.
      final track = value == 'no' ? VideoTrack.no() : VideoTrack.auto();
      await platform.setVideoTrack(track, synchronized: false);
    });
  }

  /// [StreamSubscription] for listening to video [Rect].
  StreamSubscription<VideoParams>? videoParamsSubscription;

  /// Surface resize requests must retain decoder-event order. An older async
  /// MethodChannel reply used to be able to overwrite a newer portrait size
  /// during source, quality, fullscreen or PiP transitions.
  Future<void> _videoParamsResizeQueue = Future<void>.value();
  bool _videoParamsDisposed = false;

  /// {@macro android_video_controller}
  AndroidVideoController._(super.player, super.configuration) {
    wid.addListener(widListener);
    videoParamsSubscription = player.stream.videoParams.listen(
      _scheduleVideoParams,
    );
  }

  void _scheduleVideoParams(VideoParams event) {
    if (_videoParamsDisposed) return;
    final size = resolveVideoParamsDisplaySize(event);
    if (size == null) return;
    _videoParamsResizeQueue = _videoParamsResizeQueue.then(
      (_) => _applyVideoDisplaySize(size),
    );
  }

  Future<void> _applyVideoDisplaySize(VideoDisplaySize size) async {
    try {
      if (_videoParamsDisposed) return;
      final width = size.width;
      final height = size.height;
      final isSame =
          width == rect.value?.width.toInt() &&
          height == rect.value?.height.toInt();
      if (isSame) return;

      if (_usingSurfaceView) {
        // MediaCodec directly owns the SurfaceView BufferQueue dimensions.
        // Only publish decoded video dimensions for Flutter BoxFit geometry.
        rect.value = Rect.fromLTWH(
          0.0,
          0.0,
          width.toDouble(),
          height.toDouble(),
        );
        if (!waitUntilFirstFrameRenderedCompleter.isCompleted) {
          waitUntilFirstFrameRenderedCompleter.complete();
        }
        return;
      }

      // Surface-size IPC is independent from mpv's WID/vo/vid transaction.
      // Keeping this vendor MethodChannel await inside [lock] meant one delayed
      // Android reply could prevent the headphone action from ever acquiring
      // the video-output lock. Only WID and track selection share [lock].
      final handle = await player.handle;
      if (_videoParamsDisposed) return;
      await _channel.invokeMethod('VideoOutputManager.SetSurfaceSize', {
        'handle': handle.toString(),
        'width': width.toString(),
        'height': height.toString(),
      });
      if (_videoParamsDisposed) return;

      rect.value = Rect.fromLTWH(0.0, 0.0, width.toDouble(), height.toDouble());
      // The Android callback is fire-and-forget and can arrive after this
      // MethodChannel reply. Apply the mpv geometry here as well so retaining
      // the same Surface object can never lose a size update.
      await _updateSurfaceGeometry(rect.value!);

      if (!waitUntilFirstFrameRenderedCompleter.isCompleted) {
        waitUntilFirstFrameRenderedCompleter.complete();
      }
    } catch (error, stackTrace) {
      debugPrint('media_kit: Surface-size update failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  /// {@macro android_video_controller}
  static Future<PlatformVideoController> create(
    Player player,
    VideoControllerConfiguration configuration,
  ) async {
    Future<String> getDefaultHwdec() async {
      // Enforce software rendering in emulators.
      bool hw = configuration.enableHardwareAcceleration;
      final bool isEmulator = await _channel.invokeMethod('Utils.IsEmulator');
      if (isEmulator) {
        hw = false;
        debugPrint('media_kit: Emulator detected.');
        debugPrint('media_kit: Enforcing S/W rendering.');
      }
      return hw ? 'auto-safe' : 'no';
    }

    // Update [configuration] to have default values.
    configuration = configuration.copyWith(
      vo: configuration.vo ?? 'gpu',
      hwdec: configuration.hwdec ?? await getDefaultHwdec(),
    );

    // Retrieve the native handle of the [Player].
    final handle = await player.handle;
    // Return the existing [VideoController] if it's already created.
    if (_controllers.containsKey(handle)) {
      return _controllers[handle]!;
    }

    final decoders = await queryDecoders(handle);
    if (!decoders.contains('h264')) {
      throw UnsupportedError(
        '[VideoController] requires a libmpv build with video decoders.',
      );
    }

    // Creation:
    final controller = AndroidVideoController._(player, configuration);

    // Register [_dispose] for execution upon [Player.dispose].
    player.platform?.release.add(controller._dispose);

    // Store the [VideoController] in the [_controllers].
    _controllers[handle] = controller;

    final createdSurfaceView = await _channel
        .invokeMethod<bool>('VideoOutputManager.Create', {
          'handle': handle.toString(),
          'enableSurfaceProducer': configuration.enableAndroidSurfaceProducer,
          'useSurfaceView': configuration.useAndroidSurfaceView,
        });
    controller._usingSurfaceView = createdSurfaceView == true;
    controller._createCompleted = true;
    if (!controller._usingSurfaceView &&
        configuration.useAndroidSurfaceView &&
        controller._configuredVo == 'mediacodec_embed') {
      // SurfaceView creation fell back to SurfaceProducer; restore `gpu` vo so
      // texture output and software fallback do not stay pinned to mediacodec_embed.
      controller._configuredVo = 'gpu';
    }
    final earlyResize = controller._pendingEarlyResize;
    controller._pendingEarlyResize = null;
    if (earlyResize != null && !controller._usingSurfaceView) {
      // Create fell back to SurfaceProducer whose first texture had id == 0;
      // restore the texture rect instead of keeping SurfaceView physical size.
      controller._surfacePhysicalSize = null;
      controller.rect.value = earlyResize.rect;
    }

    await controller.lock.synchronized(() async {
      if (controller._retiring) return;
      await controller.setProperties({
        // It is necessary to set vo=null here to avoid SIGSEGV, --wid must be assigned before vo=gpu is set.
        'vo': 'null',
        'hwdec': configuration.hwdec!,
        'vid': 'auto',
        'force-window': 'yes',
        'gpu-api': configuration.vo == 'gpu-next' ? 'vulkan,opengl' : 'auto',
        'sub-use-margins': 'no',
        'sub-font-provider': 'none',
        'sub-scale-with-window': 'yes',
        'hwdec-codecs': 'h264,hevc,mpeg4,mpeg2video,vp8,vp9,av1',
      });
      if (controller._retiring) return;
      controller._initialized = true;
      // Never wait for a Surface here: some devices create it only after
      // decoding begins. Reconcile an early binding, or keep vo=null safely
      // until a later callback attaches it, without disabling video decoding.
      await controller._applySurface();
    });

    // Return the [PlatformVideoController].
    return controller;
  }

  /// Sets the required size of the video output.
  /// This may yield substantial performance improvements if a small [width] & [height] is specified.
  ///
  /// Remember:
  /// * “Premature optimization is the root of all evil”
  /// * “With great power comes great responsibility”
  @override
  Future<void> setSize({int? width, int? height, bool force = false}) {
    throw UnsupportedError(
      '[AndroidVideoController.setSize] is not available on Android',
    );
  }

  /// Disposes the instance. Releases allocated resources back to the system.
  Future<void> _dispose() => _retirement ??= _retire();

  Future<void> _retire() async {
    _retiring = true;
    _videoParamsDisposed = true;
    invalidateSurfaceViewport();
    wid.removeListener(widListener);
    await videoParamsSubscription?.cancel();
    await _videoParamsResizeQueue;
    // The session owns the outer bounded quarantine. A timeout here cannot
    // cancel an mpv transaction and must never authorize early Surface release.
    await lock.synchronized(() async {
      if (_initialized && !platform.disposed) {
        try {
          await setProperty('vo', 'null');
          if (!platform.disposed) {
            await setProperty('wid', '0');
          }
        } on Object {
          // Player may finish disposing concurrently while retiring the video surface.
        }
      }
      _initialized = false;
    });
    final handle = await player.handle;
    _controllers.remove(handle);
    super.dispose();
    wid.dispose();
    await _channel.invokeMethod('VideoOutputManager.Dispose', {
      'handle': handle.toString(),
    });
  }

  /// Currently created [AndroidVideoController]s.
  static final _controllers = HashMap<int, AndroidVideoController>();

  /// [MethodChannel] for invoking platform specific native implementation.
  static final _channel =
      const MethodChannel(
        'com.alexmercerind/media_kit_video',
      )..setMethodCallHandler((MethodCall call) async {
        try {
          debugPrint(call.method.toString());
          debugPrint(call.arguments.toString());
          switch (call.method) {
            case 'VideoOutput.Resize':
              {
                // Notify about updated texture ID & [Rect].
                final int handle = call.arguments['handle'];
                final Rect rect = Rect.fromLTWH(
                  call.arguments['rect']['left'] * 1.0,
                  call.arguments['rect']['top'] * 1.0,
                  call.arguments['rect']['width'] * 1.0,
                  call.arguments['rect']['height'] * 1.0,
                );
                final int id = call.arguments['id'];
                final int wid = call.arguments['wid'];
                final controller = _controllers[handle];
                if (controller == null || controller._retiring) break;
                final bindingChanged = controller.wid.value != wid;
                final pendingSurfaceView =
                    !controller._createCompleted &&
                    controller.configuration.useAndroidSurfaceView &&
                    id == 0;
                if (controller._usingSurfaceView || pendingSurfaceView) {
                  if (pendingSurfaceView) {
                    controller._pendingEarlyResize = (
                      id: id,
                      wid: wid,
                      rect: rect,
                    );
                  }
                  final previousSurfaceSize = controller._surfacePhysicalSize;
                  controller._surfacePhysicalSize = rect.size;
                  controller.rect.value ??= rect;
                  controller.id.value = id;
                  if (bindingChanged) {
                    controller.wid.value = wid;
                  } else if (previousSurfaceSize != rect.size) {
                    await controller._updateSurfaceGeometry(rect);
                  }
                  break;
                }
                final previousRect = controller.rect.value;
                final geometryChanged = previousRect != rect;
                controller.rect.value = rect;
                controller.id.value = id;
                if (bindingChanged) {
                  // The listener performs one ordered WID/vo/vid transaction.
                  // It reads [rect] after the new geometry was published above.
                  controller.wid.value = wid;
                } else if (geometryChanged) {
                  await controller._updateSurfaceGeometry(rect);
                }
                break;
              }
            case 'VideoOutput.WaitUntilFirstFrameRenderedNotify':
              {
                // Notify about updated texture ID & [Rect].
                final int handle = call.arguments['handle'];
                debugPrint(handle.toString());
                // Notify about the first frame being rendered.
                final completer =
                    _controllers[handle]?.waitUntilFirstFrameRenderedCompleter;
                if (!(completer?.isCompleted ?? true)) {
                  completer?.complete();
                }
                break;
              }
            default:
              {
                break;
              }
          }
        } catch (exception, stacktrace) {
          debugPrint(exception.toString());
          debugPrint(stacktrace.toString());
        }
      });
}
