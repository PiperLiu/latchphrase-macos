import Foundation

public struct ImportOptions: Sendable, Equatable {
  public var respectGitignore: Bool
  public var excludeGitMetadata: Bool
  public init(respectGitignore: Bool = false, excludeGitMetadata: Bool = false) {
    self.respectGitignore = respectGitignore; self.excludeGitMetadata = excludeGitMetadata
  }
}

/// Source locations are memory-only UI diagnostics. Generic errorDescription excludes private paths.
public struct ImportFailure: Error, LocalizedError, Sendable {
  public let reason: ContentError
  public let location: String
  public let symbolicLink: Bool
  public init(_ reason: ContentError, location: String, symbolicLink: Bool = false) {
    self.reason = reason; self.location = Self.displayPath(location); self.symbolicLink = symbolicLink
  }
  public var errorDescription: String? { reason.errorDescription }
  static func contextualize(_ error: Error, at location: String, symbolicLink: Bool = false) -> Error {
    if error is ImportFailure { return error }
    guard let reason = error as? ContentError else { return error }
    return ImportFailure(reason, location: location, symbolicLink: symbolicLink)
  }
  public static func displayPath(_ path: String) -> String {
    var result = ""
    for scalar in path.unicodeScalars.prefix(4096) {
      if CharacterSet.controlCharacters.contains(scalar) || (0x202a...0x202e).contains(scalar.value)
        || (0x2066...0x2069).contains(scalar.value)
      {
        result += "\\u{\(String(scalar.value, radix: 16))}"
      } else {
        result.unicodeScalars.append(scalar)
      }
    }
    if path.unicodeScalars.count > 4096 { result += "…" }
    return result
  }
}
