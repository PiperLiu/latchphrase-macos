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
    let filename = "synthetic-probe-private-name.txt"
    let password = "synthetic local probe passphrase"
    var session = try store.create(
      name: "synthetic-probe-private-title", password: password,
      files: [VaultFile(path: filename, data: Data(sentinel.utf8))])
    guard let file = session.files.first else { throw VaultError.unsupportedFormat }
    try session.write(id: file.id, data: Data((sentinel + " edited").utf8))
    try store.save(session)
    let reopened = try store.unlock(id: session.id, password: password)
    guard reopened.files.first?.data == Data((sentinel + " edited").utf8) else {
      throw VaultError.unsupportedFormat
    }
    let package = try store.exportPackage(reopened, password: "independent export probe passphrase")
    let url = root.appendingPathComponent("export.latchpkg")
    try VaultStore.writePackage(data: package, to: url)
    let recovered = try store.importPackage(
      try VaultStore.readPackage(at: url),
      password: "independent export probe passphrase", localPassword: password)
    guard recovered.files.first?.data == reopened.files.first?.data else {
      throw VaultError.unsupportedFormat
    }
    let paths = try FileManager.default.subpathsOfDirectory(atPath: root.path)
    for path in paths {
      let item = root.appendingPathComponent(path)
      let values = try item.resourceValues(forKeys: [.isRegularFileKey])
      guard values.isRegularFile == true else { continue }
      let data = try Data(contentsOf: item)
      for value in [sentinel, filename, "synthetic-probe-private-title", password] {
        guard data.range(of: Data(value.utf8)) == nil else { throw VaultError.unsupportedFormat }
      }
    }
  }
}
