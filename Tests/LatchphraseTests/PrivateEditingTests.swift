import AppKit
import ContentTools
import VaultCore
import XCTest

@testable import Latchphrase

@MainActor final class PrivateEditingTests: XCTestCase {
  private func withEditor(
    _ text: String, body: (PrivateTextView, EditorTools, SourceEditor.Coordinator) throws -> Void
  ) throws {
    _ = NSApplication.shared
    let tools = EditorTools()
    let source = SourceEditor(
      text: text, path: "draft.txt", onChange: { _ in }, onSelection: { _ in }, tools: tools)
    let coordinator = source.makeCoordinator()
    let scroll = source.makeScrollView(coordinator: coordinator)
    let view = try XCTUnwrap(scroll.documentView as? PrivateTextView)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 570, height: 370), styleMask: [.titled], backing: .buffered,
      defer: false)
    window.isReleasedWhenClosed = false; window.contentView = scroll; window.makeFirstResponder(view)
    tools.view = view
    defer { SourceEditor.dismantleNSView(scroll, coordinator: coordinator); window.close() }
    try body(view, tools, coordinator)
  }

  func testPrivateFindWrapsAndBulkReplaceIsOneUndo() throws {
    let find = NSPasteboard(name: .find), revision = find.changeCount
    try withEditor("Lime\n青柠 lime LIme") { view, tools, coordinator in
      tools.showFind(replace: true)
      tools.query = "lime"
      XCTAssertEqual(tools.matches.count, 3)
      XCTAssertEqual(view.selectedText(), "Lime")
      tools.advance(backward: true)
      XCTAssertEqual(view.selectedText(), "LIme")
      tools.advance()
      XCTAssertEqual(view.selectedText(), "Lime")
      tools.matchCase = true
      XCTAssertEqual(tools.matches.count, 1)
      tools.replacement = "🍋"
      tools.replace(all: false)
      XCTAssertEqual(view.string, "Lime\n青柠 🍋 LIme")
      tools.matchCase = false
      tools.replace(all: true)
      XCTAssertEqual(view.string, "🍋\n青柠 🍋 🍋")
      XCTAssertEqual(coordinator.lastPublishedText, view.string)
      view.undoManager?.undo()
      XCTAssertEqual(view.string, "Lime\n青柠 🍋 LIme")
      tools.reset()
      XCTAssertTrue(tools.query.isEmpty); XCTAssertTrue(tools.replacement.isEmpty)
      XCTAssertTrue(tools.matches.isEmpty)
    }
    XCTAssertEqual(find.changeCount, revision)
  }

  func testOverBudgetEditAndReplacementPreserveNativeBuffer() throws {
    try withEditor("12ab") { view, tools, coordinator in
      view.byteLimit = 5; var refused = false
      view.onLimit = { refused = true }
      view.insertText("你好", replacementRange: NSRange(location: 0, length: 2))
      XCTAssertTrue(refused); XCTAssertEqual(view.string, "12ab")
      XCTAssertEqual(coordinator.lastPublishedText, "12ab")
      view.insertText("你", replacementRange: NSRange(location: 0, length: 2))
      XCTAssertEqual(view.string, "你ab")
      tools.showFind(replace: true); tools.query = "b"; tools.replacement = "long"
      tools.replace(all: true)
      XCTAssertEqual(view.string, "你ab"); XCTAssertNotNil(tools.feedback)
    }
  }

  func testLineReferencesAgreeWithPromptAndExactSelectionOmitsSurroundings() throws {
    let text = "before\r\n秘密 🐥 here\rnext\u{2028}after\n"
    XCTAssertEqual(TextLines.count(text), 5)
    try withEditor(text) { view, _, coordinator in
      var lines: [ClosedRange<Int>] = []
      coordinator.parent.onSelection = { lines = $0 }
      var exact = ""
      view.onEncrypt = { exact = $0 }
      view.setSelectedRange((text as NSString).range(of: "🐥"))
      view.encryptSelection()
      XCTAssertEqual(exact, "🐥")
      XCTAssertEqual(lines, [2...2])
      let prompt = try PromptComposer.compose(
        selections: [PromptSelection(path: "n.txt", content: text, ranges: lines)], allPaths: [])
      XCTAssertTrue(prompt.contains("秘密 🐥 here"))
      XCTAssertFalse(prompt.contains("next")); XCTAssertFalse(prompt.contains("before"))
      view.setSelectedRange(NSRange(location: 0, length: 0)); XCTAssertNil(view.selectedText())
    }
  }

  func testKeyCanBeCopiedAfterSwitchButCannotBeRecoveredAfterLock() throws {
    let board = NSPasteboard(name: .init("Workbench.\(UUID())"))
    let clipboard = ClipboardController(board: board)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { board.clearContents(); try? FileManager.default.removeItem(at: root) }
    let model = WorkspaceModel(rootURL: root)
    model.install(
      try model.store.create(
        name: "Fixture", password: "dummy clipboard fixture", files: [VaultFile(path: "a.txt", data: Data())])
    )
    model.shielded = false
    let id = try XCTUnwrap(model.selectedID)
    model.prepareCopy("just this", from: id)
    XCTAssertEqual(model.copyDraft?.text, "just this")
    model.copyDraft = nil
    board.clearContents()
    XCTAssertTrue(board.setString("just this", forType: .string))
    model.prepareClipboardCopy(using: clipboard)
    XCTAssertTrue(try XCTUnwrap(model.copyDraft).clipboardSource)
    let message = try ChatEnvelope.seal(XCTUnwrap(model.copyDraft).text, compact: true)
    let draft = try XCTUnwrap(model.copyDraft)
    XCTAssertTrue(model.copyEnvelope(message, from: .draft(draft.id), using: clipboard))
    let pair = try XCTUnwrap(model.transfer)
    let issued = try XCTUnwrap(board.string(forType: .string))
    XCTAssertFalse(issued.contains(message.secret)); XCTAssertFalse(issued.contains("just this"))
    model.copyDraft = nil
    model.decrypting = true
    try model.readEncryptedMessage(using: clipboard)
    XCTAssertEqual(model.incomingPayload, message.payload)
    model.shielded = true
    XCTAssertNil(model.copyDraft); XCTAssertFalse(model.copyPart(of: pair.id, key: true, using: clipboard))
    model.becameActive()
    XCTAssertTrue(model.copyPart(of: pair.id, key: true, using: clipboard))
    let key = try XCTUnwrap(board.string(forType: .string))
    XCTAssertFalse(model.decrypting)
    XCTAssertEqual(try ChatEnvelope.open(payload: XCTUnwrap(model.incomingPayload), secret: key), "just this")
    XCTAssertTrue(model.copyPart(of: pair.id, key: false, using: clipboard));
    XCTAssertEqual(board.string(forType: .string), issued)
    XCTAssertTrue(model.lock())
    XCTAssertNil(model.incomingPayload); XCTAssertNil(model.transfer);
    XCTAssertFalse(model.copyPart(of: pair.id, key: true, using: clipboard))
  }

  func testHideForgetsPrivateFindAndKeepsOnlyPositionUntilLock() throws {
    try withEditor("first line\nsecond line") { view, tools, _ in
      let id = UUID()
      tools.showFind(replace: true)
      tools.query = "second"
      tools.replacement = "draft"
      let selected = view.selectedRange()
      tools.hide(fileID: id)
      XCTAssertTrue(tools.query.isEmpty && tools.replacement.isEmpty && tools.matches.isEmpty)
      XCTAssertNil(tools.view)
      XCTAssertEqual(tools.positions[id]?.range, selected)
      tools.reset()
      XCTAssertTrue(tools.positions.isEmpty)
    }
  }

  func testDisplayChangesPreserveTextAndUndo() throws {
    try withEditor("one") { view, _, coordinator in
      let scroll = try XCTUnwrap(view.enclosingScrollView)
      view.insertText(" two", replacementRange: NSRange(location: 3, length: 0))
      var config = coordinator.parent
      config.text = view.string
      config.wraps = false
      config.readOnly = true
      config.showsLineNumbers = false
      config.fontSize = 20
      coordinator.update(config, in: scroll)
      XCTAssertTrue(scroll.hasHorizontalScroller)
      XCTAssertFalse(view.isEditable)
      XCTAssertEqual(view.string, "one two")
      config.readOnly = false; config.wraps = true; config.showsLineNumbers = true
      coordinator.update(config, in: scroll)
      XCTAssertTrue(view.isEditable && view.allowsUndo)
      XCTAssertTrue(scroll.rulersVisible)
      view.undoManager?.undo()
      XCTAssertEqual(view.string, "one")
    }
  }
}
