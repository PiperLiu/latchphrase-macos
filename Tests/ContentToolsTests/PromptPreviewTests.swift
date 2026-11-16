import Foundation
import XCTest

@testable import ContentTools

final class PromptPreviewTests: XCTestCase {
  func testLargeUnicodePreviewIsBoundedAndReassemblesWithoutLoss() throws {
    let content = String(repeating: "Synthetic line 私密 👋🏽 e\u{301}\n", count: 100_000)
    let prompt = try PromptComposer.compose(
      selections: [.init(path: "large.txt", content: content)], allPaths: [])
    let preview = try PromptPreview(text: prompt)
    XCTAssertGreaterThan(preview.pages.count, 10)
    XCTAssertTrue(preview.pages.allSatisfy { $0.utf8.count <= PromptPreview.maximumPageBytes })
    XCTAssertEqual(preview.pages.joined(), prompt)
    XCTAssertEqual(preview.text, prompt)
    XCTAssertEqual(preview.characterCount, prompt.count)
    XCTAssertGreaterThan(preview.estimatedTokens, 100_000)
  }

  func testMetricsAndOutputLimit() throws {
    XCTAssertEqual(try PromptPreview(text: "abcd").estimatedTokens, 1)
    XCTAssertEqual(try PromptPreview(text: "中文").characterCount, 2)
    XCTAssertEqual(try PromptPreview(text: "").estimatedTokens, 0)
    XCTAssertEqual(try PromptPreview(text: "").pages, [""])
    XCTAssertThrowsError(
      try PromptPreview(text: String(repeating: "x", count: PromptComposer.maximumOutputBytes + 1)))
  }

  func testChatRecipeDoesNotOutputDecodedTextAndIncludesDisclosureRules() throws {
    for mode in ChatEnvelopeMode.allCases {
      let envelope = try ChatEnvelope.seal("Synthetic private context", mode: mode)
      let recipe = try XCTUnwrap(
        envelope.message.components(separatedBy: "```python\n").last?.components(separatedBy: "```").first)
      XCTAssertFalse(recipe.contains("print("))
      XCTAssertFalse(recipe.contains("display("))
      XCTAssertFalse(recipe.contains("write("))
      XCTAssertTrue(envelope.message.contains("Unless the user explicitly requests disclosure"))
      XCTAssertTrue(envelope.message.contains("If private inspection is unavailable, stop"))
      XCTAssertFalse(envelope.message.contains("Synthetic private context"))
      XCTAssertEqual(
        try ChatEnvelope.open(payload: envelope.payload, secret: envelope.secret), "Synthetic private context"
      )
    }
  }
}
