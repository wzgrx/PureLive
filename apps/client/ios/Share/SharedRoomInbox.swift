import Foundation
import Darwin

// The app and the extension share UUID receipts, never source paths. A
// document is invisible to the reader until its complete receipt is posted.
enum SharedRoomInbox {
  private static let files = FileManager.default
  static let limit = 16_384
  static let lifetime: TimeInterval = 10 * 60
  static let capacity = 12
  private static let byteLimit = 96 * 1024 * 1024
  private static let payloadSuffix = "astra-document"
  private static let keys: Set<URLResourceKey> = [
    .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey
  ]

  enum InboxError: String, Error, Codable {
    case unavailable, full, invalid, tooLarge
  }

  struct Entry: Codable {
    let id: UUID
    var created: Date
    let text: String
    // Optional fields preserve existing text-only receipts.
    var name: String?
    var size: Int?
    var error: InboxError?

    var envelope: [String: String] {
      var result = ["id": id.uuidString, "created": String(Int64(created.timeIntervalSince1970 * 1000))]
      if let name {
        result["name"] = name
        result["size"] = String(size ?? 0)
        result["error"] = error?.rawValue
      } else {
        result["text"] = text
      }
      return result
    }
  }

  private static var directory: URL? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "AstraShareGroup") as? String,
          group.hasPrefix("group."),
          let root = files.containerURL(forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    return root.appendingPathComponent("RoomShares", isDirectory: true)
  }

  static var available: Bool { directory != nil }

  static func maximum(for name: String) -> Int? {
    switch (name as NSString).pathExtension.lowercased() {
    case "m3u", "m3u8", "txt": return 16 * 1024 * 1024
    case "xml", "gz", "json": return 48 * 1024 * 1024
    default: return nil
    }
  }

  private static func validName(_ name: String) -> Bool {
    !name.isEmpty && name.utf8.count <= 255 && !name.hasPrefix(".") &&
      name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
      name.rangeOfCharacter(from: .controlCharacters) == nil &&
      name.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:\u{2028}\u{2029}")) == nil
  }

  private static func item(_ id: UUID, in folder: URL) -> URL {
    folder.appendingPathComponent(id.uuidString).appendingPathExtension("json")
  }

  private static func payload(_ id: UUID, in folder: URL) -> URL {
    folder.appendingPathComponent(id.uuidString).appendingPathExtension(payloadSuffix)
  }

  private static func excludeFromBackup(_ url: URL) {
    var url = url
    var attributes = URLResourceValues()
    attributes.isExcludedFromBackup = true
    try? url.setResourceValues(attributes)
  }

  // Limit the critical section to reservation, metadata and bounded reads.
  // Never wait on an NSItemProvider or copy a large file while holding it.
  private static func locked<T>(_ body: (URL) throws -> T) throws -> T {
    guard let folder = directory else { throw InboxError.unavailable }
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let info = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard info.isDirectory == true, info.isSymbolicLink == false else { throw InboxError.unavailable }
    excludeFromBackup(folder)
    let fd = Darwin.open(folder.appendingPathComponent(".inbox.lock").path,
                         O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw InboxError.unavailable }
    defer { Darwin.close(fd) }
    // The other process may have been suspended while holding the lock.
    var retries = 100
    while flock(fd, LOCK_EX | LOCK_NB) != 0 {
      guard errno == EWOULDBLOCK, retries > 0 else { throw InboxError.unavailable }
      retries -= 1
      Thread.sleep(forTimeInterval: 0.01)
    }
    defer { _ = flock(fd, LOCK_UN) }
    return try body(folder)
  }

  // Never recurse or follow links during cleanup, even on a damaged inbox.
  private static func removeCopy(_ url: URL) {
    guard let info = try? url.resourceValues(forKeys: keys),
          info.isRegularFile == true, info.isSymbolicLink == false else { return }
    _ = Darwin.unlink(url.path)
  }

  // A staged body reserves a slot before a receipt is visible. Publishing
  // converts only this batch's reservations, leaving other transfers intact.
  struct Inventory {
    let entries: [Entry]
    let bytes: Int
    let reservations: Set<UUID>

    var freeSlots: Int { capacity - entries.count - reservations.count }

    func canPublish(_ batch: [Entry]) -> Bool {
      let claimed = Set(batch.lazy.filter { $0.name != nil && $0.error == nil }.map(\.id))
      return batch.count - reservations.intersection(claimed).count <= freeSlots
    }
  }

  private static func scan(_ folder: URL) throws -> Inventory {
    let urls = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                           options: .skipsHiddenFiles)
    let now = Date()
    var pending = [Entry]()
    var bodies = [UUID: (url: URL, bytes: Int, date: Date)]()
    for url in urls {
      guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
            let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
            info.isSymbolicLink == false, let length = info.fileSize else { continue }
      if url.lastPathComponent == payload(id, in: folder).lastPathComponent {
        bodies[id] = (url, length, info.contentModificationDate ?? now)
        continue
      }
      guard url.lastPathComponent == item(id, in: folder).lastPathComponent, length < 131_072
      else { continue }
      let data = try Data(contentsOf: url)
      guard var entry = try? JSONDecoder().decode(Entry.self, from: data),
            entry.id == id else { continue }
      guard entry.created <= now.addingTimeInterval(30),
            now.timeIntervalSince(entry.created) < lifetime else {
        removeCopy(url)
        if entry.name != nil { removeCopy(payload(id, in: folder)) }
        continue
      }
      if let name = entry.name {
        if !validName(name) || !entry.text.isEmpty {
          entry.name = "共享文件"
          entry.error = .invalid
        }
      } else if entry.text.isEmpty || entry.text.utf16.count > limit {
        removeCopy(url)
        continue
      }
      pending.append(entry)
    }
    let referenced = Set(pending.filter { $0.name != nil }.map(\.id))
    var bytes = 0
    var reservations = Set<UUID>()
    for (id, body) in bodies {
      if !referenced.contains(id) {
        if now.timeIntervalSince(body.date) >= lifetime { removeCopy(body.url) }
        if !files.fileExists(atPath: body.url.path) { continue }
        reservations.insert(id)
      }
      bytes = min(byteLimit, bytes + min(byteLimit, body.bytes))
    }
    for index in pending.indices {
      let entry = pending[index]
      guard let name = entry.name else { continue }
      if entry.error == nil {
        if let bound = maximum(for: name), let size = entry.size, size > 0, size <= bound {
          if bodies[entry.id]?.bytes != size { pending[index].error = .unavailable }
        } else {
          pending[index].error = .invalid
        }
      }
      if pending[index].error != nil { pending[index].size = 0 }
    }
    return Inventory(entries: pending.sorted { $0.created < $1.created }, bytes: bytes, reservations: reservations)
  }

  private static func openFile(_ url: URL) throws -> (FileHandle, stat) {
    let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
    guard fd >= 0 else { throw InboxError.unavailable }
    var info = stat()
    guard fstat(fd, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
      Darwin.close(fd)
      throw InboxError.invalid
    }
    return (FileHandle(fileDescriptor: fd, closeOnDealloc: true), info)
  }

  static func rejected(_ name: String?, _ reason: InboxError) -> Entry {
    let label = name.flatMap { validName($0) ? $0 : nil } ?? "共享文件"
    return Entry(id: UUID(), created: Date(), text: "", name: label, size: 0, error: reason)
  }

  // Consume a file representation synchronously during the provider's
  // callback. Its temporary URL may disappear as soon as the callback exits.
  static func stage(_ original: URL, name: String, cancelled: () -> Bool) -> Entry {
    guard original.isFileURL, original.path.hasPrefix("/"), !original.path.contains("\0"),
          original.host == nil || original.host == "" || original.host == "localhost",
          validName(name), let bound = maximum(for: name) else { return rejected(name, .invalid) }
    let scoped = original.startAccessingSecurityScopedResource()
    defer { if scoped { original.stopAccessingSecurityScopedResource() } }
    let id = UUID()
    var owned: URL?
    defer { if let owned { removeCopy(owned) } }
    do {
      guard !cancelled() else { throw InboxError.unavailable }
      let (input, before) = try openFile(original)
      defer { try? input.close() }
      guard before.st_size > 0 else { throw InboxError.invalid }
      guard before.st_size <= Int64(bound) else { throw InboxError.tooLarge }
      let size = Int(before.st_size)
      let output = try locked { folder -> FileHandle in
        let current = try scan(folder)
        guard current.freeSlots > 0, size <= byteLimit - current.bytes else { throw InboxError.full }
        let target = payload(id, in: folder)
        try Data().write(to: target, options: [.withoutOverwriting, .completeFileProtection])
        owned = target
        excludeFromBackup(target)
        let handle = try FileHandle(forWritingTo: target)
        // Account for the entire copy before another extension checks space.
        try handle.truncate(atOffset: UInt64(size))
        try handle.seek(toOffset: 0)
        return handle
      }
      defer { if owned != nil { try? output.close() } }
      var remaining = size
      while remaining > 0 {
        guard !cancelled() else { throw InboxError.unavailable }
        let count = try autoreleasepool { () throws -> Int in
          guard let chunk = try input.read(upToCount: min(128 * 1024, remaining)), !chunk.isEmpty
          else { throw InboxError.unavailable }
          try output.write(contentsOf: chunk)
          return chunk.count
        }
        remaining -= count
      }
      var after = stat()
      guard !cancelled(), (try input.read(upToCount: 1))?.isEmpty != false,
            fstat(input.fileDescriptor, &after) == 0, before.st_size == after.st_size,
            before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
            before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec else { throw InboxError.unavailable }
      try output.synchronize()
      try output.close()
      owned = nil
      return Entry(id: id, created: Date(), text: "", name: name, size: size)
    } catch let error as InboxError {
      return rejected(name, error)
    } catch {
      return rejected(name, .unavailable)
    }
  }

  static func discard(_ documents: [Entry]) {
    try? locked { folder in
      for doc in documents where doc.name != nil && doc.error == nil {
        if !files.fileExists(atPath: item(doc.id, in: folder).path) {
          removeCopy(payload(doc.id, in: folder))
        }
      }
    }
  }

  static func enqueue(_ text: String, documents: [Entry] = []) throws {
    guard (!text.isEmpty || !documents.isEmpty), text.utf16.count <= limit else { throw InboxError.invalid }
    try locked { folder in
      let current = try scan(folder)
      var incoming = documents
      if !text.isEmpty && !current.entries.contains(where: { $0.text == text }) {
        incoming.append(Entry(id: UUID(), created: Date(), text: text))
      }
      guard current.canPublish(incoming) else { throw InboxError.full }
      let now = Date()
      var created = [URL]()
      do {
        for (index, source) in incoming.enumerated() {
          var entry = source
          if entry.name != nil && entry.error == nil {
            let url = payload(entry.id, in: folder)
            let info = try url.resourceValues(forKeys: keys)
            guard info.isRegularFile == true, info.isSymbolicLink == false,
                  let length = info.fileSize, length > 0, entry.size == length else { throw InboxError.unavailable }
          }
          entry.created = now.addingTimeInterval(Double(index) / 1000)
          let url = item(entry.id, in: folder)
          guard !files.fileExists(atPath: url.path) else { throw InboxError.unavailable }
          try JSONEncoder().encode(entry).write(to: url, options: [.atomic, .completeFileProtection])
          created.append(url)
          excludeFromBackup(url)
        }
      } catch {
        for url in created { removeCopy(url) }
        throw error
      }
    }
  }

  static func next() throws -> Entry? {
    guard available else { return nil }
    return try locked { try scan($0).entries.first }
  }

  static func readDocument(_ value: String, offset: Int, length: Int) throws -> Data {
    guard let id = UUID(uuidString: value), offset >= 0, length >= 0, length <= 1024 * 1024
    else { throw InboxError.invalid }
    return try locked { folder in
      guard let entry = try scan(folder).entries.first(where: { $0.id == id }),
            entry.error == nil, entry.name != nil, let size = entry.size,
            offset <= size, length <= size - offset else { throw InboxError.invalid }
      let (handle, info) = try openFile(payload(id, in: folder))
      defer { try? handle.close() }
      guard info.st_size == Int64(size) else { throw InboxError.unavailable }
      try handle.seek(toOffset: UInt64(offset))
      var bytes = Data()
      while bytes.count < length {
        guard let chunk = try handle.read(upToCount: length - bytes.count), !chunk.isEmpty
        else { throw InboxError.unavailable }
        bytes.append(chunk)
      }
      return bytes
    }
  }

  static func acknowledge(_ value: String) throws -> Bool {
    guard let id = UUID(uuidString: value), available else { return false }
    return try locked { folder in
      let receipt = item(id, in: folder)
      guard let entry = try scan(folder).entries.first(where: { $0.id == id }) else {
        return !files.fileExists(atPath: receipt.path)
      }
      if entry.name != nil {
        let url = payload(id, in: folder)
        removeCopy(url)
        if files.fileExists(atPath: url.path) { return false }
      }
      removeCopy(receipt)
      return !files.fileExists(atPath: receipt.path)
    }
  }
}
