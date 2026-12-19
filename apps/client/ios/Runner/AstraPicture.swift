import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import Flutter
import UIKit

// Each native view is only an anchor. Keep the controller and the last
// frame alive across Flutter rebuilding the surface for full screen.
private final class PictureAnchor: UIView, FlutterPlatformView {
  weak var coordinator: AstraPicture?
  let texture: Int64

  init(frame: CGRect, texture: Int64, coordinator: AstraPicture) {
    self.texture = texture
    self.coordinator = coordinator
    super.init(frame: frame)
    isOpaque = false
    isUserInteractionEnabled = false
    accessibilityElementsHidden = true
    clipsToBounds = true
  }

  required init?(coder: NSCoder) { return nil }
  func view() -> UIView { self }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    coordinator?.anchorChanged(self)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    coordinator?.resize(self)
  }
}

// During a full-screen transition two Flutter platform views can briefly
// refer to the same texture. Closing the newer route can expose the first
// view again without another didMoveToWindow on that view.
private final class PictureAnchorRef {
  weak var view: PictureAnchor?
  init(_ view: PictureAnchor) { self.view = view }
}

private final class PictureBufferPool {
  private var size = (0, 0)
  private var pool: CVPixelBufferPool?
  private var format: CMVideoFormatDescription?
  private let threshold = [kCVPixelBufferPoolAllocationThresholdKey: 4] as CFDictionary

  // Producer buffers may be reused by the renderer as soon as this callback
  // returns. Bound both the size and count of independently retained frames.
  func sample(from input: CVPixelBuffer) -> CMSampleBuffer? {
    let w = CVPixelBufferGetWidth(input), h = CVPixelBufferGetHeight(input)
    guard w > 1, h > 1 else { return nil }
    let scale = min(1.0, 960.0 / Double(max(w, h)))
    let width = max(2, Int((Double(w) * scale / 2).rounded()) * 2)
    let height = max(2, Int((Double(h) * scale / 2).rounded()) * 2)
    if pool == nil || size != (width, height) {
      pool = nil
      format = nil
      let attributes: [CFString: Any] = [
        kCVPixelBufferWidthKey: width,
        kCVPixelBufferHeightKey: height,
        kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
        kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()
      ]
      guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
              == kCVReturnSuccess else { return nil }
      size = (width, height)
    }
    guard let pool = pool else { return nil }
    var copy: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, threshold, &copy)
            == kCVReturnSuccess,
          let pixel = copy, AstraCopyPicturePixels(input, pixel) else { return nil }
    if format == nil {
      guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixel,
             formatDescriptionOut: &format) == noErr else { return nil }
    }
    guard let description = format else { return nil }
    var timing = CMSampleTimingInfo(duration: .invalid,
        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixel,
            formatDescription: description, sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
          let ready = sample else { return nil }
    AstraPresentImmediately(ready)
    return ready
  }
}

final class AstraPicture: NSObject, FlutterPlatformViewFactory,
    AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
  static var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

  private let frames: AstraVideoFrames
  private let channel: FlutterMethodChannel
  private var anchors = [PictureAnchorRef]()
  private var retired = false
  private var layer: AVSampleBufferDisplayLayer?
  private var buffers: PictureBufferPool?
  private var controller: AVPictureInPictureController?
  private var owner = 0
  private var playing = false
  private var automatic = false
  private var legacyAutomatic = false
  private var floating = false
  private var confirmed = false
  private var restoring = false
  private var restoreRequest = 0
  private var restoration: ((Bool) -> Void)?
  private var starting = false
  private var pending: FlutterResult?
  private var request = 0
  private var nextFrame: CFTimeInterval = 0
  private var texture: Int64 { frames.selectedTexture }
  private var anchor: PictureAnchor? {
    for entry in anchors.reversed() {
      if let view = entry.view, view.texture == texture, view.window != nil,
         !view.bounds.isEmpty, !view.isHidden { return view }
    }
    return nil
  }

  init(frames: AstraVideoFrames, channel: FlutterMethodChannel) {
    self.frames = frames
    self.channel = channel
    super.init()
    frames.onFrame = { [weak self] id, frame in
      self?.receive(id, frame)
    }
    frames.onRetire = { [weak self] id in
      guard let self = self, self.texture == id else { return }
      self.clear()
    }
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64,
              arguments args: Any?) -> FlutterPlatformView {
    let value = (args as? [String: Any])?["texture"] as? NSNumber
    return PictureAnchor(frame: frame, texture: value?.int64Value ?? -1, coordinator: self)
  }

  fileprivate func anchorChanged(_ view: PictureAnchor) {
    guard !retired, view.texture >= 0 else { return }
    let wasAttached = layer?.superlayer === view.layer
    anchors.removeAll { $0.view === view || $0.view?.window == nil }
    if view.window != nil {
      anchors.append(PictureAnchorRef(view))
    }
    if view.texture == texture { attach() }
    // The native view can arrive after the first playing report, or an
    // existing view can regain the layer when its full-screen peer leaves.
    // Dart verifies the texture against the current decoder in both cases.
    if view.window != nil || (wasAttached && view.texture == texture && anchor != nil) {
      channel.invokeMethod("pictureAnchorReady", arguments: ["texture": view.texture])
    }
  }

  fileprivate func resize(_ view: PictureAnchor) {
    if !retired, view.texture == texture { attach() }
  }

  private func attach() {
    guard !retired, owner > 0, texture >= 0 else { return }
    guard let view = anchor else {
      layer?.removeFromSuperlayer()
      syncAutomatic()
      return
    }
    if layer == nil {
      let output = AVSampleBufferDisplayLayer()
      output.videoGravity = .resizeAspect
      layer = output
      buffers = PictureBufferPool()
    }
    guard let output = layer else { return }
    if output.superlayer !== view.layer {
      output.removeFromSuperlayer()
      view.layer.addSublayer(output)
      nextFrame = 0
    }
    if output.frame != view.bounds {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      output.frame = view.bounds
      CATransaction.commit()
    }
    if controller == nil {
      let source = AVPictureInPictureController.ContentSource(
          sampleBufferDisplayLayer: output, playbackDelegate: self)
      let pip = AVPictureInPictureController(contentSource: source)
      pip.delegate = self
      pip.requiresLinearPlayback = true
      controller = pip
    }
    syncAutomatic()
    if restoration != nil { finishRestoration(true) }
  }

  func update(owner id: Int, texture identity: Int64, playing active: Bool, automatic desired: Bool?) {
    guard !retired, id > 0, identity >= 0, Self.supported else {
      if owner != 0 { clear() }
      return
    }
    let changed = id != owner || identity != texture
    if let desired = desired {
      legacyAutomatic = false
      automatic = desired
    } else if changed {
      automatic = legacyAutomatic
    }
    if changed {
      clear()
      owner = id
      frames.selectedTexture = identity
      playing = active
      attach()
    } else if playing != active {
      playing = active
      if !active && (starting || pending != nil) && controller?.isPictureInPictureActive != true {
        endAttempt()
        return
      }
      controller?.invalidatePlaybackState()
      syncAutomatic()
    } else {
      syncAutomatic()
    }
  }

  func setAutomatic(_ enabled: Bool) {
    legacyAutomatic = enabled
    automatic = enabled
    syncAutomatic()
  }

  func setAutomatic(_ enabled: Bool, owner id: Int, texture identity: Int64) {
    guard !retired, id > 0, id == owner, identity == texture else { return }
    legacyAutomatic = false
    automatic = enabled
    syncAutomatic()
  }

  private func syncAutomatic() {
    guard let pip = controller else { return }
    let enabled = automatic && playing && anchor != nil
    if pip.canStartPictureInPictureAutomaticallyFromInline != enabled {
      pip.canStartPictureInPictureAutomaticallyFromInline = enabled
    }
  }

  private func receive(_ id: Int64, _ frame: CVPixelBuffer) {
    guard texture == id, let output = layer,
          floating || starting || anchor?.window != nil else { return }
    let now = CACurrentMediaTime()
    guard now >= nextFrame else { return }
    // The normal inline video stays at its own frame rate. Warm the system
    // layer sparingly until an automatic or explicit transition begins.
    nextFrame = now + ((floating || starting || pending != nil) ? 1.0 / 30 : 0.5)
    if output.status == .failed || output.requiresFlushToResumeDecoding { output.flush() }
    guard output.isReadyForMoreMediaData, let sample = buffers?.sample(from: frame) else { return }
    output.enqueue(sample)
  }

  func enter(owner id: Int, texture identity: Int64, result: @escaping FlutterResult) {
    guard !retired, owner == id, id > 0, texture == identity, identity >= 0, playing,
          !restoring, pending == nil else { result(false); return }
    if controller?.isPictureInPictureActive == true { result(true); return }
    request &+= 1
    pending = result
    nextFrame = 0
    let token = request
    tryStarting(token, attempts: 24)
    watchStart(token)
  }

  private func watchStart(_ token: Int) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
      guard let self = self, token == self.request, self.starting || self.pending != nil else { return }
      if self.controller?.isPictureInPictureActive == true {
        self.started()
      } else {
        self.endAttempt()
      }
    }
  }

  private func tryStarting(_ token: Int, attempts: Int) {
    guard token == request, pending != nil, !starting else { return }
    if let pip = controller, anchor?.window != nil, playing, pip.isPictureInPicturePossible {
      starting = true
      pip.startPictureInPicture()
    } else if attempts > 0 && playing {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
        self?.tryStarting(token, attempts: attempts - 1)
      }
    } else {
      finish(false)
    }
  }

  private func finish(_ started: Bool) {
    request &+= 1
    let callback = pending
    pending = nil
    starting = false
    callback?(started)
  }

  private func started() {
    confirmed = true
    signal("floating")
    finish(true)
  }

  private func finishRestoration(_ restored: Bool) {
    restoreRequest &+= 1
    let callback = restoration
    restoration = nil
    callback?(restored)
  }

  private func signal(_ mode: String) {
    let visible = mode == "floating"
    guard owner > 0, floating != visible else { return }
    floating = visible
    nextFrame = 0
    channel.invokeMethod("picture", arguments: ["id": owner, "texture": texture, "mode": mode])
  }

  private func detachController() {
    let old = controller
    controller = nil
    old?.delegate = nil
    old?.canStartPictureInPictureAutomaticallyFromInline = false
    if starting || old?.isPictureInPictureActive == true { old?.stopPictureInPicture() }
    old?.contentSource = nil
    restoring = false
    confirmed = false
    finishRestoration(false)
    signal("normal")
    finish(false)
  }

  private func endAttempt() {
    // A timed-out start must never take over the replacement in-app window.
    detachController()
    attach()
  }

  private func clear() {
    detachController()
    owner = 0
    frames.selectedTexture = -1
    playing = false
    nextFrame = 0
    layer?.flushAndRemoveImage()
    layer?.removeFromSuperlayer()
    layer = nil
    buffers = nil
  }

  func invalidate() {
    guard !retired else { return }
    retired = true
    frames.onFrame = nil
    frames.onRetire = nil
    anchors.removeAll()
    clear()
  }

  func pictureInPictureControllerWillStartPictureInPicture(_ pip: AVPictureInPictureController) {
    guard pip === controller else { return }
    // Automatic starts have no pending Flutter result. They still need an
    // end to the provisional floating state if AVKit cancels the transition.
    if !starting && pending == nil {
      // A pause or a change of policy can reach us after AVKit queued the
      // automatic start. A manual start already owns a pending request.
      guard automatic && playing else {
        starting = true
        endAttempt()
        return
      }
      request &+= 1
      watchStart(request)
    }
    restoring = false
    starting = true
    signal("floating")
  }

  func pictureInPictureControllerDidStartPictureInPicture(_ pip: AVPictureInPictureController) {
    guard pip === controller else { return }
    started()
  }

  func pictureInPictureController(_ pip: AVPictureInPictureController,
                                  failedToStartPictureInPictureWithError error: Error) {
    guard pip === controller else { return }
    confirmed = false
    restoring = false
    finishRestoration(false)
    signal("normal")
    finish(false)
  }

  func pictureInPictureController(_ pip: AVPictureInPictureController,
      restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
    guard pip === controller, owner > 0, restoration == nil else { done(false); return }
    restoring = true
    restoration = done
    restoreRequest &+= 1
    let token = restoreRequest
    // Flutter may still be moving the inline surface between routes.
    // Complete only after this owner's actual layer has a destination.
    attach()
    guard restoration != nil else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
      guard let self = self, token == self.restoreRequest else { return }
      self.finishRestoration(false)
    }
  }

  func pictureInPictureControllerDidStopPictureInPicture(_ pip: AVPictureInPictureController) {
    guard pip === controller else { return }
    let dismissed = confirmed && !restoring
    restoring = false
    confirmed = false
    finishRestoration(false)
    signal(dismissed ? "dismissed" : "normal")
    finish(false)
  }

  func pictureInPictureController(_ pip: AVPictureInPictureController, setPlaying active: Bool) {
    guard pip === controller, owner > 0, playing != active else { return }
    channel.invokeMethod("media", arguments: [
      "id": owner, "texture": texture, "command": active ? "play" : "pause"
    ])
  }

  func pictureInPictureControllerTimeRangeForPlayback(_ pip: AVPictureInPictureController) -> CMTimeRange {
    // A linear stream of the existing, already-rendered video. Seeking stays
    // on the original player, so there is no second AVKit timeline to drift.
    CMTimeRange(start: .zero, duration: .positiveInfinity)
  }

  func pictureInPictureControllerIsPlaybackPaused(_ pip: AVPictureInPictureController) -> Bool {
    pip !== controller || !playing
  }

  func pictureInPictureController(_ pip: AVPictureInPictureController,
                                  didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
    if pip === controller { nextFrame = 0 }
  }

  func pictureInPictureController(_ pip: AVPictureInPictureController,
                                  skipByInterval interval: CMTime, completion done: @escaping () -> Void) {
    done()
  }
}
