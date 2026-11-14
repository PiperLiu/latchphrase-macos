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
    "magic": "LATCHPHRASE-PACKAGE", "version": 1,
    "projectID": UUID().uuidString, "revision": UUID().uuidString,
    "salt": Data(repeating: 0, count: 16).base64EncodedString(),
    "wrappedKey": Data(repeating: 0, count: 60).base64EncodedString(),
    "manifest": Data(repeating: 0, count: 28).base64EncodedString(),
    "kdf": ["algorithm": "argon2id", "version": 19, "memoryKiB": 65536, "iterations": 3, "parallelism": 1],
    "objects": [UUID().uuidString: Data(repeating: 0, count: 28).base64EncodedString()],
  ]
  try NetworkPolicy.validatePackage(JSONSerialization.data(withJSONObject: envelope))
  envelope["magic"] = "PLAINTEXT"
  #expect(throws: NetworkPolicyError.invalidPackage) {
    try NetworkPolicy.validatePackage(JSONSerialization.data(withJSONObject: envelope))
  }
  #expect(throws: NetworkPolicyError.invalidPackage) {
    try NetworkPolicy.validatePackage(Data("private message".utf8))
  }
}

@Test func realVaultExportPassesBrokerWireContract() throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let store = VaultStore(rootURL: directory)
  let session = try store.create(
    name: "Network contract fixture", password: "local-password-for-tests",
    files: [VaultFile(path: "notes.md", data: Data("PRIVATE_NETWORK_FIXTURE".utf8))])
  let package = try store.exportPackage(session, password: "separate-export-password")
  #expect(!String(decoding: package, as: UTF8.self).contains("PRIVATE_NETWORK_FIXTURE"))
  try NetworkPolicy.validatePackage(package)
}
