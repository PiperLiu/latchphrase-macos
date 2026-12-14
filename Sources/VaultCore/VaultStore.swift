import CryptoKit
import Darwin
import Foundation
import OperationSupport

struct VaultEnvelope: Codable, Sendable {
  var catalog = VaultCatalog()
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
    let catalogHash = SHA256.hash(data: catalog.authenticationData).map { String(format: "%02x", $0) }
      .joined()
    return Data(
      "latchphrase/v\(version)/\(magic)/\(projectID.uuidString)/\(revision.uuidString)/\(salt.base64EncodedString())/\(headerHash)/\(catalogHash)/\(role)"
        .utf8)
  }
}

private struct VaultManifest: Codable {
  let name: String
  let allowedHosts: [String]
  let files: [Record]
  let directories: [String]

  struct Record: Codable {
    let id: UUID
    let path: String
    let size: Int
  }
}

public struct VaultStore: Sendable {
  public let rootURL: URL

  public init(rootURL: URL) { self.rootURL = rootURL }

  /// Reads only a bounded regular file; no path component may redirect through a symlink.
  public static func readPackage(at url: URL, progress: ProgressHandler? = nil) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let descriptor = open(try VaultFileIO.path(url), O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
    guard descriptor >= 0 else { throw VaultError.invalidPath }
    defer { close(descriptor) }
    return try VaultFileIO.read(descriptor: descriptor, progress: progress)
  }

  /// Checks the supported package wire shape, then writes using private ciphertext staging.
  public static func writePackage(data: Data, to url: URL) throws {
    _ = try decodeEnvelope(data, magic: "LATCHPHRASE-PACKAGE")
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let directory = try VaultFileIO.openDirectory(at: url.deletingLastPathComponent(), create: false)
    defer { close(directory) }
    // NSSavePanel grants the selected file, not arbitrary sibling temporary filenames.
    let stagingURL = try FileManager.default.url(
      for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
    let staging = try VaultFileIO.openDirectory(at: stagingURL, create: false, readable: true)
    defer {
      VaultFileIO.removeEmptyDirectory(at: stagingURL, matching: staging)
      close(staging)
    }
    guard fchmod(staging, 0o700) == 0 else { throw VaultError.invalidStore }
    try VaultFileIO.atomicWrite(
      data, directory: directory, name: url.lastPathComponent, stagingDirectory: staging)
  }

  public func list() throws -> [VaultDescriptor] {
    let directory = try openRoot()
    guard let stream = fdopendir(directory) else { close(directory); throw VaultError.invalidStore }
    defer { closedir(stream) }
    var projects: [VaultDescriptor] = []
    while let entry = readdir(stream) {
      let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
      }
      guard name.hasSuffix(".latchvault"), let id = UUID(uuidString: String(name.dropLast(11))) else {
        continue
      }
      var metadata = stat()
      guard fstatat(directory, name, &metadata, AT_SYMLINK_NOFOLLOW) == 0,
        metadata.st_mode & S_IFMT == S_IFREG
      else { continue }
      let modified = Date(
        timeIntervalSince1970: TimeInterval(metadata.st_mtimespec.tv_sec) + Double(
          metadata.st_mtimespec.tv_nsec) / 1_000_000_000)
      let catalog = VaultCatalog.read(directory: directory, filename: name)
      projects.append(
        VaultDescriptor(
          id: id, modified: modified, displayName: catalog?.displayName, passwordHint: catalog?.passwordHint))
    }
    return projects.sorted { $0.modified > $1.modified }
  }

  public func create(
    name: String, password: String, files: [VaultFile] = [], directories: [String] = [],
    showsNameWhenLocked: Bool = true, passwordHint: String = "", progress: ProgressHandler? = nil
  ) throws -> VaultSession {
    try validatePassword(password)
    try validateName(name)
    try VaultProjectMetadata.validateHint(passwordHint)
    try VaultProjectMetadata.checkDisclosure(
      name: name, visible: showsNameWhenLocked, hint: passwordHint, password: password)
    try VaultLimits.validate(files: files, directories: directories)
    let id = UUID()
    let key = try VaultCrypto.random(32)
    let salt = try VaultCrypto.random(16)
    progress?(WorkProgress(.derivingKey))
    let kek = try VaultCrypto.derive(password: password, salt: salt, parameters: .current)
    let wrappedKey = try VaultCrypto.seal(key, key: kek, aad: VaultCrypto.wrapAAD(id: id, salt: salt))
    let session = VaultSession(
      id: id, name: name, showsNameWhenLocked: showsNameWhenLocked,
      passwordHint: passwordHint.trimmingCharacters(in: .whitespaces), files: files, directories: directories,
      allowedHosts: [], key: key, salt: salt,
      wrappedKey: wrappedKey)
    try save(session, progress: progress)
    return session
  }

  public func unlock(id: UUID, password: String, progress: ProgressHandler? = nil) throws -> VaultSession {
    let envelope = try readEnvelope(id: id, progress: progress)
    progress?(WorkProgress(.derivingKey))
    let kek = try VaultCrypto.derive(password: password, salt: envelope.salt, parameters: envelope.kdf)
    let key = try VaultCrypto.open(
      envelope.wrappedKey, key: kek, aad: VaultCrypto.wrapAAD(id: envelope.projectID, salt: envelope.salt))
    return try decrypt(envelope, key: key, progress: progress)
  }

  public func unlock(id: UUID, key: Data, progress: ProgressHandler? = nil) throws -> VaultSession {
    try decrypt(readEnvelope(id: id, progress: progress), key: key, progress: progress)
  }

  public func save(_ session: VaultSession, progress: ProgressHandler? = nil) throws {
    let directory = try openRoot()
    defer { close(directory) }
    let data = try encrypt(session, magic: "LATCHPHRASE-VAULT", progress: progress)
    progress?(WorkProgress(.writingVault))
    try VaultFileIO.atomicWrite(data, directory: directory, name: session.id.uuidString + ".latchvault")
  }

  /// A fresh key and project identity keep an exported password independent of local device credentials.
  public func exportPackage(_ session: VaultSession, password: String, progress: ProgressHandler? = nil)
    throws -> Data
  {
    guard session.key.count == 32 else { throw VaultError.authenticationFailed }
    try validatePassword(password)
    let id = UUID()
    let key = try VaultCrypto.random(32)
    let salt = try VaultCrypto.random(16)
    progress?(WorkProgress(.derivingKey))
    let kek = try VaultCrypto.derive(password: password, salt: salt, parameters: .current)
    let wrappedKey = try VaultCrypto.seal(key, key: kek, aad: VaultCrypto.wrapAAD(id: id, salt: salt))
    let exported = VaultSession(
      id: id, name: session.name, showsNameWhenLocked: false, files: session.files,
      directories: session.directories, allowedHosts: [],
      key: key, salt: salt, wrappedKey: wrappedKey)
    return try encrypt(exported, magic: "LATCHPHRASE-PACKAGE", progress: progress)
  }

  public func importPackage(
    _ data: Data, password: String, localPassword: String? = nil, showsNameWhenLocked: Bool = false,
    passwordHint: String = "", progress: ProgressHandler? = nil
  ) throws
    -> VaultSession
  {
    progress?(WorkProgress(.verifyingPackage))
    let envelope = try Self.decodeEnvelope(data, magic: "LATCHPHRASE-PACKAGE")
    progress?(WorkProgress(.derivingKey))
    let kek = try VaultCrypto.derive(password: password, salt: envelope.salt, parameters: envelope.kdf)
    let key = try VaultCrypto.open(
      envelope.wrappedKey, key: kek, aad: VaultCrypto.wrapAAD(id: envelope.projectID, salt: envelope.salt))
    let imported = try decrypt(envelope, key: key, progress: progress)
    // Check both the package password and the new local password before persisting public fields.
    try VaultProjectMetadata.checkDisclosure(
      name: imported.name, visible: showsNameWhenLocked, hint: passwordHint, password: password)
    // Never adopt untrusted package network permissions or reuse a package key as a device key.
    return try create(
      name: imported.name, password: localPassword ?? password, files: imported.files,
      directories: imported.directories, showsNameWhenLocked: showsNameWhenLocked, passwordHint: passwordHint,
      progress: progress)
  }

  public func projectURL(id: UUID) -> URL {
    rootURL.appendingPathComponent(id.uuidString).appendingPathExtension("latchvault")
  }

  private func openRoot() throws -> Int32 {
    let directory = try VaultFileIO.openDirectory(at: rootURL, create: true, readable: true)
    guard fchmod(directory, 0o700) == 0 else { close(directory); throw VaultError.invalidStore }
    return directory
  }

  private func readEnvelope(id: UUID, progress: ProgressHandler? = nil) throws -> VaultEnvelope {
    let directory = try openRoot()
    defer { close(directory) }
    let descriptor = openat(
      directory, id.uuidString + ".latchvault", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    guard descriptor >= 0 else { throw VaultError.invalidStore }
    defer { close(descriptor) }
    let envelope = try Self.decodeEnvelope(
      VaultFileIO.read(descriptor: descriptor, progress: progress), magic: "LATCHPHRASE-VAULT")
    guard envelope.projectID == id else { throw VaultError.authenticationFailed }
    return envelope
  }

  private static func decodeEnvelope(_ data: Data, magic: String) throws -> VaultEnvelope {
    guard data.count <= VaultLimits.maximumEnvelopeBytes else { throw VaultError.limitExceeded }
    let envelope: VaultEnvelope
    do { envelope = try JSONDecoder().decode(VaultEnvelope.self, from: data) } catch {
      throw VaultError.unsupportedFormat
    }
    guard envelope.magic == magic, envelope.version == 3, envelope.kdf == .current,
      envelope.salt.count == 16, envelope.wrappedKey.count == 60,
      envelope.manifest.count >= 28, envelope.manifest.count <= 8 * 1024 * 1024,
      envelope.objects.count <= VaultLimits.maximumFiles,
      envelope.objects.allSatisfy({
        UUID(uuidString: $0.key) != nil && $0.value.count >= 28
          && $0.value.count <= VaultLimits.maximumFileBytes + 28
      })
    else { throw VaultError.unsupportedFormat }
    try envelope.catalog.validate()
    if magic == "LATCHPHRASE-PACKAGE" {
      // The package writer receives raw bytes. Do not forward fields a decoder could ignore
      // (including duplicate keys) or accept more object bytes than a project can hold.
      guard envelope.catalog == VaultCatalog(),
        envelope.objects.allSatisfy({ UUID(uuidString: $0.key)?.uuidString == $0.key }),
        envelope.objects.values.reduce(0, { $0 + $1.count - 28 }) <= VaultLimits.maximumProjectBytes,
        try VaultCrypto.encode(envelope) == data
      else { throw VaultError.unsupportedFormat }
    }
    return envelope
  }

  private func encrypt(_ session: VaultSession, magic: String, progress: ProgressHandler? = nil) throws
    -> Data
  {
    try validateName(session.name)
    try VaultProjectMetadata.validateHint(session.passwordHint)
    try VaultLimits.validate(files: session.files, directories: session.directories)
    guard session.key.count == 32, session.salt.count == 16, session.wrappedKey.count == 60,
      session.allowedHosts.count <= 128, session.allowedHosts.allSatisfy({ $0.utf8.count <= 253 })
    else { throw VaultError.unsupportedFormat }
    let key = SymmetricKey(data: session.key)
    let catalog =
      magic == "LATCHPHRASE-VAULT"
      ? VaultCatalog(
        displayName: session.showsNameWhenLocked ? session.name : nil,
        passwordHint: session.passwordHint.isEmpty ? nil : session.passwordHint)
      : VaultCatalog()
    let base = VaultEnvelope(
      catalog: catalog, magic: magic, version: 3, projectID: session.id, revision: UUID(),
      kdf: .current,
      salt: session.salt, wrappedKey: session.wrappedKey, manifest: Data(), objects: [:])
    var objects: [String: Data] = [:]
    progress?(WorkProgress(.encryptingFiles, completed: 0, total: session.files.count))
    for (index, file) in session.files.enumerated() {
      objects[file.id.uuidString] = try VaultCrypto.seal(
        file.data, key: key, aad: base.aad(role: "file/\(file.id.uuidString)"))
      progress?(WorkProgress(.encryptingFiles, completed: index + 1, total: session.files.count))
    }
    let manifest = VaultManifest(
      name: session.name, allowedHosts: session.allowedHosts,
      files: session.files.map { VaultManifest.Record(id: $0.id, path: $0.path, size: $0.data.count) },
      directories: session.directories)
    let manifestData = try VaultCrypto.encode(manifest)
    guard manifestData.count <= 8 * 1024 * 1024 - 28 else { throw VaultError.limitExceeded }
    let sealedManifest = try VaultCrypto.seal(manifestData, key: key, aad: base.aad(role: "manifest"))
    progress?(WorkProgress(.writingVault))
    let result = try VaultCrypto.encode(
      VaultEnvelope(
        catalog: base.catalog, magic: base.magic, version: base.version, projectID: base.projectID,
        revision: base.revision,
        kdf: base.kdf, salt: base.salt, wrappedKey: base.wrappedKey,
        manifest: sealedManifest, objects: objects))
    guard result.count <= VaultLimits.maximumEnvelopeBytes else { throw VaultError.limitExceeded }
    return result
  }

  private func decrypt(_ envelope: VaultEnvelope, key rawKey: Data, progress: ProgressHandler? = nil) throws
    -> VaultSession
  {
    guard rawKey.count == 32 else { throw VaultError.authenticationFailed }
    let key = SymmetricKey(data: rawKey)
    progress?(WorkProgress(.decryptingFiles))
    let manifestData = try VaultCrypto.open(envelope.manifest, key: key, aad: envelope.aad(role: "manifest"))
    let manifest: VaultManifest
    do { manifest = try JSONDecoder().decode(VaultManifest.self, from: manifestData) } catch {
      throw VaultError.unsupportedFormat
    }
    try validateName(manifest.name)
    guard envelope.catalog.displayName == nil || envelope.catalog.displayName == manifest.name else {
      throw VaultError.authenticationFailed
    }
    guard manifest.files.count == envelope.objects.count,
      manifest.allowedHosts.count <= 128, manifest.allowedHosts.allSatisfy({ $0.utf8.count <= 253 })
    else { throw VaultError.unsupportedFormat }
    var files: [VaultFile] = []
    var totalSize = 0
    progress?(WorkProgress(.decryptingFiles, completed: 0, total: manifest.files.count))
    for (index, record) in manifest.files.enumerated() {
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
      progress?(WorkProgress(.decryptingFiles, completed: index + 1, total: manifest.files.count))
    }
    try VaultLimits.validate(files: files, directories: manifest.directories)
    return VaultSession(
      id: envelope.projectID, name: manifest.name, showsNameWhenLocked: envelope.catalog.displayName != nil,
      passwordHint: envelope.catalog.passwordHint ?? "", files: files, directories: manifest.directories,
      allowedHosts: manifest.allowedHosts,
      key: rawKey, salt: envelope.salt, wrappedKey: envelope.wrappedKey)
  }

  private func validatePassword(_ password: String) throws {
    guard password.count >= 12, password.utf8.count <= 4096 else { throw VaultError.invalidPassword }
  }

  private func validateName(_ name: String) throws {
    try VaultProjectMetadata.validateName(name)
  }
}

extension VaultEnvelope {
  private enum CodingKeys: String, CodingKey, CaseIterable {
    case catalog, magic, version, projectID, revision, kdf, salt, wrappedKey, manifest, objects
  }

  init(from decoder: Decoder) throws {
    try VaultSchema.requireKeys(CodingKeys.allCases.map(\.rawValue), decoder: decoder)
    let values = try decoder.container(keyedBy: CodingKeys.self)
    catalog = try values.decode(VaultCatalog.self, forKey: .catalog)
    magic = try values.decode(String.self, forKey: .magic)
    version = try values.decode(Int.self, forKey: .version)
    projectID = try values.decode(UUID.self, forKey: .projectID)
    revision = try values.decode(UUID.self, forKey: .revision)
    kdf = try values.decode(VaultKDF.self, forKey: .kdf)
    salt = try values.decode(Data.self, forKey: .salt)
    wrappedKey = try values.decode(Data.self, forKey: .wrappedKey)
    manifest = try values.decode(Data.self, forKey: .manifest)
    objects = try values.decode([String: Data].self, forKey: .objects)
  }
}
