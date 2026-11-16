import Darwin
import Foundation
import OperationSupport
import XCTest

@testable import ContentTools

final class ImportOptionsTests: XCTestCase {
  private func scratch() throws -> URL {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }
  private func write(_ root: URL, _ path: String, _ text: String = "synthetic content") throws {
    let url = root.appendingPathComponent(path)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
  }

  func testFolderRulesMatchGitForNestedPatternsNegationAndEscapes() throws {
    let root = try scratch(); defer { try? FileManager.default.removeItem(at: root) }
    let rules = """
      # Comment
      *.log
      !important.log
      build/
      !build/keep.txt
      /root.txt
      **/cache/**
      a/**/b.txt
      asset[0-9].tmp
      digit[[:digit:]].txt
      \\#note
      \\!literal
      space\\\u{20}
      question?.txt
      """
    try write(root, ".gitignore", rules)
    try write(root, "src/.gitignore", "!keep.log\n*.tmp\n")
    let paths = [
      "readme.md", "debug.log", "important.log", "build/keep.txt", "root.txt", "src/root.txt",
      "src/keep.log", "src/drop.log", "src/code.swift", "src/file.tmp", "cache/file", "sub/cache/file",
      "a/b.txt", "a/x/y/b.txt", "asset3.tmp", "assetx.tmp", "digit7.txt", "digitx.txt", "#note", "!literal",
      "space ", "questionA.txt",
    ]
    for path in paths { try write(root, path) }
    _ = try git(root, ["-c", "init.templateDir=", "init", "--quiet"])
    let ignored = try git(
      root, ["-c", "core.ignorecase=false", "check-ignore", "--no-index", "-z", "--stdin"],
      input: Data((paths.joined(separator: "\0") + "\0").utf8))
    let ignoredPaths = Set(String(decoding: ignored, as: UTF8.self).split(separator: "\0").map(String.init))
    // An excluded parent cannot be re-included from inside.
    XCTAssertTrue(ignoredPaths.contains("build/keep.txt"))
    let imported = try FileImporter.load(
      urls: [root], options: .init(respectGitignore: true, excludeGitMetadata: true))
    let prefix = root.lastPathComponent + "/"
    let actual = Set(imported.map { String($0.path.dropFirst(prefix.count)) }).intersection(paths)
    XCTAssertEqual(actual, Set(paths).subtracting(ignoredPaths))
    XCTAssertFalse(imported.contains { $0.path.contains("/.git/") })
    let all = try FileImporter.load(
      urls: [root], options: .init(respectGitignore: false, excludeGitMetadata: true))
    XCTAssertTrue(all.contains { $0.path.hasSuffix("/debug.log") })
    XCTAssertTrue(all.contains { $0.path.hasSuffix("/build/keep.txt") })
  }

  func testIgnoredDirectoryIsPrunedBeforeReadingUnsafeChildren() throws {
    let root = try scratch(); defer { try? FileManager.default.removeItem(at: root) }
    try write(root, ".gitignore", "generated/\nignored-link\n")
    try write(root, "kept.txt")
    try write(root, "generated/plain.txt")
    try FileManager.default.createSymbolicLink(
      at: root.appendingPathComponent("generated/link"), withDestinationURL: root)
    try FileManager.default.createSymbolicLink(
      at: root.appendingPathComponent("ignored-link"), withDestinationURL: root)
    let files = try FileImporter.load(urls: [root], options: .init(respectGitignore: true))
    XCTAssertEqual(files.count, 2)
    XCTAssertThrowsError(try FileImporter.load(urls: [root])) { error in
      XCTAssertTrue((error as? ImportFailure)?.symbolicLink == true)
    }
    XCTAssertThrowsError(
      try FileImporter.load(
        urls: [root], limits: .init(maximumFiles: 2), options: .init(respectGitignore: true)))
  }

  func testIgnoreFileCannotFollowSymlinkAndRuleBudgetsFailClosed() throws {
    let root = try scratch(); defer { try? FileManager.default.removeItem(at: root) }
    try write(root, "outside-rules", "*\n")
    let rules = root.appendingPathComponent(".gitignore")
    try FileManager.default.createSymbolicLink(
      at: rules, withDestinationURL: root.appendingPathComponent("outside-rules"))
    XCTAssertThrowsError(try FileImporter.load(urls: [root], options: .init(respectGitignore: true))) {
      error in
      XCTAssertEqual((error as? ImportFailure)?.location, rules.path)
      XCTAssertTrue((error as? ImportFailure)?.symbolicLink == true)
    }
    try FileManager.default.removeItem(at: rules)
    try write(root, ".gitignore", String(repeating: "*.tmp\n", count: 4097))
    XCTAssertThrowsError(try FileImporter.load(urls: [root], options: .init(respectGitignore: true))) {
      error in
      XCTAssertEqual((error as? ImportFailure)?.reason, .invalidIgnoreRules)
      XCTAssertEqual((error as? ImportFailure)?.location, rules.path)
    }
    XCTAssertNoThrow(try FileImporter.load(urls: [root], options: .init(respectGitignore: false)))
    var budget = GitIgnoreBudget(); budget.steps = 50_000_000
    var matcher = GitIgnoreRules()
    try matcher.append(Data("*".utf8), base: "", budget: &budget)
    XCTAssertThrowsError(try matcher.excludes("file.txt", directory: false, budget: &budget))
  }

  func testDiagnosticsIdentifyExactLinkAncestorAndEscapeUnsafeNames() throws {
    let root = try scratch(); defer { try? FileManager.default.removeItem(at: root) }
    try write(root, "real/nested/file.txt")
    let alias = root.appendingPathComponent("alias")
    try FileManager.default.createSymbolicLink(
      at: alias, withDestinationURL: root.appendingPathComponent("real"))
    XCTAssertThrowsError(try FileImporter.load(urls: [alias.appendingPathComponent("nested/file.txt")])) {
      error in
      XCTAssertEqual((error as? ImportFailure)?.location, alias.path)
      XCTAssertFalse(error.localizedDescription.contains(root.path))
    }
    try FileManager.default.removeItem(at: alias)
    try write(root, "unsafe\nname.txt")
    XCTAssertThrowsError(try FileImporter.load(urls: [root])) { error in
      let failure = error as? ImportFailure
      XCTAssertTrue(failure?.location.hasSuffix("unsafe\\u{a}name.txt") == true)
      XCTAssertFalse(failure?.location.contains("\n") == true)
    }
  }

  func testImportProgressReportsActualCurrentFileBytes() throws {
    let root = try scratch(); defer { try? FileManager.default.removeItem(at: root) }
    try write(root, "large.txt", String(repeating: "s", count: 200_000))
    let events = EventRecorder()
    _ = try FileImporter.load(urls: [root], progress: { events.record($0) })
    let reading = events.values.filter { $0.stage == .readingSource }
    XCTAssertEqual(reading.first?.completed, 0)
    XCTAssertEqual(reading.last?.completed, 200_000)
    XCTAssertTrue(reading.allSatisfy { $0.total == 200_000 && $0.completed <= $0.total! })
    XCTAssertEqual(reading.map(\.completed), reading.map(\.completed).sorted())
    XCTAssertTrue(events.values.contains { $0.stage == .scanningSources && $0.fraction == nil })
  }

  private func git(_ directory: URL, _ arguments: [String], input: Data = Data()) throws -> Data {
    // Test oracle only. The application never launches Git or reads global configuration.
    let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.currentDirectoryURL = directory
    process.arguments = arguments
    process.environment = [
      "PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C",
    ]
    let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
    process.standardInput = stdin; process.standardOutput = stdout; process.standardError = stderr
    try process.run(); stdin.fileHandleForWriting.write(input); try stdin.fileHandleForWriting.close()
    let result = stdout.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
    XCTAssertTrue([0, 1].contains(process.terminationStatus))
    return result
  }
}

private final class EventRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: [WorkProgress] = []
  func record(_ value: WorkProgress) { lock.withLock { stored.append(value) } }
  var values: [WorkProgress] { lock.withLock { stored } }
}
