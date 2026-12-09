/// This file is a part of media_kit (https://github.com/media-kit/media-kit).
///
/// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
/// All rights reserved.
/// Use of this source code is governed by MIT license that can be found in the LICENSE file.
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:media_kit/media_kit.dart';

import 'package:media_kit_video/src/video_controller/video_controller.dart';

/// {@template platform_video_controller}
///
/// PlatformVideoController
/// -----------------------
///
/// This class provides the interface for platform specific [VideoController] implementations.
/// The platform specific implementations are expected to implement the methods accordingly.
///
/// The subclasses are then used in composition with the [VideoController] class, based on the platform the application is running on.
///
/// {@endtemplate}
abstract class PlatformVideoController {
  /// The [Player] instance associated with this instance.
  final Player player;

  /// User defined configuration for [VideoController].
  final VideoControllerConfiguration configuration;

  /// Texture ID of the video output, registered with Flutter engine by the native implementation.
  final ValueNotifier<int?> id = ValueNotifier<int?>(null);

  /// [Rect] of the video output, received from the native implementation.
  final ValueNotifier<Rect?> rect = ValueNotifier<Rect?>(null);

  /// Monotonic native-render progress signal.
  ///
  /// Windows increments this at a throttled rate only after a GPU-completed
  /// frame becomes available to Flutter. Other platforms may leave it at 0.
  /// It deliberately carries no pixels and is cheap enough for playback
  /// liveness supervision.
  final ValueNotifier<int> frameRevision = ValueNotifier<int>(0);

  /// {@macro platform_video_controller}
  PlatformVideoController(this.player, this.configuration);

  /// Sets the required size of the video output.
  /// This may yield substantial performance improvements if a small [width] & [height] is specified.
  ///
  /// Remember:
  /// * “Premature optimization is the root of all evil”
  /// * “With great power comes great responsibility”
  /// [force] reasserts the native output size even when the Dart-side cache
  /// already contains the same dimensions. This is required when a Flutter
  /// [Texture] view is detached and later mounted again on Windows: presentation
  /// ownership changed even though the requested viewport did not.
  Future<void> setSize({int? width, int? height, bool force = false});

  /// Enables or disables decoded video output without replacing the player.
  ///
  /// Platform implementations may override this when their rendering surface
  /// also manages mpv's selected video track.
  Future<void> setVideoOutputEnabled(bool enabled) {
    return player.setVideoTrack(enabled ? VideoTrack.auto() : VideoTrack.no());
  }

  /// Whether this controller renders via an Android native `SurfaceView`
  /// underlay instead of a Flutter [Texture].
  bool get usesAndroidSurfaceView => false;

  /// Updates the active mpv `vo` driver while preserving lock serialization
  /// with Surface attachment (used on Android for software-decode fallback).
  Future<void> setVideoOutputDriver(String vo) async {}

  Object? _surfaceViewportOwner;

  /// A mounted slot takes ownership of this controller's one native viewport.
  Object acquireSurfaceViewport() => _surfaceViewportOwner = Object();

  /// Legacy unowned calls remain supported; slots always pass their token.
  bool ownsSurfaceViewport(Object? owner) =>
      owner == null || identical(owner, _surfaceViewportOwner);

  /// Retiring an old slot never invalidates a replacement slot's token.
  void releaseSurfaceViewport(Object owner) {
    if (identical(owner, _surfaceViewportOwner)) _surfaceViewportOwner = null;
  }

  /// Native retirement invalidates all outstanding Flutter geometry callbacks.
  void invalidateSurfaceViewport() => _surfaceViewportOwner = null;

  /// Updates the native `SurfaceView` viewport rectangle in physical pixels.
  Future<void> setSurfaceViewport({
    required int left,
    required int top,
    required int width,
    required int height,
    bool visible = true,
    bool mirrored = false,
    Object? owner,
  }) async {}

  /// A [Future] that completes when the first video frame has been rendered.
  Future<void> get waitUntilFirstFrameRendered =>
      waitUntilFirstFrameRenderedCompleter.future;

  /// [Completer] used to signal the decoding & rendering of the first video frame.
  /// Use [waitUntilFirstFrameRendered] to wait for the first frame to be rendered.
  @protected
  final waitUntilFirstFrameRenderedCompleter = Completer<void>();

  void dispose() {
    id.dispose();
    rect.dispose();
    frameRevision.dispose();
  }
}

/// {@template video_controller_configuration}
///
/// VideoControllerConfiguration
/// ----------------------------
/// Configurable options for customizing the [VideoController] behavior.
///
/// {@endtemplate}
class VideoControllerConfiguration {
  /// Sets the [`--vo`](https://mpv.io/manual/stable/#options-vo) property on native backend.
  ///
  /// Default: Platform specific.
  /// * Windows, GNU/Linux, macOS & iOS: `libmpv`
  /// * Android: `gpu`
  /// * Ohos: `gpu-next`
  final String? vo;

  /// Sets the [`--hwdec`](https://mpv.io/manual/stable/#options-hwdec) property on native backend.
  ///
  /// Default: Platform specific.
  /// * Windows, GNU/Linux, macOS & iOS, Ohos : `auto`
  /// * Android: `auto-safe`
  final String? hwdec;

  /// The scale for the video output.
  /// This may be used for performance reasons. Specifying this option will cause [width] & [height] to be ignored.
  ///
  /// Default: `1.0`
  final double scale;

  /// The fixed width for the video output.
  /// This may be used for performance reasons.
  ///
  /// Default: `null`
  final int? width;

  /// The fixed height for the video output.
  /// This may be used for performance reasons.
  ///
  /// Default: `null`
  final int? height;

  /// Whether to enable hardware acceleration.
  ///
  /// DO NOT DISABLE THIS OPTION MEANINGLESSLY.
  /// THE BATTERY WILL DRAIN, THE DEVICE MAY HEAT UP & CPU USAGE WILL BE HIGH.
  ///
  /// Default: `true`
  final bool enableHardwareAcceleration;

  /// Whether to use Flutter's `SurfaceProducer` API on Android.
  ///
  /// This option only has effect on Android. If disabled, the Android
  /// implementation uses the `SurfaceTexture` code path instead. The
  /// `SurfaceTexture` code path is only effective with Android's Skia backend.
  ///
  /// Default: `true`
  final bool enableAndroidSurfaceProducer;

  /// Whether to render via a native Android `SurfaceView` underlay behind a
  /// transparent `FlutterSurfaceView` instead of Flutter's `TextureRegistry`.
  ///
  /// Enables direct HWC hardware overlay (`hwRender:1` / `DispLink`) on TV
  /// SoCs such as MediaTek MT9655 when paired with `vo=mediacodec_embed`.
  ///
  /// Default: `false`
  final bool useAndroidSurfaceView;

  /// Whether to attach `android.view.Surface` after video parameters are known.
  ///
  /// Default:
  /// * [vo] == gpu : `true`
  /// * [vo] != gpu : `false`
  final bool? androidAttachSurfaceAfterVideoParameters;

  /// {@macro video_controller_configuration}
  const VideoControllerConfiguration({
    this.vo,
    this.hwdec,
    this.width,
    this.height,
    this.scale = 1.0,
    this.enableHardwareAcceleration = true,
    this.enableAndroidSurfaceProducer = true,
    this.useAndroidSurfaceView = false,
    this.androidAttachSurfaceAfterVideoParameters,
  });

  /// Returns a copy of this class with the given fields replaced by the new values.
  VideoControllerConfiguration copyWith({
    String? vo,
    String? hwdec,
    double? scale,
    int? width,
    int? height,
    bool? enableHardwareAcceleration,
    bool? enableAndroidSurfaceProducer,
    bool? useAndroidSurfaceView,
    bool? androidAttachSurfaceAfterVideoParameters,
  }) => VideoControllerConfiguration(
    vo: vo ?? this.vo,
    hwdec: hwdec ?? this.hwdec,
    scale: scale ?? this.scale,
    width: width ?? this.width,
    height: height ?? this.height,
    enableHardwareAcceleration:
        enableHardwareAcceleration ?? this.enableHardwareAcceleration,
    enableAndroidSurfaceProducer:
        enableAndroidSurfaceProducer ?? this.enableAndroidSurfaceProducer,
    useAndroidSurfaceView: useAndroidSurfaceView ?? this.useAndroidSurfaceView,
    androidAttachSurfaceAfterVideoParameters:
        androidAttachSurfaceAfterVideoParameters ??
        this.androidAttachSurfaceAfterVideoParameters,
  );
}
