import Foundation
import XCTest

@testable import VaultCore

final class VaultCatalogTests: XCTestCase {
  private let password = "synthetic catalog passphrase"
  private func withStore(_ body: (VaultStore) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try body(VaultStore(rootURL: root))
  }

  func testPublicMetadataPersistsAndCanBeWithdrawnWithoutExposingContents() throws {
    try withStore { store in
      var session = try store.create(
        name: "Visible synthetic title", password: password,
        files: [VaultFile(path: "private-file.txt", data: Data("PRIVATE_CONTENT_MARKER".utf8))],
        passwordHint: "synthetic memory cue")
      let reopenedStore = VaultStore(rootURL: store.rootURL)
      var entry = try XCTUnwrap(reopenedStore.list().first)
      XCTAssertEqual(entry.displayName, session.name)
      XCTAssertEqual(entry.passwordHint, session.passwordHint)
      let bytes = try Data(contentsOf: store.projectURL(id: session.id))
      let raw = String(decoding: bytes, as: UTF8.self)
      XCTAssertTrue(raw.contains(session.name)); XCTAssertTrue(raw.contains(session.passwordHint))
      for secret in [
        password, "private-file.txt", "PRIVATE_CONTENT_MARKER", session.deviceKey.base64EncodedString(),
      ] {
        XCTAssertFalse(raw.contains(secret))
      }
      var reopened = try store.unlock(id: session.id, password: password)
      XCTAssertTrue(reopened.showsNameWhenLocked)
      XCTAssertEqual(reopened.passwordHint, session.passwordHint)
      session.showsNameWhenLocked = false; session.passwordHint = ""
      try store.save(session)
      entry = try XCTUnwrap(reopenedStore.list().first)
      XCTAssertNil(entry.displayName); XCTAssertNil(entry.passwordHint)
      let hidden = String(decoding: try Data(contentsOf: store.projectURL(id: session.id)), as: UTF8.self)
      XCTAssertFalse(hidden.contains(session.name)); XCTAssertFalse(hidden.contains("synthetic memory cue"))
      reopened = try store.unlock(id: session.id, key: session.deviceKey)
      XCTAssertFalse(reopened.showsNameWhenLocked); XCTAssertEqual(reopened.passwordHint, "")
      XCTAssertEqual(reopened.name, session.name); XCTAssertEqual(reopened.files, session.files)
      session.name = "Renamed synthetic title"; session.showsNameWhenLocked = true
      try store.save(session)
      XCTAssertEqual(try reopenedStore.list().first?.displayName, session.name)
    }
  }

  func testHiddenNameAndPublicHintAreIndependentAndSessionClearReleasesThem() throws {
    try withStore { store in
      var session = try store.create(
        name: "Hidden synthetic title", password: password,
        showsNameWhenLocked: false, passwordHint: " memory cue ")
      XCTAssertNil(try store.list().first?.displayName)
      XCTAssertEqual(try store.list().first?.passwordHint, "memory cue")
      XCTAssertFalse(
        String(decoding: try Data(contentsOf: store.projectURL(id: session.id)), as: UTF8.self).contains(
          session.name))
      session.clear()
      XCTAssertTrue(session.name.isEmpty); XCTAssertTrue(session.passwordHint.isEmpty)
      XCTAssertFalse(session.showsNameWhenLocked)
    }
  }

  func testCatalogTamperingFailsPasswordAndDeviceUnlock() throws {
    try withStore { store in
      let session = try store.create(name: "Original", password: password, passwordHint: "original cue")
      let url = store.projectURL(id: session.id)
      let original = try JSONDecoder().decode(VaultEnvelope.self, from: Data(contentsOf: url))
      for catalog in [
        VaultCatalog(displayName: "Impostor", passwordHint: "original cue"),
        VaultCatalog(displayName: "Original", passwordHint: "changed cue"), VaultCatalog(),
      ] {
        var changed = original; changed.catalog = catalog
        try VaultCrypto.encode(changed).write(to: url)
        XCTAssertThrowsError(try store.unlock(id: session.id, password: password))
        XCTAssertThrowsError(try store.unlock(id: session.id, key: session.deviceKey))
      }
    }
  }

  func testExportStripsLocalDisclosureAndImportUsesFreshChoices() throws {
    try withStore { store in
      let session = try store.create(
        name: "LOCAL_TITLE_MARKER", password: password, passwordHint: "LOCAL_HINT_MARKER")
      let data = try store.exportPackage(session, password: "independent export passphrase")
      let envelope = try JSONDecoder().decode(VaultEnvelope.self, from: data)
      XCTAssertEqual(envelope.version, 3); XCTAssertEqual(envelope.catalog, VaultCatalog())
      for secret in [session.name, session.passwordHint, password] {
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(secret))
      }
      let imported = try store.importPackage(data, password: "independent export passphrase")
      XCTAssertFalse(imported.showsNameWhenLocked); XCTAssertEqual(imported.passwordHint, "")
      XCTAssertNil(try store.list().first { $0.id == imported.id }?.displayName)
      let visible = try store.importPackage(
        data, password: "independent export passphrase", showsNameWhenLocked: true)
      XCTAssertEqual(try store.list().first { $0.id == visible.id }?.displayName, session.name)
      XCTAssertEqual(imported.name, session.name)
      let hidden = try store.importPackage(
        data, password: "independent export passphrase",
        showsNameWhenLocked: false, passwordHint: "fresh import cue")
      XCTAssertFalse(hidden.showsNameWhenLocked); XCTAssertEqual(hidden.passwordHint, "fresh import cue")
      var leaking = envelope; leaking.catalog.passwordHint = "unexpected public cue"
      XCTAssertThrowsError(try store.importPackage(VaultCrypto.encode(leaking), password: password))
      for version in [1, 2, 4] {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["version"] = version
        XCTAssertThrowsError(
          try store.importPackage(JSONSerialization.data(withJSONObject: json), password: password))
      }
    }
  }

  func testBoundedCatalogPrefixHandlesEscapesAndRejectsAmbiguousInput() throws {
    let catalog = VaultCatalog(displayName: "A \"quoted\" {title} \\ 中文", passwordHint: "memory cue")
    let prefix =
      Data(#"{"catalog":"#.utf8) + (try VaultCrypto.encode(catalog)) + Data(",\"manifest\":\"".utf8)
    XCTAssertEqual(VaultCatalog.decodePrefix(prefix + Data(repeating: 65, count: 100_000)), catalog)
    XCTAssertEqual(
      try VaultCrypto.encode(VaultCatalog()), Data(#"{"displayName":null,"passwordHint":null}"#.utf8))
    for text in [
      #"{"catalog":{"displayName":null},"#,
      #"{"catalog":{"displayName":null,"passwordHint":null,"extra":"leak"},"#,
      #"{"catalog":{"displayName":"one","displayName":"two","passwordHint":null},"#,
      #"{"catalog":{"displayName":"bad\nname","passwordHint":null},"#,
      #"{"catalog":{"displayName":null,"passwordHint":""},"#,
      #"{"catalog":{"displayName":null,"passwordHint":null}"#,
    ] { XCTAssertNil(VaultCatalog.decodePrefix(Data(text.utf8))) }
    XCTAssertNil(VaultCatalog.decodePrefix(Data(prefix.prefix(20))))
    XCTAssertNil(VaultCatalog.decodePrefix(Data(repeating: 32, count: 4096) + prefix))
  }

  func testMetadataValidationRejectsControlsAndBounds() throws {
    for invalid in ["", "   ", "bad\nname", "bad\u{202e}name", String(repeating: "a", count: 513)] {
      XCTAssertThrowsError(try VaultProjectMetadata.validateName(invalid))
    }
    for invalid in [
      "bad\tvalue", "bad\u{2066}value", String(repeating: "a", count: 129),
      String(repeating: "👩‍💻", count: 100),
    ] {
      XCTAssertThrowsError(try VaultProjectMetadata.validateHint(invalid))
    }
    XCTAssertNoThrow(try VaultProjectMetadata.validateHint(""))
    XCTAssertNoThrow(try VaultProjectMetadata.validateHint(String(repeating: "字", count: 128)))
  }

  func testMalformedCatalogDoesNotHideProjectAndListingSkipsSymlinks() throws {
    try withStore { store in
      let session = try store.create(name: "Valid", password: password)
      let corruptID = UUID(), linkedID = UUID()
      try Data("malformed".utf8).write(to: store.projectURL(id: corruptID))
      try FileManager.default.createSymbolicLink(
        at: store.projectURL(id: linkedID), withDestinationURL: store.projectURL(id: session.id))
      let listed = try store.list()
      XCTAssertEqual(Set(listed.map(\.id)), [session.id, corruptID])
      XCTAssertNil(listed.first { $0.id == corruptID }?.displayName)
    }
  }
}
