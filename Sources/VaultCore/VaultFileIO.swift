import Darwin
import Foundation
import OperationSupport

/// All mutations are relative to an already-open directory, never a re-resolved destination path.
enum VaultFileIO {
  static func path(_ url: URL) throws -> String {
    guard url.isFileURL else { throw VaultError.invalidPath }
    let path = url.path
    guard path.hasPrefix("/"), !path.utf8.contains(0) else { throw VaultError.invalidPath }
    // These macOS system aliases are intentional. Other symlinks remain forbidden.
    for alias in ["tmp", "var", "etc"] {
      if path == "/" + alias || path.hasPrefix("/" + alias + "/") { return "/private" + path }
    }
    return path
  }

  static func openDirectory(at url: URL, create: Bool, readable: Bool = false) throws -> Int32 {
    let components = try path(url).split(separator: "/")
    guard components.allSatisfy({ $0 != "." && $0 != ".." }) else { throw VaultError.invalidPath }
    var descriptor = open("/", O_SEARCH | O_CLOEXEC)
    guard descriptor >= 0 else { throw VaultError.invalidStore }
    do {
      for (index, component) in components.enumerated() {
        let name = String(component)
        let access = readable && index == components.count - 1 ? O_RDONLY : O_SEARCH
        var next = openat(descriptor, name, access | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if next < 0, errno == ENOENT, create {
          guard mkdirat(descriptor, name, 0o700) == 0 || errno == EEXIST else {
            throw VaultError.invalidStore
          }
          next = openat(descriptor, name, access | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        }
        guard next >= 0 else { throw VaultError.invalidStore }
        close(descriptor)
        descriptor = next
      }
      return descriptor
    } catch {
      close(descriptor)
      throw error
    }
  }

  static func read(descriptor: Int32, progress: ProgressHandler? = nil) throws -> Data {
    var metadata = stat()
    guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG else {
      throw VaultError.invalidPath
    }
    guard metadata.st_size >= 0, metadata.st_size <= VaultLimits.maximumEnvelopeBytes else {
      throw VaultError.limitExceeded
    }
    progress?(WorkProgress(.readingVault, total: Int(metadata.st_size), unit: .bytes))
    var data = Data()
    data.reserveCapacity(Int(metadata.st_size))
    var buffer = [UInt8](repeating: 0, count: 65_536)
    while true {
      let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
      if count == 0 { break }
      if count < 0 {
        if errno == EINTR { continue }
        throw VaultError.invalidPath
      }
      guard data.count <= VaultLimits.maximumEnvelopeBytes - count else { throw VaultError.limitExceeded }
      data.append(contentsOf: buffer.prefix(count))
      progress?(
        WorkProgress(.readingVault, completed: data.count, total: Int(metadata.st_size), unit: .bytes))
    }
    return data
  }

  static func atomicWrite(_ data: Data, directory: Int32, name: String, stagingDirectory: Int32? = nil) throws
  {
    guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.utf8.contains(0),
      name.utf8.count <= 255
    else { throw VaultError.invalidPath }
    guard data.count <= VaultLimits.maximumEnvelopeBytes else { throw VaultError.limitExceeded }
    try validateDestination(directory: directory, name: name)
    let staging = stagingDirectory ?? directory
    let temporary = ".latchphrase-\(UUID().uuidString).tmp"
    let descriptor = openat(staging, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { throw VaultError.invalidStore }
    var renamed = false
    defer {
      close(descriptor)
      if !renamed { unlinkat(staging, temporary, 0) }
    }
    try data.withUnsafeBytes { bytes in
      var offset = 0
      while offset < bytes.count {
        let count = Darwin.write(descriptor, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
        if count < 0, errno == EINTR { continue }
        guard count > 0 else { throw VaultError.invalidStore }
        offset += count
      }
    }
    // Set mode on the open temporary object, never on a path another process could replace.
    guard fchmod(descriptor, 0o600) == 0, fsync(descriptor) == 0 else { throw VaultError.invalidStore }
    try validateDestination(directory: directory, name: name)
    guard renameat(staging, temporary, directory, name) == 0 else { throw VaultError.invalidStore }
    renamed = true
  }

  static func removeEmptyDirectory(at url: URL, matching descriptor: Int32) {
    guard let parent = try? openDirectory(at: url.deletingLastPathComponent(), create: false) else { return }
    defer { close(parent) }
    var expected = stat()
    var current = stat()
    guard fstat(descriptor, &expected) == 0,
      fstatat(parent, url.lastPathComponent, &current, AT_SYMLINK_NOFOLLOW) == 0,
      current.st_mode & S_IFMT == S_IFDIR,
      current.st_dev == expected.st_dev, current.st_ino == expected.st_ino
    else { return }
    // Non-recursive removal intentionally leaves unexpected contents alone.
    _ = unlinkat(parent, url.lastPathComponent, AT_REMOVEDIR)
  }

  private static func validateDestination(directory: Int32, name: String) throws {
    var metadata = stat()
    if fstatat(directory, name, &metadata, AT_SYMLINK_NOFOLLOW) == 0 {
      guard metadata.st_mode & S_IFMT == S_IFREG else { throw VaultError.invalidStore }
    } else if errno != ENOENT {
      throw VaultError.invalidStore
    }
  }
}
