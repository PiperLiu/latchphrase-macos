import Foundation
import XCTest

@testable import VaultCore

final class DisclosureBoundaryTests: XCTestCase {
  private let password = "synthetic local credential"
  private let exported = "synthetic package credential"

  func testCreationRejectsPasswordInVisibleFieldsBeforeWritingAnything() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VaultStore(rootURL: root)
    for (name, hint) in [("Sample", "cue \(password)"), ("\(password) sample", "")] {
      XCTAssertThrowsError(try store.create(name: name, password: password, passwordHint: hint)) {
        XCTAssertEqual($0 as? VaultError, .credentialInCatalog)
        XCTAssertFalse($0.localizedDescription.contains(self.password))
      }
    }
    XCTAssertTrue(try store.list().isEmpty)
    let hidden = try store.create(name: "Hidden sample", password: password, showsNameWhenLocked: false)
    XCTAssertNil(try store.list().first { $0.id == hidden.id }?.displayName)
    XCTAssertEqual(try store.unlock(id: hidden.id, password: password).name, "Hidden sample")
  }

  func testBothImportPasswordsAreExcludedFromTheNewPublicCatalog() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VaultStore(rootURL: root)
    let source = try store.create(name: "Private", password: password, showsNameWhenLocked: false)
    let package = try store.exportPackage(source, password: exported)
    for text in [password, exported] {
      XCTAssertThrowsError(
        try store.importPackage(
          package, password: exported, localPassword: password, passwordHint: "remember \(text)")
      ) {
        XCTAssertEqual($0 as? VaultError, .credentialInCatalog)
      }
    }
    XCTAssertEqual(try store.list().count, 1)
    let imported = try store.importPackage(package, password: exported, localPassword: password)
    XCTAssertFalse(imported.showsNameWhenLocked)
    XCTAssertEqual(try store.unlock(id: imported.id, password: password).name, source.name)
  }

  func testPackageChecksBeforeImportAndBeforeReplacingTheChosenFile() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VaultStore(rootURL: root)
    let source = try store.create(
      name: "Sample", password: password,
      files: [VaultFile(path: "draft.md", data: Data("sample".utf8))])
    let package = try store.exportPackage(source, password: exported)
    let output = root.appendingPathComponent("selected.latchpkg")
    try VaultStore.writePackage(data: package, to: output)
    let string = String(decoding: package, as: UTF8.self)
    let duplicate = Data(
      string.replacingOccurrences(
        of: "\"passwordHint\":null",
        with: "\"passwordHint\":null,\"passwordHint\":null"
      ).utf8)
    XCTAssertNotEqual(duplicate, package)
    for malformed in [duplicate, package + Data("\n".utf8)] {
      XCTAssertThrowsError(try VaultStore.writePackage(data: malformed, to: output))
      XCTAssertEqual(try VaultStore.readPackage(at: output), package)
      XCTAssertThrowsError(try store.importPackage(malformed, password: exported))
      XCTAssertEqual(try store.list().count, 1)
    }
    let imported = try store.importPackage(package, password: exported)
    XCTAssertEqual(imported.files.first?.data, source.files.first?.data)
  }
}
