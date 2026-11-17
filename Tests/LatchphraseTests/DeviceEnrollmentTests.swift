import Foundation
import Security
import VaultCore
import XCTest

@testable import Latchphrase

final class DeviceEnrollmentTests: XCTestCase {
  private let password = "synthetic enrollment test passphrase"

  @MainActor
  func testFailedEnrollmentKeepsProjectRecoverableAndWarningAfterCreation() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = WorkspaceModel(rootURL: root) { _, _ in
      throw VaultKeychainError(status: errSecMissingEntitlement)
    }
    model.create(name: "Synthetic project", password: password, urls: [], remember: true)
    try await finished(model)
    let id = try XCTUnwrap(model.session?.id)
    XCTAssertNotNil(model.deviceUnlockIssue)
    // Ordinary sheet error handling cannot consume the enrollment warning during dismissal.
    XCTAssertNil(model.error)
    model.error = nil
    XCTAssertNotNil(model.deviceUnlockIssue)
    XCTAssertNotEqual(model.notice, L("Device unlock enabled."))
    model.shielded = true
    model.becameActive()
    XCTAssertNotNil(model.deviceUnlockIssue)
    XCTAssertTrue(model.lock())
    XCTAssertNil(model.deviceUnlockIssue)
    XCTAssertEqual(try model.store.unlock(id: id, password: password).name, "Synthetic project")
  }

  @MainActor
  func testCreationWaitsForEnrollmentAndSecurityLockRejectsLateResult() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let gate = EnrollmentGate()
    defer { gate.release.signal() }
    let model = WorkspaceModel(rootURL: root) { _, _ in
      gate.started.signal()
      guard gate.release.wait(timeout: .now() + 10) == .success else {
        throw VaultKeychainError(status: errSecUserCanceled)
      }
    }
    model.create(name: "Delayed enrollment", password: password, urls: [], remember: true)
    let started = await Task.detached { gate.waitForStart() }.value
    XCTAssertTrue(started)
    XCTAssertTrue(model.busy)
    XCTAssertNil(model.session, "Do not dismiss creation before enrollment finishes")
    model.requestSecurityLock()
    gate.release.signal()
    try await finished(model)
    XCTAssertNil(model.session)
    XCTAssertNil(model.deviceUnlockIssue)
    XCTAssertTrue(model.notice.isEmpty)
    let id = try XCTUnwrap(model.store.list().first?.id)
    XCTAssertEqual(try model.store.unlock(id: id, password: password).name, "Delayed enrollment")
  }

  @MainActor
  func testSuccessfulEnrollmentPublishesSuccessAndPasswordStillUnlocks() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let saved = SyntheticDeviceKey()
    let model = WorkspaceModel(rootURL: root) { key, id in saved.set(key, id) }
    model.create(name: "Enrolled project", password: password, urls: [], remember: true)
    try await finished(model)
    let id = try XCTUnwrap(model.session?.id)
    let (key, keyID) = try XCTUnwrap(saved.get())
    XCTAssertEqual(keyID, id)
    XCTAssertEqual(key.count, 32)
    XCTAssertNil(model.deviceUnlockIssue)
    XCTAssertEqual(model.notice, L("Device unlock enabled."))
    XCTAssertTrue(model.lock())
    XCTAssertEqual(try model.store.unlock(id: id, key: key).name, "Enrolled project")
    XCTAssertEqual(try model.store.unlock(id: id, password: password).name, "Enrolled project")
  }

  @MainActor
  private func finished(_ model: WorkspaceModel) async throws {
    let deadline = Date().addingTimeInterval(15)
    while model.busy && Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    XCTAssertFalse(model.busy)
  }
}

private final class EnrollmentGate: Sendable {
  let started = DispatchSemaphore(value: 0)
  let release = DispatchSemaphore(value: 0)
  func waitForStart() -> Bool { started.wait(timeout: .now() + 10) == .success }
}

private final class SyntheticDeviceKey: @unchecked Sendable {
  private let lock = NSLock()
  private var value: (Data, UUID)?
  func set(_ key: Data, _ id: UUID) { lock.withLock { value = (key, id) } }
  func get() -> (Data, UUID)? { lock.withLock { value } }
}
