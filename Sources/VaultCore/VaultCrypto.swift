import CArgon2
import CryptoKit
import Foundation
import Security

struct VaultKDF: Codable, Equatable, Sendable {
  let algorithm: String
  let version: Int
  let memoryKiB: UInt32
  let iterations: UInt32
  let parallelism: UInt32

  static let current = VaultKDF(
    algorithm: "argon2id", version: 19, memoryKiB: 65_536, iterations: 3, parallelism: 1)
}

enum VaultCrypto {
  static func random(_ count: Int) throws -> Data {
    var bytes = Data(count: count)
    let status = bytes.withUnsafeMutableBytes {
      SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!)
    }
    guard status == errSecSuccess else { throw VaultError.randomFailure }
    return bytes
  }

  static func derive(password: String, salt: Data, parameters: VaultKDF) throws -> SymmetricKey {
    guard parameters == .current, salt.count == 16, password.utf8.count <= 4096 else {
      throw VaultError.unsupportedFormat
    }
    var secret = Data(password.utf8)
    defer { secret.resetBytes(in: 0..<secret.count) }
    var output = Data(count: 32)
    let result = output.withUnsafeMutableBytes { destination in
      secret.withUnsafeBytes { source in
        salt.withUnsafeBytes { saltPointer in
          argon2id_hash_raw(
            parameters.iterations, parameters.memoryKiB, parameters.parallelism,
            source.baseAddress, source.count, saltPointer.baseAddress, saltPointer.count,
            destination.baseAddress, destination.count)
        }
      }
    }
    guard result == ARGON2_OK.rawValue else { throw VaultError.keyDerivationFailed }
    defer { output.resetBytes(in: 0..<output.count) }
    return SymmetricKey(data: output)
  }

  static func seal(_ data: Data, key: SymmetricKey, aad: Data) throws -> Data {
    let box = try AES.GCM.seal(data, using: key, authenticating: aad)
    guard let combined = box.combined else { throw VaultError.authenticationFailed }
    return combined
  }

  static func open(_ data: Data, key: SymmetricKey, aad: Data) throws -> Data {
    do {
      return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key, authenticating: aad)
    } catch { throw VaultError.authenticationFailed }
  }

  static func encode<T: Encodable>(_ value: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(value)
  }

  static func wrapAAD(id: UUID, salt: Data) -> Data {
    Data("latchphrase/v1/key/\(id.uuidString)/\(salt.base64EncodedString())".utf8)
  }
}
