import ContentTools
import OperationSupport
import XCTest

@testable import Latchphrase

final class OperationMonitorTests: XCTestCase {
  @MainActor
  func testLateProgressCannotRepopulateFinishedOrReplacementOperation() async throws {
    let monitor = OperationMonitor()
    let old = monitor.begin(.readingSource)
    old(WorkProgress(.readingSource, completed: 5, total: 10, path: "synthetic.txt"))
    try await Task.sleep(for: .milliseconds(80))
    XCTAssertEqual(monitor.status?.fraction, 0.5)
    monitor.finish()
    old(WorkProgress(.readingSource, path: "obsolete.txt"))
    try await Task.sleep(for: .milliseconds(80))
    XCTAssertNil(monitor.status)
    let fresh = monitor.begin(.derivingKey)
    old(WorkProgress(.readingSource, path: "obsolete.txt"))
    fresh(WorkProgress(.decryptingFiles, completed: 1, total: 2))
    try await Task.sleep(for: .milliseconds(80))
    XCTAssertEqual(monitor.status?.stage, .decryptingFiles)
    XCTAssertNil(monitor.status?.path)
    monitor.finish()
  }

  @MainActor
  func testPrivacyShieldSuppressesDetailedImportLocation() async throws {
    let failure = ImportFailure(.unsafePath, location: "synthetic/link", symbolicLink: true)
    XCTAssertTrue(importErrorMessage(failure).contains("synthetic/link"))
    XCTAssertFalse(importErrorMessage(failure, includeLocation: false).contains("synthetic/link"))
    XCTAssertFalse(failure.localizedDescription.contains("synthetic/link"))
  }
}
