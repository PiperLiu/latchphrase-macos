import AppKit
import XCTest

@testable import Latchphrase

final class SourceEditorTests: XCTestCase {
  @MainActor
  func testReadOnlyPreviewRejectsPasteAndCut() async throws {
    _ = NSApplication.shared
    let board = NSPasteboard(name: .init("LatchphraseTests.\(UUID().uuidString)"))
    defer { board.clearContents() }
    board.setString("replacement", forType: .string)
    let view = PrivateTextView()
    view.string = "Frozen preview"
    view.isEditable = false
    view.setSelectedRange(NSRange(location: 0, length: 6))
    XCTAssertFalse(view.insertPlainText(from: board))
    view.cut(nil)
    XCTAssertEqual(view.string, "Frozen preview")
  }

  @MainActor
  func testPlainTextPasteReplacesSelectionWithUnicodeAndNewlines() async throws {
    _ = NSApplication.shared
    let board = NSPasteboard(name: .init("LatchphraseTests.\(UUID().uuidString)"))
    defer { board.clearContents() }
    board.clearContents()
    XCTAssertTrue(board.setString("私密 🗝️\nsecond line", forType: .string))
    let view = PrivateTextView()
    view.isRichText = false
    view.string = "before [replace] after"
    view.setSelectedRange((view.string as NSString).range(of: "[replace]"))

    XCTAssertTrue(view.insertPlainText(from: board))
    XCTAssertEqual(view.string, "before 私密 🗝️\nsecond line after")
    XCTAssertEqual(view.selectedRange().length, 0)
  }

  @MainActor
  func testBinaryOnlyPasteDoesNotChangeTextOrSelection() async throws {
    _ = NSApplication.shared
    let board = NSPasteboard(name: .init("LatchphraseTests.\(UUID().uuidString)"))
    defer { board.clearContents() }
    board.clearContents()
    XCTAssertTrue(board.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png))
    let view = PrivateTextView()
    view.isRichText = false
    view.string = "Keep this selected text"
    let range = NSRange(location: 5, length: 4)
    view.setSelectedRange(range)

    XCTAssertFalse(view.insertPlainText(from: board))
    XCTAssertEqual(view.string, "Keep this selected text")
    XCTAssertEqual(view.selectedRange(), range)
    XCTAssertFalse(view.readSelection(from: board, type: .png))
  }

  @MainActor
  func testDismantleClearsTextStorageDelegateAndUndoHistory() async throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let scroll = NSScrollView()
    let view = PrivateTextView()
    view.allowsUndo = true
    view.string = "Sensitive test buffer"
    scroll.documentView = view
    window.contentView = scroll
    let source = SourceEditor(text: view.string, path: "notes.txt", onChange: { _ in }, onSelection: { _ in })
    let coordinator = source.makeCoordinator()
    view.delegate = coordinator
    let undo = try XCTUnwrap(view.undoManager)
    undo.registerUndo(withTarget: view) { target in target.string = "Old sensitive test buffer" }
    XCTAssertTrue(undo.canUndo)

    SourceEditor.dismantleNSView(scroll, coordinator: coordinator)

    XCTAssertTrue(view.string.isEmpty)
    XCTAssertEqual(view.textStorage?.length, 0)
    XCTAssertNil(view.delegate)
    XCTAssertNil(scroll.documentView)
    XCTAssertFalse(undo.canUndo)
    XCTAssertFalse(undo.canRedo)
    XCTAssertTrue(coordinator.parent.text.isEmpty)
    XCTAssertTrue(coordinator.parent.path.isEmpty)
  }
}
