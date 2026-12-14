import Foundation
import XCTest

@testable import ContentTools

final class ContentToolsTests: XCTestCase {
  func testImportsFolderWithoutWritingPlaintextCopies() throws {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(
      at: root.appendingPathComponent("nested"), withIntermediateDirectories: true)
    try Data("private text".utf8).write(to: root.appendingPathComponent("nested/note.md"))
    let files = try FileImporter.load(urls: [root])
    XCTAssertEqual(
      files, [ImportedFile(path: "\(root.lastPathComponent)/nested/note.md", data: Data("private text".utf8))]
    )
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["nested"])
  }

  func testRejectsDirectorySymlinksAndFileLimits() throws {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
      UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try Data("12345".utf8).write(to: root.appendingPathComponent("large.txt"))
    XCTAssertThrowsError(try FileImporter.load(urls: [root], limits: ImportLimits(maximumFileBytes: 4)))
    try FileManager.default.createSymbolicLink(
      at: root.appendingPathComponent("escape"), withDestinationURL: root)
    XCTAssertThrowsError(try FileImporter.load(urls: [root]))
  }

  func testReadsDeflatedZIPIncludingEmptyEntry() throws {
    let fixture =
      "UEsDBBQAAAAIAEUJb11IyRFIDAAAAAoAAAAPAAAAbm90ZXMvcmVhZG1lLm1ky0jNyclXqMos4AIAUEsBAhQDFAAAAAgARQlvXUjJEUgMAAAACgAAAA8AAAAAAAAAAAAAAIABAAAAAG5vdGVzL3JlYWRtZS5tZFBLBQYAAAAAAQABAD0AAAA5AAAAAAA="
    let files = try FileImporter.readZIP(XCTUnwrap(Data(base64Encoded: fixture)))
    XCTAssertEqual(files, [ImportedFile(path: "notes/readme.md", data: Data("hello zip\n".utf8))])
    let empty =
      "UEsDBBQAAAAIAEUJb10AAAAAAgAAAAAAAAAPAAAAbm90ZXMvcmVhZG1lLm1kAwBQSwECFAMUAAAACABFCW9dAAAAAAIAAAAAAAAADwAAAAAAAAAAAAAAgAEAAAAAbm90ZXMvcmVhZG1lLm1kUEsFBgAAAAABAAEAPQAAAC8AAAAAAA=="
    XCTAssertEqual(try FileImporter.readZIP(XCTUnwrap(Data(base64Encoded: empty))).first?.data, Data())
  }

  func testRejectsHostileArchivePathsAndLinks() throws {
    for path in ["../secret", "/tmp/secret", "a/../../secret", "a\\secret", "C:/secret", "a//b", "a/./b"] {
      XCTAssertThrowsError(try FileImporter.readZIP(zip(path: path)))
    }
    XCTAssertThrowsError(try FileImporter.readZIP(zip(path: "link", unixMode: 0xa1ff)))
    XCTAssertThrowsError(try FileImporter.readZIP(zip(path: "file", encrypted: true)))
    XCTAssertThrowsError(try FileImporter.readZIP(zip(path: "file", size: 0xffff_ffff)))
  }

  func testArchiveCRCAndExpansionLimits() throws {
    var archive = zip(path: "data.txt")
    archive[30 + "data.txt".utf8.count] ^= 1
    XCTAssertThrowsError(try FileImporter.readZIP(archive))
    XCTAssertThrowsError(
      try FileImporter.readZIP(zip(path: "data.txt"), limits: ImportLimits(maximumFileBytes: 2)))
    XCTAssertEqual(try FileImporter.readZIP(zip(path: "data.txt")).first?.data, Data("abc".utf8))
  }

  func testRejectsEveryTruncatedArchiveAndMismatchedLocalHeader() throws {
    let archive = zip(path: "data.txt")
    for count in 0..<archive.count {
      XCTAssertThrowsError(try FileImporter.readZIP(Data(archive.prefix(count))))
    }
    var wrongName = archive
    wrongName[30] = Character("x").asciiValue!
    XCTAssertThrowsError(try FileImporter.readZIP(wrongName))
    var wrongSize = archive
    wrongSize[22] = 2
    XCTAssertThrowsError(try FileImporter.readZIP(wrongSize))
  }

  func testPromptUsesRangesAndRelevantTree() throws {
    let selection = PromptSelection(path: "src/main.swift", content: "one\ntwo\nthree\nfour", ranges: [2...3])
    let result = try PromptComposer.compose(
      selections: [selection], allPaths: ["src/main.swift", "private/secret.txt"])
    XCTAssertTrue(result.contains("two\nthree"))
    XCTAssertFalse(result.contains("four"))
    XCTAssertFalse(result.contains("secret.txt"))
    XCTAssertTrue(result.contains("lines 2–3"))
    XCTAssertThrowsError(
      try PromptComposer.compose(
        selections: [PromptSelection(path: "a", content: "x", ranges: [2...3])], allPaths: []))
  }

  func testPromptMergesOverlapsAndEscapesFences() throws {
    let content = "a\n```\nc\nd"
    let result = try PromptComposer.compose(
      selections: [PromptSelection(path: "a.md", content: content, ranges: [1...2, 2...3])], allPaths: [],
      options: PromptOptions(includeTree: false))
    XCTAssertTrue(result.contains("````markdown"))
    XCTAssertTrue(result.contains("lines 1–3"))
    XCTAssertFalse(result.contains("lines 2–3"))
  }

  func testPromptPseudonymsAreConsistentAndStringsRemainVisible() throws {
    let result = try PromptComposer.compose(
      selections: [
        PromptSelection(
          path: "a.swift", content: "let secretName = 1\nprint(secretName)\nlet text = \"literal secret\"")
      ],
      allPaths: [], options: PromptOptions(includeTree: false, renameIdentifiers: true))
    XCTAssertFalse(result.contains("secretName"))
    XCTAssertTrue(result.contains("let symbol_1 = 1"))
    XCTAssertTrue(result.contains("print(symbol_1)"))
    XCTAssertTrue(result.contains("literal secret"))
  }

  func testChatEnvelopeRoundTripAndSeparateSecret() throws {
    let result = try ChatEnvelope.seal("私人 hello 👋")
    XCTAssertEqual(try ChatEnvelope.open(payload: result.payload, secret: result.secret), "私人 hello 👋")
    XCTAssertFalse(result.message.contains(result.secret))
    XCTAssertFalse(result.message.contains("私人"))
    let second = try ChatEnvelope.seal("私人 hello 👋")
    XCTAssertNotEqual(result.secret, second.secret)
    XCTAssertNotEqual(result.payload, second.payload)
    XCTAssertThrowsError(try ChatEnvelope.open(payload: result.payload, secret: second.secret))
    let convenience = try ChatEnvelope.seal("hello", mode: .includedKey)
    XCTAssertTrue(convenience.message.contains(convenience.secret))
    XCTAssertTrue(convenience.message.contains("obfuscation only"))
  }

  func testChatEnvelopeRejectsTampering() throws {
    let result = try ChatEnvelope.seal("sensitive")
    var bytes = try XCTUnwrap(Data(base64Encoded: result.payload))
    bytes[bytes.count - 1] ^= 1
    XCTAssertThrowsError(try ChatEnvelope.open(payload: bytes.base64EncodedString(), secret: result.secret))
    XCTAssertThrowsError(try ChatEnvelope.open(payload: "bad", secret: result.secret))
  }

  private func zip(path: String, unixMode: UInt32 = 0x81a4, encrypted: Bool = false, size: UInt32 = 3) -> Data
  {
    var output = Data()
    func append(_ value: UInt32, bytes: Int) {
      for index in 0..<bytes { output.append(UInt8(truncatingIfNeeded: value >> (index * 8))) }
    }
    let name = Data(path.utf8)
    append(0x04034b50, bytes: 4)
    append(20, bytes: 2)
    append(encrypted ? 1 : 0, bytes: 2)
    append(0, bytes: 2)
    append(0, bytes: 4)
    append(0x352441c2, bytes: 4)
    append(3, bytes: 4)
    append(size, bytes: 4)
    append(UInt32(name.count), bytes: 2)
    append(0, bytes: 2)
    output.append(name)
    output.append(Data("abc".utf8))
    let centralOffset = output.count
    append(0x02014b50, bytes: 4)
    append(0x0314, bytes: 2)
    append(20, bytes: 2)
    append(encrypted ? 1 : 0, bytes: 2)
    append(0, bytes: 2)
    append(0, bytes: 4)
    append(0x352441c2, bytes: 4)
    append(3, bytes: 4)
    append(size, bytes: 4)
    append(UInt32(name.count), bytes: 2)
    append(0, bytes: 2)
    append(0, bytes: 2)
    append(0, bytes: 2)
    append(0, bytes: 2)
    append(unixMode << 16, bytes: 4)
    append(0, bytes: 4)
    output.append(name)
    let centralSize = output.count - centralOffset
    append(0x06054b50, bytes: 4)
    append(0, bytes: 2)
    append(0, bytes: 2)
    append(1, bytes: 2)
    append(1, bytes: 2)
    append(UInt32(centralSize), bytes: 4)
    append(UInt32(centralOffset), bytes: 4)
    append(0, bytes: 2)
    return output
  }
}

final class CompactMessageTests: XCTestCase {
  func testCompactMessageNeedsIndependentKeyAndRejectsMalformedInputs() throws {
    let message = try ChatEnvelope.seal("selection only 🦉", compact: true)
    let payload = try ChatEnvelope.compactPayload(message.message)
    XCTAssertEqual(message.payload, payload)
    XCTAssertEqual(message.mode, .separateKey)
    XCTAssertFalse(message.message.contains(message.secret))
    XCTAssertFalse(message.message.contains("selection only"))
    XCTAssertEqual(try ChatEnvelope.open(payload: payload, secret: message.secret), "selection only 🦉")
    XCTAssertThrowsError(try ChatEnvelope.seal("test", mode: .includedKey, compact: true))
    XCTAssertThrowsError(try ChatEnvelope.compactPayload("latchphrase:v1:"))
    XCTAssertThrowsError(try ChatEnvelope.compactPayload(message.message + "\nprint(1)"))
    XCTAssertThrowsError(try ChatEnvelope.compactPayload("latchphrase:v2:" + payload))
    XCTAssertThrowsError(try ChatEnvelope.compactPayload(try ChatEnvelope.seal("test").message))
    let other = try ChatEnvelope.seal("different", compact: true)
    XCTAssertThrowsError(try ChatEnvelope.open(payload: payload, secret: other.secret))
  }
}
