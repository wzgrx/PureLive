# PureLive media_kit_video patch

- Upstream: `https://github.com/Predidit/media-kit.git`
- Base commit: `803c4a27912091db6f839d48d1b984a0d9f588c7` (2026-09-26, "fix(native): handle unavailable mpv properties safely"; `media_kit` follows the same commit)
- Synced to `6b188ae978808a63e5b58b7ce61f7725238c04c5` (2026-10-14): upstream's only change, "update libmpv video binaries to v1.3.0", applies to `media_kit/hook/native_bundles.json` alone; the arm64, arm and x86_64 bundles here are PureLive's own builds (mpv 0.41.0, FFmpeg 9.0.2), so only the x86 bundle moved to v1.3.0.
- Package version: `media_kit_video 1.2.5`
- License: MIT; the upstream `LICENSE` is retained in this directory.

This revision uses `media_kit`'s Native Assets hook rather than the removed
`media_kit_libs_*` packages. The local patch was replayed with a three-way
merge against the new upstream video implementation. Android JNI references
now call the helper class shipped by `media_kit` directly. The unused upstream
`deletedGlobalObjectRefs` field was dropped; reference deletion remains
serialized by the existing Surface owner and delayed teardown.

## Why this copy exists

On Android, `AndroidVideoController` owns the `vo`, `wid` and Surface lifecycle.
PureLive's room-scoped audio mode also needs to select `vid=no` without replacing
the player or reopening the live stream. Sending that property independently
could race a rotation, PiP or Surface resize update and leave the UI waiting for
a video track or Surface that had already vanished.

This patch adds `VideoController.setVideoOutputEnabled` and makes the Android
controller the single owner of both the requested video-output state and the
Surface lifecycle. Track properties are issued from the controller's lock via
media_kit's asynchronous mpv request. The synchronous string-property FFI call
is deliberately avoided for headphone switching because a busy live demuxer
can block Flutter's isolate before the audio presentation or timeout paints.
Video mode always selects `vid=auto`, including while WID is temporarily zero;
only an explicit audio-only request selects `vid=no`. This avoids a startup
deadlock where disabling video before a Surface callback also prevented the
callback that would restore it. Surface replacement follows Flutter's
`SurfaceProducer` contract: every availability/resize queries `getSurface()`, a
changed Java Surface receives a new JNI global reference, and the old WID is
detached exactly once before delayed reference deletion. Geometry-only updates
do not reset `vo`, and Surface changes do not seek a live stream merely to
refresh rendering. The Android Surface-size MethodChannel request remains
outside the controller lock. Desktop platforms retain media_kit's existing
`setVideoTrack` behavior.

On Windows, PureLive also exposes a throttled `frameRevision` liveness signal.
The native D3D11 mailbox emits it only after a fence-confirmed frame has been
promoted for Flutter consumption; software rendering emits it after a completed
render. This lets `PlayerManager` distinguish “libmpv still says playing” from
“the presentation surface has stopped advancing”, recreate the renderer once,
then fall through to the existing CDN-line recovery. The signal carries no
pixels, is limited to two events per second, and does not alter normal frame
delivery or aspect-ratio policy.

`VideoController.setSize` also accepts an opt-in `force` flag on every platform
(only the Windows native implementation changes behavior). PureLive uses it on
the first layout after a Windows `Texture` remount so the current native output
receives a viewport even when its controller cache still contains equal width
and height. Normal resize calls keep the upstream equality fast path. Together
with the frame-progress fence, this prevents a 0×0 replacement output from
being treated as presentation-ready after an overlay route or transport retry.

## Maintenance

When updating the pinned media-kit revision:

1. Replace this directory with the new upstream package.
2. Reapply the controller API, Android state-owner patch, and Windows
   fence-confirmed frame-progress callback.
3. Compare every file against the new upstream commit; only the files described
   above, `pubspec.yaml`, this note and the policy helper should differ.
4. Run `flutter analyze`, the full test suite, Windows release build and Android
   ARM64 release build.
5. On Android, repeat video/audio toggles plus rotation, PiP and room re-entry.
6. On Windows, verify a deliberately stalled renderer is recreated once, a
   stalled CDN advances to the next line, a 0×0 candidate never replaces the
   active texture, remounting reasserts viewport size, and explicit pause never
   triggers the watchdog.

## iOS: no OpenGL ES frame in the background (2026-10-18)

`ios/.../plugin/TextureHW.swift` skips `render` while the app is in the
background (`AppVisibility`, following `didEnterBackground` /
`willEnterForeground`). iOS ends an app that issues OpenGL ES commands in the
background; with PureLive's background play (A18.1 c5) mpv keeps playing the
sound and the next frame is drawn once the app is back. The simulator's
software path (`TextureSW`) has no GL and is unchanged.

## Android initialization ordering (2026-10-30)

Initial mpv options and Surface attachment now share the controller lock.
A Surface published before the Create reply is retained and replayed after
initialization, so the startup vo=null cannot overwrite a valid gpu binding.
Creation still does not wait for a Surface. The application keys Video by its
controller because VideoState binds player width/height streams in initState;
replacing a native player must replace those listeners too. Factory race tests
and Android 9 generated-media native/screen comparisons cover both paths.

## Independent native player queues (2026-10-30)

The companion `media_kit` NativePlayer lock is instance-owned. Upstream's
static lock serialized every player's create/open/control/dispose operation,
so a held stop reply in a retired player also blocked its replacement from
initializing. The session's bounded retirement alone could not bypass that
shared queue. Each player's existing serialization and native event-buffer
ownership remain intact. The real-handle regression
`packages/live_player/test/native_instance_isolation_test.dart` holds an old
stop reply during disposal and requires a replacement to initialize, change
volume and pause before releasing the old reply. The original shared lock
times out; the instance lock passes. This is an identified common defect,
not original Sony/Huawei/Honor hardware acceptance.


## Early native lifecycle evidence (2026-10-31)

The companion media_kit NativePlayer exposes an optional exception-isolated
lifecycle listener. It emits fixed phase names and numeric end-file errors,
never media paths or native log text. MpvEngine assigns its diagnostic identity
before initialization, owns cleanup when its factory fails, and retains the
original setup exception. The real-handle setup-failure regression verifies
release before propagation. Session creation/stop retirement is bounded and
late completions cannot adopt a new room (G02.13).

## 2026-11-25 upstream render-API migration

Rebased onto Predidit/media-kit 484639aca5ffc754a65876c22f01dbb070225732.
Windows uses the upstream D3D11 render API; preserve PureLive's fence-confirmed
ProducerCommit result as the presented-frame signal. Failed native renders must
not increment frameRevision. Existing Surface, disposal, audio mode and viewport
patches remain. The native bundle must export the matching render API.
Linux prefers upstream's GLES3 context and keeps its GLES2 fallback.


## 2026-11-26：纹理退休与失败分配保留

Windows的Resize现在等待Flutter异步UnregisterTexture回调完成后，才调整旧共享mailbox并替换其句柄。该回调不再因destroyed标志提前跳过完成信号；析构的render-worker栅栏因而也涵盖先前resize的退休操作。契约来源为Flutter3.50.1官方texture_registrar.h和flutter_windows_texture_registrar.cc。

mailbox先完整分配替换槽再提交；失败保留旧槽、fence和尺寸，避免下一帧解引用空资源。Renderer仅在成功后更新尺寸，输出回调报告实际尺寸；失败重试在CheckAndResize中限为每秒一次，期间继续使用有效旧资源。

原生回归windows/tests/mailbox_resize_test.cc：在VS x64开发环境，以该目录为-I，编译测试和mailbox_swap_chain.cc，链接d3d11.lib/dxgi.lib；D3D11 WARP拒绝非法纹理尺寸后必须保留有效mailbox，并能再次正常resize及ProducerCommit。旧实现返回10，新实现返回0。此回归验证分配失败的处理，不冒充原用户显卡或原闪退转储已复现；同源成品的多播放器压力/长播另行记录。


### 注册发布竞态

独立生成数据压力场景的原生转储证明：GPU描述符回调在textures_.at(texture_id_)抛std::out_of_range，what为invalid unordered_map<K, T> key，跨Flutter引擎noexcept边界后进程fastfail。新ID此前在入表锁之前就已可见。现将RegisterTexture/ID发布/两张表入表一并加锁；硬件及软件回调显式find并拒绝destroyed状态，不让失效纹理异常穿过引擎边界。

### 实际纹理尺寸与描述符一致

失败分配保留要求先用请求width/height分配替换mailbox，成功后才提交renderer尺寸；不能用旧width_/height_分配却向Flutter报告新尺寸。windows/tests/renderer_dimensions_test.cc以D3D11 WARP读取真实texture GetDesc，覆盖成功resize、非法尺寸失败保留、再次resize。保留GPU输出及原硬件解码偏好；不含私有软件输出强制实验或直接纹理指针实验。Flutter GetGraphicsAdapter的自有引用由ComPtr::Attach接管并释放。

## Android native SurfaceView underlay (TV direct hardware overlay)

On Android TV SoCs such as MediaTek MT9655 (Android 14), binding MediaCodec
(`vo=mediacodec_embed`) to Flutter's `SurfaceProducer` (`ImageReader`, `maxImages=7`)
or `SurfaceTexture` forces `C2MtkVdecTv` onto `hwRender:0, gdec:1`, which deadlocks
on 2K high-fps streams (e.g. 2560×1440@90fps) when all 7 BufferQueue slots fill and
leaks VDEC instances (`ENOMEM / -12`) until force-stop.

`VideoControllerConfiguration.useAndroidSurfaceView` (opt-in, default `false`)
adds an Android `NativeSurfaceViewHost` managed via `ActivityAware` in
`MediaKitVideoPlugin`:

- Places an opaque black underlay `FrameLayout` at index 0 of `android.R.id.content`
  behind a transparent `FlutterSurfaceView` (`TransparencyMode.transparent` on TV),
  with an independent `SurfaceView` per active player handle so room switches never
  collide on `ANativeWindow` producer ownership.
- Passes the real `SurfaceView` `Surface` JNI global ref directly as mpv `--wid`
  with `vo=mediacodec_embed` + `hwdec=mediacodec`, enabling `hwRender:1, gdec:0`
  and `DispLinkClient` hardware direct overlay while Flutter UI and danmaku
  composite transparently above via `FlutterSurfaceView`.
- Synchronizes `BoxFit` viewport bounds in physical pixels via
  `VideoOutputManager.SetSurfaceViewport`, tracks visibility through
  `AndroidSurfaceViewOverlay` (deferring ancestor notifications to post-frame
  callbacks when called during build/dispose passes) + `TickerMode`, supports
  dynamic `setVideoOutputDriver` (`mediacodec_embed` → `gpu`) for software
  fallback, and explicitly detaches `vo=null` / `wid=0` before
  `VideoOutputManager.Dispose`.

### 2026-12-07 maintainer integration of PR339

The contribution is pinned to Grayon/PureLive commit 1f3613dbbc699faf64ccc2c485a02e1e74343bf0. Its TCL/MT9655 profile observations remain contributor evidence, separate from the maintainer's checks.

Upgrade defaults retain texture output. The opt-in requires a detected Android TV single-view owner; multiview, initial mirror and an explicit software decoder cannot opt in. Runtime mirror and route visibility are sent per native handle, with a presentation-owner token preventing old slots from hiding their replacement. A returning retained route reclaims its existing controller. Activity detach removes old views without discarding active handle records.

Native retirement has no inner timeout that pretends to cancel queued mpv work: old callbacks are fenced, vo/wid detach completes before Surface disposal, and the existing session-level bounded quarantine owns delayed retirement. Decoder fallback on an already created native surface uses gpu on that SurfaceView; it is not relabeled as a newly created SurfaceProducer.

## 2026-12-09: Windows D3D11 → S/W fallback & DXGI/VDD diagnostics (#327)

- Added non-throwing `D3D11Renderer::Create(...)` safe under `_HAS_EXCEPTIONS=0`, replacing startup exception-based fallback and removing `assert()` / unchecked `pixel_buffer_textures_.at(...)` calls in `windows/video_output.cc` so D3D11 device creation, mailbox allocation, or OOM failures never terminate the process.
- Added runtime D3D11 → `MPV_RENDER_API_TYPE_SW` pixel-buffer fallback (`VideoOutput::FallbackToSoftware`): when `MailboxSwapChain` reports sticky submission failure, `DXGI_ERROR_DEVICE_REMOVED`/`RESET`/`HUNG`, device loss during `Resize()`, or repeated `mpv_render_context_render` errors, the GPU texture is retired via `UnregisterTexture` before freeing the D3D11 render context and device, then seamlessly switches to `FlutterDesktopPixelBuffer` and emits a fresh `VideoOutput.Resize` texture ID to Dart instead of stranding playback on a black screen.
- Fixed S/W dimension clamping (`windows/sw_dimensions.h`) so portrait and ultrawide streams preserve aspect ratio instead of collapsing to `0px` from integer division.
- Added structured single-line DXGI adapter/LUID/multi-GPU/VDD diagnostics (`D3D11AdapterDiagnostics`, hardware identifiers only, no URLs/secrets/paths) on D3D11 initialization and fallback, covered by `windows/tests/d3d11_diagnostics_and_fallback_test.cc`.

## 2026-12-29: Upstream Predidit/media-kit sync (733f5d6b)

Synced onto Predidit/media-kit `733f5d6b87fdec8773bd13b89225cbd54df2ccc3`:
- Integrated `feat(linux): desktop gl (#47)` in `media_kit_video/linux/` (prefer desktop OpenGL core profile for libplacebo `gpu-next` compute shaders, falling back to GLES 3 then GLES 2) while preserving PureLive's EGL 1.5 core `eglGetPlatformDisplay` fallback.
- Updated upstream-sourced `android_ia32` (`v1.3.2`) and `linux_arm64` (`20261224`) entries in `media_kit/hook/native_bundles.json`, retaining PureLive's self-built mpv 0.42.0 + FFmpeg 9.1 bundles for Android arm64/arm/x64, Windows x64/arm64, Linux x64, iOS, and macOS.
