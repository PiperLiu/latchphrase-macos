import AppKit
import ContentTools
import VaultCore
import XCTest

@testable import Latchphrase

@MainActor final class PrivacyBoundaryTests: XCTestCase {
  private let password = "synthetic boundary passphrase"

  private func workspace(_ root: URL) throws -> WorkspaceModel {
    _ = NSApplication.shared
    let model = WorkspaceModel(rootURL: root)
    let session = try model.store.create(
      name: "Sample", password: password,
      files: [VaultFile(path: "notes.txt", data: Data("Original".utf8))], showsNameWhenLocked: false)
    model.install(session)
    model.shielded = false
    return model
  }

  func testFirstEventAtDeadlineCannotRenewSessionAndEditsSurvive() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try workspace(root)
    let project = try XCTUnwrap(model.session?.id)
    model.edited("confirmed draft")
    let justBefore = model.lastActivity.advanced(by: .seconds(299))
    XCTAssertTrue(model.acceptInput(at: justBefore))
    XCTAssertTrue(model.workspaceVisible)
    XCTAssertFalse(model.acceptInput(at: justBefore.advanced(by: .seconds(300))))
    XCTAssertNil(model.session)
    XCTAssertEqual(
      try model.store.unlock(id: project, password: password).files.first?.data, Data("confirmed draft".utf8))
  }

  func testIdleMonitorLocksWithoutAnotherEventAndQueuesDuringWork() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try workspace(root)
    model.busy = true
    model.lastActivity = .now.advanced(by: .seconds(-301))
    let timer = Task { await model.monitorIdleTime() }
    defer { timer.cancel() }
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !model.pendingSecurityLock && .now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertTrue(model.pendingSecurityLock)
    XCTAssertTrue(model.shielded)
    model.busy = false
    XCTAssertNil(model.session)
  }

  func testInactiveWorkspaceRevokesPanelsAndPreventsNewDeviceAndExportRequests() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try workspace(root)
    let id = try XCTUnwrap(model.session?.id)
    let former = model.securityGeneration
    XCTAssertNotNil(model.beginExport(expectedProjectID: id, generation: former))
    model.shielded = true
    XCTAssertFalse(model.mayFinishExport(projectID: id, generation: former))
    model.busy = false
    XCTAssertNil(model.beginExport(expectedProjectID: id, generation: model.securityGeneration))
    model.setHosts(["example.com"])
    XCTAssertTrue(model.session?.allowedHosts.isEmpty == true)
    model.becameActive()
    XCTAssertNil(model.beginExport(expectedProjectID: id, generation: former))
    XCTAssertNotNil(model.beginExport(expectedProjectID: id, generation: model.securityGeneration))
    model.busy = false
    XCTAssertTrue(model.lock())
  }

  func testShieldImmediatelyDetachesAllNativeBuffersAndRejectsLateUpdates() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try workspace(root)
    let file = try XCTUnwrap(model.file)
    let sources = [
      SourceEditor(
        text: model.text, path: file.path, onChange: { model.edited($0) },
        onSelection: { _ in }, tools: model.editor, fileID: file.id, workspace: model),
      SourceEditor(
        text: "frozen review", path: "", readOnly: true,
        onChange: { _ in }, onSelection: { _ in }),
      SourceEditor(
        text: "private filter", path: "", onChange: { _ in }, onSelection: { _ in },
        field: .init(label: "Filter", focus: 0, submit: { _ in }, close: {})),
    ]
    let pairs = sources.map { source in
      let coordinator = source.makeCoordinator()
      return (source.makeScrollView(coordinator: coordinator, buffers: model.protectedBuffers), coordinator)
    }
    defer {
      for (scroll, coordinator) in pairs { SourceEditor.dismantleNSView(scroll, coordinator: coordinator) }
    }
    let view = try XCTUnwrap(pairs[0].0.documentView as? PrivateTextView)
    model.editor.view = view
    view.insertText(" edit", replacementRange: NSRange(location: 8, length: 0))
    XCTAssertEqual(model.text, "Original edit")
    view.selectAll(nil)
    XCTAssertTrue(view.undoManager?.canUndo == true)
    model.shielded = true
    model.becameActive()
    for (index, pair) in pairs.enumerated() {
      let (scroll, coordinator) = pair
      let native = try XCTUnwrap(scroll.documentView as? PrivateTextView)
      coordinator.update(sources[index], in: scroll)
      native.insertText("late event", replacementRange: NSRange(location: 0, length: 0))
      XCTAssertTrue(native.string.isEmpty)
      XCTAssertNil(native.delegate)
      XCTAssertNil(native.editMenu())
      XCTAssertFalse(native.undoManager?.canUndo ?? true)
      XCTAssertTrue(coordinator.lastPublishedText.isEmpty)
      XCTAssertTrue(coordinator.parent.text.isEmpty)
    }
    XCTAssertEqual(model.text, "Original edit")
    XCTAssertTrue(model.lock())
  }

  func testOldDraftAndReviewCannotPublishAfterReturningToTheSameProject() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let board = NSPasteboard(name: .init("OldDraft.\(UUID())"))
    defer { try? FileManager.default.removeItem(at: root); board.clearContents() }
    let model = try workspace(root)
    let clipboard = ClipboardController(board: board)
    let id = try XCTUnwrap(model.selectedID)
    model.prepareCopy("example", from: id)
    let draft = try XCTUnwrap(model.copyDraft)
    let message = try ChatEnvelope.seal(draft.text, compact: true)
    model.shielded = true
    model.becameActive()
    model.prepareCopy("example", from: id)
    let revision = board.changeCount
    XCTAssertFalse(model.copyEnvelope(message, from: .draft(draft.id), using: clipboard))
    XCTAssertNil(model.transfer)
    model.copyDraft = nil
    model.addSelection(wholeFile: true)
    model.beginPromptReview()
    let review = try XCTUnwrap(model.promptReview)
    model.promptReview = nil
    model.beginPromptReview()
    XCTAssertFalse(model.copyEnvelope(message, from: .review(review.id), using: clipboard))
    XCTAssertEqual(board.changeCount, revision)
    let current = try XCTUnwrap(model.promptReview)
    XCTAssertTrue(model.copyEnvelope(message, from: .review(current.id), using: clipboard))
    clipboard.clearOwned()
    XCTAssertTrue(model.lock())
  }

  func testRestrictedNativeSelectionAndPrivateDeletion() throws {
    _ = NSApplication.shared
    let board = NSPasteboard(name: .init("Boundaries.\(UUID())"))
    defer { board.clearContents() }
    let view = PrivateTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 150))
    view.isRichText = false
    view.isEditable = true
    view.allowsUndo = true
    view.string = "first line\n中文"
    view.selectAll(nil)
    let count = board.changeCount
    XCTAssertTrue(view.writablePasteboardTypes.isEmpty)
    XCTAssertFalse(view.writeSelection(to: board, type: .string))
    XCTAssertFalse(view.writeSelection(to: board, types: [.string]))
    XCTAssertEqual(board.changeCount, count)
    view.setSelectedRange(NSRange(location: 5, length: 0))
    view.deleteToEndOfParagraph(nil)
    XCTAssertEqual(view.string, "first\n中文")
    view.yank(nil)
    XCTAssertEqual(view.string, "first\n中文")
    view.undoManager?.undo()
    XCTAssertEqual(view.string, "first line\n中文")
    view.isEditable = false
    view.selectAll(nil)
    view.deleteWordBackward(nil)
    XCTAssertEqual(view.string, "first line\n中文")
  }
}
