import AppKit
import Combine
import ContentTools
import Foundation
import NetworkBridge
import NetworkPolicy
import OperationSupport
import VaultCore

@MainActor
final class WorkspaceModel: ObservableObject {
  static let shared = WorkspaceModel()
  let store: VaultStore
  private let saveDeviceKey: @Sendable (Data, UUID) throws -> Void
  let broker = BrokerClient()
  let operation = OperationMonitor()
  var uploadTask: Task<Void, Never>?
  private(set) var securityGeneration: UInt64 = 0
  @Published var projects: [VaultDescriptor] = []
  @Published var session: VaultSession?
  @Published var selectedID: UUID?
  @Published var openIDs: [UUID] = []
  @Published var navigatorPath: String?
  @Published var expandedDirectories: Set<String> = []
  var dragTicket: ProjectDragTicket?
  @Published var text = ""
  @Published var dirty = false
  @Published var busy = false {
    didSet {
      if !busy { operation.finish() }
      if !busy && pendingSecurityLock { requestSecurityLock() }
    }
  }
  private(set) var pendingSecurityLock = false
  @Published var error: String?
  @Published var deviceUnlockIssue: String?
  @Published var notice = ""
  @Published var shielded = false {
    didSet { if shielded { promptReview = nil; dragTicket = nil } }
  }
  @Published var inspector = false
  @Published var promptSelections: [PromptBasketItem] = []
  @Published var promptReview: PromptReview?
  @Published var selectedRanges: [ClosedRange<Int>] = []
  @Published var uploadInProgress = false
  @Published var networkEvents: [String] = []
  var saveTask: Task<Void, Never>?
  var lastActivity = Date()
  private var textEligibility: [UUID: Bool] = [:]
  var file: VaultFile? { session?.files.first { $0.id == selectedID } }
  var files: [VaultFile] {
    session?.files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending } ?? []
  }
  var workspaceVisible: Bool { session != nil && !shielded }
  var textIsEditable: Bool {
    guard let file, file.data.count <= 2_000_000 else { return false }
    return isTextFile(file)
  }
  // Files retain their UUID while edits remain UTF-8. Avoid decoding the whole project on each keystroke.
  func isTextFile(_ file: VaultFile) -> Bool {
    if let cached = textEligibility[file.id] { return cached }
    let value = String(data: file.data, encoding: .utf8) != nil
    textEligibility[file.id] = value
    return value
  }

  init(
    rootURL: URL? = nil,
    saveDeviceKey: @escaping @Sendable (Data, UUID) throws -> Void = {
      try VaultKeychain.save(key: $0, projectID: $1)
    }
  ) {
    self.saveDeviceKey = saveDeviceKey
    let root =
      rootURL
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Latchphrase/Vaults", isDirectory: true)
    store = VaultStore(rootURL: root)
    refresh()
  }

  func refresh() {
    do { projects = try store.list() } catch {
      self.error = importErrorMessage(error, includeLocation: !shielded)
    }
  }
  func install(_ value: VaultSession) {
    guard !pendingSecurityLock else { refresh(); return }
    textEligibility = [:]
    deviceUnlockIssue = nil
    navigatorPath = nil; expandedDirectories = []; dragTicket = nil
    session = value; openIDs = []; selectedID = nil; promptSelections = []; promptReview = nil;
    networkEvents = []
    text = ""; selectedRanges = []; notice = ""; inspector = false
    shielded = !(NSApp?.isActive ?? false); dirty = false; lastActivity = Date()
    if let first = files.first {
      selectedID = first.id; openIDs = [first.id]
      navigatorPath = first.path; reveal(first.path)
      text = String(data: first.data, encoding: .utf8) ?? ""
    }
    refresh()
  }
  func create(
    name: String, password: String, urls: [URL], remember: Bool, options: ImportOptions = ImportOptions(),
    showsNameWhenLocked: Bool = true, passwordHint: String = ""
  ) {
    guard promptReview == nil, !busy, !pendingSecurityLock else { return }
    busy = true
    let vaultStore = store
    let progress = operation.begin(.scanningSources)
    Task {
      do {
        let result = try await Task.detached {
          let imported = try FileImporter.load(urls: urls, options: options, progress: progress)
          let files = imported.map { VaultFile(path: $0.path, data: $0.data) }
          return try vaultStore.create(
            name: name, password: password, files: files,
            showsNameWhenLocked: showsNameWhenLocked, passwordHint: passwordHint, progress: progress)
        }.value
        var enrollmentIssue: String?
        if remember, !pendingSecurityLock {
          enrollmentIssue = await enrollDeviceKey(
            key: result.deviceKey, projectID: result.id, progress: progress)
        }
        install(result)
        if remember, session?.id == result.id, !pendingSecurityLock {
          deviceUnlockIssue = enrollmentIssue
          if enrollmentIssue == nil { notice = L("Device unlock enabled.") }
        }
      } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
      busy = false
    }
  }
  func unlock(_ id: UUID, password: String, useDevice: Bool = false) {
    guard promptReview == nil, !busy, !pendingSecurityLock else { return }
    busy = true
    let vaultStore = store
    let reason = L("Unlock encrypted project")
    let progress = operation.begin(useDevice ? .waitingForDevice : .readingVault)
    Task {
      do {
        let result = try await Task.detached {
          if useDevice {
            let key = try VaultKeychain.load(projectID: id, reason: reason)
            return try vaultStore.unlock(id: id, key: key, progress: progress)
          }
          return try vaultStore.unlock(id: id, password: password, progress: progress)
        }.value
        install(result)
      } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
      busy = false
    }
  }
  func importPackage(
    url: URL, password: String, localPassword: String,
    showsNameWhenLocked: Bool = true, passwordHint: String = ""
  ) {
    guard promptReview == nil, !busy, !pendingSecurityLock else { return }
    busy = true
    let vaultStore = store
    let progress = operation.begin(.readingVault)
    Task {
      do {
        let result = try await Task.detached {
          let data = try VaultStore.readPackage(at: url, progress: progress)
          return try vaultStore.importPackage(
            data, password: password, localPassword: localPassword.isEmpty ? nil : localPassword,
            showsNameWhenLocked: showsNameWhenLocked, passwordHint: passwordHint, progress: progress)
        }.value
        install(result)
      } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
      busy = false
    }
  }
  func addFiles(_ urls: [URL], options: ImportOptions = ImportOptions()) {
    guard promptReview == nil, !busy, !pendingSecurityLock, session != nil, save() else { return }
    busy = true
    let progress = operation.begin(.scanningSources)
    let vaultStore = store
    Task {
      do {
        let imported = try await Task.detached {
          try FileImporter.load(urls: urls, options: options, progress: progress)
        }.value
        guard var next = session else { busy = false; return }
        for file in imported { try next.add(path: file.path, data: file.data) }
        let captured = next
        try await Task.detached { try vaultStore.save(captured, progress: progress) }.value
        session = next
        if selectedID == nil, let first = files.first {
          selectedID = first.id; openIDs = [first.id]
          text = String(data: first.data, encoding: .utf8) ?? ""
          selectedRanges = []; dirty = false
        }
        notice = String(
          format: L("Imported %d files. Original files remain in their source location."), imported.count)
      } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
      busy = false
    }
  }
  func newFile(path: String) {
    guard promptReview == nil, !busy, !pendingSecurityLock, save(), var next = session else { return }
    do {
      try next.add(path: path, data: Data())
      try store.save(next); session = next
      if let file = next.files.first(where: { $0.path == path }) { select(file.id) }
    } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
  }
  func select(_ id: UUID) {
    guard promptReview == nil, !busy, !pendingSecurityLock, id != selectedID, save() else { return }
    selectedID = id
    navigatorPath = file?.path
    if !openIDs.contains(id) { openIDs.append(id) }
    text = file.flatMap { String(data: $0.data, encoding: .utf8) } ?? ""
    selectedRanges = []; dirty = false
  }
  func edited(_ newText: String) {
    guard !busy, promptReview == nil, selectedID != nil, newText != text else { return }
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
      textEligibility[id] = true
      return true
    } catch { self.error = importErrorMessage(error, includeLocation: !shielded); return false }
  }
  @discardableResult func lock() -> Bool {
    PreferencePrivacy.shared.purge()
    SecureClipboard.clearOwned()
    if busy { requestSecurityLock(); return false }
    securityGeneration &+= 1
    promptReview = nil
    guard save() else { pendingSecurityLock = true; shielded = true; return false }
    saveTask?.cancel(); saveTask = nil
    textEligibility = [:]
    session?.clear()
    session = nil; selectedID = nil; openIDs = []; text = ""; promptSelections = []; selectedRanges = []
    navigatorPath = nil; expandedDirectories = []; dragTicket = nil
    networkEvents = []; notice = ""; error = nil; deviceUnlockIssue = nil;
    shielded = !(NSApp?.isActive ?? false); inspector = false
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
    guard promptReview == nil, !busy, !pendingSecurityLock, securityGeneration == generation,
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
    guard promptReview == nil, !busy, !pendingSecurityLock, let session else { return }
    busy = true
    let key = session.deviceKey; let id = session.id
    deviceUnlockIssue = nil
    Task {
      let issue = await enrollDeviceKey(key: key, projectID: id)
      if !pendingSecurityLock, self.session?.id == id {
        deviceUnlockIssue = issue
        if issue == nil { notice = L("Device unlock enabled.") }
      }
      busy = false
    }
  }
  private func enrollDeviceKey(key: Data, projectID: UUID, progress: ProgressHandler? = nil) async -> String?
  {
    let report = progress ?? operation.begin(.waitingForDevice)
    report(WorkProgress(.waitingForDevice))
    do {
      let saveKey = saveDeviceKey
      try await Task.detached { try saveKey(key, projectID) }.value
      return nil
    } catch {
      return
        L("Device unlock could not be enabled. Your project password still works.") + "\n"
        + L(error.localizedDescription)
    }
  }
  func forgetKey() {
    guard promptReview == nil, !busy, !pendingSecurityLock, let id = session?.id else { return }
    busy = true
    Task {
      do {
        try await Task.detached { try VaultKeychain.remove(projectID: id) }.value
        if !pendingSecurityLock { notice = L("Device unlock removed."); deviceUnlockIssue = nil }
      } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
      busy = false
    }
  }
  func uploadSnapshot(to url: URL, password: String) {
    guard promptReview == nil, !busy, !pendingSecurityLock, save(), let snapshot = session else { return }
    do {
      guard BrokerClient.uploadsEnabled else { throw NetworkPolicyError.uploadUnavailable }
      _ = try NetworkPolicy.validate(url, allowedHosts: snapshot.allowedHosts)
    } catch { self.error = importErrorMessage(error, includeLocation: !shielded); return }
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
        if !pendingSecurityLock { self.error = importErrorMessage(error, includeLocation: !shielded) }
        networkEvents.append(L("Upload failed") + " · " + (url.host ?? ""))
      }
    }
  }
  func addSelection(wholeFile: Bool = false, fileID: UUID? = nil) {
    guard promptReview == nil, !busy, !pendingSecurityLock,
      let target = session?.files.first(where: { $0.id == (fileID ?? selectedID) }),
      isTextFile(target)
    else { return }
    // A caret is not a selected range. Whole-file capture is always explicit.
    guard wholeFile || !selectedRanges.isEmpty else { return }
    let ranges = wholeFile ? [] : selectedRanges
    let item = PromptBasketItem(fileID: target.id, path: target.path, ranges: ranges)
    inspector = true
    if promptSelections.contains(where: { $0.fileID == item.fileID && $0.ranges == item.ranges }) { return }
    guard promptSelections.count < 10_000,
      promptSelections.reduce(0, { $0 + max(1, $1.ranges.count) }) + max(1, ranges.count) <= 10_000
    else { error = L(ContentError.limitExceeded.localizedDescription); return }
    promptSelections.append(item)
  }

  func beginPromptReview() {
    guard promptReview == nil, !busy, !pendingSecurityLock, !shielded,
      !promptSelections.isEmpty, save(), let session
    else { return }
    let selectedFiles = Set(promptSelections.map(\.fileID))
    promptReview = PromptReview(
      items: promptSelections,
      files: session.files.filter { selectedFiles.contains($0.id) }, allPaths: session.files.map(\.path))
  }
  func setHosts(_ hosts: [String]) {
    guard promptReview == nil, !busy, !pendingSecurityLock, save(), var next = session else { return }
    do {
      guard hosts.count <= 64 else { throw NetworkPolicyError.blockedHost }
      let normalized = try hosts.map { try NetworkPolicy.canonicalHost($0) }
      next.allowedHosts = Array(Set(normalized)).sorted()
      try store.save(next); session = next
    } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
  }
}
