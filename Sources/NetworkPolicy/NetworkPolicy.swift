import Foundation

public enum NetworkPolicyError: Error, LocalizedError, Equatable, Sendable {
  case invalidHost
  case blockedHost
  case insecureURL
  case invalidPackage
  case uploadFailed(Int)
  case brokerUnavailable

  public var errorDescription: String? {
    switch self {
    case .invalidHost: "Enter a public hostname without a scheme, path, wildcard, or port."
    case .blockedHost: "This hostname is not in this project's allowlist."
    case .insecureURL:
      "Only HTTPS on port 443 is allowed. Local addresses, credentials, and fragments are blocked."
    case .invalidPackage: "Only a bounded encrypted Latchphrase package can be uploaded."
    case .uploadFailed(let status) where status == 0:
      "The upload did not complete. Check the URL and connection."
    case .uploadFailed(let status): "The destination rejected the upload (HTTP \(status))."
    case .brokerUnavailable:
      "The network service is unavailable. Open the packaged Latchphrase app and try again."
    }
  }
}

/// A per-operation capability, not a general-purpose browsing permission.
public enum NetworkPolicy {
  public static let maxPackageBytes = 192 * 1024 * 1024

  public static func canonicalHost(_ value: String) throws -> String {
    let host = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard host.utf8.count <= 253, host.utf8.count >= 4,
      host.unicodeScalars.allSatisfy({ $0.isASCII }), !host.hasSuffix("."),
      !host.contains(":"), !host.contains("/"), !host.contains("@"),
      !host.contains("*"), !host.contains("%"), !host.contains("\\")
    else { throw NetworkPolicyError.invalidHost }
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    guard labels.count >= 2,
      labels.allSatisfy({ label in
        !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-"
          && label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
      }), let last = labels.last,
      last.utf8.allSatisfy({ (97...122).contains($0) }), last.count >= 2,
      !["localhost", "local", "internal", "lan", "home", "test", "invalid"].contains(String(last)),
      host != "localhost.localdomain"
    else { throw NetworkPolicyError.invalidHost }
    return host
  }

  public static func validate(_ url: URL, allowedHosts: [String]) throws -> String {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      components.scheme?.lowercased() == "https", let rawHost = components.host,
      components.user == nil, components.password == nil, components.fragment == nil,
      components.port == nil || components.port == 443,
      url.absoluteString.utf8.count <= 16_384
    else { throw NetworkPolicyError.insecureURL }
    let host = try canonicalHost(rawHost)
    let canonical = try Set(allowedHosts.map(canonicalHost))
    guard canonical.count <= 64, canonical.contains(host) else { throw NetworkPolicyError.blockedHost }
    return host
  }
}

public struct UploadReceipt: Sendable, Equatable {
  public let host: String
  public let byteCount: Int
  public let statusCode: Int
  public init(host: String, byteCount: Int, statusCode: Int) {
    self.host = host
    self.byteCount = byteCount
    self.statusCode = statusCode
  }
}

extension NetworkPolicy {
  /// Checks the encrypted container's wire shape only; the broker intentionally has no decryption key.
  public static func validatePackage(_ data: Data) throws {
    guard data.count >= 100, data.count <= maxPackageBytes,
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      json["magic"] as? String == "LATCHPHRASE-PACKAGE", json["version"] as? Int == 1,
      let id = json["projectID"] as? String, UUID(uuidString: id) != nil,
      let revision = json["revision"] as? String, UUID(uuidString: revision) != nil,
      let salt = json["salt"] as? String, Data(base64Encoded: salt)?.count == 16,
      let wrapped = json["wrappedKey"] as? String, Data(base64Encoded: wrapped)?.count == 60,
      let manifest = json["manifest"] as? String,
      let manifestBytes = Data(base64Encoded: manifest), manifestBytes.count >= 28,
      let kdf = json["kdf"] as? [String: Any], kdf["algorithm"] as? String == "argon2id",
      kdf["version"] as? Int == 19, kdf["memoryKiB"] as? Int == 65536,
      kdf["iterations"] as? Int == 3, kdf["parallelism"] as? Int == 1,
      let objects = json["objects"] as? [String: String], objects.count <= 10_000,
      objects.allSatisfy({ id, value in
        UUID(uuidString: id) != nil && (Data(base64Encoded: value)?.count ?? 0) >= 28
      })
    else { throw NetworkPolicyError.invalidPackage }
  }
}
