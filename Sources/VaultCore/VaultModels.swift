import Foundation

public enum VaultError: Error, LocalizedError, Equatable {
  case invalidPassword
  case authenticationFailed
  case unsupportedFormat
  case invalidPath
  case duplicatePath
  case limitExceeded
  case missingFile
  case invalidStore
  case randomFailure
  case keyDerivationFailed

  public var errorDescription: String? {
    switch self {
    case .invalidPassword: "Use a password of at least 12 characters."
    case .authenticationFailed: "The password is incorrect, or the encrypted project was damaged."
    case .unsupportedFormat: "This encrypted package has an unsupported or invalid format."
    case .invalidPath: "This file has an unsafe or unsupported path."
    case .duplicatePath: "A file already exists at this path."
    case .limitExceeded: "This project exceeds the first-version size limit."
    case .missingFile: "The file no longer exists in this project."
    case .invalidStore: "The encrypted project storage location is invalid."
    case .randomFailure: "Secure random generation failed."
    case .keyDerivationFailed: "Password key derivation failed."
    }
  }
}

public enum VaultLimits {
  public static let maximumFileBytes = 32 * 1024 * 1024
  public static let maximumProjectBytes = 128 * 1024 * 1024
  public static let maximumEnvelopeBytes = 192 * 1024 * 1024
  public static let maximumFiles = 10_000
  public static let maximumPathDepth = 64

  public static func validate(path: String) throws {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    guard !path.isEmpty, path.utf8.count <= 4096, parts.count <= maximumPathDepth,
      !path.contains("\\"), !path.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }),
      parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 })
    else { throw VaultError.invalidPath }
  }

  static func canonicalPath(_ path: String) -> String {
    path.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
      .precomposedStringWithCanonicalMapping
  }

  public static func validate(files: [VaultFile]) throws {
    guard files.count <= maximumFiles else { throw VaultError.limitExceeded }
    var paths: Set<String> = []
    var ids: Set<UUID> = []
    var size = 0
    for file in files {
      try validate(path: file.path)
      guard paths.insert(canonicalPath(file.path)).inserted, ids.insert(file.id).inserted else {
        throw VaultError.duplicatePath
      }
      guard file.data.count <= maximumFileBytes else { throw VaultError.limitExceeded }
      size += file.data.count
      guard size <= maximumProjectBytes else { throw VaultError.limitExceeded }
    }
    // A path may never be both a regular file and an implied directory.
    for path in paths {
      let components = path.split(separator: "/")
      var prefix = ""
      for component in components.dropLast() {
        prefix += prefix.isEmpty ? String(component) : "/" + component
        guard !paths.contains(prefix) else {
          throw VaultError.duplicatePath
        }
      }
    }
  }
}

public struct VaultFile: Identifiable, Codable, Sendable, Equatable {
  public var id: UUID
  public var path: String
  public var data: Data

  public init(id: UUID = UUID(), path: String, data: Data) {
    self.id = id
    self.path = path
    self.data = data
  }
}

public struct VaultDescriptor: Identifiable, Sendable {
  public let id: UUID
  public let modified: Date
}

public struct VaultSession: Sendable {
  public let id: UUID
  public var name: String
  public var files: [VaultFile]
  public var allowedHosts: [String]
  var key: Data
  var salt: Data
  var wrappedKey: Data
  public var deviceKey: Data { key }

  public func read(id: UUID) throws -> Data {
    guard let file = files.first(where: { $0.id == id }) else { throw VaultError.missingFile }
    return file.data
  }

  public mutating func add(path: String, data: Data) throws {
    let candidate = files + [VaultFile(path: path, data: data)]
    try VaultLimits.validate(files: candidate)
    files = candidate
  }

  public mutating func write(id: UUID, data: Data) throws {
    guard let index = files.firstIndex(where: { $0.id == id }) else { throw VaultError.missingFile }
    guard data.count <= VaultLimits.maximumFileBytes,
      files.reduce(0, { $0 + $1.data.count }) - files[index].data.count + data.count
        <= VaultLimits.maximumProjectBytes
    else { throw VaultError.limitExceeded }
    files[index].data = data
  }

  public mutating func remove(id: UUID) { files.removeAll { $0.id == id } }

  /// Releases owned buffers; Swift value copies and system memory are not guaranteed to be zeroized.
  public mutating func clear() {
    for index in files.indices { files[index].data.resetBytes(in: 0..<files[index].data.count) }
    files.removeAll()
    key.resetBytes(in: 0..<key.count)
    key.removeAll(keepingCapacity: false)
    name = ""
    allowedHosts.removeAll()
  }
}
