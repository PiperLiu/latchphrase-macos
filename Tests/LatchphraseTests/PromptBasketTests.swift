import ContentTools
import Foundation
import VaultCore
import XCTest

@testable import Latchphrase

final class PromptBasketTests: XCTestCase {
  func testReferencesResolveByIdentityAndUseCurrentRangeContents() throws {
    let first = VaultFile(path: "one.txt", data: Data("new first\nnew second\nnew third".utf8))
    let second = VaultFile(path: "two.txt", data: Data("complete file".utf8))
    let items = [
      PromptBasketItem(fileID: first.id, path: first.path, ranges: [2...2]),
      PromptBasketItem(fileID: second.id, path: second.path, ranges: []),
    ]
    let resolved = try PromptBasketItem.resolve(items, files: [second, first])
    let output = try PromptComposer.compose(
      selections: resolved, allPaths: [], options: .init(includeTree: false))
    XCTAssertTrue(output.contains("new second"))
    XCTAssertTrue(output.contains("complete file"))
    XCTAssertFalse(output.contains("new first"))
    XCTAssertFalse(output.contains("new third"))
    XCTAssertThrowsError(try PromptBasketItem.resolve(items, files: [first]))
  }

  func testResolvedSnapshotsRetainAggregateByteLimit() throws {
    let file = VaultFile(path: "large.txt", data: Data(repeating: 120, count: 1024 * 1024))
    let items = (0..<129).map { _ in PromptBasketItem(fileID: file.id, path: file.path, ranges: []) }
    XCTAssertThrowsError(try PromptBasketItem.resolve(items, files: [file])) { error in
      XCTAssertEqual(error as? ContentError, .limitExceeded)
    }
  }
}
