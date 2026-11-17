import CryptoKit
import Foundation
import XCTest

@testable import VaultCore

final class VaultAuditTests: XCTestCase {
  private let password = "audit package password with entropy"

  private func withStore(_ action: (VaultStore) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try action(VaultStore(rootURL: root))
  }

  func testDeeplyNestedAuthenticatedPackageIsRejectedBeforeSessionCreation() throws {
    try withStore { store in
      let session = try store.create(
        name: "Untrusted import", password: password,
        files: [
          VaultFile(path: "notes.txt", data: Data("hello".utf8))
        ])
      let package = try store.exportPackage(session, password: password)
      let envelope = try JSONDecoder().decode(VaultEnvelope.self, from: package)
      let kek = try VaultCrypto.derive(password: password, salt: envelope.salt, parameters: envelope.kdf)
      let rawKey = try VaultCrypto.open(
        envelope.wrappedKey, key: kek,
        aad: VaultCrypto.wrapAAD(id: envelope.projectID, salt: envelope.salt))
      let key = SymmetricKey(data: rawKey)
      let manifestBytes = try VaultCrypto.open(
        envelope.manifest, key: key, aad: envelope.aad(role: "manifest"))
      var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: manifestBytes) as? [String: Any])
      var files = try XCTUnwrap(manifest["files"] as? [[String: Any]])
      files[0]["path"] = Array(repeating: "a", count: 256).joined(separator: "/") + "/notes.txt"
      manifest["files"] = files
      let forgedManifest = try VaultCrypto.seal(
        JSONSerialization.data(withJSONObject: manifest), key: key, aad: envelope.aad(role: "manifest"))
      let hostile = VaultEnvelope(
        catalog: envelope.catalog, magic: envelope.magic, version: envelope.version,
        projectID: envelope.projectID,
        revision: envelope.revision, kdf: envelope.kdf, salt: envelope.salt,
        wrappedKey: envelope.wrappedKey, manifest: forgedManifest, objects: envelope.objects)
      XCTAssertThrowsError(try store.importPackage(VaultCrypto.encode(hostile), password: password))
      XCTAssertEqual(try store.list().count, 1, "A rejected import must not create a new local project")
    }
  }

  func testExcessivePathDepthRejectedAndNormalNestedProjectsRemainSupported() throws {
    let hostile = Array(repeating: "a", count: 256).joined(separator: "/")
    XCTAssertThrowsError(try VaultLimits.validate(path: hostile))
    XCTAssertNoThrow(try VaultLimits.validate(path: "one/two/three/note.md"))
  }

  func testUnknownEnvelopeAndKDFFIeldsCannotCarryPlaintextSidecars() throws {
    try withStore { store in
      let session = try store.create(name: "Sample", password: password)
      let package = try store.exportPackage(session, password: password)
      var object = try XCTUnwrap(JSONSerialization.jsonObject(with: package) as? [String: Any])
      object["plaintextNote"] = "Unexpected plaintext sidecar"
      XCTAssertThrowsError(
        try store.importPackage(JSONSerialization.data(withJSONObject: object), password: password))
      object.removeValue(forKey: "plaintextNote")
      var kdf = try XCTUnwrap(object["kdf"] as? [String: Any])
      kdf["plaintextHint"] = "Unexpected plaintext sidecar"
      object["kdf"] = kdf
      XCTAssertThrowsError(
        try store.importPackage(JSONSerialization.data(withJSONObject: object), password: password))
      XCTAssertEqual(try store.list().count, 1)
    }
  }

  func testClearedSessionCannotBeReusedWithAnAllZeroKey() throws {
    try withStore { store in
      var session = try store.create(name: "Sample", password: password)
      let original = try Data(contentsOf: store.projectURL(id: session.id))
      session.clear()
      session.name = "Accidental reuse"
      XCTAssertTrue(session.deviceKey.isEmpty)
      XCTAssertThrowsError(try store.save(session))
      XCTAssertThrowsError(try store.exportPackage(session, password: password))
      XCTAssertEqual(try Data(contentsOf: store.projectURL(id: session.id)), original)
      XCTAssertEqual(try store.unlock(id: session.id, password: password).name, "Sample")
    }
  }

  func testUnicodeCaseFoldedFileAndDirectoryCollisionsAreRejected() throws {
    XCTAssertThrowsError(
      try VaultLimits.validate(files: [
        VaultFile(path: "Straße.txt", data: Data()), VaultFile(path: "STRASSE.txt", data: Data()),
      ]))
    XCTAssertThrowsError(
      try VaultLimits.validate(files: [
        VaultFile(path: "Straße", data: Data()), VaultFile(path: "STRASSE/note.md", data: Data()),
      ]))
    XCTAssertThrowsError(
      try VaultLimits.validate(files: [
        VaultFile(path: "café.txt", data: Data()), VaultFile(path: "cafe\u{0301}.txt", data: Data()),
      ]))
  }

}
