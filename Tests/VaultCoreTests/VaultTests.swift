import CArgon2
import CryptoKit
import Darwin
import Foundation
import XCTest

@testable import VaultCore

final class VaultTests: XCTestCase {
  private let password = "correct horse battery staple"
  private let exportPassword = "portable secret never forget"

  private func withStore(_ action: (VaultStore) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try action(VaultStore(rootURL: root))
  }

  func testVendoredArgon2MatchesUpstreamKnownAnswer() throws {
    let passwordBytes = Data("password".utf8)
    let salt = Data("somesalt".utf8)
    var output = Data(count: 32)
    let status = output.withUnsafeMutableBytes { destination in
      passwordBytes.withUnsafeBytes { source in
        salt.withUnsafeBytes { saltPointer in
          argon2id_hash_raw(
            2, 65_536, 1, source.baseAddress, source.count,
            saltPointer.baseAddress, saltPointer.count, destination.baseAddress, destination.count)
        }
      }
    }
    XCTAssertEqual(status, ARGON2_OK.rawValue)
    XCTAssertEqual(
      output.map { String(format: "%02x", $0) }.joined(),
      "09316115d5cf24ed5a15a31a3ba326e5cf32edc24702987c02b6566f61913cf7")
  }

  func testCreateSaveReopenEncryptsNamesAndContents() throws {
    try withStore { store in
      let secret = "NEVER-WRITE-THIS-PLAINTEXT"
      var session = try store.create(
        name: "Hidden research project", password: password,
        files: [
          VaultFile(path: "private/strategy.md", data: Data(secret.utf8))
        ], showsNameWhenLocked: false)
      let originalID = session.files[0].id
      try session.write(id: originalID, data: Data((secret + " edited").utf8))
      session.allowedHosts = ["storage.example.com"]
      try store.save(session)
      let disk = try Data(contentsOf: store.projectURL(id: session.id))
      let text = String(decoding: disk, as: UTF8.self)
      for sentinel in [secret, "Hidden research project", "strategy.md", "private/", "storage.example.com"] {
        XCTAssertFalse(text.contains(sentinel))
      }
      let opened = try store.unlock(id: session.id, password: password)
      XCTAssertEqual(opened.name, session.name)
      XCTAssertEqual(opened.files, session.files)
      XCTAssertEqual(opened.allowedHosts, session.allowedHosts)
      XCTAssertEqual(try store.list().map(\.id), [session.id])
      XCTAssertEqual(try store.unlock(id: session.id, key: session.deviceKey).files, session.files)
    }
  }

  func testWrongPasswordAndDeviceKeyFailClosed() throws {
    try withStore { store in
      let session = try store.create(name: "Sample", password: password)
      XCTAssertThrowsError(try store.unlock(id: session.id, password: "wrong password"))
      XCTAssertThrowsError(try store.unlock(id: session.id, key: Data(repeating: 0, count: 32)))
    }
  }

  func testExportUsesIndependentPasswordKeyAndResetsNetworkPolicy() throws {
    try withStore { store in
      var session = try store.create(
        name: "Portable", password: password,
        files: [
          VaultFile(path: "demo.swift", data: Data("let secret = 42".utf8))
        ])
      session.allowedHosts = ["storage.example.com"]
      let data = try store.exportPackage(session, password: exportPassword)
      let envelope = try JSONDecoder().decode(VaultEnvelope.self, from: data)
      XCTAssertNotEqual(envelope.projectID, session.id)
      XCTAssertNotEqual(envelope.salt, session.salt)
      XCTAssertThrowsError(
        try VaultCrypto.open(
          envelope.manifest, key: SymmetricKey(data: session.deviceKey), aad: envelope.aad(role: "manifest")))
      XCTAssertThrowsError(try store.importPackage(data, password: password))
      let restored = try store.importPackage(data, password: exportPassword, localPassword: password)
      XCTAssertEqual(restored.files, session.files)
      XCTAssertNotEqual(restored.id, session.id)
      XCTAssertNotEqual(restored.deviceKey, session.deviceKey)
      XCTAssertTrue(restored.allowedHosts.isEmpty)
      XCTAssertEqual(try store.unlock(id: restored.id, password: password).files, session.files)
      XCTAssertThrowsError(try store.unlock(id: restored.id, password: exportPassword))
    }
  }

  func testCiphertextTamperingAndOldObjectSubstitutionFail() throws {
    try withStore { store in
      var session = try store.create(
        name: "Sample", password: password,
        files: [
          VaultFile(path: "one.txt", data: Data("original".utf8))
        ])
      let url = store.projectURL(id: session.id)
      let old = try JSONDecoder().decode(VaultEnvelope.self, from: Data(contentsOf: url))
      try session.write(id: session.files[0].id, data: Data("replacement".utf8))
      try store.save(session)
      let new = try JSONDecoder().decode(VaultEnvelope.self, from: Data(contentsOf: url))
      XCTAssertNotEqual(old.revision, new.revision)
      let substituted = VaultEnvelope(
        catalog: new.catalog, magic: new.magic, version: new.version, projectID: new.projectID,
        revision: new.revision,
        kdf: new.kdf, salt: new.salt, wrappedKey: new.wrappedKey, manifest: new.manifest, objects: old.objects
      )
      try VaultCrypto.encode(substituted).write(to: url)
      XCTAssertThrowsError(try store.unlock(id: session.id, key: session.deviceKey))
      var manifest = new.manifest
      manifest[manifest.startIndex] ^= 1
      let tampered = VaultEnvelope(
        catalog: new.catalog, magic: new.magic, version: new.version, projectID: new.projectID,
        revision: new.revision,
        kdf: new.kdf, salt: new.salt, wrappedKey: new.wrappedKey, manifest: manifest, objects: new.objects)
      try VaultCrypto.encode(tampered).write(to: url)
      XCTAssertThrowsError(try store.unlock(id: session.id, password: password))
    }
  }

  func testProjectSubstitutionAndKDFResourceAbuseRejected() throws {
    try withStore { store in
      let session = try store.create(name: "Sample", password: password)
      let data = try Data(contentsOf: store.projectURL(id: session.id))
      let otherID = UUID()
      try data.write(to: store.projectURL(id: otherID))
      XCTAssertThrowsError(try store.unlock(id: otherID, key: session.deviceKey))
      var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
      json["kdf"] = [
        "algorithm": "argon2id", "version": 19, "memoryKiB": 4_000_000_000, "iterations": 3, "parallelism": 1,
      ]
      try JSONSerialization.data(withJSONObject: json).write(to: store.projectURL(id: session.id))
      XCTAssertThrowsError(try store.unlock(id: session.id, password: password)) { error in
        XCTAssertEqual(error as? VaultError, .unsupportedFormat)
      }
    }
  }

  func testPathValidationAndAtomicSessionMutation() throws {
    for path in ["../secret", "/absolute", "a/../b", "a//b", "a\\b", "a\u{0000}b", "folder/"] {
      XCTAssertThrowsError(try VaultLimits.validate(path: path), path)
    }
    try withStore { store in
      var session = try store.create(
        name: "Sample", password: password, files: [VaultFile(path: "Readme.md", data: Data())])
      XCTAssertThrowsError(try session.add(path: "README.md", data: Data()))
      XCTAssertThrowsError(try session.add(path: "Readme.md/child", data: Data()))
      XCTAssertEqual(session.files.count, 1)
      try session.add(path: "folder/note.md", data: Data("text".utf8))
      session.remove(id: session.files[0].id)
      try store.save(session)
      XCTAssertEqual(
        try store.unlock(id: session.id, password: password).files.map(\.path), ["folder/note.md"])
    }
  }

  func testRejectsSymlinkVaultFileAndStore() throws {
    try withStore { store in
      let session = try store.create(name: "Sample", password: password)
      let url = store.projectURL(id: session.id)
      let other = store.rootURL.appendingPathComponent("other")
      try FileManager.default.moveItem(at: url, to: other)
      try FileManager.default.createSymbolicLink(at: url, withDestinationURL: other)
      XCTAssertThrowsError(try store.unlock(id: session.id, password: password))
      XCTAssertThrowsError(try store.save(session))
      XCTAssertTrue(try store.list().isEmpty)
      let linked = store.rootURL.appendingPathComponent("linked")
      try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: store.rootURL)
      XCTAssertThrowsError(try VaultStore(rootURL: linked).list())
    }
  }

  func testPackageReaderRejectsSymlinksAndSpecialFilesWithoutBlocking() throws {
    try withStore { store in
      _ = try store.list()
      let source = store.rootURL.appendingPathComponent("sample.latchpkg")
      let expected = Data("bounded package input".utf8)
      try expected.write(to: source)
      XCTAssertEqual(try VaultStore.readPackage(at: source), expected)
      let link = store.rootURL.appendingPathComponent("link.latchpkg")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
      XCTAssertThrowsError(try VaultStore.readPackage(at: link))
      let fifo = store.rootURL.appendingPathComponent("pipe.latchpkg")
      XCTAssertEqual(mkfifo(fifo.path, 0o600), 0)
      XCTAssertThrowsError(try VaultStore.readPackage(at: fifo))
      XCTAssertThrowsError(try VaultStore.readPackage(at: URL(string: "https://example.com/a.latchpkg")!))
    }
  }

  func testImportFailureDoesNotCreateProject() throws {
    try withStore { store in
      XCTAssertThrowsError(try store.importPackage(Data("not a package".utf8), password: password))
      XCTAssertTrue(try store.list().isEmpty)
      XCTAssertThrowsError(try store.create(name: "Short", password: "abc"))
      XCTAssertTrue(try store.list().isEmpty)
    }
  }

  func testRandomizedExportsAndUnsupportedVersion() throws {
    try withStore { store in
      let session = try store.create(name: "Sample", password: password)
      let first = try store.exportPackage(session, password: exportPassword)
      let second = try store.exportPackage(session, password: exportPassword)
      XCTAssertNotEqual(first, second)
      var json = try XCTUnwrap(JSONSerialization.jsonObject(with: first) as? [String: Any])
      json["version"] = 99
      XCTAssertThrowsError(
        try store.importPackage(JSONSerialization.data(withJSONObject: json), password: exportPassword))
    }
  }
}
