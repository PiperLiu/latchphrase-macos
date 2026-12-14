import ContentTools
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
    model.shielded = false
    XCTAssertFalse(model.lock())
    XCTAssertTrue(model.shielded)
    XCTAssertTrue(model.pendingSecurityLock)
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
  @MainActor
  func testManualLockDuringWorkImmediatelyShieldsAndQueuesLock() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    model.shielded = false
    model.busy = true
    XCTAssertFalse(model.lock())
    XCTAssertTrue(model.shielded)
    XCTAssertTrue(model.pendingSecurityLock)
    model.busy = false
    XCTAssertNil(model.session)
  }

  @MainActor
  func testSaveDialogAuthorizationIsRevokedByLockEvenAfterReunlock() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try XCTUnwrap(model.session?.id)
    let generation = model.securityGeneration
    XCTAssertTrue(model.lock())
    model.install(try model.store.unlock(id: id, password: password))
    XCTAssertNil(model.beginExport(expectedProjectID: id, generation: generation))
    model.shielded = false
    let fresh = model.securityGeneration
    XCTAssertNotNil(model.beginExport(expectedProjectID: id, generation: fresh))
    model.requestSecurityLock()
    XCTAssertFalse(model.mayFinishExport(projectID: id, generation: fresh))
    model.busy = false
    XCTAssertNil(model.session)
  }

  @MainActor
  func testConcurrentUnlockOrImportCannotReplaceBusySession() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = model.session?.id
    model.busy = true
    model.unlock(UUID(), password: "ignored")
    model.create(name: "Rejected concurrent project", password: password, urls: [], remember: false)
    model.newFile(path: "must-not-exist.txt")
    model.edited("Must not change while an import is persisting")
    XCTAssertEqual(model.text, "Original note")
    XCTAssertFalse(model.dirty)
    XCTAssertEqual(model.session?.id, id)
    XCTAssertEqual(try model.store.list().count, 1)
    XCTAssertEqual(model.files.count, 1)
    XCTAssertNil(model.error)
    model.busy = false
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testBasketRejectsTooManyReferencesAndDeduplicatesExactSelections() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    model.addSelection(wholeFile: true)
    model.addSelection(wholeFile: true)
    XCTAssertEqual(model.promptSelections.count, 1)
    let id = try XCTUnwrap(model.selectedID)
    model.promptSelections = (0..<10_000).map { _ in .init(fileID: id, path: "notes.md", ranges: [1...1]) }
    model.addSelection(wholeFile: true)
    XCTAssertEqual(model.promptSelections.count, 10_000)
    XCTAssertNotNil(model.error)
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testReviewReadsLatestUnsavedContentAndBlocksEditsUntilBack() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    model.shielded = false
    model.addSelection(wholeFile: true)
    model.edited("Latest synthetic note\nAn added line")
    model.beginPromptReview()
    let review = try XCTUnwrap(model.promptReview)
    let selections = try review.resolve()
    XCTAssertEqual(selections.first?.content, "Latest synthetic note\nAn added line")
    XCTAssertEqual(selections.first?.ranges, [])
    XCTAssertFalse(model.dirty)
    model.edited("Must not change during review")
    model.newFile(path: "blocked.txt")
    XCTAssertEqual(model.text, "Latest synthetic note\nAn added line")
    XCTAssertEqual(model.files.count, 1)
    let output = try PromptComposer.compose(selections: selections, allPaths: review.allPaths)
    let envelope = try ChatEnvelope.seal(output, mode: .includedKey)
    XCTAssertEqual(try ChatEnvelope.open(payload: envelope.payload, secret: envelope.secret), output)
    XCTAssertTrue(output.contains("An added line"))
    XCTAssertFalse(output.contains("Original note"))
    model.promptReview = nil
    model.edited("Changed after Back")
    XCTAssertEqual(try review.resolve().first?.content, "Latest synthetic note\nAn added line")
    model.beginPromptReview()
    XCTAssertEqual(try model.promptReview?.resolve().first?.content, "Changed after Back")
    model.shielded = true
    XCTAssertNil(model.promptReview)
    XCTAssertEqual(model.promptSelections.count, 1)
    XCTAssertTrue(model.lock())
    XCTAssertTrue(model.promptSelections.isEmpty)
  }

  @MainActor
  func testNoSelectedLinesDoesNotSilentlySelectWholeFileAndInvalidRangesFail() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    model.shielded = false
    model.addSelection()
    XCTAssertTrue(model.promptSelections.isEmpty)
    model.edited("first\nsecond\nthird")
    model.selectedRanges = [2...3]
    model.addSelection()
    model.edited("shortened")
    model.beginPromptReview()
    XCTAssertThrowsError(try XCTUnwrap(model.promptReview).resolve())
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testInstallingEmptyProjectDropsPreviousEditorAndPromptState() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    model.addSelection(wholeFile: true)
    model.selectedRanges = [1...1]
    let empty = try model.store.create(name: "Empty project", password: password)
    model.install(empty)
    XCTAssertTrue(model.text.isEmpty)
    XCTAssertTrue(model.selectedRanges.isEmpty)
    XCTAssertTrue(model.promptSelections.isEmpty)
    XCTAssertNil(model.selectedID)
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testImportIntoEmptyProjectSelectsFileAndPersistsIt() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
    defer {
      try? FileManager.default.removeItem(at: root)
      try? FileManager.default.removeItem(at: source)
    }
    try Data("Imported document".utf8).write(to: source)
    let model = WorkspaceModel(rootURL: root)
    let session = try model.store.create(name: "Empty", password: password, files: [])
    model.install(session)
    XCTAssertNil(model.selectedID)
    model.addFiles([source])
    let deadline = Date().addingTimeInterval(10)
    while model.busy && Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertFalse(model.busy)
    XCTAssertNil(model.error)
    XCTAssertEqual(model.text, "Imported document")
    XCTAssertEqual(model.openIDs, [try XCTUnwrap(model.selectedID)])
    XCTAssertTrue(model.lock())
    let recovered = try model.store.unlock(id: session.id, password: password)
    XCTAssertEqual(recovered.files.first?.data, Data("Imported document".utf8))
  }

}
