import Foundation
import VaultCore
import XCTest

@testable import Latchphrase

final class WorkspaceLifecycleTests: XCTestCase {
  private let password = "a unique lifecycle test passphrase"

  @MainActor
  private func makeModel() throws -> (WorkspaceModel, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = WorkspaceModel(rootURL: root)
    let session = try model.store.create(
      name: "Private title", password: password,
      files: [
        VaultFile(path: "notes.md", data: Data("Original note".utf8))
      ])
    model.install(session)
    return (model, root)
  }

  @MainActor
  func testLockSavesDirtyTextAndClearsSessionState() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try XCTUnwrap(model.session?.id)
    model.edited("Changed note before lock")
    model.addSelection(wholeFile: true)
    XCTAssertTrue(model.dirty)
    XCTAssertFalse(model.promptSelections.isEmpty)
    XCTAssertTrue(model.lock())
    XCTAssertNil(model.session)
    XCTAssertNil(model.selectedID)
    XCTAssertTrue(model.text.isEmpty)
    XCTAssertTrue(model.openIDs.isEmpty)
    XCTAssertTrue(model.promptSelections.isEmpty)
    XCTAssertNil(model.saveTask)
    XCTAssertEqual(
      try model.store.unlock(id: id, password: password).files.first?.data,
      Data("Changed note before lock".utf8))
  }

  @MainActor
  func testSecurityLockDuringBusyOperationRejectsLateInstall() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let pendingResult = try XCTUnwrap(model.session)
    model.busy = true
    model.requestSecurityLock()
    XCTAssertTrue(model.pendingSecurityLock)
    XCTAssertTrue(model.shielded)
    model.becameActive()
    XCTAssertTrue(model.shielded)
    XCTAssertTrue(model.pendingSecurityLock)
    model.install(pendingResult)
    XCTAssertTrue(model.pendingSecurityLock)
    XCTAssertTrue(model.shielded)
    model.busy = false
    XCTAssertNil(model.session)
    XCTAssertFalse(model.pendingSecurityLock)
    XCTAssertTrue(model.text.isEmpty)
    model.becameActive()
    XCTAssertNil(model.session)
  }

  @MainActor
  func testSecurityLockWhileInitiallyLockedRejectsUnlockResult() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let result = try XCTUnwrap(model.session)
    XCTAssertTrue(model.lock())
    model.busy = true
    model.requestSecurityLock()
    model.install(result)
    XCTAssertNil(model.session)
    model.busy = false
    XCTAssertNil(model.session)
    XCTAssertTrue(model.text.isEmpty)
  }

  @MainActor
  func testFailedSaveRetainsEditsAndPrivacyShieldUntilRecovery() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try XCTUnwrap(model.session?.id)
    let url = model.store.projectURL(id: id)
    let backup = root.appendingPathComponent("safe-backup")
    try FileManager.default.moveItem(at: url, to: backup)
    try FileManager.default.createSymbolicLink(at: url, withDestinationURL: backup)
    model.edited("Edits must survive storage failure")
    model.saveTask?.cancel()
    XCTAssertFalse(model.lock())
    XCTAssertNotNil(model.session)
    XCTAssertTrue(model.dirty)
    XCTAssertEqual(model.text, "Edits must survive storage failure")
    model.requestSecurityLock()
    model.becameActive()
    XCTAssertTrue(model.shielded)
    XCTAssertTrue(model.pendingSecurityLock)
    XCTAssertNotNil(model.error)
    XCTAssertEqual(model.text, "Edits must survive storage failure")
    try FileManager.default.removeItem(at: url)
    try FileManager.default.moveItem(at: backup, to: url)
    model.becameActive()
    XCTAssertNil(model.session)
    XCTAssertFalse(model.pendingSecurityLock)
    XCTAssertEqual(
      try model.store.unlock(id: id, password: password).files.first?.data,
      Data("Edits must survive storage failure".utf8))
  }
}
