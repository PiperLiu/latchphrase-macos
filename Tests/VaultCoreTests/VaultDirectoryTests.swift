import CryptoKit
import Foundation
import XCTest

@testable import VaultCore

final class VaultDirectoryTests: XCTestCase {
  private let password = "synthetic directory test password"

  private func withStore(_ body: (VaultStore) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try body(VaultStore(rootURL: root))
  }

  func testEncryptedDirectoryRoundTrip() throws {
    try withStore { store in
      var session = try store.create(
        name: "Synthetic tree", password: password,
        files: [VaultFile(path: "draft/note.md", data: Data("synthetic text".utf8))])
      let legacy = try Data(contentsOf: store.projectURL(id: session.id))
      XCTAssertEqual(try JSONDecoder().decode(VaultEnvelope.self, from: legacy).version, 3)
      session = try store.unlock(id: session.id, password: password)
      try session.addDirectory(path: "private-empty-folder/child")
      try store.save(session)
      let saved = try Data(contentsOf: store.projectURL(id: session.id))
      XCTAssertEqual(try JSONDecoder().decode(VaultEnvelope.self, from: saved).version, 3)
      XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("private-empty-folder"))
      XCTAssertEqual(
        try store.unlock(id: session.id, password: password).allDirectories,
        session.allDirectories)
      let package = try store.exportPackage(session, password: password)
      let imported = try store.importPackage(package, password: password)
      XCTAssertEqual(imported.directories, session.directories)
      XCTAssertEqual(imported.files, session.files)
      XCTAssertNotEqual(imported.deviceKey, session.deviceKey)
      var downgraded = try XCTUnwrap(JSONSerialization.jsonObject(with: package) as? [String: Any])
      downgraded["version"] = 1
      XCTAssertThrowsError(
        try store.importPackage(
          JSONSerialization.data(
            withJSONObject: downgraded, options: [.sortedKeys, .withoutEscapingSlashes]),
          password: password))
    }
  }

  func testFileAndSubtreeMovesRetainIdentityBytesAndEmptyParents() throws {
    try withStore { store in
      var session = try store.create(
        name: "Moves", password: password,
        files: [VaultFile(path: "draft/note.txt", data: Data("keep these bytes".utf8))],
        directories: ["draft/empty", "archive"])
      let file = try XCTUnwrap(session.files.first)
      try session.relocate(path: "draft/note.txt", to: "draft/NOTE.md")
      try session.move(path: "draft", into: "archive")
      XCTAssertEqual(session.files.first?.id, file.id)
      XCTAssertEqual(session.files.first?.data, file.data)
      XCTAssertEqual(session.files.first?.path, "archive/draft/NOTE.md")
      XCTAssertTrue(session.allDirectories.contains("archive/draft/empty"))
      try session.move(path: "archive/draft/NOTE.md", into: "")
      XCTAssertTrue(session.allDirectories.contains("archive/draft"))
      XCTAssertEqual(session.files.first?.path, "NOTE.md")
      try store.save(session)
      XCTAssertEqual(try store.unlock(id: session.id, password: password).directories, session.directories)
    }
  }

  func testInvalidMutationsDoNotPartiallyChangeTree() throws {
    try withStore { store in
      var session = try store.create(
        name: "Conflicts", password: password,
        files: [VaultFile(path: "docs/a.txt", data: Data()), VaultFile(path: "b.txt", data: Data())],
        directories: ["docs/empty", "other"])
      let files = session.files, directories = session.directories
      for target in ["B.TXT", "other", "../escape", "b.txt/child"] {
        XCTAssertThrowsError(try session.relocate(path: "docs/a.txt", to: target))
        XCTAssertEqual(session.files, files)
        XCTAssertEqual(session.directories, directories)
      }
      XCTAssertThrowsError(try session.move(path: "docs", into: "docs/empty"))
      XCTAssertThrowsError(try session.addDirectory(path: "DOCS"))
      XCTAssertThrowsError(try session.addDirectory(path: "b.txt/child"))
      XCTAssertThrowsError(try session.add(path: "other", data: Data()))
      XCTAssertThrowsError(try session.move(path: "b.txt", into: "missing"))
      XCTAssertEqual(session.files, files)
      XCTAssertEqual(session.directories, directories)
      try session.relocate(path: "docs", to: "DOCS")
      XCTAssertEqual(session.files[0].path, "DOCS/a.txt")
    }
  }

  func testAuthenticatedInvalidDirectoryManifestsAreRejected() throws {
    try withStore { store in
      let session = try store.create(
        name: "Directory validation", password: password,
        files: [VaultFile(path: "note.txt", data: Data())], directories: ["empty"])
      let original = try Data(contentsOf: store.projectURL(id: session.id))
      let envelope = try JSONDecoder().decode(VaultEnvelope.self, from: original)
      let key = SymmetricKey(data: session.deviceKey)
      let bytes = try VaultCrypto.open(envelope.manifest, key: key, aad: envelope.aad(role: "manifest"))
      let originalManifest = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
      for directories: [String]? in [
        nil, ["../escape"], ["note.txt"], ["one", "ONE"],
        Array(repeating: "folder", count: VaultLimits.maximumFiles + 1),
      ] {
        var manifest = originalManifest
        manifest["directories"] = directories
        let sealed = try VaultCrypto.seal(
          JSONSerialization.data(withJSONObject: manifest), key: key,
          aad: envelope.aad(role: "manifest"))
        let hostile = VaultEnvelope(
          catalog: envelope.catalog, magic: envelope.magic, version: envelope.version,
          projectID: envelope.projectID, revision: envelope.revision, kdf: envelope.kdf,
          salt: envelope.salt, wrappedKey: envelope.wrappedKey, manifest: sealed, objects: envelope.objects)
        try VaultCrypto.encode(hostile).write(to: store.projectURL(id: session.id))
        XCTAssertThrowsError(try store.unlock(id: session.id, key: session.deviceKey))
      }
    }
  }
}
