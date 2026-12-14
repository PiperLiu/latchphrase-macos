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
  case invalidMove
  case invalidProjectName
  case invalidPasswordHint
  case credentialInCatalog

  public var errorDescription: String? {
    switch self {
    case .invalidPassword: "Use a password of at least 12 characters."
    case .authenticationFailed: "The password is incorrect, or the encrypted project was damaged."
    case .unsupportedFormat: "This encrypted package has an unsupported or invalid format."
    case .invalidPath: "This file has an unsafe or unsupported path."
    case .duplicatePath: "A file or folder already exists at this path."
    case .limitExceeded: "This project exceeds the first-version size limit."
    case .missingFile: "The file no longer exists in this project."
    case .invalidStore: "The encrypted project storage location is invalid."
    case .randomFailure: "Secure random generation failed."
    case .keyDerivationFailed: "Password key derivation failed."
    case .invalidMove: "Choose a different folder outside the item being moved."
    case .invalidProjectName: "Enter a project name of up to 512 UTF-8 bytes, without control characters."
    case .invalidPasswordHint: "Use a password hint of up to 128 characters on one line."
    case .credentialInCatalog: "Remove the password from the hint or visible project name, or hide the name."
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

  public static func validate(files: [VaultFile], directories: [String] = []) throws {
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
    guard directories.count <= maximumFiles else { throw VaultError.limitExceeded }
    var explicit = Set<String>()
    for directory in directories {
      try validate(path: directory)
      guard explicit.insert(canonicalPath(directory)).inserted else { throw VaultError.duplicatePath }
    }
    let folders = directoryPaths(files: files, directories: directories)
    guard folders.count <= maximumFiles else { throw VaultError.limitExceeded }
    guard folders.allSatisfy({ !paths.contains(canonicalPath($0)) }) else { throw VaultError.duplicatePath }
  }

  static func directoryPaths(files: [VaultFile], directories: [String]) -> [String] {
    var result = Set(directories)
    for path in files.map(\.path) + directories {
      let parts = path.split(separator: "/")
      for count in 1..<max(1, parts.count) { result.insert(parts.prefix(count).joined(separator: "/")) }
    }
    return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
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
  public var displayName: String? = nil
  public var passwordHint: String? = nil
}

public struct VaultSession: Sendable {
  public let id: UUID
  public var name: String
  public var showsNameWhenLocked = true
  public var passwordHint = ""
  public var files: [VaultFile]
  public var directories: [String] = []
  public var allowedHosts: [String]
  var key: Data
  var salt: Data
  var wrappedKey: Data
  public var deviceKey: Data { key }
  public var allDirectories: [String] { VaultLimits.directoryPaths(files: files, directories: directories) }

  public func read(id: UUID) throws -> Data {
    guard let file = files.first(where: { $0.id == id }) else { throw VaultError.missingFile }
    return file.data
  }

  public mutating func add(path: String, data: Data) throws {
    let candidate = files + [VaultFile(path: path, data: data)]
    try VaultLimits.validate(files: candidate, directories: directories)
    files = candidate
  }

  public mutating func addDirectory(path: String) throws {
    let normalized = path.precomposedStringWithCanonicalMapping
    guard
      !allDirectories.contains(where: {
        VaultLimits.canonicalPath($0) == VaultLimits.canonicalPath(normalized)
      })
    else { throw VaultError.duplicatePath }
    let candidate = directories + [normalized]
    try VaultLimits.validate(files: files, directories: candidate)
    directories = candidate
  }

  /// Atomically changes paths while retaining file UUIDs, bytes and now-empty source parents.
  public mutating func relocate(path: String, to proposedPath: String) throws {
    let destination = proposedPath.precomposedStringWithCanonicalMapping
    try VaultLimits.validate(path: destination)
    let folders = allDirectories
    let isFolder = folders.contains(path)
    guard isFolder || files.contains(where: { $0.path == path }) else { throw VaultError.missingFile }
    if destination == path { return }
    let sourceKey = VaultLimits.canonicalPath(path), targetKey = VaultLimits.canonicalPath(destination)
    if isFolder && targetKey.hasPrefix(sourceKey + "/") { throw VaultError.invalidMove }
    func belongs(_ value: String) -> Bool { value == path || (isFolder && value.hasPrefix(path + "/")) }
    let outside = files.map(\.path) + folders
    guard !outside.contains(where: { !belongs($0) && VaultLimits.canonicalPath($0) == targetKey })
    else { throw VaultError.duplicatePath }
    func translated(_ value: String) -> String {
      belongs(value) ? destination + value.dropFirst(path.count) : value
    }
    var nextFiles = files
    for index in nextFiles.indices { nextFiles[index].path = translated(nextFiles[index].path) }
    let nextDirectories = folders.map(translated)
    try VaultLimits.validate(files: nextFiles, directories: nextDirectories)
    files = nextFiles; directories = nextDirectories
  }

  public mutating func move(path: String, into folder: String) throws {
    guard folder.isEmpty || allDirectories.contains(folder) else { throw VaultError.missingFile }
    if folder == path || folder.hasPrefix(path + "/") { throw VaultError.invalidMove }
    let destination = (folder.isEmpty ? "" : folder + "/") + (path as NSString).lastPathComponent
    try relocate(path: path, to: destination)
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
    directories.removeAll()
    key.resetBytes(in: 0..<key.count)
    key.removeAll(keepingCapacity: false)
    name = ""
    passwordHint = ""; showsNameWhenLocked = false
    allowedHosts.removeAll()
  }
}
