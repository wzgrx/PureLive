import AVFoundation
import Flutter
import UniformTypeIdentifiers

/// Serve only the already-fetched fragment. No temporary media file or
/// second connection to the provider is needed for the audio reader.
private final class PlaybackFragment: NSObject, AVAssetResourceLoaderDelegate {
  let bytes: Data
  let url: URL
  let contentType: String
  private let queue = DispatchQueue(label: "astra.fragment.bytes")

  init?(data: Data, ext: String) {
    guard !data.isEmpty, data.count <= 16 * 1024 * 1024,
          ext == "mp4" || ext == "aac",
          let url = URL(string: "astra-playback://audio/fragment." + ext),
          let type = UTType(filenameExtension: ext) else { return nil }
    self.url = url
    self.contentType = type.identifier
    self.bytes = data
    super.init()
  }

  func asset() -> AVURLAsset {
    let asset = AVURLAsset(url: url)
    asset.resourceLoader.setDelegate(self, queue: queue)
    return asset
  }

  func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
      shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
    guard request.request.url == url else { return false }
    if let info = request.contentInformationRequest {
      info.contentType = contentType
      info.contentLength = Int64(bytes.count)
      info.isByteRangeAccessSupported = true
    }
    if let part = request.dataRequest {
      let start = max(part.requestedOffset, part.currentOffset)
      guard part.requestedOffset >= 0, start >= 0, start <= Int64(bytes.count), part.requestedLength >= 0 else {
        request.finishLoading(with: URLError(.badServerResponse))
        return true
      }
      let available = bytes.count - Int(start)
      let remaining = max(0, part.requestedLength - Int(start - part.requestedOffset))
      let size = part.requestsAllDataToEndOfResource ? available : min(available, remaining)
      if size > 0 { part.respond(with: bytes.subdata(in: Int(start)..<(Int(start) + size))) }
    }
    request.finishLoading()
    return true
  }
}

/// The reader and all of its AVFoundation state belong to the serial queue.
/// The caller pulls one local PCM batch at a time and owns the job identifier.
final class RecordingPcm {
  private let work = DispatchQueue(label: "astra.recording.pcm", qos: .utility)
  private var owner: Int64?
  private var fragment: PlaybackFragment?
  private var firstPts: Int64?
  private var reader: AVAssetReader?
  private var output: AVAssetReaderTrackOutput?
  private enum Failure: Error { case invalid, unavailable }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
      let id = (args["id"] as? NSNumber)?.int64Value, id > 0
    else {
      result(FlutterError(code: "invalid", message: "Invalid recording job", details: nil))
      return
    }
    work.async {
      autoreleasepool {
        do {
          let value: Any?
          switch call.method {
          case "open":
            guard self.owner == nil, let path = args["path"] as? String,
              path.hasPrefix("/"), let offset = (args["offset"] as? NSNumber)?.int64Value,
              offset >= 0 else { throw Failure.invalid }
            self.owner = id
            try self.open(path, offset: offset)
            value = nil
          case "fragment":
            guard self.owner == nil, let data = args["bytes"] as? FlutterStandardTypedData,
                  let ext = args["ext"] as? String,
                  let part = PlaybackFragment(data: data.data, ext: ext)
            else { throw Failure.invalid }
            self.owner = id
            self.fragment = part
            try self.prepare(part.asset(), offset: 0)
            value = nil
          case "read":
            guard self.owner == id else { throw Failure.invalid }
            value = try self.read()
          case "close":
            self.close(id)
            value = nil
          default:
            throw Failure.invalid
          }
          DispatchQueue.main.async { result(value) }
        } catch {
          self.close(id)
          DispatchQueue.main.async {
            result(FlutterError(code: "decode", message: "Recording audio unavailable", details: nil))
          }
        }
      }
    }
  }

  private func open(_ path: String, offset: Int64) throws {
    let url = URL(fileURLWithPath: path)
    guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
    else { throw Failure.invalid }
    try prepare(AVURLAsset(url: url), offset: offset)
  }

  private func prepare(_ source: AVURLAsset, offset: Int64) throws {
    guard let track = source.tracks(withMediaType: .audio).first else { throw Failure.unavailable }
    let decoder = try AVAssetReader(asset: source)
    let target = AVAssetReaderTrackOutput(track: track, outputSettings: [
      AVFormatIDKey: kAudioFormatLinearPCM,
      AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false,
      AVLinearPCMIsNonInterleaved: false
    ])
    target.alwaysCopiesSampleData = false
    guard decoder.canAdd(target) else { throw Failure.unavailable }
    decoder.add(target)
    if offset > 0 {
      decoder.timeRange = CMTimeRange(start: CMTime(value: offset, timescale: 1000000),
                                      duration: .positiveInfinity)
    }
    guard decoder.startReading() else { throw Failure.unavailable }
    reader = decoder
    output = target
  }

  private func read() throws -> [Any]? {
    guard let reader, let output else { throw Failure.invalid }
    guard let sample = output.copyNextSampleBuffer() else {
      guard reader.status == .completed else { throw Failure.unavailable }
      return nil
    }
    guard let description = CMSampleBufferGetFormatDescription(sample),
          let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
          format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel == 16,
          format.mSampleRate >= 8000, format.mSampleRate <= 192000,
          (1...8).contains(format.mChannelsPerFrame),
          let block = CMSampleBufferGetDataBuffer(sample)
    else { throw Failure.unavailable }
    let size = CMBlockBufferGetDataLength(block)
    let time = CMSampleBufferGetPresentationTimeStamp(sample)
    guard size > 0, size <= 1048576, time.isNumeric else { throw Failure.unavailable }
    var data = Data(count: size)
    let status = data.withUnsafeMutableBytes { raw in
      CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: size, destination: raw.baseAddress!)
    }
    guard status == kCMBlockBufferNoErr else { throw Failure.unavailable }
    let pts = CMTimeConvertScale(time, timescale: 1000000, method: .default).value
    if fragment != nil, firstPts == nil { firstPts = pts }
    return [pts - (firstPts ?? 0), Int(format.mSampleRate), Int(format.mChannelsPerFrame),
            FlutterStandardTypedData(bytes: data)]
  }

  private func close(_ id: Int64) {
    guard owner == id else { return }
    reader?.cancelReading()
    output = nil
    reader = nil
    fragment = nil
    firstPts = nil
    owner = nil
  }

  deinit { reader?.cancelReading() }
}
