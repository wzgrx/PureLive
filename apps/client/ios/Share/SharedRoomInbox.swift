import Foundation

// Both targets use the same envelope. Only a share explicitly accepted by
// the sender is stored. The receiving UI acknowledges each item separately.
enum SharedRoomInbox {
  private static let files = FileManager.default
  static let limit = 16_384
  static let lifetime: TimeInterval = 10 * 60
  private static let capacity = 12

  struct Entry: Codable {
    let id: UUID
    let created: Date
    let text: String
  }

  enum InboxError: Error {
    case unavailable, full, invalid
  }

  private static var directory: URL? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "AstraShareGroup") as? String,
          group.hasPrefix("group."),
          let root = files.containerURL(forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    return root.appendingPathComponent("RoomShares", isDirectory: true)
  }

  static var available: Bool { directory != nil }

  private static func item(_ id: UUID, in folder: URL) -> URL {
    folder.appendingPathComponent(id.uuidString).appendingPathExtension("json")
  }

  private static func entries(in folder: URL) throws -> [Entry] {
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
    let urls = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                           options: .skipsHiddenFiles)
    let now = Date()
    var pending = [Entry]()
    for url in urls where url.pathExtension == "json" {
      guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
            let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
            info.isSymbolicLink == false, let length = info.fileSize, length < 131_072,
            let data = try? Data(contentsOf: url) else { continue }
      guard let entry = try? JSONDecoder().decode(Entry.self, from: data),
            entry.id == id, !entry.text.isEmpty, entry.text.utf16.count <= limit,
            entry.created <= now.addingTimeInterval(30),
            now.timeIntervalSince(entry.created) < lifetime else {
        try? files.removeItem(at: url)
        continue
      }
      pending.append(entry)
    }
    return pending.sorted { $0.created < $1.created }
  }

  static func enqueue(_ text: String) throws {
    guard !text.isEmpty, text.utf16.count <= limit else { throw InboxError.invalid }
    guard let folder = directory else { throw InboxError.unavailable }
    let pending = try entries(in: folder)
    if pending.contains(where: { $0.text == text }) { return }
    guard pending.count < capacity else { throw InboxError.full }
    let entry = Entry(id: UUID(), created: Date(), text: text)
    var url = item(entry.id, in: folder)
    let data = try JSONEncoder().encode(entry)
    try data.write(to: url, options: [.atomic, .completeFileProtection])
    var attributes = URLResourceValues()
    attributes.isExcludedFromBackup = true
    try? url.setResourceValues(attributes)
  }

  static func next() throws -> Entry? {
    guard let folder = directory else { return nil }
    return try entries(in: folder).first
  }

  static func acknowledge(_ value: String) throws {
    guard let id = UUID(uuidString: value), let folder = directory else { throw InboxError.invalid }
    let url = item(id, in: folder)
    if files.fileExists(atPath: url.path) { try files.removeItem(at: url) }
  }
}
