import CryptoKit
import Darwin
import Foundation

struct VaultEnvelope: Codable, Sendable {
  let magic: String
  let version: Int
  let projectID: UUID
  let revision: UUID
  let kdf: VaultKDF
  let salt: Data
  let wrappedKey: Data
  let manifest: Data
  let objects: [String: Data]

  func aad(role: String) -> Data {
    let headerHash = SHA256.hash(data: wrappedKey).map { String(format: "%02x", $0) }.joined()
    return Data(
      "latchphrase/v1/\(magic)/\(projectID.uuidString)/\(revision.uuidString)/\(salt.base64EncodedString())/\(headerHash)/\(role)"
        .utf8)
  }
}

private struct VaultManifest: Codable {
  let name: String
  let allowedHosts: [String]
  let files: [Record]

  struct Record: Codable {
    let id: UUID
    let path: String
    let size: Int
  }
}

public struct VaultStore: Sendable {
  public let rootURL: URL

  public init(rootURL: URL) { self.rootURL = rootURL }

  /// Reads only a bounded regular file; symlinks and special files never become package input.
  public static func readPackage(at url: URL) throws -> Data {
    guard url.isFileURL else { throw VaultError.invalidPath }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    guard descriptor >= 0 else { throw VaultError.invalidPath }
    defer { close(descriptor) }
    var metadata = stat()
    guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG else {
      throw VaultError.invalidPath
    }
    guard metadata.st_size >= 0, metadata.st_size <= VaultLimits.maximumEnvelopeBytes else {
      throw VaultError.limitExceeded
    }
    var data = Data()
    data.reserveCapacity(Int(metadata.st_size))
    var buffer = [UInt8](repeating: 0, count: 65_536)
    while true {
      let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
      if count == 0 { break }
      if count < 0 {
        if errno == EINTR { continue }
        throw VaultError.invalidPath
      }
      guard data.count <= VaultLimits.maximumEnvelopeBytes - count else { throw VaultError.limitExceeded }
      data.append(contentsOf: buffer.prefix(count))
    }
    return data
  }

  public func list() throws -> [VaultDescriptor] {
    try prepareRoot()
    return try FileManager.default.contentsOfDirectory(
      at: rootURL,
      includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
    ).compactMap { url in
      guard url.pathExtension == "latchvault",
        let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent)
      else { return nil }
      let values = try url.resourceValues(forKeys: [
        .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
      ])
      guard values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
      return VaultDescriptor(id: id, modified: values.contentModificationDate ?? .distantPast)
    }.sorted { $0.modified > $1.modified }
  }

  public func create(name: String, password: String, files: [VaultFile] = []) throws -> VaultSession {
    try validatePassword(password)
    try validateName(name)
    try VaultLimits.validate(files: files)
    let id = UUID()
    let key = try VaultCrypto.random(32)
    let salt = try VaultCrypto.random(16)
    let kek = try VaultCrypto.derive(password: password, salt: salt, parameters: .current)
    let wrappedKey = try VaultCrypto.seal(key, key: kek, aad: VaultCrypto.wrapAAD(id: id, salt: salt))
    let session = VaultSession(
      id: id, name: name, files: files, allowedHosts: [], key: key, salt: salt, wrappedKey: wrappedKey)
    try save(session)
    return session
  }

  public func unlock(id: UUID, password: String) throws -> VaultSession {
    let envelope = try readEnvelope(id: id)
    let kek = try VaultCrypto.derive(password: password, salt: envelope.salt, parameters: envelope.kdf)
    let key = try VaultCrypto.open(
      envelope.wrappedKey, key: kek, aad: VaultCrypto.wrapAAD(id: envelope.projectID, salt: envelope.salt))
    return try decrypt(envelope, key: key)
  }

  public func unlock(id: UUID, key: Data) throws -> VaultSession {
    try decrypt(readEnvelope(id: id), key: key)
  }

  public func save(_ session: VaultSession) throws {
    try prepareRoot()
    let data = try encrypt(session, magic: "LATCHPHRASE-VAULT")
    let url = projectURL(id: session.id)
    if FileManager.default.fileExists(atPath: url.path) {
      let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
      guard values.isSymbolicLink != true, values.isRegularFile == true else { throw VaultError.invalidStore }
    }
    try data.write(to: url, options: [.atomic, .completeFileProtection])
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }

  /// A fresh key and project identity keep an exported password independent of local device credentials.
  public func exportPackage(_ session: VaultSession, password: String) throws -> Data {
    try validatePassword(password)
    let id = UUID()
    let key = try VaultCrypto.random(32)
    let salt = try VaultCrypto.random(16)
    let kek = try VaultCrypto.derive(password: password, salt: salt, parameters: .current)
    let wrappedKey = try VaultCrypto.seal(key, key: kek, aad: VaultCrypto.wrapAAD(id: id, salt: salt))
    let exported = VaultSession(
      id: id, name: session.name, files: session.files, allowedHosts: [],
      key: key, salt: salt, wrappedKey: wrappedKey)
    return try encrypt(exported, magic: "LATCHPHRASE-PACKAGE")
  }

  public func importPackage(_ data: Data, password: String, localPassword: String? = nil) throws
    -> VaultSession
  {
    let envelope = try decodeEnvelope(data, magic: "LATCHPHRASE-PACKAGE")
    let kek = try VaultCrypto.derive(password: password, salt: envelope.salt, parameters: envelope.kdf)
    let key = try VaultCrypto.open(
      envelope.wrappedKey, key: kek, aad: VaultCrypto.wrapAAD(id: envelope.projectID, salt: envelope.salt))
    let imported = try decrypt(envelope, key: key)
    // Never adopt untrusted package network permissions or reuse a package key as a device key.
    return try create(name: imported.name, password: localPassword ?? password, files: imported.files)
  }

  public func projectURL(id: UUID) -> URL {
    rootURL.appendingPathComponent(id.uuidString).appendingPathExtension("latchvault")
  }

  private func prepareRoot() throws {
    let manager = FileManager.default
    if !manager.fileExists(atPath: rootURL.path) {
      try manager.createDirectory(
        at: rootURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    let values = try rootURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
    guard values.isDirectory == true, values.isSymbolicLink != true else { throw VaultError.invalidStore }
    try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: rootURL.path)
  }

  private func readEnvelope(id: UUID) throws -> VaultEnvelope {
    try prepareRoot()
    let url = projectURL(id: id)
    let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
    guard values.isSymbolicLink != true, values.isRegularFile == true else { throw VaultError.invalidStore }
    guard let size = values.fileSize, size <= VaultLimits.maximumEnvelopeBytes else {
      throw VaultError.limitExceeded
    }
    let envelope = try decodeEnvelope(Self.readPackage(at: url), magic: "LATCHPHRASE-VAULT")
    guard envelope.projectID == id else { throw VaultError.authenticationFailed }
    return envelope
  }

  private func decodeEnvelope(_ data: Data, magic: String) throws -> VaultEnvelope {
    guard data.count <= VaultLimits.maximumEnvelopeBytes else { throw VaultError.limitExceeded }
    let envelope: VaultEnvelope
    do { envelope = try JSONDecoder().decode(VaultEnvelope.self, from: data) } catch {
      throw VaultError.unsupportedFormat
    }
    guard envelope.magic == magic, envelope.version == 1, envelope.kdf == .current,
      envelope.salt.count == 16, envelope.wrappedKey.count == 60,
      envelope.manifest.count >= 28, envelope.manifest.count <= 8 * 1024 * 1024,
      envelope.objects.count <= VaultLimits.maximumFiles,
      envelope.objects.allSatisfy({
        UUID(uuidString: $0.key) != nil && $0.value.count >= 28
          && $0.value.count <= VaultLimits.maximumFileBytes + 28
      })
    else { throw VaultError.unsupportedFormat }
    return envelope
  }

  private func encrypt(_ session: VaultSession, magic: String) throws -> Data {
    try validateName(session.name)
    try VaultLimits.validate(files: session.files)
    guard session.key.count == 32, session.salt.count == 16, session.wrappedKey.count == 60,
      session.allowedHosts.count <= 128, session.allowedHosts.allSatisfy({ $0.utf8.count <= 253 })
    else { throw VaultError.unsupportedFormat }
    let key = SymmetricKey(data: session.key)
    let base = VaultEnvelope(
      magic: magic, version: 1, projectID: session.id, revision: UUID(), kdf: .current,
      salt: session.salt, wrappedKey: session.wrappedKey, manifest: Data(), objects: [:])
    var objects: [String: Data] = [:]
    for file in session.files {
      objects[file.id.uuidString] = try VaultCrypto.seal(
        file.data, key: key, aad: base.aad(role: "file/\(file.id.uuidString)"))
    }
    let manifest = VaultManifest(
      name: session.name, allowedHosts: session.allowedHosts,
      files: session.files.map { VaultManifest.Record(id: $0.id, path: $0.path, size: $0.data.count) })
    let manifestData = try VaultCrypto.encode(manifest)
    guard manifestData.count <= 8 * 1024 * 1024 - 28 else { throw VaultError.limitExceeded }
    let sealedManifest = try VaultCrypto.seal(manifestData, key: key, aad: base.aad(role: "manifest"))
    let result = try VaultCrypto.encode(
      VaultEnvelope(
        magic: base.magic, version: base.version, projectID: base.projectID, revision: base.revision,
        kdf: base.kdf, salt: base.salt, wrappedKey: base.wrappedKey,
        manifest: sealedManifest, objects: objects))
    guard result.count <= VaultLimits.maximumEnvelopeBytes else { throw VaultError.limitExceeded }
    return result
  }

  private func decrypt(_ envelope: VaultEnvelope, key rawKey: Data) throws -> VaultSession {
    guard rawKey.count == 32 else { throw VaultError.authenticationFailed }
    let key = SymmetricKey(data: rawKey)
    let manifestData = try VaultCrypto.open(envelope.manifest, key: key, aad: envelope.aad(role: "manifest"))
    let manifest: VaultManifest
    do { manifest = try JSONDecoder().decode(VaultManifest.self, from: manifestData) } catch {
      throw VaultError.unsupportedFormat
    }
    try validateName(manifest.name)
    guard manifest.files.count == envelope.objects.count,
      manifest.allowedHosts.count <= 128, manifest.allowedHosts.allSatisfy({ $0.utf8.count <= 253 })
    else { throw VaultError.unsupportedFormat }
    var files: [VaultFile] = []
    var totalSize = 0
    for record in manifest.files {
      try VaultLimits.validate(path: record.path)
      guard record.size >= 0, record.size <= VaultLimits.maximumFileBytes else {
        throw VaultError.limitExceeded
      }
      totalSize += record.size
      guard totalSize <= VaultLimits.maximumProjectBytes else { throw VaultError.limitExceeded }
      guard let ciphertext = envelope.objects[record.id.uuidString] else {
        throw VaultError.authenticationFailed
      }
      let data = try VaultCrypto.open(
        ciphertext, key: key, aad: envelope.aad(role: "file/\(record.id.uuidString)"))
      guard data.count == record.size else { throw VaultError.authenticationFailed }
      files.append(VaultFile(id: record.id, path: record.path, data: data))
    }
    try VaultLimits.validate(files: files)
    return VaultSession(
      id: envelope.projectID, name: manifest.name, files: files, allowedHosts: manifest.allowedHosts,
      key: rawKey, salt: envelope.salt, wrappedKey: envelope.wrappedKey)
  }

  private func validatePassword(_ password: String) throws {
    guard password.count >= 12, password.utf8.count <= 4096 else { throw VaultError.invalidPassword }
  }

  private func validateName(_ name: String) throws {
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.utf8.count <= 512 else {
      throw VaultError.invalidPath
    }
  }
}
