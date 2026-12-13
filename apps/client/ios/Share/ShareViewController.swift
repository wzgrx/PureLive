import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
  private let prompt = UILabel()
  private let item = UILabel()
  private let accept = UIButton(type: .system)
  private let copyButton = UIButton(type: .system)
  private let cancelButton = UIButton(type: .system)
  private var contents = ""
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

  private static func collect(_ items: [NSExtensionItem]) async -> [String] {
    var entries = [String]()
    func save(_ value: String) {
      let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
      if !cleaned.isEmpty && !cleaned.lowercased().hasPrefix("file:") &&
          !cleaned.contains("\0") && !entries.contains(cleaned) {
        entries.append(cleaned)
      }
    }
    for item in items.prefix(16) {
      for provider in (item.attachments ?? []).prefix(16) {
        if Task.isCancelled { return [] }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) { continue }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
           let value = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier),
           let url = value as? URL, let scheme = url.scheme?.lowercased(),
           ["https", "http"].contains(scheme), url.host != nil, url.user == nil, url.password == nil {
          save(url.absoluteString)
        } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                  let value = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) {
          if let text = value as? String { save(text) }
          if let attributed = value as? NSAttributedString { save(attributed.string) }
          if let data = value as? Data, let text = String(data: data, encoding: .utf8) { save(text) }
        }
      }
      if let text = item.attributedContentText?.string { save(text) }
    }
    return entries
  }

  private func display(_ entries: [String]) {
    let value = entries.joined(separator: "\n")
    guard !value.isEmpty else {
      prompt.text = "请选择直播间网址、分享码或含链接的文字。"
      return
    }
    guard value.utf16.count <= SharedRoomInbox.limit else {
      prompt.text = "分享文字过长，请只选择直播间网址。"
      return
    }
    contents = value
    item.text = entries.count == 1 ? "已读取 1 项分享内容" : "已读取 \(entries.count) 项分享内容"
    copyButton.isHidden = false
    accept.isHidden = !SharedRoomInbox.available
    prompt.text = accept.isHidden
      ? "此安装未启用共享容器。复制后打开 PureLive，在搜索框内粘贴。"
      : "发送后请在 10 分钟内打开 PureLive，确认要进入的直播间。"
  }

  @objc private func send() {
    guard !finished, !contents.isEmpty else { return }
    do {
      try SharedRoomInbox.enqueue(contents)
      close()
    } catch SharedRoomInbox.InboxError.full {
      prompt.text = "待处理的分享已满，请先打开 PureLive，也可以复制到搜索框。"
    } catch {
      prompt.text = "暂时未能保存。请复制后在 PureLive 搜索框粘贴。"
    }
  }

  @objc private func copyText() {
    guard !finished, !contents.isEmpty else { return }
    UIPasteboard.general.setItems([[UTType.plainText.identifier: contents]],
        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
    close()
  }

  @objc private func close() {
    guard !finished else { return }
    finished = true
    operation?.cancel()
    timeout?.cancel()
    extensionContext?.completeRequest(returningItems: nil)
  }
}
