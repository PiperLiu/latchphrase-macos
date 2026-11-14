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

public struct PromptOptions: Sendable, Equatable {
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
  public static func compose(
    selections: [PromptSelection], allPaths: [String], options: PromptOptions = PromptOptions()
  ) throws -> String {
    guard !selections.isEmpty, selections.count <= 10_000 else {
      throw ContentError.invalidSelection
    }
    var output: [String] = []
    var identifiers: [String: String] = [:]
    if options.includeTree {
      let paths = options.relatedFilesOnly ? selections.map(\.path) : allPaths
      output.append("Project tree\n" + fenced(tree(paths: paths, depth: options.treeDepth), language: "text"))
    }
    for selection in selections {
      _ = try FileImporter.safePath(selection.path)
      guard selection.content.utf8.count <= ImportLimits.default.maximumFileBytes else {
        throw ContentError.limitExceeded
      }
      let lines = selection.content.components(separatedBy: "\n")
      let ranges = selection.ranges.isEmpty ? [1...max(1, lines.count)] : selection.ranges
      guard ranges.allSatisfy({ $0.lowerBound >= 1 && $0.upperBound <= lines.count }) else {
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
      for range in merged {
        var content = lines[(range.lowerBound - 1)..<range.upperBound].joined(separator: "\n")
        if options.renameIdentifiers { content = pseudonymize(content, mapping: &identifiers) }
        if options.compactWhitespace {
          content = content.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let pathFence = String(repeating: "`", count: max(1, longestBacktickRun(selection.path) + 1))
        output.append(
          "\(pathFence)\(selection.path)\(pathFence) · lines \(range.lowerBound)–\(range.upperBound)\n"
            + fenced(content, language: language(for: selection.path)))
      }
    }
    let result = output.joined(separator: "\n\n")
    guard result.utf8.count <= ImportLimits.default.maximumTotalBytes else {
      throw ContentError.limitExceeded
    }
    return result
  }

  public static func tree(paths: [String], depth: Int) -> String {
    let depth = min(32, max(1, depth))
    var visible = Set<String>()
    for path in paths {
      guard let safe = try? FileImporter.safePath(path) else { continue }
      let parts = safe.split(separator: "/")
      for count in 1...min(parts.count, depth) {
        let prefix = parts.prefix(count).joined(separator: "/")
        visible.insert(prefix + (count < parts.count ? "/" : ""))
      }
    }
    return visible.sorted().map { path in
      let parts = path.split(separator: "/")
      return String(repeating: "  ", count: max(0, parts.count - 1))
        + String(parts.last ?? "") + (path.hasSuffix("/") ? "/" : "")
    }.joined(separator: "\n")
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

  private static func fenced(_ content: String, language: String) -> String {
    let fence = String(repeating: "`", count: max(3, longestBacktickRun(content) + 1))
    return "\(fence)\(language)\n\(content)\n\(fence)"
  }

  private static func longestBacktickRun(_ text: String) -> Int {
    var longest = 0
    var current = 0
    for character in text {
      current = character == "`" ? current + 1 : 0
      longest = max(longest, current)
    }
    return longest
  }

  /// Deliberately lexical: this is a readability transform, not anonymization or compilable rewriting.
  private static func pseudonymize(_ text: String, mapping: inout [String: String]) -> String {
    let keywords = Set(
      "let var const func function def class struct enum protocol import from as if else elif guard return throw throws try catch finally for while in of do switch case default break continue true false True False nil null None self this super public private protected internal static async await new export extends implements interface type typeof void int float double bool char string String Int Double Bool Data print console log include using namespace template where mut fn pub use mod impl trait match loop yield with pass is not and or lambda except raise del global nonlocal final override required convenience init deinit get set some any actor nonisolated package open repeat defer weak unowned associatedtype typealias extension mutating nonmutating inout operator precedencegroup fileprivate dynamic throws rethrows unsafe sizeof unsigned signed long short auto register extern volatile typedef union goto select package chan map range make len cap append copy delete panic recover fallthrough defer go"
        .split(separator: " ").map(String.init))
    // Quoted strings and comments are preserved; they can still contain sensitive data.
    let pattern =
      #"("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`|//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/)|\b[A-Za-z_][A-Za-z0-9_]*\b"#
    guard let expression = try? NSRegularExpression(pattern: pattern) else { return text }
    let input = text as NSString
    let matches = expression.matches(in: text, range: NSRange(location: 0, length: input.length))
    var output = ""
    var cursor = 0
    for match in matches {
      output += input.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
      let token = input.substring(with: match.range)
      if match.range(at: 1).location != NSNotFound || keywords.contains(token) {
        output += token
      } else {
        if mapping[token] == nil { mapping[token] = "symbol_\(mapping.count + 1)" }
        output += mapping[token] ?? token
      }
      cursor = NSMaxRange(match.range)
    }
    output += input.substring(from: cursor)
    return output
  }
}
