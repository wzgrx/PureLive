import UIKit
import UniformTypeIdentifiers

private struct SharedAttachment {
  let provider: NSItemProvider
  let location: String?
  let representation: String?
  let suggestedName: String?

  init?(_ provider: NSItemProvider, fileFromURL: Bool = false) {
    let fileURL = provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
    let name = provider.suggestedName
    let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }.filter {
      $0.conforms(to: .data) && !$0.conforms(to: .url)
    }
    let document = types.first { type in
      guard let suffix = type.preferredFilenameExtension, suffix.lowercased() != "txt" else { return false }
      return SharedRoomInbox.maximum(for: "file." + suffix) != nil
    }
    // Preserve genuine text and web shares, including their plain-text fallbacks.
    // A file URL or a named playlist takes precedence over its text representation.
    if !fileURL && !fileFromURL {
      guard !provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
            !types.isEmpty else { return nil }
      let namedDocument = name.flatMap { SharedRoomInbox.maximum(for: $0) } != nil
      let binaryFile = !provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) &&
        (types.contains(.data) || name.map { !($0 as NSString).pathExtension.isEmpty } == true)
      guard document != nil || namedDocument || binaryFile else { return nil }
    }
    self.provider = provider
    location = fileURL ? UTType.fileURL.identifier : (fileFromURL ? UTType.url.identifier : nil)
    representation = document?.identifier ?? types.first?.identifier
    suggestedName = name
  }
}

private struct IncomingShare {
  var documents = [SharedAttachment]()
  var texts = [String]()
  var tooLong = false
  var tooMany = false
}

// NSItemProvider owns its temporary file only for the duration of the callback.
// Copy there, off the UI thread, and retain just a bounded list of receipts.
private final class ShareTransfer: @unchecked Sendable {
  private let lock = NSLock()
  private var stopped = false
  private var progress: Progress?
  private var staged = [SharedRoomInbox.Entry]()

  private func cancelled() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return stopped
  }

  private func track(_ job: Progress) {
    lock.lock()
    let cancel = stopped
    if !cancel { progress = job }
    lock.unlock()
    if cancel { job.cancel() }
  }

  func stop(completion: (() -> Void)? = nil) {
    lock.lock()
    stopped = true
    let entries = staged
    staged.removeAll()
    let job = progress
    progress = nil
    lock.unlock()
    job?.cancel()
    if entries.isEmpty {
      completion?()
    } else {
      DispatchQueue.global(qos: .utility).async {
        SharedRoomInbox.discard(entries)
        if let completion { DispatchQueue.main.async(execute: completion) }
      }
    }
  }

  private func record(_ entry: SharedRoomInbox.Entry) {
    lock.lock()
    let drop = stopped
    if !drop { staged.append(entry) }
    progress = nil
    lock.unlock()
    if drop { SharedRoomInbox.discard([entry]) }
  }

  func stage(_ file: SharedAttachment) async {
    guard !cancelled() else { return }
    var originalName: String?
    if let location = file.location {
      let entry: SharedRoomInbox.Entry = await withCheckedContinuation { continuation in
        file.provider.loadItem(forTypeIdentifier: location, options: nil) { [self] item, _ in
          let url = (item as? URL) ?? (item as? Data).flatMap { data -> URL? in
            guard data.count <= 16_384 else { return nil }
            return URL(dataRepresentation: data, relativeTo: nil)
          }
          guard let url, url.isFileURL else {
            continuation.resume(returning: SharedRoomInbox.rejected(file.suggestedName, .unavailable))
            return
          }
          continuation.resume(returning: SharedRoomInbox.stage(url, name: url.lastPathComponent, cancelled: cancelled))
        }
      }
      if entry.error != .unavailable || file.representation == nil || cancelled() {
        record(entry)
        return
      }
      if let name = entry.name, SharedRoomInbox.maximum(for: name) != nil { originalName = name }
    }
    guard let type = file.representation, !cancelled() else { return }
    let name = originalName ?? file.suggestedName.flatMap { ($0 as NSString).pathExtension.isEmpty ? nil : $0 }
    let entry: SharedRoomInbox.Entry = await withCheckedContinuation { continuation in
      let job = file.provider.loadFileRepresentation(forTypeIdentifier: type) { [self] url, _ in
        guard let url else {
          continuation.resume(returning: SharedRoomInbox.rejected(name, .unavailable))
          return
        }
        continuation.resume(returning: SharedRoomInbox.stage(url, name: name ?? url.lastPathComponent,
                                                           cancelled: cancelled))
      }
      track(job)
    }
    record(entry)
  }

  func publish(_ text: String) throws {
    lock.lock()
    let entries = staged
    let cancelled = stopped
    lock.unlock()
    guard !cancelled else { throw SharedRoomInbox.InboxError.unavailable }
    try SharedRoomInbox.enqueue(text, documents: entries)
  }
}

final class ShareViewController: UIViewController {
  private let prompt = UILabel()
  private let item = UILabel()
  private let accept = UIButton(type: .system)
  private let copyButton = UIButton(type: .system)
  private let cancelButton = UIButton(type: .system)
  private var contents = ""
  private var documents = [SharedAttachment]()
  private var transfer: ShareTransfer?
  private var finished = false
  private var operation: Task<Void, Never>?
  private var timeout: Task<Void, Never>?

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    let scroll = UIScrollView()
    let stack = UIStackView()
    for element in [scroll, stack] { element.translatesAutoresizingMaskIntoConstraints = false }
    view.addSubview(scroll)
    scroll.addSubview(stack)
    stack.axis = .vertical
    stack.spacing = 14
    let frame = scroll.frameLayoutGuide
    let body = scroll.contentLayoutGuide
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
      stack.topAnchor.constraint(equalTo: body.topAnchor, constant: 24),
      stack.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -20),
      stack.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 20),
      stack.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -20),
      stack.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -40)
    ])
    let title = UILabel()
    title.text = "分享到 PureLive Astra"
    title.font = .preferredFont(forTextStyle: .title2)
    title.accessibilityTraits = .header
    prompt.font = .preferredFont(forTextStyle: .body)
    prompt.textColor = .secondaryLabel
    prompt.text = "正在读取分享内容…"
    item.font = .preferredFont(forTextStyle: .headline)
    for label in [title, item, prompt] {
      label.numberOfLines = 0
      label.adjustsFontForContentSizeCategory = true
      stack.addArrangedSubview(label)
    }
    let actions: [(UIButton, String, Selector)] = [
      (accept, "发送到 PureLive", #selector(send)),
      (copyButton, "复制并返回", #selector(copyText)),
      (cancelButton, "取消", #selector(close))
    ]
    for (button, name, action) in actions {
      var style: UIButton.Configuration = button === accept ? .filled() : .tinted()
      style.title = name
      style.cornerStyle = .large
      button.configuration = style
      button.addTarget(self, action: action, for: .touchUpInside)
      button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
      stack.addArrangedSubview(button)
    }
    accept.isHidden = true
    copyButton.isHidden = true
    preferredContentSize = CGSize(width: 440, height: 370)
    let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
    operation = Task { @MainActor [weak self] in
      let result = await Self.collect(items)
      guard !Task.isCancelled, let self, !self.finished else { return }
      self.timeout?.cancel()
      self.display(result)
    }
    timeout = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: 12_000_000_000)
      guard !Task.isCancelled, let self, !self.finished else { return }
      self.operation?.cancel()
      self.prompt.text = "读取超时，请返回来源应用后重试。"
    }
  }

  private static func collect(_ items: [NSExtensionItem]) async -> IncomingShare {
    var result = IncomingShare()
    var count = 0
    func save(_ value: String) {
      guard value.utf16.count <= SharedRoomInbox.limit else { result.tooLong = true; return }
      let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
      if !cleaned.isEmpty && !cleaned.lowercased().hasPrefix("file:") &&
          !cleaned.contains("\0") && !result.texts.contains(cleaned) {
        count += cleaned.utf16.count + (result.texts.isEmpty ? 0 : 1)
        guard count <= SharedRoomInbox.limit else { result.tooLong = true; return }
        result.texts.append(cleaned)
      }
    }
    guard items.count <= 16 else { result.tooMany = true; return result }
    for item in items {
      let attachments = item.attachments ?? []
      let before = result.documents.count
      guard attachments.count <= 16 else { result.tooMany = true; return result }
      for provider in attachments {
        if Task.isCancelled { return result }
        if let file = SharedAttachment(provider) {
          result.documents.append(file)
          continue
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
           let value = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier),
           let url = value as? URL {
          if url.isFileURL, let file = SharedAttachment(provider, fileFromURL: true) {
            result.documents.append(file)
            continue
          }
          if let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
             url.host != nil, url.user == nil, url.password == nil {
            save(url.absoluteString)
            continue
          }
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
           let value = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) {
          if let text = value as? String { save(text) }
          if let attributed = value as? NSAttributedString { save(attributed.string) }
          if let data = value as? Data {
            if data.count > 4 * SharedRoomInbox.limit { result.tooLong = true }
            else if let text = String(data: data, encoding: .utf8) { save(text) }
          }
        }
      }
      // Some providers repeat filenames as attributed text. Keep those out of room search.
      if before == result.documents.count, let text = item.attributedContentText?.string { save(text) }
    }
    return result
  }

  private static let manual = "请将文件保存到“文件”，再到 PureLive 的频道管理、节目单或备份导入中选择文件。"

  private func display(_ share: IncomingShare) {
    guard !share.tooMany, share.documents.count + (share.texts.isEmpty ? 0 : 1) <= SharedRoomInbox.capacity else {
      prompt.text = "一次最多接收 \(SharedRoomInbox.capacity) 项分享，请分批发送。"
      return
    }
    guard !share.tooLong else {
      prompt.text = "分享文字过长，请只选择直播间网址。"
      return
    }
    contents = share.texts.joined(separator: "\n")
    documents = share.documents
    guard !contents.isEmpty || !documents.isEmpty else {
      prompt.text = "请选择直播间网址、分享码、含链接的文字或要导入的文件。"
      return
    }
    copyButton.isHidden = contents.isEmpty
    accept.isHidden = !SharedRoomInbox.available
    if !documents.isEmpty {
      item.text = "已选择 \(documents.count) 个文件" + (contents.isEmpty ? "" : "和分享文字")
      if !contents.isEmpty { copyButton.configuration?.title = "仅复制文字并返回" }
      prompt.text = accept.isHidden
        ? "此安装未启用共享容器。" + Self.manual + (contents.isEmpty ? "" : "文字可复制到搜索框。")
        : "M3U、M3U8、TXT 每个限 16 MiB，XML、GZ、JSON 每个限 48 MiB，暂存共限 96 MiB。发送后请在 10 分钟内打开 PureLive 确认导入。"
      return
    }
    item.text = "已读取 \(share.texts.count) 项分享内容"
    prompt.text = accept.isHidden
      ? "此安装未启用共享容器。复制后打开 PureLive，在搜索框内粘贴。"
      : "发送后请在 10 分钟内打开 PureLive，确认要进入的直播间。"
  }

  private func retry(_ message: String) {
    timeout?.cancel()
    operation?.cancel()
    transfer?.stop()
    transfer = nil
    accept.isEnabled = true
    copyButton.isEnabled = true
    cancelButton.isEnabled = true
    prompt.text = message
  }

  @objc private func send() {
    guard !finished, transfer == nil, !contents.isEmpty || !documents.isEmpty else { return }
    let job = ShareTransfer()
    let files = documents
    let text = contents
    transfer = job
    accept.isEnabled = false
    copyButton.isEnabled = false
    operation = Task { @MainActor [weak self] in
      for (index, file) in files.enumerated() {
        guard !Task.isCancelled, self?.transfer === job else { job.stop(); return }
        self?.prompt.text = "正在暂存文件（\(index + 1) / \(files.count)）…"
        await job.stage(file)
      }
      guard !Task.isCancelled, let self, self.transfer === job else { job.stop(); return }
      self.timeout?.cancel()
      self.cancelButton.isEnabled = false
      do {
        try await Task.detached(priority: .userInitiated) { try job.publish(text) }.value
        self.transfer = nil
        self.close()
      } catch SharedRoomInbox.InboxError.full {
        self.retry("待处理的分享已满，请先打开 PureLive 处理已有分享，再分批发送。")
      } catch {
        self.retry(files.isEmpty ? "暂时未能保存。请复制后在 PureLive 搜索框粘贴。" : "暂时未能保存。" + Self.manual)
      }
    }
    timeout = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: 60_000_000_000)
      guard !Task.isCancelled, let self, self.transfer === job else { return }
      self.retry("暂存超时，请重试。" + Self.manual)
    }
  }

  @objc private func copyText() {
    guard !finished, transfer == nil, !contents.isEmpty else { return }
    UIPasteboard.general.setItems([[UTType.plainText.identifier: contents]],
        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
    close()
  }

  @objc private func close() {
    guard !finished else { return }
    finished = true
    operation?.cancel()
    timeout?.cancel()
    if let job = transfer {
      transfer = nil
      job.stop { [context = extensionContext] in context?.completeRequest(returningItems: nil) }
    } else {
      extensionContext?.completeRequest(returningItems: nil)
    }
  }
}
