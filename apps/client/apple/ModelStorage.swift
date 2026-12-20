import Foundation

// Only queried before a local model install. Never include capacity in a report.
func availableModelBytes(_ argument: Any?) -> Int64? {
  guard let path = argument as? String,
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: path),
        let bytes = attributes[.systemFreeSize] as? NSNumber else { return nil }
  return bytes.int64Value
}
