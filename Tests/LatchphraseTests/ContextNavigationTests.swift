import AppKit
import Foundation
import VaultCore
import XCTest

@testable import Latchphrase

@MainActor final class ContextNavigationTests: XCTestCase {
  private let password = "synthetic context menu fixture"

  private func makeWorkspace(_ root: URL) throws -> WorkspaceModel {
    _ = NSApplication.shared
    let model = WorkspaceModel(rootURL: root)
    model.install(
      try model.store.create(
        name: "Sample", password: password,
        files: [
          VaultFile(path: "a/one.md", data: Data("first\r\n🌱 sample text".utf8)),
          VaultFile(path: "a/sub/two.txt", data: Data("sample".utf8)),
          VaultFile(path: "ab/one.md", data: Data("another sample".utf8)),
        ], directories: ["empty"]))
    model.shielded = false
    return model
  }

  func testJumpUsesBothColonFormsAndOneBasedColumns() async throws {
    for raw in [":12", "：１２", " :12:1 ", "：12：１"] {
      let q = JumpQuery(raw)
      XCTAssertEqual(q.path, ""); XCTAssertEqual(q.line, 12); XCTAssertEqual(q.column, 1)
      XCTAssertTrue(q.valid)
    }
    let path = JumpQuery("notes/草稿.md： 17：5")
    XCTAssertEqual(path.path, "notes/草稿.md")
    XCTAssertEqual(path.line, 17)
    XCTAssertEqual(path.column, 5)
    XCTAssertEqual(JumpQuery("17:5", lineOnly: true), JumpQuery(":17:5"))
    XCTAssertEqual(JumpQuery("：１７：５", lineOnly: true), JumpQuery(":17:5"))
    XCTAssertEqual(JumpQuery("a:42", exactPath: true).path, "a:42")
    for value in [":", ":0", ":-3", ":1:0", ":1:", ":1:2:3", "notes.md:0", ":9999999999999999999999"] {
      XCTAssertFalse(JumpQuery(value).valid)
    }
    let text = "one\r\n🌿e\u{301}中\n"
    let file = VaultFile(path: "sample.txt", data: Data(text.utf8))
    let target = try await JumpQuery.location(line: 2, column: 3, file: file, draft: nil)
    XCTAssertEqual(target?.range.location, (text as NSString).range(of: "中").location)
    let outside = try await JumpQuery.location(line: 2, column: 5, file: file, draft: nil)
    XCTAssertNil(outside)
    let blank = try await JumpQuery.location(line: 3, column: 1, file: file, draft: nil)
    XCTAssertEqual(blank?.range.location, text.utf16.count)
  }

  func testExactRelativePathOutranksRecentlyOpenedSuffix() async throws {
    let exact = VaultFile(path: "notes/a:42", data: Data())
    let suffix = VaultFile(path: "old/notes/a:42", data: Data())
    let files = [suffix, exact].map(QuickFile.init)
    let result = try await QuickFile.ranked(files, query: exact.path, recent: [suffix.id])
    XCTAssertEqual(result.first?.id, exact.id)
  }

  func testColumnInVeryLongLineCanCrossAPage() async throws {
    let text = "a\n" + String(repeating: "x", count: 2_000_001) + "🌱"
    let file = VaultFile(path: "long.txt", data: Data(text.utf8))
    let target = try await JumpQuery.location(line: 2, column: TextPages.stride + 3, file: file, draft: nil)
    XCTAssertEqual(target?.page, 1)
    XCTAssertEqual(target?.range.location, 4)
    let draft = try await JumpQuery.location(line: 2, column: 2, file: file, draft: "x\n🌱草")
    XCTAssertEqual(draft?.range.location, 4)
  }

  func testBreadcrumbChildrenAndScopedSearchFollowRenameAndClearOnShield() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try makeWorkspace(root)
    let trail = BreadcrumbTarget.trail(for: "a/sub/two.txt")
    XCTAssertEqual(trail.map(\.folder), ["", "a", "a/sub"])
    XCTAssertEqual(trail.map(\.highlighted), ["a", "a/sub", "a/sub/two.txt"])
    XCTAssertEqual(model.index.children["a"]?.map(\.id), ["a/sub", "a/one.md"])
    XCTAssertEqual(model.index.children["empty"]?.count, 0)
    model.revealInTree("")
    XCTAssertNil(model.navigatorPath)
    model.projectSearch.scope(model, to: "a", query: "sample")
    try await waitForSearch(model)
    XCTAssertEqual(model.projectSearch.result.groups.map(\.path), ["a/one.md", "a/sub/two.txt"])
    let moved = await model.performFileOperation(.relocate("a", "new"))
    XCTAssertTrue(moved)
    try await waitForSearch(model)
    XCTAssertEqual(model.projectSearch.folder, "new")
    XCTAssertEqual(model.projectSearch.result.groups.map(\.path), ["new/one.md", "new/sub/two.txt"])
    XCTAssertNil(model.index.children["a"])
    model.shielded = true
    XCTAssertNil(model.projectSearch.folder)
    XCTAssertTrue(model.projectSearch.result.groups.isEmpty)
    XCTAssertTrue(model.lock())
  }

  func testDuplicateIncludesLatestDraftAndCollisionNeverOverwrites() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try makeWorkspace(root)
    let project = try XCTUnwrap(model.session?.id)
    let original = try XCTUnwrap(model.selectedID)
    model.edited("changed 🪴")
    let collision = await model.performFileOperation(.duplicate("a/one.md", "ab/one.md"))
    XCTAssertFalse(collision)
    XCTAssertTrue(model.dirty)
    XCTAssertEqual(model.selectedID, original)
    model.error = nil
    let duplicated = await model.performFileOperation(.duplicate("a/one.md", "a/copy.md"))
    XCTAssertTrue(duplicated)
    XCTAssertFalse(model.dirty)
    let copy = try XCTUnwrap(model.selectedID)
    XCTAssertNotEqual(copy, original)
    XCTAssertEqual(model.file?.path, "a/copy.md")
    XCTAssertEqual(model.text, "changed 🪴")
    XCTAssertTrue(model.lock())
    let saved = try model.store.unlock(id: project, password: password)
    XCTAssertEqual(try saved.read(id: copy), Data("changed 🪴".utf8))
    XCTAssertEqual(try saved.read(id: original), try saved.read(id: copy))
    XCTAssertEqual(saved.files.first(where: { $0.path == "ab/one.md" })?.data, Data("another sample".utf8))
  }

  func testTextMenuFollowsSelectionAndRejectsActionsAfterShielding() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try makeWorkspace(root)
    let file = try XCTUnwrap(model.file)
    let source = SourceEditor(
      text: model.text, path: file.path, onChange: { model.edited($0) },
      onSelection: { model.selectedRanges = $0 }, tools: model.editor, fileID: file.id, workspace: model,
      onEncrypt: { model.prepareCopy($0, from: file.id) })
    let coordinator = source.makeCoordinator()
    let scroll = source.makeScrollView(coordinator: coordinator)
    defer { SourceEditor.dismantleNSView(scroll, coordinator: coordinator) }
    let view = try XCTUnwrap(scroll.documentView as? PrivateTextView)
    model.editor.view = view
    let range = (model.text as NSString).range(of: "sample")
    view.setSelectedRange(range); view.prepareMenu(at: range.location + 2)
    XCTAssertEqual(view.selectedRange(), range)
    let menu = try XCTUnwrap(view.editMenu())
    func item(_ tag: PrivateTextView.MenuCommand) throws -> NSMenuItem {
      try XCTUnwrap(menu.item(withTag: tag.rawValue))
    }
    XCTAssertFalse(menu.items.contains { $0.title.contains("sample") })
    view.performMenuCommand(try item(.agent))
    let review = try XCTUnwrap(model.agentReview)
    XCTAssertEqual(review.initial, .selection)
    XCTAssertEqual(try review.build(.init(source: .selection, rename: false)).preview.text, "sample")
    XCTAssertFalse(model.agent.active)
    model.agentReview = nil
    view.performMenuCommand(try item(.search))
    XCTAssertEqual(model.projectSearch.query, "sample")
    view.performMenuCommand(try item(.prompt))
    XCTAssertEqual(model.promptSelections.first?.ranges, [2...2])
    view.performMenuCommand(try item(.encrypt))
    XCTAssertEqual(model.copyDraft?.text, "sample")
    model.copyDraft = nil
    view.prepareMenu(at: 0)
    XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 0))
    let caret = try XCTUnwrap(view.editMenu())
    XCTAssertNil(caret.item(withTag: PrivateTextView.MenuCommand.agent.rawValue))
    XCTAssertNil(caret.item(withTag: PrivateTextView.MenuCommand.encrypt.rawValue))
    XCTAssertEqual(caret.item(withTag: PrivateTextView.MenuCommand.copy.rawValue)?.isEnabled, false)
    view.isEditable = false
    view.setSelectedRange(range)
    let readMenu = try XCTUnwrap(view.editMenu())
    XCTAssertNil(readMenu.item(withTag: PrivateTextView.MenuCommand.cut.rawValue))
    XCTAssertNil(readMenu.item(withTag: PrivateTextView.MenuCommand.paste.rawValue))
    XCTAssertNotNil(readMenu.item(withTag: PrivateTextView.MenuCommand.encrypt.rawValue))
    model.shielded = true
    view.performMenuCommand(try item(.encrypt)); view.performMenuCommand(try item(.search))
    view.performMenuCommand(try item(.agent))
    XCTAssertNil(model.agentReview)
    XCTAssertNil(model.copyDraft); XCTAssertTrue(model.projectSearch.query.isEmpty)
    XCTAssertNil(view.editMenu())
    XCTAssertTrue(model.lock())
  }

  func testSecondaryClickOnTrailingGlyphAndBlankSpace() throws {
    _ = NSApplication.shared
    let source = SourceEditor(
      text: "Sample", path: "example.txt", showsLineNumbers: false, onChange: { _ in }, onSelection: { _ in })
    let coordinator = source.makeCoordinator()
    let scroll = source.makeScrollView(coordinator: coordinator)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 480, height: 240), styleMask: [.titled], backing: .buffered,
      defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = scroll
    defer { SourceEditor.dismantleNSView(scroll, coordinator: coordinator); window.close() }
    let view = try XCTUnwrap(scroll.documentView as? PrivateTextView)
    let layout = try XCTUnwrap(view.layoutManager)
    let container = try XCTUnwrap(view.textContainer)
    window.layoutIfNeeded()
    layout.ensureLayout(for: container)
    let last = layout.boundingRect(forGlyphRange: NSRange(location: 5, length: 1), in: container)
    func click(_ point: NSPoint) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: .rightMouseDown, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
          windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    }
    view.selectAll(nil)
    let end = NSPoint(
      x: view.textContainerOrigin.x + last.maxX - 0.8, y: view.textContainerOrigin.y + last.midY)
    XCTAssertNotNil(try view.menu(for: click(end)))
    XCTAssertEqual(view.selectedText(), "Sample")
    let blank = NSPoint(x: end.x, y: end.y + 95)
    XCTAssertNotNil(try scroll.menu(for: click(blank)))
    XCTAssertEqual(view.selectedRange().length, 0)
    XCTAssertNil(view.selectedText())
  }

  func testDirectExportUsesInactiveFileAndOmitsProjectContext() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = try makeWorkspace(root)
    let original = model.selectedID
    let file = try XCTUnwrap(model.files.first(where: { $0.path == "a/sub/two.txt" }))
    XCTAssertNotEqual(original, file.id)
    let snapshot = try XCTUnwrap(model.session).exportSnapshot(only: file.id)
    XCTAssertEqual(snapshot.files.map(\.path), ["two.txt"])
    XCTAssertEqual(snapshot.files.first?.data, file.data)
    XCTAssertTrue(snapshot.directories.isEmpty)
    XCTAssertTrue(snapshot.passwordHint.isEmpty)
    XCTAssertNotEqual(snapshot.name, model.session?.name)
    XCTAssertEqual(model.selectedID, original)
    XCTAssertTrue(model.lock())
  }

  func testExplicitPathCopyUsesClickedItemAndLocalClipboardPolicy() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let board = NSPasteboard(name: .init("SyntheticPathCopy.\(UUID())"))
    defer { try? FileManager.default.removeItem(at: root); board.clearContents() }
    let clipboard = ClipboardController(board: board)
    let model = try makeWorkspace(root)
    model.copyPath("a/sub/two.txt", to: clipboard)
    XCTAssertEqual(board.string(forType: .string), "a/sub/two.txt")
    XCTAssertEqual(clipboard.preparedOptions, [.currentHostOnly])
    model.copyPath("a/sub/two.txt", nameOnly: true, to: clipboard)
    XCTAssertEqual(board.string(forType: .string), "two.txt")
    XCTAssertEqual(model.file?.path, "a/one.md")
    model.shielded = true
    let revision = board.changeCount
    model.copyPath("a/one.md", to: clipboard)
    XCTAssertEqual(revision, board.changeCount)
    clipboard.clearOwned()
    XCTAssertTrue(model.lock())
  }

  private func waitForSearch(_ model: WorkspaceModel) async throws {
    let deadline = Date().addingTimeInterval(5)
    while model.projectSearch.searching, Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertFalse(model.projectSearch.searching)
  }
}
