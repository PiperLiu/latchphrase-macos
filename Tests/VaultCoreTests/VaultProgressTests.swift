import Foundation
import OperationSupport
import XCTest

@testable import VaultCore

final class VaultProgressTests: XCTestCase {
  func testProgressTracksAuthenticatedRoundTripWithoutLeakingFileNames() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VaultStore(rootURL: root)
    let events = Recorder()
    let progress: ProgressHandler = { events.append($0) }
    let session = try store.create(
      name: "Synthetic", password: "synthetic progress passphrase",
      files: [
        VaultFile(path: "private.txt", data: Data("private payload".utf8)),
        VaultFile(path: "second.txt", data: Data()),
      ], progress: progress)
    XCTAssertTrue(events.values.contains { $0.stage == .derivingKey && $0.fraction == nil })
    XCTAssertEqual(events.values.filter { $0.stage == .encryptingFiles }.map(\.completed), [0, 1, 2])
    events.clear()
    let recovered = try store.unlock(
      id: session.id, password: "synthetic progress passphrase", progress: progress)
    XCTAssertEqual(recovered.files, session.files)
    XCTAssertEqual(
      events.values.filter { $0.stage == .decryptingFiles && $0.total != nil }.map(\.completed), [0, 1, 2])
    XCTAssertTrue(events.values.allSatisfy { $0.path == nil })
    events.clear()
    XCTAssertThrowsError(try store.unlock(id: session.id, password: "wrong password", progress: progress))
    XCTAssertFalse(events.values.contains { $0.stage == .decryptingFiles })
    let package = try store.exportPackage(
      session, password: "synthetic portable passphrase", progress: progress)
    let imported = try store.importPackage(
      package, password: "synthetic portable passphrase", progress: progress)
    XCTAssertEqual(imported.files, session.files)
  }
}

private final class Recorder: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: [WorkProgress] = []
  func append(_ value: WorkProgress) { lock.withLock { stored.append(value) } }
  func clear() { lock.withLock { stored = [] } }
  var values: [WorkProgress] { lock.withLock { stored } }
}
