import Foundation

public struct PromptSelection: Sendable, Equatable {
  public var path: String
  public var content: String
  /// One-based inclusive line ranges. An empty array selects the whole document.
  public var ranges: [ClosedRange<Int>]

  public init(path: String, content: String, ranges: [ClosedRange<Int>] = []) {
    self.path = path
    self.content = content
    self.ranges = ranges
  }
}

public struct PromptOptions: Sendable, Hashable {
  public var includeTree: Bool
  public var treeDepth: Int
  public var relatedFilesOnly: Bool
  public var renameIdentifiers: Bool
  public var compactWhitespace: Bool

  public init(
    includeTree: Bool = true, treeDepth: Int = 4, relatedFilesOnly: Bool = true,
    renameIdentifiers: Bool = false, compactWhitespace: Bool = false
  ) {
    self.includeTree = includeTree
    self.treeDepth = treeDepth
    self.relatedFilesOnly = relatedFilesOnly
    self.renameIdentifiers = renameIdentifiers
    self.compactWhitespace = compactWhitespace
  }
}

public enum PromptComposer {
  public static let maximumOutputBytes = 8 * 1_024 * 1_024
  private static let maximumItems = 10_000

  public static func renamingIdentifiers(in text: String) throws -> String {
    guard text.utf8.count <= maximumOutputBytes else { throw ContentError.limitExceeded }
    var mapping: [String: String] = [:]
    return try pseudonymize(text, mapping: &mapping)
  }

  public static func compose(
    selections: [PromptSelection], allPaths: [String], options: PromptOptions = PromptOptions()
  ) throws -> String {
    guard !selections.isEmpty, selections.count <= maximumItems else {
      throw ContentError.invalidSelection
    }
    var inputBytes = 0
    var rangeCount = 0
    // Validate before constructing any output; repeated snapshots count toward the budget.
    for selection in selections {
      try Task.checkCancellation()
      _ = try FileImporter.safePath(selection.path)
      let count = selection.content.utf8.count
      guard count <= ImportLimits.default.maximumFileBytes,
        count <= ImportLimits.default.maximumTotalBytes - inputBytes,
        max(1, selection.ranges.count) <= maximumItems - rangeCount
      else { throw ContentError.limitExceeded }
      inputBytes += count
      rangeCount += max(1, selection.ranges.count)
    }
    var output = ""
    var outputBytes = 0
    var identifiers: [String: String] = [:]
    func append(_ block: String) throws {
      let separator = output.isEmpty ? "" : "\n\n"
      let count = block.utf8.count + separator.utf8.count
      guard count <= maximumOutputBytes - outputBytes else { throw ContentError.limitExceeded }
      output += separator
      output += block
      outputBytes += count
    }
    if options.includeTree {
      let paths = options.relatedFilesOnly ? selections.map(\.path) : allPaths
      let contents = try tree(paths: paths, depth: options.treeDepth)
      try append("Project tree\n" + fenced(contents, language: "text"))
    }
    for selection in selections {
      try Task.checkCancellation()
      let lines = TextLines.count(selection.content)
      let ranges = selection.ranges.isEmpty ? [1...lines] : selection.ranges
      guard ranges.allSatisfy({ $0.lowerBound >= 1 && $0.upperBound <= lines }) else {
        throw ContentError.invalidSelection
      }
      var merged: [ClosedRange<Int>] = []
      for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
        if let last = merged.last, range.lowerBound <= last.upperBound + 1 {
          merged[merged.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
        } else {
          merged.append(range)
        }
      }
      for (range, slice) in selectedSlices(selection.content, ranges: merged) {
        var content = slice
        if options.renameIdentifiers { content = try pseudonymize(content, mapping: &identifiers) }
        if options.compactWhitespace { content = try compact(content) }
        let pathFence = String(repeating: "`", count: max(1, longestBacktickRun(selection.path) + 1))
        let header =
          "\(pathFence)\(selection.path)\(pathFence) · lines \(range.lowerBound)–\(range.upperBound)\n"
        try append(header + fenced(content, language: language(for: selection.path)))
      }
    }
    return output
  }

  public static func tree(paths: [String], depth: Int) throws -> String {
    guard paths.count <= maximumItems else { throw ContentError.limitExceeded }
    let depth = min(32, max(1, depth))
    var visible = Set<String>()
    var pathBytes = 0
    for path in paths {
      let safe = try FileImporter.safePath(path)
      guard safe.utf8.count <= maximumOutputBytes - pathBytes else { throw ContentError.limitExceeded }
      pathBytes += safe.utf8.count
      let parts = safe.split(separator: "/")
      for count in 1...min(parts.count, depth) {
        let prefix = parts.prefix(count).joined(separator: "/")
        visible.insert(prefix + (count < parts.count ? "/" : ""))
        guard visible.count <= maximumItems else { throw ContentError.limitExceeded }
      }
    }
    var result = ""
    var count = 0
    for path in visible.sorted() {
      let parts = path.split(separator: "/")
      let line =
        String(repeating: "  ", count: max(0, parts.count - 1))
        + String(parts.last ?? "") + (path.hasSuffix("/") ? "/" : "")
      guard line.utf8.count + 1 <= maximumOutputBytes - count else { throw ContentError.limitExceeded }
      if !result.isEmpty { result += "\n"; count += 1 }
      result += line
      count += line.utf8.count
    }
    return result
  }

  // Scan line boundaries once. An attacker-controlled newline-only document must not allocate
  // one String/Substring object for every byte in the source document.
  private static func selectedSlices(_ text: String, ranges: [ClosedRange<Int>]) -> [(
    ClosedRange<Int>, String
  )] {
    let bytes = text.utf8
    var result: [(ClosedRange<Int>, String)] = []
    var selected = 0
    var line = 1
    var start = bytes.startIndex
    TextLines.enumerateBreaks(text) { index, end in
      if line == ranges[selected].upperBound {
        result.append((ranges[selected], String(decoding: bytes[start..<index], as: UTF8.self)))
        selected += 1
        if selected == ranges.count { return false }
      }
      line += 1
      if line == ranges[selected].lowerBound { start = end }
      return true
    }
    if selected == ranges.count { return result }
    result.append((ranges[selected], String(decoding: bytes[start..<bytes.endIndex], as: UTF8.self)))
    return result
  }

  public static func language(for path: String) -> String {
    switch (path as NSString).pathExtension.lowercased() {
    case "swift": "swift"
    case "py": "python"
    case "js", "mjs", "cjs", "jsx": "javascript"
    case "ts", "tsx": "typescript"
    case "rs": "rust"
    case "c", "h": "c"
    case "cpp", "cc", "hpp": "cpp"
    case "java": "java"
    case "go": "go"
    case "rb": "ruby"
    case "json": "json"
    case "md", "markdown": "markdown"
    case "sh", "zsh", "bash": "bash"
    case "html": "html"
    case "css": "css"
    case "yaml", "yml": "yaml"
    case "sql": "sql"
    default: "text"
    }
  }

  private static func fenced(_ content: String, language: String) throws -> String {
    let count = max(3, longestBacktickRun(content) + 1)
    guard content.utf8.count + count * 2 + language.utf8.count + 2 <= maximumOutputBytes else {
      throw ContentError.limitExceeded
    }
    let fence = String(repeating: "`", count: count)
    return "\(fence)\(language)\n\(content)\n\(fence)"
  }

  private static func longestBacktickRun(_ text: String) -> Int {
    var longest = 0
    var current = 0
    for byte in text.utf8 {
      current = byte == 96 ? current + 1 : 0
      longest = max(longest, current)
    }
    return longest
  }

  private static func compact(_ text: String) throws -> String {
    var result = ""
    var count = 0
    var separator = false
    for scalar in text.unicodeScalars {
      if CharacterSet.whitespacesAndNewlines.contains(scalar) {
        separator = !result.isEmpty
      } else {
        let value = String(scalar)
        let added = value.utf8.count + (separator ? 1 : 0)
        guard added <= maximumOutputBytes - count else { throw ContentError.limitExceeded }
        if separator { result += " " }
        result += value
        count += added
        separator = false
      }
    }
    return result
  }

  private static let keywords = Set(
    "let var const func function def class struct enum protocol import from as if else elif guard return throw throws try catch finally for while in of do switch case default break continue true false True False nil null None self this super public private protected internal static async await new export extends implements interface type typeof void int float double bool char string String Int Double Bool Data print console log include using namespace template where mut fn pub use mod impl trait match loop yield with pass is not and or lambda except raise del global nonlocal final override required convenience init deinit get set some any actor nonisolated package open repeat defer weak unowned associatedtype typealias extension mutating nonmutating inout operator precedencegroup fileprivate dynamic throws rethrows unsafe sizeof unsigned signed long short auto register extern volatile typedef union goto select package chan map range make len cap append copy delete panic recover fallthrough defer go"
      .split(separator: " ").map(String.init))

  /// Bounded lexical scanning, not anonymization or language-aware rewriting.
  private static func pseudonymize(_ text: String, mapping: inout [String: String]) throws -> String {
    let bytes = Array(text.utf8)
    var output: [UInt8] = []
    var index = 0
    func append(_ part: ArraySlice<UInt8>) throws {
      guard part.count <= maximumOutputBytes - output.count else { throw ContentError.limitExceeded }
      output.append(contentsOf: part)
    }
    func isStart(_ value: UInt8) -> Bool {
      value == 95 || (65...90).contains(value) || (97...122).contains(value)
    }
    func isWord(_ value: UInt8) -> Bool { isStart(value) || (48...57).contains(value) }
    while index < bytes.count {
      let start = index
      let value = bytes[index]
      if value == 34 || value == 39 || value == 96 {
        index += 1
        while index < bytes.count {
          if bytes[index] == 92 {
            index = min(bytes.count, index + 2)
          } else if bytes[index] == value {
            index += 1; break
          } else {
            index += 1
          }
        }
        try append(bytes[start..<index])
      } else if value == 35 || (value == 47 && index + 1 < bytes.count && bytes[index + 1] == 47) {
        while index < bytes.count && bytes[index] != 10 { index += 1 }
        try append(bytes[start..<index])
      } else if value == 47 && index + 1 < bytes.count && bytes[index + 1] == 42 {
        index += 2
        while index + 1 < bytes.count && !(bytes[index] == 42 && bytes[index + 1] == 47) { index += 1 }
        index = min(bytes.count, index + 2)
        try append(bytes[start..<index])
      } else if isStart(value) && (index == 0 || !isWord(bytes[index - 1])) {
        index += 1
        while index < bytes.count && isWord(bytes[index]) { index += 1 }
        let token = String(decoding: bytes[start..<index], as: UTF8.self)
        if keywords.contains(token) {
          try append(bytes[start..<index])
        } else {
          if mapping[token] == nil {
            guard mapping.count < 100_000 else { throw ContentError.limitExceeded }
            mapping[token] = "symbol_\(mapping.count + 1)"
          }
          let replacement = Array((mapping[token] ?? token).utf8)
          try append(replacement[...])
        }
      } else {
        index += 1
        try append(bytes[start..<index])
      }
    }
    return String(decoding: output, as: UTF8.self)
  }
}
