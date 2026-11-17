import CoreFoundation
import Foundation

public enum NetworkPolicyError: Error, LocalizedError, Equatable, Sendable {
  case invalidHost
  case blockedHost
  case insecureURL
  case invalidPackage
  case uploadFailed(Int)
  case brokerUnavailable
  case uploadUnavailable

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
    case .uploadUnavailable:
      "Network uploads require a trusted Developer ID build. This local build remains offline."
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
      !host.hasSuffix(".localdomain"), host != "home.arpa", !host.hasSuffix(".home.arpa")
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
    guard allowedHosts.count <= 64 else { throw NetworkPolicyError.blockedHost }
    let canonical = try Set(allowedHosts.map(canonicalHost))
    guard canonical.contains(host) else { throw NetworkPolicyError.blockedHost }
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
  /// Validate the exact wire format. This cannot authenticate ciphertext without a vault key.
  public static func validatePackage(_ data: Data) throws {
    _ = try validatedPackage(data)
  }

  /// Reject ignored fields and noncanonical JSON, including duplicate-key payload smuggling.
  /// Only these returned bytes may be handed to the network transport.
  public static func validatedPackage(_ data: Data) throws -> Data {
    let topKeys: Set<String> = [
      "catalog", "magic", "version", "projectID", "revision", "kdf", "salt", "wrappedKey", "manifest",
      "objects",
    ]
    let kdfKeys: Set<String> = ["algorithm", "version", "memoryKiB", "iterations", "parallelism"]
    guard data.count >= 100, data.count <= maxPackageBytes,
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      Set(json.keys) == topKeys,
      json["magic"] as? String == "LATCHPHRASE-PACKAGE",
      integer(json["version"], equals: 3),
      let catalog = json["catalog"] as? [String: Any], Set(catalog.keys) == ["displayName", "passwordHint"],
      catalog["displayName"] is NSNull, catalog["passwordHint"] is NSNull,
      let id = json["projectID"] as? String, UUID(uuidString: id)?.uuidString == id,
      let revision = json["revision"] as? String, UUID(uuidString: revision)?.uuidString == revision,
      let salt = canonicalBase64(json["salt"]), salt.count == 16,
      let wrapped = canonicalBase64(json["wrappedKey"]), wrapped.count == 60,
      let manifest = canonicalBase64(json["manifest"]), (28...(8 * 1024 * 1024)).contains(manifest.count),
      let kdf = json["kdf"] as? [String: Any], Set(kdf.keys) == kdfKeys,
      kdf["algorithm"] as? String == "argon2id", integer(kdf["version"], equals: 19),
      integer(kdf["memoryKiB"], equals: 65536), integer(kdf["iterations"], equals: 3),
      integer(kdf["parallelism"], equals: 1),
      let objects = json["objects"] as? [String: String], objects.count <= 10_000
    else { throw NetworkPolicyError.invalidPackage }
    var totalBytes = 0
    for (id, encoded) in objects {
      guard UUID(uuidString: id)?.uuidString == id,
        let ciphertext = canonicalBase64(encoded), (28...(32 * 1024 * 1024 + 28)).contains(ciphertext.count)
      else { throw NetworkPolicyError.invalidPackage }
      totalBytes += ciphertext.count - 28
      guard totalBytes <= 128 * 1024 * 1024 else { throw NetworkPolicyError.invalidPackage }
    }
    let canonical = try JSONSerialization.data(
      withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes])
    guard canonical == data else { throw NetworkPolicyError.invalidPackage }
    return canonical
  }

  private static func integer(_ value: Any?, equals expected: Int) -> Bool {
    guard let number = value as? NSNumber, CFGetTypeID(number) == CFNumberGetTypeID(),
      !["f", "d"].contains(String(cString: number.objCType))
    else { return false }
    return number.int64Value == Int64(expected)
  }

  private static func canonicalBase64(_ value: Any?) -> Data? {
    guard let string = value as? String, let data = Data(base64Encoded: string),
      data.base64EncodedString() == string
    else { return nil }
    return data
  }
}
