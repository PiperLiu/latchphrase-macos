import Foundation
import VaultCore

/// Synthetic, self-cleaning round trip for the actual signed App Sandbox runtime.
enum StorageProbe {
  static func run() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "Latchphrase-probe-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VaultStore(rootURL: root.appendingPathComponent("Vaults", isDirectory: true))
    let sentinel = "synthetic-probe-content-\(UUID().uuidString)"
    let filename = "synthetic-probe-private-name-\(UUID().uuidString).txt"
    let title = "synthetic-probe-private-title-\(UUID().uuidString)"
    let password = "synthetic-local-passphrase-\(UUID().uuidString)"
    let exportPassword = "synthetic-export-passphrase-\(UUID().uuidString)"
    let importedPassword = "synthetic-import-passphrase-\(UUID().uuidString)"
    let host = "synthetic-\(UUID().uuidString.lowercased()).example.com"
    var session = try store.create(
      name: title, password: password,
      files: [VaultFile(path: filename, data: Data(sentinel.utf8))], showsNameWhenLocked: false)
    guard let file = session.files.first else { throw VaultError.unsupportedFormat }
    try session.write(id: file.id, data: Data((sentinel + " edited").utf8))
    session.allowedHosts = [host]
    try store.save(session)
    let reopened = try store.unlock(id: session.id, password: password)
    guard reopened.files.first?.data == Data((sentinel + " edited").utf8) else {
      throw VaultError.unsupportedFormat
    }
    let package = try store.exportPackage(reopened, password: exportPassword)
    let url = root.appendingPathComponent("export.latchpkg")
    try VaultStore.writePackage(data: package, to: url)
    let recovered = try store.importPackage(
      try VaultStore.readPackage(at: url),
      password: exportPassword, localPassword: importedPassword, showsNameWhenLocked: false)
    guard recovered.files.first?.data == reopened.files.first?.data else {
      throw VaultError.unsupportedFormat
    }
    let patterns = leakPatterns(
      strings: [sentinel, filename, title, password, exportPassword, importedPassword, host],
      keys: [session.deviceKey, recovered.deviceKey])
    let paths = try FileManager.default.subpathsOfDirectory(atPath: root.path)
    var regularFiles = 0
    for path in paths {
      let item = root.appendingPathComponent(path)
      let values = try item.resourceValues(forKeys: [.isRegularFileKey])
      guard values.isRegularFile == true else { continue }
      regularFiles += 1
      let data = try Data(contentsOf: item)
      let permissions =
        try FileManager.default.attributesOfItem(atPath: item.path)[.posixPermissions] as? NSNumber
      guard permissions?.intValue == 0o600,
        !containsLeak(data, patterns: patterns), !containsLeak(Data(path.utf8), patterns: patterns)
      else { throw VaultError.unsupportedFormat }
    }
    guard regularFiles == 3 else { throw VaultError.unsupportedFormat }
  }

  /// Check ordinary bytes plus common accidental text encodings; never print matched secrets.
  static func leakPatterns(strings: [String], keys: [Data]) -> [Data] {
    var raw = keys
    for value in strings {
      raw.append(Data(value.utf8))
      if let data = value.data(using: .utf16LittleEndian) { raw.append(data) }
      if let data = value.data(using: .utf16BigEndian) { raw.append(data) }
    }
    return raw.flatMap { value in
      [
        value, Data(value.base64EncodedString().utf8),
        Data(value.map { String(format: "%02x", $0) }.joined().utf8),
      ]
    }.filter { !$0.isEmpty }
  }

  static func containsLeak(_ data: Data, patterns: [Data]) -> Bool {
    patterns.contains { data.range(of: $0) != nil }
  }
}
