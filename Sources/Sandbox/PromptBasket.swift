import ContentTools
import Foundation
import VaultCore

/// A reference to current project content, never a snapshot captured at Add time.
struct PromptBasketItem: Identifiable, Equatable, Sendable {
  let id = UUID()
  let fileID: UUID
  var path: String
  /// Empty means the entire file, including lines added later.
  let ranges: [ClosedRange<Int>]

  static func resolve(_ items: [Self], files: [VaultFile]) throws -> [PromptSelection] {
    guard !items.isEmpty, items.count <= 10_000 else { throw ContentError.invalidSelection }
    let byID = Dictionary(uniqueKeysWithValues: files.map { ($0.id, $0) })
    var bytes = 0
    var rangeCount = 0
    return try items.map { item in
      try Task.checkCancellation()
      guard let file = byID[item.fileID], let content = String(data: file.data, encoding: .utf8) else {
        throw PromptBasketError.unavailable
      }
      guard file.data.count <= ImportLimits.default.maximumFileBytes,
        file.data.count <= ImportLimits.default.maximumTotalBytes - bytes,
        max(1, item.ranges.count) <= 10_000 - rangeCount
      else { throw ContentError.limitExceeded }
      bytes += file.data.count
      rangeCount += max(1, item.ranges.count)
      let lines = 1 + content.utf8.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
      guard item.ranges.allSatisfy({ $0.lowerBound >= 1 && $0.upperBound <= lines }) else {
        throw PromptBasketError.unavailable
      }
      return PromptSelection(path: file.path, content: content, ranges: item.ranges)
    }
  }
}

enum PromptBasketError: LocalizedError {
  case unavailable
  var errorDescription: String? {
    "A selected file or line range is no longer available. Remove it from the list and select it again."
  }
}

struct PromptReview: Identifiable, Sendable {
  let id = UUID()
  let items: [PromptBasketItem]
  let files: [VaultFile]
  func resolve() throws -> [PromptSelection] { try PromptBasketItem.resolve(items, files: files) }
  let allPaths: [String]
}
