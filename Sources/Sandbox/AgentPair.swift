import CryptoKit
import Foundation

enum AgentCipher: UInt8, CaseIterable {
  case aes = 1
  case chacha = 2

  var title: String { self == .aes ? "AES-256-GCM" : "ChaCha20-Poly1305" }
}

/// Independent ephemeral keys per pairing. No project key, password or content enters the handshake.
struct AgentPair {
  typealias PrivateKey = Curve25519.KeyAgreement.PrivateKey
  static let hello: UInt8 = 1
  private static let read: UInt8 = 2
  let code: String
  private let payloadKey: SymmetricKey
  private let authenticationKey: SymmetricKey
  private let context: Data

  init(key: PrivateKey, peer: Data, channel: Int, server: Bool) throws {
    let publicKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peer)
    let shared = try key.sharedSecretFromKeyAgreement(with: publicKey)
    let own = key.publicKey.rawRepresentation
    let transcript = Data("Latchphrase/MCP/1/\(channel)/".utf8) + (server ? peer + own : own + peer)
    context = transcript
    func derive(_ purpose: String) -> SymmetricKey {
      shared.hkdfDerivedSymmetricKey(
        using: SHA256.self, salt: transcript, sharedInfo: Data(purpose.utf8), outputByteCount: 32)
    }
    payloadKey = derive("snapshot")
    authenticationKey = derive("authorization")
    let digits = derive("compare").withUnsafeBytes {
      $0.prefix(4).reduce(UInt64(0)) { $0 * 256 + UInt64($1) }
    }
    code = String(format: "%08llu", digits % 100_000_000)
  }

  var request: Data {
    Data([Self.read]) + Data(HMAC<SHA256>.authenticationCode(for: context, using: authenticationKey))
  }

  func accepts(_ request: Data) -> Bool {
    request.count == 33 && request.first == Self.read
      && HMAC<SHA256>.isValidAuthenticationCode(
        request.dropFirst(), authenticating: context, using: authenticationKey)
  }

  func seal(_ text: String, cipher: AgentCipher) throws -> Data {
    guard !text.isEmpty, text.utf8.count <= AgentChannel.maximumText else {
      throw AgentChannel.Failure.invalid
    }
    let header = Data([cipher.rawValue])
    let bytes = Data(text.utf8)
    switch cipher {
    case .aes:
      guard
        let combined = try AES.GCM.seal(bytes, using: payloadKey, authenticating: context + header).combined
      else { throw AgentChannel.Failure.invalid }
      return header + combined
    case .chacha:
      return try header + ChaChaPoly.seal(bytes, using: payloadKey, authenticating: context + header).combined
    }
  }

  func open(_ data: Data) throws -> String {
    guard let first = data.first, let cipher = AgentCipher(rawValue: first),
      data.count <= AgentChannel.maximumFrame
    else { throw AgentChannel.Failure.invalid }
    let box = Data(data.dropFirst())
    let aad = context + Data([first])
    let clear: Data
    switch cipher {
    case .aes:
      clear = try AES.GCM.open(AES.GCM.SealedBox(combined: box), using: payloadKey, authenticating: aad)
    case .chacha:
      clear = try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: box), using: payloadKey, authenticating: aad)
    }
    guard !clear.isEmpty, clear.count <= AgentChannel.maximumText,
      let result = String(data: clear, encoding: .utf8)
    else { throw AgentChannel.Failure.invalid }
    return result
  }
}
