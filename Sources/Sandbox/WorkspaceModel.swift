import AppKit
import Combine
import ContentTools
import Foundation
import NetworkBridge
import NetworkPolicy
import VaultCore

@MainActor
final class WorkspaceModel: ObservableObject {
  static let shared = WorkspaceModel()
  let store: VaultStore
  let broker = BrokerClient()
  var uploadTask: Task<Void, Never>?
  private(set) var securityGeneration: UInt64 = 0
  @Published var projects: [VaultDescriptor] = []
  @Published var session: VaultSession?
  @Published var selectedID: UUID?
  @Published var openIDs: [UUID] = []
  @Published var text = ""
  @Published var dirty = false
  @Published var busy = false {
    didSet { if !busy && pendingSecurityLock { requestSecurityLock() } }
  }
  private(set) var pendingSecurityLock = false
  @Published var error: String?
  @Published var notice = ""
  @Published var shielded = false
  @Published var inspector = false
  @Published var promptSelections: [PromptSelection] = []
  @Published var selectedRanges: [ClosedRange<Int>] = []
  @Published var uploadInProgress = false
  @Published var networkEvents: [String] = []
  var saveTask: Task<Void, Never>?
  var lastActivity = Date()
  var file: VaultFile? { session?.files.first { $0.id == selectedID } }
  var files: [VaultFile] {
    session?.files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending } ?? []
  }
  var workspaceVisible: Bool { session != nil && !shielded }
  var textIsEditable: Bool {
    file.flatMap { String(data: $0.data, encoding: .utf8) } != nil && (file?.data.count ?? 0) <= 2_000_000
  }

  init(rootURL: URL? = nil) {
    let root =
      rootURL
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Latchphrase/Vaults", isDirectory: true)
    store = VaultStore(rootURL: root)
    refresh()
  }

  func refresh() { do { projects = try store.list() } catch { self.error = L(error.localizedDescription) } }
  func install(_ value: VaultSession) {
    guard !pendingSecurityLock else { refresh(); return }
    session = value; openIDs = []; selectedID = nil; promptSelections = []; networkEvents = []
    text = ""; selectedRanges = []; notice = ""; inspector = false
    shielded = !(NSApp?.isActive ?? false); dirty = false; lastActivity = Date()
    if let first = files.first {
      selectedID = first.id; openIDs = [first.id]
      text = String(data: first.data, encoding: .utf8) ?? ""
    }
    refresh()
  }
  func create(name: String, password: String, urls: [URL], remember: Bool) {
    guard !busy, !pendingSecurityLock else { return }
    busy = true
    let vaultStore = store
    Task {
      do {
        let result = try await Task.detached {
          let imported = try FileImporter.load(urls: urls)
          let files = imported.map { VaultFile(path: $0.path, data: $0.data) }
          return try vaultStore.create(name: name, password: password, files: files)
        }.value
        install(result)
        if remember, session?.id == result.id, !pendingSecurityLock {
          await enrollDeviceKey(key: result.deviceKey, projectID: result.id)
        }
      } catch { self.error = L(error.localizedDescription) }
      busy = false
    }
  }
  func unlock(_ id: UUID, password: String, useDevice: Bool = false) {
    guard !busy, !pendingSecurityLock else { return }
    busy = true
    let vaultStore = store
    Task {
      do {
        let result = try await Task.detached {
          if useDevice {
            let key = try VaultKeychain.load(projectID: id, reason: "Unlock encrypted project")
            return try vaultStore.unlock(id: id, key: key)
          }
          return try vaultStore.unlock(id: id, password: password)
        }.value
        install(result)
      } catch { self.error = L(error.localizedDescription) }
      busy = false
    }
  }
  func importPackage(url: URL, password: String, localPassword: String) {
    guard !busy, !pendingSecurityLock else { return }
    busy = true
    let vaultStore = store
    Task {
      do {
        let result = try await Task.detached {
          let data = try VaultStore.readPackage(at: url)
          return try vaultStore.importPackage(
            data, password: password, localPassword: localPassword.isEmpty ? nil : localPassword)
        }.value
        install(result)
      } catch { self.error = L(error.localizedDescription) }
      busy = false
    }
  }
  func addFiles(_ urls: [URL]) {
    guard !busy, !pendingSecurityLock, session != nil, save() else { return }
    busy = true
    Task {
      do {
        let imported = try await Task.detached { try FileImporter.load(urls: urls) }.value
        guard var next = session else { busy = false; return }
        for file in imported { try next.add(path: file.path, data: file.data) }
        try store.save(next)
        session = next
        if selectedID == nil, let first = files.first {
          selectedID = first.id; openIDs = [first.id]
          text = String(data: first.data, encoding: .utf8) ?? ""
          selectedRanges = []; dirty = false
        }
        notice = L("Imported. Original files remain in their source location.")
      } catch { self.error = L(error.localizedDescription) }
      busy = false
    }
  }
  func newFile(path: String) {
    guard !busy, !pendingSecurityLock, save(), var next = session else { return }
    do {
      try next.add(path: path, data: Data())
      try store.save(next); session = next
      if let file = next.files.first(where: { $0.path == path }) { select(file.id) }
    } catch { self.error = L(error.localizedDescription) }
  }
  func select(_ id: UUID) {
    guard !busy, !pendingSecurityLock, id != selectedID, save() else { return }
    selectedID = id
    if !openIDs.contains(id) { openIDs.append(id) }
    text = file.flatMap { String(data: $0.data, encoding: .utf8) } ?? ""
    selectedRanges = []; dirty = false
  }
  func edited(_ newText: String) {
    guard selectedID != nil, newText != text else { return }
    text = newText; dirty = true; lastActivity = Date()
    saveTask?.cancel()
    saveTask = Task {
      try? await Task.sleep(for: .milliseconds(700)); if !Task.isCancelled { _ = save() }
    }
  }
  @discardableResult func save() -> Bool {
    guard dirty, var next = session, let id = selectedID else { return true }
    do {
      try next.write(id: id, data: Data(text.utf8))
      try store.save(next); session = next; dirty = false
      return true
    } catch { self.error = L(error.localizedDescription); return false }
  }
  @discardableResult func lock() -> Bool {
    SecureClipboard.clearOwned()
    if busy { requestSecurityLock(); return false }
    securityGeneration &+= 1
    guard save() else { pendingSecurityLock = true; shielded = true; return false }
    saveTask?.cancel(); saveTask = nil
    session?.clear()
    session = nil; selectedID = nil; openIDs = []; text = ""; promptSelections = []; selectedRanges = []
    networkEvents = []; notice = ""; error = nil; shielded = !(NSApp?.isActive ?? false); inspector = false
    pendingSecurityLock = false
    SecureClipboard.clearOwned(); refresh()
    return true
  }
  func requestSecurityLock() {
    securityGeneration &+= 1
    pendingSecurityLock = true
    shielded = true
    SecureClipboard.clearOwned()
    uploadTask?.cancel()
    broker.cancelAll()
    if !busy { _ = lock() }
  }
  func beginExport(expectedProjectID: UUID, generation: UInt64) -> VaultSession? {
    guard !busy, !pendingSecurityLock, securityGeneration == generation,
      session?.id == expectedProjectID, save()
    else { return nil }
    busy = true
    return session
  }
  func mayFinishExport(projectID: UUID, generation: UInt64) -> Bool {
    !pendingSecurityLock && securityGeneration == generation && session?.id == projectID
  }
  func becameActive() {
    if pendingSecurityLock { requestSecurityLock() } else { shielded = false }
    lastActivity = Date()
  }
  func rememberKey() {
    guard !busy, !pendingSecurityLock, let session else { return }
    busy = true
    let key = session.deviceKey; let id = session.id
    Task {
      await enrollDeviceKey(key: key, projectID: id); busy = false
    }
  }
  private func enrollDeviceKey(key: Data, projectID: UUID) async {
    do {
      try await Task.detached { try VaultKeychain.save(key: key, projectID: projectID) }.value
      if !pendingSecurityLock { notice = L("Device unlock enabled.") }
    } catch {
      self.error =
        L("Device unlock could not be enabled. Your project password still works.") + "\n"
        + L(error.localizedDescription)
    }
  }
  func forgetKey() {
    guard !busy, !pendingSecurityLock, let id = session?.id else { return }
    busy = true
    Task {
      do {
        try await Task.detached { try VaultKeychain.remove(projectID: id) }.value
        if !pendingSecurityLock { notice = L("Device unlock removed.") }
      } catch { self.error = L(error.localizedDescription) }
      busy = false
    }
  }
  func uploadSnapshot(to url: URL, password: String) {
    guard !busy, !pendingSecurityLock, save(), let snapshot = session else { return }
    do {
      guard BrokerClient.uploadsEnabled else { throw NetworkPolicyError.uploadUnavailable }
      _ = try NetworkPolicy.validate(url, allowedHosts: snapshot.allowedHosts)
    } catch { self.error = L(error.localizedDescription); return }
    busy = true; uploadInProgress = true
    let generation = securityGeneration
    let store = store; let broker = broker
    networkEvents.append(L("Upload requested") + " · " + (url.host ?? ""))
    uploadTask = Task {
      defer { uploadInProgress = false; uploadTask = nil; busy = false }
      do {
        let package = try await Task.detached { try store.exportPackage(snapshot, password: password) }.value
        try Task.checkCancellation()
        guard mayFinishExport(projectID: snapshot.id, generation: generation) else {
          throw CancellationError()
        }
        let receipt = try await broker.upload(package: package, to: url, allowedHosts: snapshot.allowedHosts)
        try Task.checkCancellation()
        networkEvents.append(
          L("Uploaded") + " · \(receipt.host) · \(receipt.byteCount) bytes · HTTP \(receipt.statusCode)")
      } catch is CancellationError {} catch {
        if !pendingSecurityLock { self.error = L(error.localizedDescription) }
        networkEvents.append(L("Upload failed") + " · " + (url.host ?? ""))
      }
    }
  }
  func addSelection(wholeFile: Bool = false) {
    guard !pendingSecurityLock, let file, textIsEditable else { return }
    let ranges =
      wholeFile || selectedRanges.isEmpty
      ? [1...max(1, text.components(separatedBy: "\n").count)] : selectedRanges
    guard promptSelections.count < 10_000,
      promptSelections.reduce(0, { $0 + $1.content.utf8.count }) + text.utf8.count
        <= VaultLimits.maximumProjectBytes,
      promptSelections.reduce(0, { $0 + max(1, $1.ranges.count) }) + ranges.count <= 10_000
    else { error = L(ContentError.limitExceeded.localizedDescription); return }
    promptSelections.append(PromptSelection(path: file.path, content: text, ranges: ranges))
    inspector = true
  }
  func setHosts(_ hosts: [String]) {
    guard !busy, !pendingSecurityLock, save(), var next = session else { return }
    do {
      guard hosts.count <= 64 else { throw NetworkPolicyError.blockedHost }
      let normalized = try hosts.map { try NetworkPolicy.canonicalHost($0) }
      next.allowedHosts = Array(Set(normalized)).sorted()
      try store.save(next); session = next
    } catch { self.error = L(error.localizedDescription) }
  }
}
