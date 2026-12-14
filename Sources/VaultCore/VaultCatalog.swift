import Darwin
import Foundation

/// The only intentionally readable project fields. Never include credentials or file metadata here.
struct VaultCatalog: Codable, Sendable, Equatable {
  var displayName: String? = nil
  var passwordHint: String? = nil

  var authenticationData: Data {
    var result = Data()
    for value in [displayName, passwordHint] {
      result.append(value == nil ? 0 : 1)
      let bytes = Data((value ?? "").utf8)
      var length = UInt32(bytes.count).bigEndian
      withUnsafeBytes(of: &length) { result.append(contentsOf: $0) }
      result.append(bytes)
    }
    return result
  }

  func validate() throws {
    if let displayName { try VaultProjectMetadata.validateName(displayName) }
    if let passwordHint {
      try VaultProjectMetadata.validateHint(passwordHint)
      guard !passwordHint.isEmpty else { throw VaultError.unsupportedFormat }
    }
  }

  // Catalog is the first sorted JSON key. A bounded prefix is sufficient for a locked library;
  // opening the project authenticates it with the rest of the envelope before use.
  static let maximumPrefixBytes = 4096
  static func read(directory: Int32, filename: String) -> VaultCatalog? {
    let file = openat(directory, filename, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    guard file >= 0 else { return nil }
    defer { close(file) }
    var metadata = stat()
    guard fstat(file, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
      metadata.st_size <= VaultLimits.maximumEnvelopeBytes
    else { return nil }
    var bytes = [UInt8](repeating: 0, count: maximumPrefixBytes)
    var count: Int
    repeat { count = pread(file, &bytes, bytes.count, 0) } while count < 0 && errno == EINTR
    guard count > 0 else { return nil }
    return decodePrefix(Data(bytes.prefix(count)))
  }

  static func decodePrefix(_ data: Data) -> VaultCatalog? {
    let prefix = Array(#"{"catalog":"#.utf8)
    let bytes = Array(data.prefix(maximumPrefixBytes))
    guard bytes.starts(with: prefix), bytes.count > prefix.count, bytes[prefix.count] == 123 else {
      return nil
    }
    var depth = 0, quoted = false, escaped = false
    for index in prefix.count..<bytes.count {
      let byte = bytes[index]
      if quoted {
        if escaped {
          escaped = false
        } else if byte == 92 {
          escaped = true
        } else if byte == 34 {
          quoted = false
        }
      } else {
        if byte == 34 {
          quoted = true
        } else if byte == 123 {
          depth += 1
        } else if byte == 125 {
          depth -= 1
          if depth == 0 {
            let encoded = Data(bytes[prefix.count...index])
            guard index + 1 < bytes.count, bytes[index + 1] == 44,
              let catalog = try? JSONDecoder().decode(Self.self, from: encoded),
              (try? catalog.validate()) != nil,
              (try? VaultCrypto.encode(catalog)) == encoded
            else { return nil }
            return catalog
          }
        }
      }
    }
    return nil
  }

  private enum CodingKeys: String, CodingKey, CaseIterable { case displayName, passwordHint }
  init(displayName: String? = nil, passwordHint: String? = nil) {
    self.displayName = displayName; self.passwordHint = passwordHint
  }
  init(from decoder: Decoder) throws {
    try VaultSchema.requireKeys(CodingKeys.allCases.map(\.rawValue), decoder: decoder)
    let values = try decoder.container(keyedBy: CodingKeys.self)
    displayName = try values.decodeIfPresent(String.self, forKey: .displayName)
    passwordHint = try values.decodeIfPresent(String.self, forKey: .passwordHint)
  }
  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(displayName, forKey: .displayName)
    try values.encode(passwordHint, forKey: .passwordHint)
  }
}

public enum VaultProjectMetadata {
  public static func validateName(_ name: String) throws {
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      name.utf8.count <= 512, isSingleLine(name)
    else { throw VaultError.invalidProjectName }
  }
  public static func validateHint(_ hint: String) throws {
    guard hint.count <= 128, hint.utf8.count <= 512, isSingleLine(hint) else {
      throw VaultError.invalidPasswordHint
    }
  }
  /// Only while the user supplies a password. Do not keep another verifier in the open session.
  static func checkDisclosure(name: String, visible: Bool, hint: String, password: String) throws {
    guard !password.isEmpty else { return }
    if hint.contains(password) || (visible && name.contains(password)) {
      throw VaultError.credentialInCatalog
    }
  }

  private static func isSingleLine(_ value: String) -> Bool {
    !value.unicodeScalars.contains {
      CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0)
        || (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value)
    }
  }
}
