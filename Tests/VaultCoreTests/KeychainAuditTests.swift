import Foundation
import LocalAuthentication
import Security
import XCTest

@testable import VaultCore

final class KeychainAuditTests: XCTestCase {
  func testAvailabilityDistinguishesMissingCredentialFromKeychainFailureWithoutPrompting() {
    let cases: [(OSStatus, DeviceUnlockAvailability)] = [
      (errSecSuccess, .enrolled), (errSecInteractionNotAllowed, .enrolled),
      (errSecItemNotFound, .notEnrolled),
      (errSecMissingEntitlement, .unavailable(errSecMissingEntitlement)),
      (errSecNotAvailable, .unavailable(errSecNotAvailable)),
      (errSecAuthFailed, .unavailable(errSecAuthFailed)),
    ]
    for (status, expected) in cases {
      let client = KeychainFixture(key: nil)
      client.copyStatus = status
      let id = UUID()
      XCTAssertEqual(VaultKeychain.availability(projectID: id, client: client), expected)
      XCTAssertEqual(client.lastQuery?[kSecAttrAccount as String] as? String, id.uuidString)
      XCTAssertEqual(client.lastQuery?[kSecReturnAttributes as String] as? Bool, true)
      XCTAssertNil(client.lastQuery?[kSecReturnData as String])
      XCTAssertEqual(client.interactionDisabled, [true])
      XCTAssertEqual(client.updates, 0)
      XCTAssertNil(client.key)
    }
  }

  func testSandboxIdentityAloneDoesNotQualifyForProtectedKeychainAccess() {
    XCTAssertFalse(VaultKeychain.hasKeychainIdentity(["com.apple.security.app-sandbox": true]))
    XCTAssertFalse(VaultKeychain.hasKeychainIdentity(["com.apple.application-identifier": ""]))
    XCTAssertFalse(VaultKeychain.hasKeychainIdentity(["keychain-access-groups": [""]]))
    XCTAssertTrue(
      VaultKeychain.hasKeychainIdentity(["com.apple.application-identifier": "TESTTEAM01.test.app"]))
    XCTAssertTrue(VaultKeychain.hasKeychainIdentity(["keychain-access-groups": ["TESTTEAM01.test.app"]]))
    XCTAssertFalse(DeviceUnlockAvailability.unavailable(errSecMissingEntitlement).canEnroll)
    XCTAssertTrue(DeviceUnlockAvailability.notEnrolled.canEnroll)
  }

  func testFailedReenrollmentPreservesPreviouslyWorkingDeviceKey() throws {
    let oldKey = Data(repeating: 1, count: 32)
    let client = KeychainFixture(key: oldKey)
    client.updateStatus = errSecUserCanceled
    XCTAssertThrowsError(
      try VaultKeychain.save(key: Data(repeating: 2, count: 32), projectID: UUID(), client: client)
    ) {
      XCTAssertEqual(($0 as? VaultKeychainError)?.status, errSecUserCanceled)
    }
    XCTAssertEqual(client.key, oldKey, "Cancelling enrollment must not remove the existing device credential")
    XCTAssertEqual(client.updates, 1)
  }

  func testReenrollmentUpdatesOnlyScopedItemAndRetainsProtectedACL() throws {
    let id = UUID()
    let client = KeychainFixture(key: Data(repeating: 1, count: 32))
    let replacement = Data(repeating: 2, count: 32)
    try VaultKeychain.save(key: replacement, projectID: id, client: client)
    XCTAssertEqual(client.key, replacement)
    XCTAssertEqual(client.lastQuery?[kSecAttrAccount as String] as? String, id.uuidString)
    XCTAssertEqual(client.lastQuery?[kSecUseDataProtectionKeychain as String] as? Bool, true)
    XCTAssertEqual(client.lastQuery?[kSecAttrSynchronizable as String] as? Bool, false)
    XCTAssertNotNil(client.lastChanges?[kSecAttrAccessControl as String])
  }

  func testNewEnrollmentFailureDoesNotCreateCredentialOrFallback() throws {
    let client = KeychainFixture(key: nil)
    client.addStatus = errSecMissingEntitlement
    XCTAssertThrowsError(
      try VaultKeychain.save(key: Data(repeating: 9, count: 32), projectID: UUID(), client: client))
    XCTAssertNil(client.key)
    XCTAssertEqual(client.updates, 0)
  }

  func testMalformedKeychainSuccessAndCanceledRetrievalFailClosed() throws {
    for malformed in [Data(), Data(repeating: 1, count: 31), Data(repeating: 1, count: 33)] {
      let client = KeychainFixture(key: malformed)
      XCTAssertThrowsError(try VaultKeychain.load(projectID: UUID(), reason: "Test unlock", client: client)) {
        XCTAssertEqual(($0 as? VaultKeychainError)?.status, errSecDecode)
      }
    }
    let client = KeychainFixture(key: Data(repeating: 1, count: 32))
    client.copyStatus = errSecUserCanceled
    XCTAssertThrowsError(try VaultKeychain.load(projectID: UUID(), reason: "Test unlock", client: client)) {
      XCTAssertEqual(($0 as? VaultKeychainError)?.status, errSecUserCanceled)
    }
  }

  func testDiagnosticChecksPresenceAndDeletesOnlyItsOwnEntryEvenOnCancel() throws {
    for status in [errSecSuccess, errSecUserCanceled] {
      let client = KeychainFixture(key: nil)
      client.simulateProtectedKey = true
      client.copyStatus = status
      if status == errSecSuccess {
        try VaultKeychain.verifyUserPresence(reason: "Fixture", client: client)
      } else {
        XCTAssertThrowsError(try VaultKeychain.verifyUserPresence(reason: "Fixture", client: client)) {
          XCTAssertEqual(($0 as? VaultKeychainError)?.status, errSecUserCanceled)
        }
      }
      XCTAssertEqual(client.interactionDisabled, [true, false, true])
      XCTAssertEqual(client.reuseDurations, [0, 0, 0])
      XCTAssertEqual(client.deletions, 1)
      XCTAssertNil(client.key)
      XCTAssertTrue(
        (client.lastQuery?[kSecAttrService as String] as? String)?.hasSuffix(".diagnostic") == true)
    }
  }

  func testDiagnosticRefusesPreexistingAndUnprotectedItemsAndReportsCleanupFailure() {
    let previous = Data(repeating: 1, count: 32)
    let conflict = KeychainFixture(key: previous)
    XCTAssertThrowsError(try VaultKeychain.verifyUserPresence(reason: "Fixture", client: conflict))
    XCTAssertEqual(conflict.key, previous)
    XCTAssertEqual(conflict.updates, 0)
    XCTAssertEqual(conflict.deletions, 0)
    let unprotected = KeychainFixture(key: nil)
    XCTAssertThrowsError(try VaultKeychain.verifyUserPresence(reason: "Fixture", client: unprotected)) {
      XCTAssertEqual($0 as? VaultError, .authenticationFailed)
    }
    XCTAssertEqual(unprotected.deletions, 1)
    XCTAssertNil(unprotected.key)
    let failing = KeychainFixture(key: nil)
    failing.simulateProtectedKey = true
    failing.deleteStatus = errSecNotAvailable
    XCTAssertThrowsError(try VaultKeychain.verifyUserPresence(reason: "Fixture", client: failing)) {
      XCTAssertTrue($0 is VaultKeychain.DiagnosticCleanupError)
    }
  }

  func testDeviceKeyRetrievalHasFreshAuthenticationContext() throws {
    let client = KeychainFixture(key: Data(repeating: 3, count: 32))
    let id = UUID()
    _ = try VaultKeychain.load(projectID: id, reason: "First", client: client)
    _ = try VaultKeychain.load(projectID: id, reason: "Second", client: client)
    XCTAssertEqual(client.contexts.count, 2)
    XCTAssertFalse(client.contexts[0] === client.contexts[1])
    XCTAssertEqual(client.reuseDurations, [0, 0])
  }
}

/// Models Security.framework failures without enrolling a real credential or claiming biometric validation.
private final class KeychainFixture: VaultKeychainClient {
  var key: Data?
  var addStatus: OSStatus = errSecSuccess
  var updateStatus: OSStatus = errSecSuccess
  var copyStatus: OSStatus = errSecSuccess
  var updates = 0
  var deletions = 0
  var simulateProtectedKey = false
  var deleteStatus: OSStatus = errSecSuccess
  private var addedScope: [String: Any]?
  func delete(_ query: [String: Any]) -> OSStatus {
    deletions += 1
    for property in [kSecAttrService, kSecAttrAccount] {
      guard let created = addedScope?[property as String] as? String,
        created == query[property as String] as? String
      else { return errSecParam }
    }
    if deleteStatus == errSecSuccess { key = nil }
    return deleteStatus
  }
  var lastQuery: [String: Any]?
  var lastChanges: [String: Any]?
  var contexts: [LAContext] = []
  var reuseDurations: [TimeInterval] = []
  var interactionDisabled: [Bool] = []
  init(key: Data?) { self.key = key }

  func add(_ attributes: [String: Any]) -> OSStatus {
    if key != nil { return errSecDuplicateItem }
    guard addStatus == errSecSuccess else { return addStatus }
    addedScope = attributes
    key = attributes[kSecValueData as String] as? Data
    return errSecSuccess
  }
  func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
    updates += 1
    lastQuery = query
    lastChanges = attributes
    guard updateStatus == errSecSuccess else { return updateStatus }
    key = attributes[kSecValueData as String] as? Data
    return errSecSuccess
  }
  func copyMatching(_ query: [String: Any], result: UnsafeMutablePointer<CFTypeRef?>) -> OSStatus {
    lastQuery = query
    if let context = query[kSecUseAuthenticationContext as String] as? LAContext {
      contexts.append(context)
      reuseDurations.append(context.touchIDAuthenticationAllowableReuseDuration)
      interactionDisabled.append(context.interactionNotAllowed)
    }
    if deletions > 0, key == nil { return errSecItemNotFound }
    if simulateProtectedKey, interactionDisabled.last == true { return errSecInteractionNotAllowed }
    result.pointee = key as CFTypeRef?
    return copyStatus
  }
}
