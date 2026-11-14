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
    shielded = !(NSApp?.isActive ?? false); dirty = false; lastActivity = Date()
    if let first = files.first { select(first.id) }
    refresh()
  }
  func create(name: String, password: String, urls: [URL], remember: Bool) {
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
        if remember { rememberKey() }
      } catch { self.error = L(error.localizedDescription) }
      busy = false
    }
  }
  func unlock(_ id: UUID, password: String, useDevice: Bool = false) {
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
    guard session != nil, save() else { return }
    busy = true
    Task {
      do {
        let imported = try await Task.detached { try FileImporter.load(urls: urls) }.value
        guard var next = session else { busy = false; return }
        for file in imported { try next.add(path: file.path, data: file.data) }
        try store.save(next)
        session = next
        notice = L("Imported. Original files remain in their source location.")
      } catch { self.error = L(error.localizedDescription) }
      busy = false
    }
  }
  func newFile(path: String) {
    guard save(), var next = session else { return }
    do {
      try next.add(path: path, data: Data())
      try store.save(next); session = next
      if let file = next.files.first(where: { $0.path == path }) { select(file.id) }
    } catch { self.error = L(error.localizedDescription) }
  }
  func select(_ id: UUID) {
    guard id != selectedID, save() else { return }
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
    guard !busy, save() else { return false }
    saveTask?.cancel(); saveTask = nil
    session?.clear()
    session = nil; selectedID = nil; openIDs = []; text = ""; promptSelections = []; selectedRanges = []
    networkEvents = []; notice = ""; shielded = !(NSApp?.isActive ?? false); inspector = false
    pendingSecurityLock = false
    SecureClipboard.clearOwned(); refresh()
    return true
  }
  func requestSecurityLock() {
    pendingSecurityLock = true
    shielded = true
    if !busy { _ = lock() }
  }
  func becameActive() {
    if pendingSecurityLock { requestSecurityLock() } else { shielded = false }
    lastActivity = Date()
  }
  func rememberKey() {
    guard let session else { return }
    do {
      try VaultKeychain.save(key: session.deviceKey, projectID: session.id);
      notice = L("Device unlock enabled.")
    } catch {
      self.error =
        L("Device unlock could not be enabled. Your project password still works.") + "\n"
        + L(error.localizedDescription)
    }
  }
  func forgetKey() {
    guard let session else { return }
    do { try VaultKeychain.remove(projectID: session.id); notice = L("Device unlock removed.") } catch {
      self.error = L(error.localizedDescription)
    }
  }
  func addSelection(wholeFile: Bool = false) {
    guard let file, textIsEditable else { return }
    let ranges =
      wholeFile || selectedRanges.isEmpty
      ? [1...max(1, text.components(separatedBy: "\n").count)] : selectedRanges
    promptSelections.append(PromptSelection(path: file.path, content: text, ranges: ranges))
    inspector = true
  }
  func setHosts(_ hosts: [String]) {
    guard save(), var next = session else { return }
    do {
      let normalized = try hosts.map { try NetworkPolicy.canonicalHost($0) }
      next.allowedHosts = Array(Set(normalized)).sorted()
      try store.save(next); session = next
    } catch { self.error = L(error.localizedDescription) }
  }
}

@MainActor enum SecureClipboard {
  static var ownedChange: Int?
  static func copy(_ text: String) {
    let board = NSPasteboard.general
    board.clearContents()
    board.setString(text, forType: .string)
    board.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    board.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
    board.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"))
    ownedChange = board.changeCount
    let revision = board.changeCount
    Task {
      try? await Task.sleep(for: .seconds(60)); if ownedChange == revision { clearOwned() }
    }
  }
  static func clearOwned() {
    if let ownedChange, NSPasteboard.general.changeCount == ownedChange {
      NSPasteboard.general.clearContents()
    }
    ownedChange = nil
  }
}
