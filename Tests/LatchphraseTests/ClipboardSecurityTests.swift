import AppKit
import XCTest

@testable import Latchphrase

final class ClipboardSecurityTests: XCTestCase {
  @MainActor
  func testCopyPublishesOneMarkedLocalOnlyItemAndClearsOnlyOwnedRevision() async throws {
    let board = NSPasteboard(name: .init("LatchphraseAudit.\(UUID())"))
    defer { board.clearContents() }
    let clipboard = ClipboardController(board: board)
    XCTAssertTrue(clipboard.copy("synthetic secret"))
    XCTAssertEqual(clipboard.preparedOptions, [.currentHostOnly])
    XCTAssertEqual(board.pasteboardItems?.count, 1)
    XCTAssertEqual(board.string(forType: .string), "synthetic secret")
    for marker in ClipboardController.privacyTypes { XCTAssertNotNil(board.data(forType: marker)) }
    clipboard.clearOwned()
    XCTAssertNil(board.string(forType: .string))
    XCTAssertTrue(clipboard.copy("another secret"))
    board.clearContents()
    XCTAssertTrue(board.setString("later unrelated copy", forType: .string))
    clipboard.clearOwned()
    XCTAssertEqual(board.string(forType: .string), "later unrelated copy")
  }

  @MainActor
  func testExpiryReleasesOwnedText() async throws {
    let board = NSPasteboard(name: .init("LatchphraseAudit.\(UUID())"))
    defer { board.clearContents() }
    let clipboard = ClipboardController(board: board, lifetime: .milliseconds(20))
    XCTAssertTrue(clipboard.copy("expiring secret"))
    for _ in 0..<50 {
      if clipboard.ownedChange == nil { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertNil(clipboard.ownedChange)
    XCTAssertNil(board.string(forType: .string))
  }

  @MainActor
  func testNativeFindAndServicesCannotExportSelection() async throws {
    _ = NSApplication.shared
    let board = NSPasteboard(name: .find)
    let revision = board.changeCount
    let view = PrivateTextView()
    view.string = "selection must not enter shared Find history"
    view.setSelectedRange(NSRange(location: 0, length: (view.string as NSString).length))
    let action = NSMenuItem()
    action.tag = 7  // NSFindPanelActionSetFindString
    view.performFindPanelAction(action)
    XCTAssertEqual(board.changeCount, revision)
    XCTAssertNil(view.validRequestor(forSendType: .string, returnType: nil))
  }
}
