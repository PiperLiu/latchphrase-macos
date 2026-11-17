import AppKit
import Foundation
import VaultCore
import XCTest

@testable import Latchphrase

final class ProjectFileOperationTests: XCTestCase {
  private let password = "synthetic tree operation password"

  @MainActor
  private func makeModel() throws -> (WorkspaceModel, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = WorkspaceModel(rootURL: root)
    model.install(
      try model.store.create(
        name: "Synthetic project", password: password,
        files: [VaultFile(path: "draft/note.txt", data: Data("original".utf8))], directories: ["archive"]))
    model.shielded = false
    return (model, root)
  }

  @MainActor
  func testRenameCommitsDirtyBufferAndPreservesTabsAndBasketIdentity() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let projectID = try XCTUnwrap(model.session?.id), fileID = try XCTUnwrap(model.selectedID)
    model.addSelection(wholeFile: true)
    model.edited("latest unsaved synthetic content")
    let renamed = await model.performFileOperation(.relocate("draft/note.txt", "draft/renamed.md"))
    XCTAssertTrue(renamed)
    XCTAssertFalse(model.dirty)
    XCTAssertEqual(model.selectedID, fileID)
    XCTAssertEqual(model.openIDs, [fileID])
    XCTAssertEqual(model.promptSelections.first?.fileID, fileID)
    XCTAssertEqual(model.promptSelections.first?.path, "draft/renamed.md")
    XCTAssertEqual(model.text, "latest unsaved synthetic content")
    let recovered = try model.store.unlock(id: projectID, password: password)
    XCTAssertEqual(recovered.files.first?.path, "draft/renamed.md")
    XCTAssertEqual(recovered.files.first?.data, Data(model.text.utf8))
    XCTAssertTrue(model.lock())
    XCTAssertNil(model.navigatorPath)
    XCTAssertTrue(model.expandedDirectories.isEmpty)
  }

  @MainActor
  func testFailedMutationSaveRetainsDirtyTextAndOriginalTreeUntilRetry() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try XCTUnwrap(model.session?.id)
    let url = model.store.projectURL(id: id), backup = root.appendingPathComponent("backup")
    try FileManager.default.moveItem(at: url, to: backup)
    try FileManager.default.createSymbolicLink(at: url, withDestinationURL: backup)
    model.edited("edits survive a failed move")
    let failed = await model.performFileOperation(.relocate("draft/note.txt", "archive/note.txt"))
    XCTAssertFalse(failed)
    XCTAssertEqual(model.files.first?.path, "draft/note.txt")
    XCTAssertEqual(model.text, "edits survive a failed move")
    XCTAssertTrue(model.dirty)
    XCTAssertFalse(model.busy)
    XCTAssertNotNil(model.error)
    try FileManager.default.removeItem(at: url)
    try FileManager.default.moveItem(at: backup, to: url)
    let retried = await model.performFileOperation(.relocate("draft/note.txt", "archive/note.txt"))
    XCTAssertTrue(retried)
    let recovered = try model.store.unlock(id: id, password: password)
    XCTAssertEqual(recovered.files.first?.path, "archive/note.txt")
    XCTAssertEqual(recovered.files.first?.data, Data("edits survive a failed move".utf8))
    XCTAssertTrue(recovered.allDirectories.contains("draft"))
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testDragCapabilitiesRejectWrongTokensReplayAndSecurityTransitions() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try XCTUnwrap(model.session?.id)
    let token = try XCTUnwrap(model.beginProjectDrag(path: "draft/note.txt"))
    let wrong = await model.finishProjectDrag(token: UUID(), into: "archive")
    XCTAssertFalse(wrong)
    let moved = await model.finishProjectDrag(token: token, into: "archive")
    XCTAssertTrue(moved)
    let replayed = await model.finishProjectDrag(token: token, into: "")
    XCTAssertFalse(replayed)
    let stale = try XCTUnwrap(model.beginProjectDrag(path: "archive/note.txt"))
    model.shielded = true
    model.shielded = false
    let shieldReplay = await model.finishProjectDrag(token: stale, into: "")
    XCTAssertFalse(shieldReplay)
    let beforeLock = try XCTUnwrap(model.beginProjectDrag(path: "archive/note.txt"))
    XCTAssertTrue(model.lock())
    model.install(try model.store.unlock(id: id, password: password)); model.shielded = false
    let lockReplay = await model.finishProjectDrag(token: beforeLock, into: "")
    XCTAssertFalse(lockReplay)
    model.busy = true
    XCTAssertNil(model.beginProjectDrag(path: "archive/note.txt"))
    let busyMutation = await model.performFileOperation(.newFolder("blocked"))
    XCTAssertFalse(busyMutation)
    model.busy = false
    model.addSelection(wholeFile: true); model.beginPromptReview()
    let reviewMutation = await model.performFileOperation(.newFolder("blocked"))
    XCTAssertFalse(reviewMutation)
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testEmptyFoldersAppearAndNewFilesUseSelectedParent() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let createdFolder = await model.performFileOperation(.newFolder("draft/empty"))
    XCTAssertTrue(createdFolder)
    XCTAssertEqual(model.creationFolder, "draft/empty")
    let tree = FileNode.build(model.files, directories: model.directories, textIDs: [])
    XCTAssertTrue(tree.contains { $0.id == "draft" && $0.children.contains { $0.id == "draft/empty" } })
    let createdFile = await model.performFileOperation(.newFile("draft/empty/new.md"))
    XCTAssertTrue(createdFile)
    XCTAssertEqual(model.file?.path, "draft/empty/new.md")
    XCTAssertTrue(model.text.isEmpty)
    XCTAssertTrue(model.expandedDirectories.contains("draft/empty"))
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testDragPasteboardContainsOnlyOpaqueCapability() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let item = ProjectDrag.item(token: UUID())
    XCTAssertEqual(item.types, [ProjectDrag.type])
    let payload = try XCTUnwrap(item.data(forType: ProjectDrag.type))
    XCTAssertEqual(payload.count, 36)
    XCTAssertNotNil(UUID(uuidString: String(decoding: payload, as: UTF8.self)))
    XCTAssertFalse(String(decoding: payload, as: UTF8.self).contains("note.txt"))
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testNativeDropRequiresLiveSourceObjectAndIdenticalWorkspace() throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = ProjectDragView(), target = ProjectDragView(), impostor = ProjectDragView()
    source.model = model; source.path = "draft/note.txt"
    target.model = model; target.destination = "archive"
    impostor.model = model
    let item = try XCTUnwrap(source.prepareDragItem())
    let data = try XCTUnwrap(item.data(forType: ProjectDrag.type))
    let token = try XCTUnwrap(target.acceptedToken(source: source, data: data))
    XCTAssertNil(target.acceptedToken(source: nil, data: data))
    XCTAssertNil(target.acceptedToken(source: NSObject(), data: data))
    XCTAssertNil(target.acceptedToken(source: impostor, data: data))
    XCTAssertNil(target.acceptedToken(source: source, data: Data(UUID().uuidString.utf8)))
    target.model = nil
    XCTAssertNil(target.acceptedToken(source: source, data: data))
    target.model = model
    XCTAssertNotNil(model.takeProjectDrop(token: token, into: "archive"))
    XCTAssertNil(target.acceptedToken(source: source, data: data))
    let cancelled = try XCTUnwrap(source.prepareDragItem()).data(forType: ProjectDrag.type)
    source.endDrag()
    XCTAssertNil(target.acceptedToken(source: source, data: cancelled))
    XCTAssertNil(model.dragTicket)
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testPropertiesCommitDirtyTextAndRefreshLibraryWithoutChangingNavigation() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try XCTUnwrap(model.session?.id), fileID = try XCTUnwrap(model.selectedID)
    model.addSelection(wholeFile: true)
    let path = model.navigatorPath
    model.edited("current buffer survives settings")
    let saved = await model.performFileOperation(
      .properties(name: "Updated title", showsName: false, hint: "memory cue"))
    XCTAssertTrue(saved); XCTAssertFalse(model.dirty)
    XCTAssertEqual(model.selectedID, fileID); XCTAssertEqual(model.openIDs, [fileID])
    XCTAssertEqual(model.navigatorPath, path); XCTAssertEqual(model.promptSelections.first?.fileID, fileID)
    XCTAssertNil(model.projects.first?.displayName);
    XCTAssertEqual(model.projects.first?.passwordHint, "memory cue")
    let recovered = try model.store.unlock(id: id, password: password)
    XCTAssertEqual(recovered.name, "Updated title"); XCTAssertFalse(recovered.showsNameWhenLocked)
    XCTAssertEqual(recovered.passwordHint, "memory cue")
    XCTAssertEqual(recovered.files.first?.data, Data(model.text.utf8))
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testFailedSettingsSavePreservesOriginalPropertiesAndDirtyBufferUntilRetry() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try XCTUnwrap(model.session?.id)
    let url = model.store.projectURL(id: id), backup = root.appendingPathComponent("backup")
    let original = try Data(contentsOf: url)
    try FileManager.default.moveItem(at: url, to: backup)
    try FileManager.default.createSymbolicLink(at: url, withDestinationURL: backup)
    model.edited("draft retained after settings failure")
    let operation = ProjectFileOperation.properties(name: "New name", showsName: false, hint: "new cue")
    let failed = await model.performFileOperation(operation)
    XCTAssertFalse(failed); XCTAssertTrue(model.dirty); XCTAssertFalse(model.busy)
    XCTAssertEqual(model.session?.name, "Synthetic project")
    XCTAssertEqual(model.session?.passwordHint, "")
    XCTAssertEqual(model.text, "draft retained after settings failure")
    XCTAssertEqual(try Data(contentsOf: backup), original)
    try FileManager.default.removeItem(at: url)
    try FileManager.default.moveItem(at: backup, to: url)
    model.error = nil
    let retried = await model.performFileOperation(operation)
    XCTAssertTrue(retried)
    XCTAssertEqual(try model.store.unlock(id: id, password: password).passwordHint, "new cue")
    XCTAssertTrue(model.lock())
  }

  @MainActor
  func testSettingsCannotMutateInvalidOrLockedOrReviewedWorkspace() async throws {
    let (model, root) = try makeModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try XCTUnwrap(model.session?.id)
    let original = try Data(contentsOf: model.store.projectURL(id: id))
    let invalid = await model.performFileOperation(.properties(name: "", showsName: true, hint: ""))
    XCTAssertFalse(invalid)
    let action = ProjectFileOperation.properties(name: "Changed", showsName: true, hint: "cue")
    model.busy = true
    let busy = await model.performFileOperation(action); XCTAssertFalse(busy)
    model.busy = false
    model.addSelection(wholeFile: true); model.beginPromptReview()
    let reviewed = await model.performFileOperation(action); XCTAssertFalse(reviewed)
    XCTAssertTrue(model.lock())
    let locked = await model.performFileOperation(action); XCTAssertFalse(locked)
    XCTAssertEqual(try Data(contentsOf: model.store.projectURL(id: id)), original)
  }

  func testLargeTreeGroupsFilesAndEmptyFoldersWithoutLosingNodes() {
    let files = (0..<10_000).map { VaultFile(path: "group-\($0 % 100)/file-\($0).txt", data: Data()) }
    let tree = FileNode.build(files, directories: ["empty/child"], textIDs: [])
    XCTAssertEqual(tree.count, 101)
    XCTAssertEqual(tree.flatMap(\.children).filter { $0.fileID != nil }.count, 10_000)
    XCTAssertEqual(tree.first(where: { $0.id == "empty" })?.children.first?.id, "empty/child")
  }
}
