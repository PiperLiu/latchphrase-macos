import Foundation

/// Bounds parsing and polynomial matching across the entire import, including ignored entries.
struct GitIgnoreBudget {
  static let maximumFileBytes = 256 * 1_024
  var sourceBytes = 0
  var rules = 0
  var steps = 0
  mutating func spend(_ count: Int) throws {
    guard count >= 0, count <= 50_000_000 - steps else { throw ContentError.ignoreWorkLimit }
    steps += count
  }
}

struct GitIgnoreRules: Sendable {
  private struct Rule: Sendable {
    let base: String
    let negated: Bool
    let directoryOnly: Bool
    let anchored: Bool
    let segments: [Segment]
  }
  private enum Segment: Sendable { case recursive, glob([Token]) }
  private enum Token: Sendable {
    case literal(UInt32), one, star, characterClass([ClosedRange<UInt32>], Bool)
    func accepts(_ scalar: UInt32) -> Bool {
      switch self {
      case .literal(let value): value == scalar
      case .one: true
      case .star: true
      case .characterClass(let ranges, let negated): ranges.contains { $0.contains(scalar) } != negated
      }
    }
  }
  private var rules: [Rule] = []

  mutating func append(_ data: Data, base: String, budget: inout GitIgnoreBudget) throws {
    guard data.count <= GitIgnoreBudget.maximumFileBytes,
      data.count <= 1_024 * 1_024 - budget.sourceBytes,
      let text = String(data: data, encoding: .utf8), !text.utf8.contains(0)
    else { throw ContentError.invalidIgnoreRules }
    budget.sourceBytes += data.count
    for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
      var line = String(raw)
      if line.hasSuffix("\r") { line.removeLast() }
      // Only unescaped trailing spaces are insignificant.
      while line.hasSuffix(" ") {
        let slashes = line.dropLast().reversed().prefix { $0 == "\\" }.count
        if slashes % 2 == 1 { break }
        line.removeLast()
      }
      if line.isEmpty || line.hasPrefix("#") { continue }
      guard line.utf8.count <= 1_024, budget.rules < 4_096 else { throw ContentError.invalidIgnoreRules }
      budget.rules += 1
      let negated = line.hasPrefix("!")
      if negated { line.removeFirst() }
      if line.isEmpty { continue }
      let directoryOnly = line.hasSuffix("/")
      if directoryOnly { line.removeLast() }
      let anchored = line.contains("/")
      if line.hasPrefix("/") { line.removeFirst() }
      if line.isEmpty { continue }
      let parts = line.split(separator: "/", omittingEmptySubsequences: false)
      var segments: [Segment] = []
      for part in parts {
        if anchored && part == "**" {
          segments.append(.recursive)
        } else {
          segments.append(.glob(try Self.tokens(String(part))))
        }
      }
      rules.append(
        Rule(
          base: base, negated: negated, directoryOnly: directoryOnly, anchored: anchored, segments: segments))
    }
  }

  func excludes(_ path: String, directory: Bool, budget: inout GitIgnoreBudget) throws -> Bool {
    var excluded = false
    for rule in rules {
      if rule.directoryOnly && !directory { continue }
      guard rule.base.isEmpty || path.hasPrefix(rule.base + "/") else { continue }
      let relative = rule.base.isEmpty ? path : String(path.dropFirst(rule.base.count + 1))
      let components = relative.split(separator: "/").map { Array($0.unicodeScalars.map(\.value)) }
      guard !components.isEmpty else { continue }
      let candidates = rule.anchored ? components : [components.last!]
      var previous = [Bool](repeating: false, count: candidates.count + 1)
      previous[0] = true
      for (index, segment) in rule.segments.enumerated() {
        try budget.spend(candidates.count + 1)
        var current = [Bool](repeating: false, count: candidates.count + 1)
        switch segment {
        case .recursive:
          // A trailing /** requires a descendant, rather than excluding its parent itself.
          let trailing = index == rule.segments.count - 1
          current[0] = trailing ? false : previous[0]
          for j in 1...candidates.count {
            current[j] = current[j - 1] || (trailing ? previous[j - 1] : previous[j])
          }
        case .glob(let tokens):
          for j in 1...candidates.count where previous[j - 1] {
            current[j] = try Self.matches(tokens, candidates[j - 1], budget: &budget)
          }
        }
        previous = current
      }
      if previous[candidates.count] { excluded = !rule.negated }
    }
    return excluded
  }

  private static func matches(_ tokens: [Token], _ name: [UInt32], budget: inout GitIgnoreBudget) throws
    -> Bool
  {
    try budget.spend((tokens.count + 1) * (name.count + 1))
    var previous = [Bool](repeating: false, count: name.count + 1)
    previous[0] = true
    for token in tokens {
      var current = [Bool](repeating: false, count: name.count + 1)
      if case .star = token {
        current[0] = previous[0]
        for j in 1..<(name.count + 1) { current[j] = previous[j] || current[j - 1] }
      } else {
        for j in 1..<(name.count + 1) { current[j] = previous[j - 1] && token.accepts(name[j - 1]) }
      }
      previous = current
    }
    return previous[name.count]
  }

  private static func posixClass(_ name: String) -> [ClosedRange<UInt32>]? {
    switch name {
    case "alnum": [48...57, 65...90, 97...122]
    case "alpha": [65...90, 97...122]
    case "blank": [9...9, 32...32]
    case "cntrl": [0...31, 127...127]
    case "digit": [48...57]
    case "graph": [33...126]
    case "lower": [97...122]
    case "print": [32...126]
    case "punct": [33...47, 58...64, 91...96, 123...126]
    case "space": [9...13, 32...32]
    case "upper": [65...90]
    case "xdigit": [48...57, 65...70, 97...102]
    default: nil
    }
  }

  private static func tokens(_ pattern: String) throws -> [Token] {
    let chars = Array(pattern.unicodeScalars.map(\.value))
    var result: [Token] = []
    var index = 0
    while index < chars.count {
      let value = chars[index]; index += 1
      switch value {
      case 92:
        // An invalid trailing escape never matches.
        guard index < chars.count else { return [.literal(UInt32.max)] }
        result.append(.literal(chars[index])); index += 1
      case 42:
        if case .star? = result.last {} else { result.append(.star) }
      case 63: result.append(.one)
      case 91:
        let start = index
        var negated = false
        if index < chars.count, chars[index] == 33 || chars[index] == 94 { negated = true; index += 1 }
        var ranges: [ClosedRange<UInt32>] = []
        if index < chars.count, chars[index] == 93 { ranges.append(93...93); index += 1 }
        while index < chars.count && chars[index] != 93 {
          var lower = chars[index]; index += 1
          if lower == 92, index < chars.count { lower = chars[index]; index += 1 }
          if lower == 91, index < chars.count, chars[index] == 58 {
            index += 1
            let start = index
            while index < chars.count && chars[index] != 58 { index += 1 }
            guard index + 1 < chars.count, chars[index + 1] == 93 else {
              throw ContentError.invalidIgnoreRules
            }
            let name = String(String.UnicodeScalarView(chars[start..<index].compactMap(Unicode.Scalar.init)))
            guard let values = posixClass(name) else { throw ContentError.invalidIgnoreRules }
            ranges += values; index += 2; continue
          }
          if index + 1 < chars.count, chars[index] == 45, chars[index + 1] != 93 {
            index += 1
            var upper = chars[index]; index += 1
            if upper == 92, index < chars.count { upper = chars[index]; index += 1 }
            if lower <= upper { ranges.append(lower...upper) }
          } else {
            ranges.append(lower...lower)
          }
        }
        if index < chars.count && !ranges.isEmpty {
          index += 1; result.append(.characterClass(ranges, negated))
        } else {
          index = start; result.append(.literal(91))
        }
      default: result.append(.literal(value))
      }
    }
    return result
  }
}

/// ZIPs are fully validated and resource-limited before optional in-memory filtering.
enum ArchiveIgnoreFilter {
  static func apply(
    _ files: [ImportedFile], options: ImportOptions, source: String, budget: inout GitIgnoreBudget
  ) throws -> [ImportedFile] {
    guard options.respectGitignore || options.excludeGitMetadata else { return files }
    let ignoreFiles = Dictionary(
      uniqueKeysWithValues: files.filter { ($0.path as NSString).lastPathComponent == ".gitignore" }.map {
        ($0.path, $0.data)
      })
    var rulesByDirectory: [String: GitIgnoreRules] = [:]
    var excluded = Set<String>()
    func rulesFor(_ directory: String) throws -> GitIgnoreRules? {
      if excluded.contains(directory) { return nil }
      if let rules = rulesByDirectory[directory] { return rules }
      var rules = GitIgnoreRules()
      if !directory.isEmpty {
        let parent = (directory as NSString).deletingLastPathComponent
        guard let inherited = try rulesFor(parent) else { excluded.insert(directory); return nil }
        rules = inherited
        if try options.excludeGitMetadata && (directory as NSString).lastPathComponent == ".git"
          || (options.respectGitignore && (rules.excludes(directory, directory: true, budget: &budget)))
        {
          excluded.insert(directory); return nil
        }
      }
      let path = directory.isEmpty ? ".gitignore" : directory + "/.gitignore"
      if options.respectGitignore, let data = ignoreFiles[path] {
        do { try rules.append(data, base: directory, budget: &budget) } catch {
          throw ImportFailure.contextualize(error, at: source + " → " + path)
        }
      }
      rulesByDirectory[directory] = rules
      return rules
    }
    return try files.filter { file in
      let parent = (file.path as NSString).deletingLastPathComponent
      guard let rules = try rulesFor(parent) else { return false }
      if options.excludeGitMetadata && (file.path as NSString).lastPathComponent == ".git" { return false }
      return try !options.respectGitignore || !rules.excludes(file.path, directory: false, budget: &budget)
    }
  }
}
