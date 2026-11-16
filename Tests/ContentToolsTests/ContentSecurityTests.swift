import CryptoKit
import Darwin
import Foundation
import XCTest

@testable import ContentTools

final class ContentSecurityTests: XCTestCase {
  func testCloudPlaceholderMetadataIsRejectedWithoutReadingContent() throws {
    var metadata = stat()
    metadata.st_mode = mode_t(S_IFREG | 0o600)
    metadata.st_flags = UInt32(SF_DATALESS)
    XCTAssertThrowsError(try FileImporter.requireLocalContent(metadata)) {
      XCTAssertEqual($0 as? ContentError, .cloudFileUnavailable)
    }
    metadata.st_flags = 0
    XCTAssertNoThrow(try FileImporter.requireLocalContent(metadata))
    metadata.st_mode = mode_t(S_IFLNK | 0o777)
    metadata.st_flags = UInt32(SF_DATALESS)
    XCTAssertThrowsError(try FileImporter.requireLocalContent(metadata)) {
      XCTAssertEqual($0 as? ContentError, .unsafePath)
    }
  }

  func testReadFailureCategoriesDoNotAssumeCloudStorage() {
    XCTAssertEqual(FileImporter.sourceReadError(EACCES), .sourcePermissionDenied)
    XCTAssertEqual(FileImporter.sourceReadError(EPERM), .sourcePermissionDenied)
    XCTAssertEqual(FileImporter.sourceReadError(ENOENT), .sourceMissing)
    XCTAssertEqual(FileImporter.sourceReadError(ENOTDIR), .sourceMissing)
    XCTAssertEqual(FileImporter.sourceReadError(ELOOP), .unsafePath)
    XCTAssertEqual(FileImporter.sourceReadError(EIO), .unreadableFile)
  }

  func testMissingSelectedFileHasActionableError() throws {
    let root = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    XCTAssertThrowsError(try FileImporter.load(urls: [root.appendingPathComponent("missing.txt")])) {
      XCTAssertEqual(($0 as? ImportFailure)?.reason, .sourceMissing)
    }
  }

  func testPermissionDeniedIsDistinctForSelectedAndNestedFiles() throws {
    let root = try scratch()
    let file = root.appendingPathComponent("restricted.txt")
    defer {
      _ = chmod(file.path, 0o600)
      try? FileManager.default.removeItem(at: root)
    }
    try Data("synthetic permission fixture".utf8).write(to: file)
    XCTAssertEqual(chmod(file.path, 0), 0)
    for selection in [[file], [root]] {
      XCTAssertThrowsError(try FileImporter.load(urls: selection)) {
        XCTAssertEqual(($0 as? ImportFailure)?.reason, .sourcePermissionDenied)
      }
    }
  }

  func testSelectedSourceRejectsSymlinkAncestors() throws {
    let root = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    let real = root.appendingPathComponent("real")
    try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
    try Data("synthetic outside target".utf8).write(to: real.appendingPathComponent("note.txt"))
    let alias = root.appendingPathComponent("alias")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: real)
    XCTAssertThrowsError(try FileImporter.load(urls: [alias.appendingPathComponent("note.txt")]))
  }

  func testZIPRejectsFileAndExplicitDirectoryAncestorCollision() throws {
    for items in [
      [Entry("parent"), Entry("parent/child/", data: Data())],
      [Entry("parent/child/", data: Data()), Entry("parent")],
    ] {
      XCTAssertThrowsError(try FileImporter.readZIP(archive(items)))
    }
  }

  func testZIPRequiresCorrectDataDescriptor() throws {
    let missing = Entry("file.txt", flags: 8)
    XCTAssertThrowsError(try FileImporter.readZIP(archive([missing])))
    let wrong = Entry("file.txt", flags: 8, descriptor: Data(repeating: 0, count: 16))
    XCTAssertThrowsError(try FileImporter.readZIP(archive([wrong])))
  }

  func testZIPRejectsConflictingUnicodePathAndTruncatedExtras() throws {
    var extra = Data()
    extra.le(0x7075, bytes: 2)
    let dangerous = Data("../outside.txt".utf8)
    extra.le(UInt32(5 + dangerous.count), bytes: 2)
    extra.append(1)
    extra.le(crc(Data("safe.txt".utf8)), bytes: 4)
    extra.append(dangerous)
    XCTAssertThrowsError(try FileImporter.readZIP(archive([Entry("safe.txt", extra: extra)])))
    XCTAssertThrowsError(try FileImporter.readZIP(archive([Entry("safe.txt", extra: Data([1]))])))
  }

  func testTopLevelDirectoriesShareEntryBudget() throws {
    let root = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    let folders = ["a", "b"].map { root.appendingPathComponent($0) }
    for folder in folders {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    XCTAssertThrowsError(try FileImporter.load(urls: folders, limits: ImportLimits(maximumFiles: 1)))
  }

  func testPromptRejectsUnboundedRanges() throws {
    let selection = PromptSelection(
      path: "note.txt", content: "one", ranges: Array(repeating: 1...1, count: 10_001))
    XCTAssertThrowsError(try PromptComposer.compose(selections: [selection], allPaths: []))
  }

  func testPromptRejectsUnsafeTreeInsteadOfSilentlyDroppingIt() throws {
    XCTAssertThrowsError(
      try PromptComposer.compose(
        selections: [PromptSelection(path: "note.txt", content: "text")], allPaths: ["../secret"],
        options: PromptOptions(relatedFilesOnly: false)))
  }

  func testZIPAcceptsBothDescriptorEncodings() throws {
    for signature in [false, true] {
      var descriptor = Data()
      if signature { descriptor.le(0x08074b50, bytes: 4) }
      descriptor.le(crc(Data("abc".utf8)), bytes: 4)
      descriptor.le(3, bytes: 4); descriptor.le(3, bytes: 4)
      let result = try FileImporter.readZIP(archive([Entry("note.txt", flags: 8, descriptor: descriptor)]))
      XCTAssertEqual(result, [ImportedFile(path: "note.txt", data: Data("abc".utf8))])
    }
  }

  func testZIPRejectsUnicodeAndCaseFoldCollisions() throws {
    for names in [
      ["Readme.md", "README.md"], ["café.txt", "cafe\u{301}.txt"], ["Straße.txt", "STRASSE.txt"],
    ] {
      XCTAssertThrowsError(try FileImporter.readZIP(archive(names.map { Entry($0) })))
    }
    XCTAssertThrowsError(try FileImporter.safePath("safe\u{202e}txt"))
    XCTAssertThrowsError(try FileImporter.safePath("safe\u{2066}txt"))
  }

  func testZIPDirectoryEntryBudgetsAreGlobalAcrossArchives() throws {
    let root = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    let first = root.appendingPathComponent("first.zip")
    let second = root.appendingPathComponent("second.zip")
    try archive([Entry("a/", data: Data()), Entry("a/one.txt")]).write(to: first)
    try archive([Entry("b/", data: Data()), Entry("b/two.txt")]).write(to: second)
    XCTAssertThrowsError(try FileImporter.load(urls: [first, second], limits: ImportLimits(maximumFiles: 5)))
    XCTAssertEqual(
      try FileImporter.load(urls: [first, second], limits: ImportLimits(maximumFiles: 6)).count, 2)
  }

  func testZIPBoundsImplicitDirectoryNodesAndDishonestDeflateSize() throws {
    let nested = archive([Entry("a/b/file.txt")])
    XCTAssertThrowsError(try FileImporter.readZIP(nested, limits: ImportLimits(maximumFiles: 1)))
    XCTAssertEqual(try FileImporter.readZIP(nested, limits: ImportLimits(maximumFiles: 3)).count, 1)
    let fixture =
      "UEsDBBQAAAAIAEUJb11IyRFIDAAAAAoAAAAPAAAAbm90ZXMvcmVhZG1lLm1ky0jNyclXqMos4AIAUEsBAhQDFAAAAAgARQlvXUjJEUgMAAAACgAAAA8AAAAAAAAAAAAAAIABAAAAAG5vdGVzL3JlYWRtZS5tZFBLBQYAAAAAAQABAD0AAAA5AAAAAAA="
    var dishonest = try XCTUnwrap(Data(base64Encoded: fixture))
    dishonest[22] = 1
    dishonest[57 + 24] = 1
    XCTAssertThrowsError(try FileImporter.readZIP(dishonest)) { error in
      XCTAssertEqual(error as? ContentError, .invalidArchive)
    }
  }

  func testImportRejectsUnsafeLimitsWithoutArithmeticOverflow() throws {
    for limits in [
      ImportLimits(maximumFiles: -1), ImportLimits(maximumTotalBytes: Int.min),
      ImportLimits(maximumArchiveBytes: Int.max), ImportLimits(maximumFileBytes: Int.max),
    ] {
      XCTAssertThrowsError(try FileImporter.load(urls: [], limits: limits))
    }
  }

  func testRepeatedSuccessAndFailureReleaseDescriptorsAndPreserveSource() throws {
    let root = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    let directory = root.appendingPathComponent("source")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let original = Data("synthetic immutable source".utf8)
    let file = directory.appendingPathComponent("file.txt")
    try original.write(to: file)
    let link = root.appendingPathComponent("link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    _ = try FileImporter.load(urls: [directory])
    func descriptors() -> Int { (0..<512).reduce(0) { $0 + (fcntl(Int32($1), F_GETFD) >= 0 ? 1 : 0) } }
    let before = descriptors()
    for _ in 0..<50 {
      XCTAssertEqual(try FileImporter.load(urls: [directory]).first?.data, original)
      XCTAssertThrowsError(try FileImporter.load(urls: [link]))
    }
    XCTAssertEqual(descriptors(), before)
    XCTAssertEqual(try Data(contentsOf: file), original)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["file.txt"])
  }

  func testImportRejectsPipesWithoutBlockingAndBoundsRecursion() throws {
    let root = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    let pipe = root.appendingPathComponent("pipe")
    XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
    XCTAssertThrowsError(try FileImporter.load(urls: [pipe]))
    let deepRoot = root.appendingPathComponent("deep")
    var deep = deepRoot
    for _ in 0..<65 { deep.appendPathComponent("a") }
    try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
    XCTAssertThrowsError(try FileImporter.load(urls: [deepRoot]))
  }

  func testZIPMutationCorpusDoesNotEscapeBounds() throws {
    let original = archive([Entry("notes/one.txt"), Entry("notes/two.txt")])
    for offset in original.indices {
      var mutation = original
      mutation[offset] ^= 0xff
      do {
        let files = try FileImporter.readZIP(mutation)
        XCTAssertTrue(files.allSatisfy { $0.path.hasPrefix("notes/") && $0.data == Data("abc".utf8) })
      } catch { XCTAssertTrue(error is ContentError) }
    }
  }

  func testPromptPreflightsSnapshotAndExpandedOutputBudgets() throws {
    let text = String(repeating: "x", count: ImportLimits.default.maximumFileBytes)
    let repeated = Array(repeating: PromptSelection(path: "note.txt", content: text), count: 5)
    XCTAssertThrowsError(try PromptComposer.compose(selections: repeated, allPaths: []))
    let ticks = String(repeating: "`", count: PromptComposer.maximumOutputBytes / 2)
    XCTAssertThrowsError(
      try PromptComposer.compose(
        selections: [PromptSelection(path: "note.txt", content: ticks)], allPaths: [],
        options: PromptOptions(includeTree: false)))
    XCTAssertThrowsError(
      try PromptComposer.tree(paths: Array(repeating: "safe.txt", count: 10_001), depth: 1))
  }

  func testPromptLineScanningPreservesSparseSelectionsAndTrailingEmptyLine() throws {
    let text = String(repeating: "\n", count: 1_024 * 1_024) + "tail\n"
    let last = 1_024 * 1_024 + 1
    let result = try PromptComposer.compose(
      selections: [PromptSelection(path: "note.txt", content: text, ranges: [1...1, last...(last + 1)])],
      allPaths: [], options: PromptOptions(includeTree: false))
    XCTAssertTrue(result.contains("tail\n\n```"))
    XCTAssertLessThan(result.utf8.count, 200)
  }

  func testChatEnvelopeRejectsOversizedExternalPayloadAndSecret() throws {
    let key = SymmetricKey(size: .bits256)
    let secret = key.withUnsafeBytes { Data($0).base64EncodedString() }
    let bytes = Data(repeating: 65, count: ImportLimits.default.maximumFileBytes + 1)
    let sealed = try AES.GCM.seal(bytes, using: key, authenticating: Data("latchphrase.chat.v1".utf8))
    let payload = try XCTUnwrap(sealed.combined).base64EncodedString()
    XCTAssertThrowsError(try ChatEnvelope.open(payload: payload, secret: secret))
    XCTAssertThrowsError(
      try ChatEnvelope.open(payload: "AA==", secret: String(repeating: "A", count: 1_024 * 1_024))
    ) { error in
      XCTAssertEqual(error as? ContentError, .invalidEnvelope)
      XCTAssertFalse(error.localizedDescription.contains(secret))
    }
  }

  private func scratch() throws -> URL {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      "content-audit-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  func testZIPImportFiltersRulesAndReportsUnsafeMemberLocation() throws {
    let root = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("synthetic.zip")
    try archive([
      Entry("repo/.gitignore", data: Data("*.log\n".utf8)),
      Entry("repo/error.log"), Entry("repo/source.swift"), Entry("repo/.git/config"),
    ]).write(to: url)
    let filtered = try FileImporter.load(
      urls: [url], options: .init(respectGitignore: true, excludeGitMetadata: true))
    XCTAssertEqual(Set(filtered.map(\.path)), ["repo/.gitignore", "repo/source.swift"])
    XCTAssertEqual(try FileImporter.load(urls: [url]).count, 4)
    try archive([Entry("repo/escape", unixMode: 0xa1ff)]).write(to: url)
    XCTAssertThrowsError(try FileImporter.load(urls: [url], options: .init(respectGitignore: true))) {
      error in
      XCTAssertEqual((error as? ImportFailure)?.location, url.path + " → repo/escape")
      XCTAssertTrue((error as? ImportFailure)?.symbolicLink == true)
    }
  }

  private struct Entry {
    var path: String
    var data: Data
    var flags: UInt32
    var extra: Data
    var descriptor: Data
    var unixMode: UInt32
    init(
      _ path: String, data: Data = Data("abc".utf8), flags: UInt32 = 0, extra: Data = Data(),
      descriptor: Data = Data(), unixMode: UInt32 = 0x81a4
    ) {
      self.path = path; self.data = data; self.flags = flags; self.extra = extra
      self.descriptor = descriptor; self.unixMode = unixMode
    }
  }

  private func archive(_ entries: [Entry]) -> Data {
    var data = Data()
    var directory = Data()
    for entry in entries {
      let offset = data.count
      let name = Data(entry.path.utf8)
      data.le(0x04034b50, bytes: 4); data.le(20, bytes: 2); data.le(entry.flags, bytes: 2)
      data.le(0, bytes: 2); data.le(0, bytes: 4)
      data.le(entry.flags & 8 == 0 ? crc(entry.data) : 0, bytes: 4)
      data.le(entry.flags & 8 == 0 ? UInt32(entry.data.count) : 0, bytes: 4)
      data.le(entry.flags & 8 == 0 ? UInt32(entry.data.count) : 0, bytes: 4)
      data.le(UInt32(name.count), bytes: 2); data.le(UInt32(entry.extra.count), bytes: 2)
      data.append(name); data.append(entry.extra); data.append(entry.data); data.append(entry.descriptor)
      directory.le(0x02014b50, bytes: 4); directory.le(0x0314, bytes: 2); directory.le(20, bytes: 2)
      directory.le(entry.flags, bytes: 2); directory.le(0, bytes: 2); directory.le(0, bytes: 4)
      directory.le(crc(entry.data), bytes: 4); directory.le(UInt32(entry.data.count), bytes: 4)
      directory.le(UInt32(entry.data.count), bytes: 4); directory.le(UInt32(name.count), bytes: 2)
      directory.le(UInt32(entry.extra.count), bytes: 2); directory.le(0, bytes: 2)
      directory.le(0, bytes: 2); directory.le(0, bytes: 2); directory.le(entry.unixMode << 16, bytes: 4)
      directory.le(UInt32(offset), bytes: 4); directory.append(name); directory.append(entry.extra)
    }
    let offset = data.count
    data.append(directory)
    data.le(0x06054b50, bytes: 4); data.le(0, bytes: 2); data.le(0, bytes: 2)
    data.le(UInt32(entries.count), bytes: 2); data.le(UInt32(entries.count), bytes: 2)
    data.le(UInt32(directory.count), bytes: 4); data.le(UInt32(offset), bytes: 4); data.le(0, bytes: 2)
    return data
  }

  private func crc(_ data: Data) -> UInt32 {
    var value = UInt32.max
    for byte in data {
      value ^= UInt32(byte)
      for _ in 0..<8 { value = value & 1 == 1 ? (value >> 1) ^ 0xedb88320 : value >> 1 }
    }
    return ~value
  }
}

extension Data {
  fileprivate mutating func le(_ value: UInt32, bytes: Int) {
    for index in 0..<bytes { append(UInt8(truncatingIfNeeded: value >> (index * 8))) }
  }
}
