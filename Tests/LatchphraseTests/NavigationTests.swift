import AppKit
import ContentTools
import VaultCore
import XCTest

@testable import Latchphrase

@MainActor final class NavigationTests: XCTestCase {
  func testLargeTreeFilterAndFuzzyRankingRetainOriginalExpansion() async throws {
    let files = (0..<10_000).map { VaultFile(path: "set\($0 / 100)/entry\($0).md", data: Data()) }
    let nodes = FileNode.build(files, directories: ["set7/empty"], textIDs: [])
    let initial = try TreeRow.visible(nodes, expanded: ["set7"])
    XCTAssertEqual(initial.count, 201)
    XCTAssertEqual(try TreeRow.visible(nodes, expanded: []).count, 100)
    let filtered = try await TreeRow.filter(nodes, query: "ENTRY740.md", folded: [])
    XCTAssertEqual(filtered.map(\.id), ["set7", "set7/entry740.md"])
    XCTAssertEqual(filtered.map(\.depth), [0, 1])
    let folded = try await TreeRow.filter(nodes, query: "740.md", folded: ["set7"])
    XCTAssertFalse(folded.contains { $0.id == "set7/entry740.md" })
    XCTAssertEqual(try TreeRow.visible(nodes, expanded: ["set7"]).map(\.id), initial.map(\.id))
    let index = files.map(QuickFile.init)
    let ranked = try await QuickFile.ranked(index, query: "ety740.md", recent: [])
    XCTAssertEqual(ranked.first?.id, files[740].id)
    let path = try await QuickFile.ranked(index, query: "set7/entry740", recent: [])
    XCTAssertEqual(path.first?.id, files[740].id)
    let recent = try await QuickFile.ranked(index, query: "", recent: [files[7].id])
    XCTAssertEqual(recent.count, 100)
    XCTAssertEqual(recent.first?.id, files[7].id)
    let results = try await SearchResult.find(
      "absent", matchCase: false, files: files, textIDs: Set(files.map(\.id)))
    XCTAssertEqual(results.count, 0)
  }

  func testParallelSearchKeepsFileOrderAndExactOverflowAcrossBatches() async throws {
    let files = (0..<1100).map { VaultFile(path: "\($0).txt", data: Data("ab".utf8)) }
    let ids = Set(files.map(\.id))
    let result = try await SearchResult.find("b", matchCase: false, files: files, textIDs: ids, limit: 609)
    XCTAssertEqual(result.count, 609)
    XCTAssertTrue(result.truncated)
    XCTAssertEqual(result.groups.map(\.id), files.prefix(609).map(\.id))
    XCTAssertEqual(result.groups.flatMap(\.hits).map(\.id), Array(0..<609))
    let exact = try await SearchResult.find(
      "a", matchCase: true, files: files, textIDs: Set(files.prefix(512).map(\.id)), limit: 512)
    XCTAssertEqual(exact.count, 512)
    XCTAssertFalse(exact.truncated)
    let cancelled = Task { try await SearchResult.find("b", matchCase: false, files: files, textIDs: ids) }
    cancelled.cancel()
    do {
      _ = try await cancelled.value
      XCTFail("A cancelled search should never publish a result")
    } catch is CancellationError {}
  }

  func testResultsUseCommittedDraftUTF16AndRespectCaseBinaryAndCap() async throws {
    let files = ["a.md", "b.md", "image.bin"].map {
      VaultFile(path: $0, data: Data("original pear Pear".utf8))
    }
    let textIDs = Set(files.prefix(2).map(\.id))
    let draft = "未保存\r\n📓 Pear\r中\u{2028}PEAR"
    let result = try await SearchResult.find(
      "pear", matchCase: false, files: files, textIDs: textIDs, draftID: files[0].id, draft: draft)
    XCTAssertEqual(result.count, 4)
    XCTAssertEqual(result.groups.map(\.id), files.prefix(2).map(\.id))
    XCTAssertEqual(result.groups.first?.hits.map(\.line), [2, 4])
    let hit = try XCTUnwrap(result.groups.first?.hits.first)
    XCTAssertEqual(hit.location.range, (draft as NSString).range(of: "Pear"))
    XCTAssertEqual(hit.before, "📓 ")
    let limited = try await SearchResult.find(
      "pear", matchCase: true, files: files, textIDs: textIDs, limit: 1)
    XCTAssertEqual(limited.count, 1)
    XCTAssertEqual(limited.groups.count, 1)
    XCTAssertTrue(limited.truncated)
    let exact = try await SearchResult.find("Pear", matchCase: true, files: files, textIDs: textIDs, limit: 2)
    XCTAssertFalse(exact.truncated)
    XCTAssertEqual(exact.count, 2)
  }

  func testLargeSearchAndLineJumpAcrossPageAndCRLFBoundaries() async throws {
    let text =
      String(repeating: "a", count: TextPages.stride - 2) + "pear\n"
      + String(repeating: "b", count: TextPages.stride - 4) + "\r\n🌿 Pear\n"
      + String(repeating: "c", count: 2_000_001)
    let file = VaultFile(path: "long.txt", data: Data(text.utf8))
    let pages = TextPages(data: file.data)
    XCTAssertTrue(pages.text(1).hasSuffix("\r\n"))
    let result = try await SearchResult.find("pear", matchCase: false, files: [file], textIDs: [file.id])
    XCTAssertEqual(result.count, 2)
    let hits = try XCTUnwrap(result.groups.first?.hits)
    XCTAssertEqual(hits.map(\.line), [1, 3])
    XCTAssertEqual(hits.map(\.location.page), [0, 2])
    XCTAssertEqual(hits[0].location.range.length, 2)
    XCTAssertEqual((pages.text(2) as NSString).substring(with: hits[1].location.range), "Pear")
    let target = try await JumpQuery.location(line: 3, file: file, draft: nil)
    XCTAssertEqual(target, EditorLocation(fileID: file.id, page: 2, range: NSRange(location: 0, length: 0)))
    let invalid = try await JumpQuery.location(line: 5, file: file, draft: nil)
    XCTAssertNil(invalid)
    let draft = try await JumpQuery.location(line: 2, file: file, draft: "📓\nTest")
    XCTAssertEqual(draft?.range.location, 3)
    XCTAssertEqual(JumpQuery("notes/a.md:72").line, 72)
    XCTAssertEqual(JumpQuery("notes/a.md:72").path, "notes/a.md")
    XCTAssertNil(JumpQuery("notes/a.md").line)
  }

  func testProjectSearchCancelsOldResultsAndRevokesOnShielding() async throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = WorkspaceModel(rootURL: root)
    let files = ["a.txt", "b/b.txt"].map { VaultFile(path: $0, data: Data("Start".utf8)) }
    model.install(try model.store.create(name: "Test", password: "sample project navigation", files: files))
    model.shielded = false
    let search = model.projectSearch
    model.showSidebar(.search)
    search.update(model, query: "Start")
    model.edited("new draft")
    search.update(model, query: "new")
    try await waitFor { !search.searching }
    XCTAssertEqual(search.result.groups.map(\.id), [files[0].id])
    model.edited("second draft")
    try await waitFor { !search.searching }
    XCTAssertEqual(search.result.count, 0)
    model.rootExpanded = false
    model.navigate(to: EditorLocation(fileID: files[1].id, range: NSRange(location: 1, length: 3)))
    XCTAssertEqual(model.selectedID, files[1].id)
    XCTAssertTrue(model.rootExpanded)
    XCTAssertTrue(model.expandedDirectories.contains("b"))
    XCTAssertEqual(model.editor.target?.range.length, 3)
    model.cycleTab(-1)
    XCTAssertEqual(model.text, "second draft")
    XCTAssertNil(model.editor.target)
    model.jump = .file
    search.update(model, query: "draft")
    model.shielded = true
    try await Task.sleep(for: .milliseconds(260))
    XCTAssertTrue(search.query.isEmpty)
    XCTAssertTrue(search.result.groups.isEmpty)
    XCTAssertNil(model.jump)
    XCTAssertTrue(model.lock())
  }

  func testLineMovesDuplicateAndIndentPreserveUnicodeUndoAndBudget() throws {
    _ = NSApplication.shared
    let source = SourceEditor(
      text: "one\r\n🪴 two\r\n末", path: "lines.txt", onChange: { _ in }, onSelection: { _ in })
    let coordinator = source.makeCoordinator()
    let scroll = source.makeScrollView(coordinator: coordinator)
    defer { SourceEditor.dismantleNSView(scroll, coordinator: coordinator) }
    let view = try XCTUnwrap(scroll.documentView as? PrivateTextView)
    view.setSelectedRange(NSRange(location: 5, length: 0))
    view.run(.moveDown)
    XCTAssertEqual(view.string, "one\r\n末\r\n🪴 two")
    view.run(.moveUp)
    XCTAssertEqual(view.string, "one\r\n🪴 two\r\n末")
    view.run(.copyDown)
    XCTAssertEqual(view.string, "one\r\n🪴 two\r\n🪴 two\r\n末")
    view.undoManager?.undo()
    XCTAssertEqual(view.string, "one\r\n🪴 two\r\n末")
    view.setSelectedRange(NSRange(location: 0, length: 13))
    view.run(.indent)
    XCTAssertEqual(view.string, "  one\r\n  🪴 two\r\n末")
    view.run(.outdent)
    XCTAssertEqual(view.string, "one\r\n🪴 two\r\n末")
    view.setSelectedRange(NSRange(location: 7, length: 0))
    view.run(.select)
    XCTAssertEqual(view.selectedText(), "🪴 two\r\n")
    view.byteLimit = view.string.utf8.count
    var rejected = false
    view.onLimit = { rejected = true }
    view.run(.copyUp)
    XCTAssertTrue(rejected)
    XCTAssertEqual(view.string, "one\r\n🪴 two\r\n末")
    view.isEditable = false
    view.run(.moveDown)
    XCTAssertEqual(view.string, "one\r\n🪴 two\r\n末")
  }

  func testDeferredDocumentFindAndJumpUseCurrentBufferOnly() async throws {
    let text = String(repeating: "long line\n", count: 4200) + "🍐 match"
    let id = UUID()
    let tools = EditorTools()
    _ = NSApplication.shared
    let source = SourceEditor(
      text: text, path: "sample.txt", onChange: { _ in }, onSelection: { _ in }, tools: tools)
    let coordinator = source.makeCoordinator()
    let scroll = source.makeScrollView(coordinator: coordinator)
    defer { SourceEditor.dismantleNSView(scroll, coordinator: coordinator) }
    let view = try XCTUnwrap(scroll.documentView as? PrivateTextView)
    tools.view = view; tools.showFind()
    tools.query = "line"; tools.query = "match"
    try await waitFor { !tools.searching }
    XCTAssertEqual(tools.matches, [(text as NSString).range(of: "match")])
    XCTAssertEqual(view.selectedText(), "match")
    tools.query = "line"; tools.closeFind()
    tools.target = EditorLocation(fileID: id, range: (text as NSString).range(of: "🍐"))
    view.documentID = UUID()
    tools.applyTarget(id: id)
    XCTAssertNotNil(tools.target)
    view.documentID = id
    tools.applyTarget(id: UUID())
    XCTAssertNotNil(tools.target)
    tools.applyTarget(id: id)
    XCTAssertEqual(view.selectedText(), "🍐")
    try await Task.sleep(for: .milliseconds(160))
    XCTAssertTrue(tools.matches.isEmpty)
  }

  func testIncrementalLineMapAgreesWithFullScanIncludingSplitCRLF() {
    let original = "a\r\n🍐b\u{0085}中国\nsum\r\n\nlast\u{2028}tail\nx\ny"
    let source = original as NSString
    let base = TextLines.Index(original)
    let boundaries = (0...source.length).filter { n in
      n == source.length || !(0xdc00...0xdfff).contains(Int(source.character(at: n)))
    }
    for start in boundaries {
      for end in boundaries where end >= start {
        for insertion in ["", "a", "🍋", "\n", "\r", "a\r\nb\n中"] {
          let changed = source.replacingCharacters(
            in: NSRange(location: start, length: end - start), with: insertion)
          var index = base
          index.update(
            changed, edited: NSRange(location: start, length: insertion.utf16.count),
            changeInLength: insertion.utf16.count - (end - start))
          XCTAssertEqual(index.starts, TextLines.Index(changed).starts)
        }
      }
    }
  }

  private func waitFor(_ finished: () -> Bool) async throws {
    let end = Date().addingTimeInterval(6)
    while !finished() && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertTrue(finished())
  }
}
