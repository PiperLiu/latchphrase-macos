import AppKit
import XCTest

@testable import Latchphrase

@MainActor
final class FilePanelCoordinatorTests: XCTestCase {
  private final class Panel: FilePanelPresenting {
    var owner: NSWindow?
    var callback: (@MainActor ([URL]?) -> Void)?
    var cancelled = false
    func begin(on window: NSWindow, completion: @escaping @MainActor ([URL]?) -> Void) {
      owner = window; callback = completion
    }
    func cancel() { cancelled = true; callback?(nil) }
  }

  private func window() -> NSWindow {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    return window
  }

  func testPresentationReturnsBeforeSelectionAndDeliversOnce() {
    let owner = window(); let panel = Panel(); let coordinator = FilePanelCoordinator()
    let url = URL(fileURLWithPath: "/synthetic/example.md")
    var results: [[URL]?] = []
    XCTAssertTrue(coordinator.present(panel, on: owner) { results.append($0) })
    XCTAssertTrue(panel.owner === owner)
    XCTAssertTrue(coordinator.isPresented)
    XCTAssertTrue(results.isEmpty)
    panel.callback?([url]); panel.callback?([url])
    XCTAssertEqual(results.count, 1)
    XCTAssertEqual(results.first!, [url])
    XCTAssertFalse(coordinator.isPresented)
  }

  func testCancelInvalidatesReentrantAndLateCallbacksWithoutAffectingNextRequest() {
    let owner = window(); let coordinator = FilePanelCoordinator(); let first = Panel(); let second = Panel()
    var firstResults: [[URL]?] = []; var secondResults: [[URL]?] = []
    XCTAssertTrue(coordinator.present(first, on: owner) { firstResults.append($0) })
    XCTAssertFalse(coordinator.present(second, on: owner) { secondResults.append($0) })
    coordinator.cancel()
    XCTAssertTrue(first.cancelled)
    XCTAssertEqual(firstResults.count, 1)
    XCTAssertNil(firstResults.first!)
    XCTAssertTrue(coordinator.present(second, on: owner) { secondResults.append($0) })
    first.callback?([URL(fileURLWithPath: "/synthetic/stale.md")])
    XCTAssertEqual(firstResults.count, 1)
    XCTAssertTrue(coordinator.isPresented)
    XCTAssertTrue(secondResults.isEmpty)
    second.callback?(nil)
    XCTAssertEqual(secondResults.count, 1)
    XCTAssertFalse(coordinator.isPresented)
  }

  func testMissingWindowDoesNotStartAnInvisiblePanel() {
    let coordinator = FilePanelCoordinator(); let panel = Panel()
    XCTAssertFalse(coordinator.present(panel, on: nil) { _ in XCTFail("Unpresented request completed") })
    XCTAssertNil(panel.callback)
    XCTAssertFalse(coordinator.isPresented)
  }

  func testCompletionCanStartNextPanelWithoutBeingClearedByPreviousRequest() {
    let owner = window(); let coordinator = FilePanelCoordinator(); let first = Panel(); let next = Panel()
    XCTAssertTrue(
      coordinator.present(first, on: owner) { _ in
        XCTAssertTrue(coordinator.present(next, on: owner) { _ in })
      })
    first.callback?(nil)
    XCTAssertTrue(coordinator.isPresented)
    coordinator.cancel()
    XCTAssertTrue(next.cancelled)
  }
}
