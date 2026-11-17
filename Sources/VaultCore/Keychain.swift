import Foundation
import LocalAuthentication
import Security

public struct VaultKeychainError: Error, LocalizedError {
  public let status: OSStatus
  public init(status: OSStatus) { self.status = status }
  public var errorDescription: String? {
    switch status {
    case errSecMissingEntitlement:
      "This build cannot use protected device keys. Use your project password; device unlock needs a properly signed and provisioned app."
    case errSecItemNotFound:
      "No device key is saved for this project. Unlock with your project password, then enable device unlock in Settings."
    case errSecUserCanceled:
      "Device authentication was canceled. Try again or use your project password."
    case errSecNotAvailable, errSecInteractionNotAllowed:
      "The Mac Keychain is currently unavailable. Unlock your Mac and try again, or use your project password."
    default:
      "Device unlock is unavailable (Keychain \(status)). Keep using your project password."
    }
  }
}

public enum DeviceUnlockAvailability: Equatable, Sendable {
  case readyToEnroll, notEnrolled, enrolled, unavailable(OSStatus)

  public var canEnroll: Bool {
    switch self {
    case .readyToEnroll, .notEnrolled, .enrolled: true
    case .unavailable: false
    }
  }
}

/// Device convenience credentials never enter portable packages and always require system user presence.
public enum VaultKeychain {
  private static let service = "dev.piperliu.latchphrase.project-key.v1"

  private static func query(_ projectID: UUID) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: projectID.uuidString,
      kSecUseDataProtectionKeychain as String: true,
      kSecAttrSynchronizable as String: false,
    ]
  }

  public static func save(key: Data, projectID: UUID) throws {
    try save(key: key, projectID: projectID, client: SystemVaultKeychainClient())
  }

  static func save(key: Data, projectID: UUID, client: any VaultKeychainClient) throws {
    guard key.count == 32 else { throw VaultError.authenticationFailed }
    var error: Unmanaged<CFError>?
    guard
      let control = SecAccessControlCreateWithFlags(
        nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, &error)
    else {
      if let error { throw error.takeRetainedValue() as Error }
      throw VaultKeychainError(status: errSecParam)
    }
    let changes: [String: Any] = [
      kSecAttrAccessControl as String: control,
      kSecValueData as String: key,
      kSecAttrLabel as String: "Latchphrase project device unlock",
    ]
    var attributes = query(projectID)
    attributes.merge(changes) { _, replacement in replacement }
    var status = client.add(attributes)
    if status == errSecDuplicateItem {
      // Update in place: a failed or cancelled replacement must not delete a working key.
      status = client.update(query(projectID), attributes: changes)
    }
    guard status == errSecSuccess else { throw VaultKeychainError(status: status) }
  }

  public static func load(projectID: UUID, reason: String) throws -> Data {
    try load(projectID: projectID, reason: reason, client: SystemVaultKeychainClient())
  }

  static func load(projectID: UUID, reason: String, client: any VaultKeychainClient) throws -> Data {
    let context = LAContext()
    context.localizedReason = reason
    context.touchIDAuthenticationAllowableReuseDuration = 0
    var attributes = query(projectID)
    attributes[kSecReturnData as String] = true
    attributes[kSecMatchLimit as String] = kSecMatchLimitOne
    attributes[kSecUseAuthenticationContext as String] = context
    var result: CFTypeRef?
    let status = client.copyMatching(attributes, result: &result)
    context.invalidate()
    guard status == errSecSuccess else { throw VaultKeychainError(status: status) }
    guard let key = result as? Data, key.count == 32 else {
      throw VaultKeychainError(status: errSecDecode)
    }
    return key
  }

  public static func remove(projectID: UUID) throws {
    let status = SecItemDelete(query(projectID) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw VaultKeychainError(status: status)
    }
  }

  /// Read-only, noninteractive preflight. A missing item is distinct from an unsupported build.
  public static func availability(projectID: UUID? = nil) -> DeviceUnlockAvailability {
    var code: SecCode?
    var staticCode: SecStaticCode?
    var information: CFDictionary?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
      SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
      SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
        == errSecSuccess,
      let info = information as? [String: Any],
      let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any],
      hasKeychainIdentity(entitlements)
    else { return .unavailable(errSecMissingEntitlement) }
    guard let projectID else { return .readyToEnroll }
    return availability(projectID: projectID, client: SystemVaultKeychainClient())
  }

  static func hasKeychainIdentity(_ entitlements: [String: Any]) -> Bool {
    if let identifier = entitlements["com.apple.application-identifier"] as? String, !identifier.isEmpty {
      return true
    }
    return (entitlements["keychain-access-groups"] as? [String])?.contains { !$0.isEmpty } == true
  }

  static func availability(projectID: UUID, client: any VaultKeychainClient) -> DeviceUnlockAvailability {
    let context = LAContext()
    context.interactionNotAllowed = true
    defer { context.invalidate() }
    var attributes = query(projectID)
    attributes[kSecUseAuthenticationContext as String] = context
    attributes[kSecReturnAttributes as String] = true
    attributes[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    switch client.copyMatching(attributes, result: &result) {
    case errSecSuccess, errSecInteractionNotAllowed: return .enrolled
    case errSecItemNotFound: return .notEnrolled
    case let status: return .unavailable(status)
    }
  }
}

/// Injection stays local to an individual call; production has no mutable test backend.
protocol VaultKeychainClient {
  func add(_ attributes: [String: Any]) -> OSStatus
  func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus
  func copyMatching(_ query: [String: Any], result: UnsafeMutablePointer<CFTypeRef?>) -> OSStatus
}

private struct SystemVaultKeychainClient: VaultKeychainClient {
  func add(_ attributes: [String: Any]) -> OSStatus { SecItemAdd(attributes as CFDictionary, nil) }
  func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
    SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
  }
  func copyMatching(_ query: [String: Any], result: UnsafeMutablePointer<CFTypeRef?>) -> OSStatus {
    SecItemCopyMatching(query as CFDictionary, result)
  }
}
