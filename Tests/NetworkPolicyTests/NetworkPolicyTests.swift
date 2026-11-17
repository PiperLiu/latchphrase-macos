import Foundation
import NetworkPolicy
import Testing
import VaultCore

@Test func exactHostAllowlistDoesNotPermitSubdomainsOrSuffixConfusion() throws {
  let hosts = ["bucket.s3.amazonaws.com"]
  #expect(
    try NetworkPolicy.validate(
      URL(string: "https://bucket.s3.amazonaws.com/object?signature=x")!, allowedHosts: hosts) == hosts[0])
  #expect(throws: NetworkPolicyError.blockedHost) {
    try NetworkPolicy.validate(
      URL(string: "https://evil.bucket.s3.amazonaws.com/object")!, allowedHosts: hosts)
  }
  #expect(throws: NetworkPolicyError.blockedHost) {
    try NetworkPolicy.validate(
      URL(string: "https://bucket.s3.amazonaws.com.evil.com/object")!, allowedHosts: hosts)
  }
  #expect(throws: NetworkPolicyError.blockedHost) {
    try NetworkPolicy.validate(URL(string: "https://bucket.s3.amazonaws.com/object")!, allowedHosts: [])
  }
}

@Test func unsafeDestinationsAreRejected() {
  for destination in [
    "http://example.com/path", "https://user:pass@example.com/path", "https://example.com:8443/path",
    "https://example.com/path#fragment", "https://127.0.0.1/path", "https://[::1]/path",
    "https://localhost/path", "https://metadata.google.internal/path", "file:///private/tmp/file",
  ] {
    #expect(throws: (any Error).self) {
      try NetworkPolicy.validate(URL(string: destination)!, allowedHosts: ["example.com"])
    }
  }
}

@Test func hostnameCanonicalizationIsStrict() throws {
  #expect(try NetworkPolicy.canonicalHost(" Bucket.S3.AmazonAWS.com ") == "bucket.s3.amazonaws.com")
  for host in [
    "*.example.com", "https://example.com", "example.com/path", "example.com.", "-a.com", "a-.com", "a..com",
    "localhost", "foo.local", "1.2.3.4", "foo.invalid", "éxample.com",
  ] {
    #expect(throws: NetworkPolicyError.invalidHost) { try NetworkPolicy.canonicalHost(host) }
  }
}

@Test func onlyContainerShapedPayloadsPassBrokerBoundary() throws {
  var envelope: [String: Any] = [
    "magic": "LATCHPHRASE-PACKAGE", "version": 3,
    "catalog": ["displayName": NSNull(), "passwordHint": NSNull()],
    "projectID": UUID().uuidString, "revision": UUID().uuidString,
    "salt": Data(repeating: 0, count: 16).base64EncodedString(),
    "wrappedKey": Data(repeating: 0, count: 60).base64EncodedString(),
    "manifest": Data(repeating: 0, count: 28).base64EncodedString(),
    "kdf": ["algorithm": "argon2id", "version": 19, "memoryKiB": 65536, "iterations": 3, "parallelism": 1],
    "objects": [UUID().uuidString: Data(repeating: 0, count: 28).base64EncodedString()],
  ]
  try NetworkPolicy.validatePackage(
    JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys, .withoutEscapingSlashes]))
  envelope["magic"] = "PLAINTEXT"
  #expect(throws: NetworkPolicyError.invalidPackage) {
    try NetworkPolicy.validatePackage(
      JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys, .withoutEscapingSlashes]))
  }
  #expect(throws: NetworkPolicyError.invalidPackage) {
    try NetworkPolicy.validatePackage(Data("private message".utf8))
  }
}

@Test func realVaultExportPassesBrokerWireContract() throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = VaultStore(rootURL: directory)
  var session = try store.create(
    name: "Network contract fixture", password: "local-password-for-tests",
    files: [VaultFile(path: "notes.md", data: Data("PRIVATE_NETWORK_FIXTURE".utf8))])
  let package = try store.exportPackage(session, password: "separate-export-password")
  #expect(!String(decoding: package, as: UTF8.self).contains("PRIVATE_NETWORK_FIXTURE"))
  try NetworkPolicy.validatePackage(package)
  try session.addDirectory(path: "empty/child")
  let directoryPackage = try store.exportPackage(session, password: "separate-export-password")
  try NetworkPolicy.validatePackage(directoryPackage)
  let future = String(decoding: directoryPackage, as: UTF8.self)
    .replacingOccurrences(of: "\"version\":3,", with: "\"version\":4,")
  #expect(throws: NetworkPolicyError.invalidPackage) {
    try NetworkPolicy.validatePackage(Data(future.utf8))
  }
}

func syntheticPackage() throws -> Data {
  let json: [String: Any] = [
    "magic": "LATCHPHRASE-PACKAGE", "version": 3,
    "catalog": ["displayName": NSNull(), "passwordHint": NSNull()],
    "projectID": UUID().uuidString, "revision": UUID().uuidString,
    "salt": Data(repeating: 0, count: 16).base64EncodedString(),
    "wrappedKey": Data(repeating: 0, count: 60).base64EncodedString(),
    "manifest": Data(repeating: 0, count: 28).base64EncodedString(),
    "kdf": ["algorithm": "argon2id", "version": 19, "memoryKiB": 65536, "iterations": 3, "parallelism": 1],
    "objects": [UUID().uuidString: Data(repeating: 0, count: 28).base64EncodedString()],
  ]
  return try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes])
}

@Test func plaintextCovertFieldsAreRejected() throws {
  let package = try syntheticPackage()
  var json = try #require(JSONSerialization.jsonObject(with: package) as? [String: Any])
  json["plaintextLeak"] = "PRIVATE_UNKNOWN_FIELD_MARKER"
  #expect(throws: NetworkPolicyError.invalidPackage) {
    try NetworkPolicy.validatePackage(
      JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes]))
  }
  json.removeValue(forKey: "plaintextLeak")
  var kdf = try #require(json["kdf"] as? [String: Any])
  kdf["password"] = "PRIVATE_KDF_FIELD_MARKER"
  json["kdf"] = kdf
  #expect(throws: NetworkPolicyError.invalidPackage) {
    try NetworkPolicy.validatePackage(
      JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes]))
  }
}

@Test func duplicateKeysAndNonIntegerVersionsAreRejected() throws {
  let package = try syntheticPackage()
  let text = String(decoding: package, as: UTF8.self)
  let duplicate = text.replacingOccurrences(
    of: "{", with: "{\"version\":\"PRIVATE_DUPLICATE_MARKER\",", options: [],
    range: text.startIndex..<text.index(after: text.startIndex))
  #expect(throws: NetworkPolicyError.invalidPackage) {
    try NetworkPolicy.validatePackage(Data(duplicate.utf8))
  }
  for replacement in ["true", "3.0", "3e0", "1", "2", "4"] {
    let malformed = text.replacingOccurrences(of: "\"version\":3,", with: "\"version\":\(replacement),")
    #expect(throws: NetworkPolicyError.invalidPackage) {
      try NetworkPolicy.validatePackage(Data(malformed.utf8))
    }
  }
  #expect(throws: NetworkPolicyError.invalidPackage) {
    try NetworkPolicy.validatePackage(package + Data(" \n".utf8))
  }
}

@Test func duplicateAllowlistFloodAndLocalDomainAliasesAreRejected() {
  #expect(throws: NetworkPolicyError.blockedHost) {
    try NetworkPolicy.validate(
      URL(string: "https://example.com/upload")!, allowedHosts: Array(repeating: "example.com", count: 65))
  }
  for host in ["device.localdomain", "home.arpa", "router.home.arpa"] {
    #expect(throws: NetworkPolicyError.invalidHost) { try NetworkPolicy.canonicalHost(host) }
  }
}

@Test func oversizedEncryptedManifestIsRejectedBeforeTransport() throws {
  var json = try #require(JSONSerialization.jsonObject(with: syntheticPackage()) as? [String: Any])
  json["manifest"] = Data(repeating: 0, count: 8 * 1024 * 1024 + 1).base64EncodedString()
  let package = try JSONSerialization.data(
    withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes])
  #expect(throws: NetworkPolicyError.invalidPackage) { try NetworkPolicy.validatePackage(package) }
}

@Test func publicCatalogMetadataCannotCrossBrokerBoundary() throws {
  let original = try #require(JSONSerialization.jsonObject(with: syntheticPackage()) as? [String: Any])
  for catalog: [String: Any] in [
    ["displayName": "PUBLIC_TITLE", "passwordHint": NSNull()],
    ["displayName": NSNull(), "passwordHint": "PUBLIC_HINT"],
    ["displayName": NSNull()],
    ["displayName": NSNull(), "passwordHint": NSNull(), "extra": "leak"],
  ] {
    var json = original; json["catalog"] = catalog
    #expect(throws: NetworkPolicyError.invalidPackage) {
      try NetworkPolicy.validatePackage(
        JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes]))
    }
  }
}
