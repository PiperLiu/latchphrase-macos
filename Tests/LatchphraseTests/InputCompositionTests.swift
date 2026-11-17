import AppKit
import VaultCore
import XCTest

@testable import Latchphrase

@MainActor
final class InputCompositionTests: XCTestCase {
  private func withEditor(
    _ body: (NSScrollView, PrivateTextView, SourceEditor.Coordinator, NSWindow) throws -> Void
  ) throws {
    _ = NSApplication.shared
    let source = SourceEditor(text: "", path: "note.md", onChange: { _ in }, onSelection: { _ in })
    let coordinator = source.makeCoordinator()
    let scroll = source.makeScrollView(coordinator: coordinator)
    let view = try XCTUnwrap(scroll.documentView as? PrivateTextView)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = scroll
    window.makeFirstResponder(view)
    defer { SourceEditor.dismantleNSView(scroll, coordinator: coordinator); window.close() }
    try body(scroll, view, coordinator, window)
  }

  func testMarkedPinyinSurvivesHighlightAndStaleModelRefresh() throws {
    try withEditor { scroll, view, coordinator, _ in
      var published: [String] = []
      coordinator.parent.onChange = { published.append($0) }
      let marked = NSAttributedString(
        string: "nihao", attributes: [.underlineStyle: NSUnderlineStyle.single.rawValue])
      view.setMarkedText(
        marked, selectedRange: NSRange(location: 5, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      // AppKit may render marked styles through temporary layout attributes rather than storage.
      let nativeAttributes = view.textStorage?.attributes(at: 0, effectiveRange: nil) as NSDictionary?
      let nativeLayout =
        view.layoutManager?.temporaryAttributes(atCharacterIndex: 0, effectiveRange: nil) as NSDictionary?
      coordinator.highlight(view)
      coordinator.update(coordinator.parent, in: scroll)
      XCTAssertTrue(view.hasMarkedText())
      XCTAssertEqual(view.string, "nihao")
      XCTAssertEqual(view.markedRange(), NSRange(location: 0, length: 5))
      XCTAssertTrue(published.isEmpty, "Unconfirmed phonetics must not replace the committed model.")
      if view.textStorage?.length == 5 {
        XCTAssertEqual(
          view.textStorage?.attributes(at: 0, effectiveRange: nil) as NSDictionary?, nativeAttributes)
        XCTAssertEqual(
          view.layoutManager?.temporaryAttributes(atCharacterIndex: 0, effectiveRange: nil) as NSDictionary?,
          nativeLayout)
        let rect = view.firstRect(forCharacterRange: view.markedRange(), actualRange: nil)
        XCTAssertGreaterThan(rect.height, 0)
      }
    }
  }

  func testCandidateCommitPublishesOnlyFinalUnicodeAndContinuesEditing() throws {
    try withEditor { scroll, view, coordinator, _ in
      var published: [String] = []
      coordinator.parent.onChange = { published.append($0) }
      for value in ["n", "ni", "nihao"] {
        view.setMarkedText(
          value, selectedRange: NSRange(location: value.utf16.count, length: 0),
          replacementRange: NSRange(location: NSNotFound, length: 0))
      }
      view.insertText("你好", replacementRange: NSRange(location: NSNotFound, length: 0))
      XCTAssertFalse(view.hasMarkedText()); XCTAssertEqual(view.string, "你好")
      XCTAssertEqual(published, ["你好"])
      var echoed = coordinator.parent; echoed.text = "你好"
      coordinator.update(echoed, in: scroll)
      view.insertText(" 🗝️\n", replacementRange: NSRange(location: NSNotFound, length: 0))
      XCTAssertEqual(published.last, "你好 🗝️\n")
    }
  }

  func testUnmarkCommitsPhoneticsAndCancellationLeavesNoDraft() throws {
    try withEditor { _, view, coordinator, _ in
      var published: [String] = []
      coordinator.parent.onChange = { published.append($0) }
      view.setMarkedText(
        "swift", selectedRange: NSRange(location: 5, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      view.unmarkText()
      XCTAssertEqual(published, ["swift"])
      view.setMarkedText(
        "ni", selectedRange: NSRange(location: 2, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      view.setMarkedText(
        "", selectedRange: NSRange(location: 0, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      view.unmarkText()
      XCTAssertEqual(view.string, "swift"); XCTAssertEqual(published, ["swift"])
    }
  }

  func testCompositionReplacesSelectionAndUndoRestoresOriginal() throws {
    try withEditor { _, view, coordinator, _ in
      view.string = "before 🗝️ after"
      view.setSelectedRange((view.string as NSString).range(of: "🗝️"))
      var published: [String] = []
      coordinator.parent.onChange = { published.append($0) }
      view.setMarkedText(
        "zhongwen", selectedRange: NSRange(location: 8, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      view.insertText("中文", replacementRange: NSRange(location: NSNotFound, length: 0))
      XCTAssertEqual(view.string, "before 中文 after")
      XCTAssertEqual(published, ["before 中文 after"])
      view.breakUndoCoalescing()
      view.undoManager?.undo()
      XCTAssertEqual(view.string, "before 🗝️ after")
    }
  }

  func testCommittedIMETextSurvivesEncryptedSaveAndLock() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = WorkspaceModel(rootURL: root)
    let password = "synthetic composition passphrase"
    model.install(
      try model.store.create(
        name: "Composition fixture", password: password,
        files: [VaultFile(path: "note.md", data: Data())]))
    model.shielded = false
    let id = try XCTUnwrap(model.session?.id)
    try withEditor { scroll, view, coordinator, _ in
      coordinator.parent.onChange = { model.edited($0) }
      coordinator.parent.onSelection = { model.selectedRanges = $0 }
      view.setMarkedText(
        "nihao", selectedRange: NSRange(location: 5, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      XCTAssertFalse(model.dirty); XCTAssertTrue(model.text.isEmpty)
      var refresh = coordinator.parent; refresh.text = model.text
      coordinator.update(refresh, in: scroll)
      XCTAssertTrue(view.hasMarkedText())
      view.insertText("你好，世界", replacementRange: NSRange(location: NSNotFound, length: 0))
      XCTAssertTrue(model.dirty); XCTAssertEqual(model.text, "你好，世界")
      XCTAssertTrue(model.lock())
      let reopened = try model.store.unlock(id: id, password: password)
      XCTAssertEqual(reopened.files.first?.data, Data("你好，世界".utf8))
    }
  }

  func testHighlightUsesPresentationAttributesWithoutChangingTextOrUndo() throws {
    try withEditor { _, view, coordinator, _ in
      view.insertText("# Heading", replacementRange: NSRange(location: NSNotFound, length: 0))
      let before = NSAttributedString(attributedString: try XCTUnwrap(view.textStorage))
      coordinator.highlight(view)
      XCTAssertEqual(view.textStorage, before)
      XCTAssertNotNil(
        view.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil))
      view.breakUndoCoalescing()
      view.undoManager?.undo()
      XCTAssertTrue(view.string.isEmpty)
    }
  }

  func testDismantleDropsActiveCompositionWithoutPublishingIt() throws {
    try withEditor { scroll, view, coordinator, _ in
      var published: [String] = []
      coordinator.parent.onChange = { published.append($0) }
      view.setMarkedText(
        "sensitive draft", selectedRange: NSRange(location: 15, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      SourceEditor.dismantleNSView(scroll, coordinator: coordinator)
      XCTAssertFalse(view.hasMarkedText()); XCTAssertTrue(view.string.isEmpty)
      XCTAssertTrue(published.isEmpty)
      XCTAssertTrue(coordinator.lastPublishedText.isEmpty)
      XCTAssertNil(view.onInputTransactionEnded)
    }
  }
}
