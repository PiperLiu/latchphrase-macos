import AppKit
import ContentTools
import VaultCore
import XCTest

@testable import Latchphrase

@MainActor
final class WorkbenchTests: XCTestCase {
  private let password = "synthetic notebook fixture"
  private func notebook(_ root: URL) throws -> WorkspaceModel {
    let model = WorkspaceModel(rootURL: root)
    model.install(
      try model.store.create(
        name: "Synthetic notebook", password: password,
        files: [
          VaultFile(path: "a/one.md", data: Data("first".utf8)),
          VaultFile(path: "two.txt", data: Data("second".utf8)),
        ], directories: ["empty"], showsNameWhenLocked: false, passwordHint: "fixture"))
    model.shielded = false
    return model
  }

  private func waitUntil(_ finished: () -> Bool) async throws {
    let end = Date().addingTimeInterval(10)
    while !finished() && Date() < end { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertTrue(finished())
  }

  func testDebounceThenEditDuringWriteAndCloseCommitsLatestVersion() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try notebook(root)
    let id = try XCTUnwrap(model.session?.id)
    let first = try XCTUnwrap(model.selectedID)
    let second = model.files[1].id
    model.edited("autosave only")
    try await waitUntil { !model.dirty }
    XCTAssertEqual(
      try model.store.unlock(id: id, password: password).read(id: first), Data("autosave only".utf8))
    model.select(second); model.select(first)
    model.edited("older"); model.scheduleSave(immediately: true)
    await Task.yield()
    model.edited("newest 🗝️\r\n你好")
    model.closeTab(first)
    XCTAssertEqual(model.selectedID, second)
    XCTAssertEqual(model.navigatorPath, "two.txt")
    XCTAssertEqual(model.openIDs, [second])
    XCTAssertEqual(model.text, "second")
    model.closeTab(second)
    XCTAssertNil(model.selectedID)
    model.select(first)
    XCTAssertEqual(model.text, "newest 🗝️\r\n你好")
    XCTAssertTrue(model.lock())
    try await Task.sleep(for: .milliseconds(30))
    XCTAssertNil(model.session)
    XCTAssertEqual(
      try model.store.unlock(id: id, password: password).read(id: first), Data("newest 🗝️\r\n你好".utf8))
  }

  func testFailedAutosaveAndCloseKeepTabThenRetryWithoutLosingEdits() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try notebook(root)
    let id = try XCTUnwrap(model.session?.id), first = try XCTUnwrap(model.selectedID)
    let url = model.store.projectURL(id: id), backup = root.appendingPathComponent("backup")
    try FileManager.default.moveItem(at: url, to: backup)
    try FileManager.default.createSymbolicLink(at: url, withDestinationURL: backup)
    model.edited("retry buffer"); model.scheduleSave(immediately: true)
    try await waitUntil { model.saveFailure != nil }
    model.closeTab(first)
    XCTAssertEqual(model.selectedID, first)
    XCTAssertEqual(model.openIDs, [first])
    XCTAssertEqual(model.text, "retry buffer")
    XCTAssertTrue(model.dirty)
    try FileManager.default.removeItem(at: url)
    try FileManager.default.moveItem(at: backup, to: url)
    model.scheduleSave(immediately: true)
    try await waitUntil { !model.dirty }
    XCTAssertNil(model.saveFailure)
    XCTAssertTrue(model.lock())
    XCTAssertEqual(
      try model.store.unlock(id: id, password: password).read(id: first), Data("retry buffer".utf8))
  }

  func testImportIsAtomicWithDuplicateAndCanRetryInsideAnotherFolder() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try notebook(root)
    let id = try XCTUnwrap(model.session?.id)
    let source = root.appendingPathComponent("two.txt"), other = root.appendingPathComponent("other.txt")
    try Data("different".utf8).write(to: source)
    try Data("note".utf8).write(to: other)
    model.edited("keep these edits")
    model.addFiles([other, source])
    try await waitUntil { !model.busy }
    XCTAssertNotNil(model.error); XCTAssertEqual(model.files.count, 2)
    XCTAssertEqual(try model.store.unlock(id: id, password: password).files.count, 2)
    model.error = nil
    model.addFiles([other, source], into: "empty/new")
    try await waitUntil { !model.busy }
    XCTAssertNil(model.error); XCTAssertEqual(model.files.count, 4)
    XCTAssertEqual(model.text, "keep these edits")
    XCTAssertTrue(model.expandedDirectories.contains("empty/new"))
    let saved = try model.store.unlock(id: id, password: password)
    XCTAssertEqual(saved.files.first { $0.path == "empty/new/two.txt" }?.data, try Data(contentsOf: source))
    XCTAssertThrowsError(
      try ImportPlan.add([ImportedFile(path: "x", data: Data())], into: "../escape", to: saved))
    XCTAssertThrowsError(try ImportPlan.add([], into: "", to: saved))
    XCTAssertTrue(model.lock())
  }

  func testPackageRoutingFailedImportAndSingleFileRoundTrip() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try notebook(root)
    let file = try XCTUnwrap(model.selectedID)
    let old = try XCTUnwrap(model.session?.id)
    let package = root.appendingPathComponent("copy.LATCHPKG")
    let other = root.appendingPathComponent("a.txt")
    XCTAssertEqual(try ImportPlan.package(in: [package]), package)
    XCTAssertNil(try ImportPlan.package(in: [other]))
    XCTAssertThrowsError(try ImportPlan.package(in: [other, package]))
    XCTAssertThrowsError(try ImportPlan.package(in: [package, other]))
    XCTAssertThrowsError(try ImportPlan.package(in: [package, package]))
    model.edited("selected only")
    let snapshot = try XCTUnwrap(
      model.beginExport(expectedProjectID: old, generation: model.securityGeneration))
    let single = try snapshot.exportSnapshot(only: file)
    XCTAssertThrowsError(try snapshot.exportSnapshot(only: UUID()))
    let exportPassword = "fresh export fixture password"
    try VaultStore.writePackage(
      data: model.store.exportPackage(single, password: exportPassword), to: package)
    model.busy = false
    model.importPackage(url: package, password: "invalid", localPassword: "")
    try await waitUntil { !model.busy }
    XCTAssertEqual(model.session?.id, old)
    XCTAssertEqual(model.text, "selected only"); XCTAssertNotNil(model.error)
    model.error = nil
    model.importPackage(
      url: package, password: exportPassword, localPassword: password, showsNameWhenLocked: false)
    try await waitUntil { !model.busy }
    XCTAssertNil(model.error)
    XCTAssertNotEqual(model.session?.id, old)
    XCTAssertEqual(model.files.map(\.path), ["one.md"])
    XCTAssertEqual(model.text, "selected only")
    XCTAssertTrue(model.directories.isEmpty)
    XCTAssertEqual(model.session?.passwordHint, "")
    XCTAssertNotEqual(model.session?.name, "Synthetic notebook")
    XCTAssertEqual(try model.store.unlock(id: old, password: password).files.count, 2)
    XCTAssertTrue(model.lock())
  }

  func testByteExactEditsAndLargeTextPagination() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try notebook(root)
    model.edited("é"); XCTAssertTrue(model.save())
    model.edited("e\u{301}"); XCTAssertTrue(model.dirty); XCTAssertTrue(model.save())
    XCTAssertEqual(model.file?.data, Data("e\u{301}".utf8))
    model.edited(String(repeating: "x", count: WorkspaceModel.editorLimit + 1))
    XCTAssertFalse(model.dirty); XCTAssertTrue(model.textIsEditable)
    XCTAssertEqual(model.file?.data, Data("e\u{301}".utf8))
    let text = String(repeating: String(repeating: "a", count: 65535) + "🐥\r\n", count: 34)
    let pages = TextPages(data: Data(text.utf8))
    XCTAssertEqual(Data((0..<pages.count).map { pages.text($0) }.joined().utf8), Data(text.utf8))
    XCTAssertTrue(model.lock())
  }

  func testReturningAfterTimeoutLocksBeforeRevealingContent() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try notebook(root)
    model.shielded = true
    model.lastActivity = .now.advanced(by: .seconds(-301))
    model.becameActive()
    XCTAssertNil(model.session)
    XCTAssertFalse(model.workspaceVisible)
    XCTAssertTrue(model.editor.positions.isEmpty)
  }
}
