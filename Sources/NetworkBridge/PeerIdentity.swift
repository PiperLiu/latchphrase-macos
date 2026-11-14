import Foundation
import NetworkPolicy
import Security

/// Both the installed app and helper must have a valid Developer ID signature from the same team.
/// Never trust a replacement helper merely because its own newly generated cdhash is readable.
public enum PeerIdentity {
  public static func requirement(for bundleURL: URL) throws -> String {
    let parent = try staticCode(at: Bundle.main.bundleURL)
    let developerID =
      "anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
    try validate(parent, against: developerID)
    var information: CFDictionary?
    guard SecCodeCopySigningInformation(parent, [], &information) == errSecSuccess,
      let values = information as? [String: Any],
      let team = values[kSecCodeInfoTeamIdentifier as String] as? String,
      team.utf8.count == 10,
      team.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) })
    else { throw NetworkPolicyError.uploadUnavailable }
    let helper = try staticCode(at: bundleURL)
    let requirement =
      "identifier \"dev.piperliu.latchphrase.NetworkBroker\" and \(developerID) and certificate leaf[subject.OU] = \"\(team)\""
    try validate(helper, against: requirement)
    return requirement
  }

  private static func staticCode(at url: URL) throws -> SecStaticCode {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
      throw NetworkPolicyError.brokerUnavailable
    }
    return code
  }

  private static func validate(_ code: SecStaticCode, against expression: String) throws {
    var requirement: SecRequirement?
    guard SecRequirementCreateWithString(expression as CFString, [], &requirement) == errSecSuccess,
      let requirement, SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
    else { throw NetworkPolicyError.uploadUnavailable }
  }
}
