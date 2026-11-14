import Foundation
import NetworkPolicy
import Security

/// Derive the exact installed peer's requirement, including ad-hoc cdhash in local builds.
/// This prevents a process with only a matching bundle identifier from using the capability.
public enum PeerIdentity {
  public static func requirement(for bundleURL: URL) throws -> String {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &code) == errSecSuccess,
      let code
    else { throw NetworkPolicyError.brokerUnavailable }
    var requirement: SecRequirement?
    guard SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess,
      let requirement
    else { throw NetworkPolicyError.brokerUnavailable }
    var text: CFString?
    guard SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text else {
      throw NetworkPolicyError.brokerUnavailable
    }
    return text as String
  }
}
