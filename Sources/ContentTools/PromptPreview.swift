import Foundation

/// Full output is kept for explicit copy; only one bounded page is laid out by the UI.
public struct PromptPreview: Sendable {
  public let text: String
  public let pages: [String]
  public let characterCount: Int
  public let estimatedTokens: Int
  public static let maximumPageBytes = 64 * 1_024

  public init(text: String) throws {
    guard text.utf8.count <= PromptComposer.maximumOutputBytes else { throw ContentError.limitExceeded }
    try Task.checkCancellation()
    self.text = text
    characterCount = text.count
    var ascii = 0
    var nonASCII = 0
    var pages: [String] = []
    var start = text.unicodeScalars.startIndex
    var pageBytes = 0
    for index in text.unicodeScalars.indices {
      let scalar = text.unicodeScalars[index]
      let bytes = scalar.utf8.count
      if pageBytes + bytes > Self.maximumPageBytes {
        try Task.checkCancellation()
        pages.append(String(text.unicodeScalars[start..<index]))
        start = index
        pageBytes = 0
      }
      pageBytes += bytes
      if scalar.isASCII { ascii += 1 } else { nonASCII += 1 }
    }
    pages.append(String(text.unicodeScalars[start...]))
    self.pages = pages
    // A rough mixed-language estimate, not a model-specific tokenizer or context-window guarantee.
    estimatedTokens = (ascii + 3) / 4 + nonASCII
    try Task.checkCancellation()
  }
}
