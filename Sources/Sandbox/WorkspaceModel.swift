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
  let agent = AgentAccess()
  @Published var agentReview: AgentReview?
  let operation = OperationMonitor()
  var uploadTask: Task<Void, Never>?
  @Published private(set) var securityGeneration: UInt64 = 0
  let protectedBuffers = ProtectedBuffers()
  @Published var projects: [VaultDescriptor] = []
  @Published var session: VaultSession? {
    didSet {
      cachedIndex = nil
      if session?.id != oldValue?.id {
        agent.stop(); agentReview = nil
        projectSearch.clear()
      } else if !projectSearch.query.isEmpty && !savingContent {
        projectSearch.update(self)
      }
    }
  }
  private var savingContent = false
  private var cachedIndex: ProjectIndex?
  var index: ProjectIndex {
    if let cachedIndex { return cachedIndex }
    let value = ProjectIndex(session: session, isText: isTextFile)
    cachedIndex = value
    return value
  }
  weak var workspaceWindow: NSWindow?
  let editor = EditorTools()
  let projectSearch = ProjectSearch()
  enum Sidebar { case files, search }
  enum Jump: String, Identifiable {
    case file, line
    var id: Self { self }
  }
  @Published var sidebar = Sidebar.files
  @Published var sidebarHidden = false
  @Published var sidebarFocus = 0
  @Published var rootExpanded = true
  @Published var jump: Jump?
  @Published var revealRequest = 0
  @Published var breadcrumbFocus = 0

  func showSidebar(_ section: Sidebar, focus: Bool = true) {
    guard workspaceVisible, !busy, !pendingSecurityLock, promptReview == nil, copyDraft == nil else { return }
    sidebarHidden = false
    sidebar = section
    if focus { sidebarFocus &+= 1 }
  }

  func revealInTree(_ path: String) {
    showSidebar(.files, focus: false)
    navigatorPath = path.isEmpty ? nil : path
    reveal(path)
    if directories.contains(path) { expandedDirectories.insert(path) }
    revealRequest &+= 1
  }

  func cycleTab(_ step: Int) {
    guard workspaceVisible, let selectedID, let i = openIDs.firstIndex(of: selectedID), openIDs.count > 1
    else { return }
    select(openIDs[(i + step + openIDs.count) % openIDs.count])
  }

  func navigate(to location: EditorLocation) {
    guard workspaceVisible, !busy, !pendingSecurityLock, promptReview == nil, copyDraft == nil else { return }
    select(location.fileID)
    guard selectedID == location.fileID else { return }
    editor.closeFind(focus: false)
    editor.preview = false
    editor.target = location
    editor.page = location.page
    editor.applyTarget(id: location.fileID)
  }

  private func resetNavigation() {
    projectSearch.clear(); jump = nil; sidebar = .files; sidebarHidden = false
    sidebarFocus = 0; rootExpanded = true; revealRequest = 0
  }
  @Published var copyDraft: CopyDraft?
  @Published var incomingPayload: String?
  @Published var decrypting = false
  @Published var transfer: EncryptedTransfer?
  @Published var saving = false
  @Published var saveFailure: String?
  private let writer = DispatchQueue(label: "Latchphrase.encrypted-writes", qos: .userInitiated)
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
    didSet {
      if shielded {
        agent.rememberHandoff(agentReview)
        agentReview = nil
        if !oldValue { securityGeneration &+= 1 }
        promptReview = nil; copyDraft = nil; decrypting = false; dragTicket = nil
        projectSearch.clear(); jump = nil; sidebarFocus = 0
        selectedRanges = []; editor.hide(fileID: selectedID)
        protectedBuffers.revoke()
        if !pendingSecurityLock { error = nil }
      }
    }
  }
  @Published var inspector = false
  @Published var promptSelections: [PromptBasketItem] = []
  @Published var promptReview: PromptReview?
  @Published var selectedRanges: [ClosedRange<Int>] = []
  @Published var uploadInProgress = false
  @Published var networkEvents: [String] = []
  var saveTask: Task<Void, Never>?
  static let idleLimit: Duration = .seconds(300)
  var lastActivity = ContinuousClock.now

  // Check the previous deadline before counting the event. A delayed UI task must not let
  // the first keystroke after expiry renew a still-visible document.
  @discardableResult
  func acceptInput(at now: ContinuousClock.Instant = .now) -> Bool {
    if pendingSecurityLock { return true }  // Allow Retry on the shield.
    if (session != nil || busy) && now >= lastActivity.advanced(by: Self.idleLimit) {
      requestSecurityLock()
      return false
    }
    lastActivity = now
    return true
  }

  func monitorIdleTime() async {
    while !Task.isCancelled {
      let deadline = lastActivity.advanced(by: Self.idleLimit)
      do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
      guard !Task.isCancelled else { return }
      let now = ContinuousClock.now
      if now >= lastActivity.advanced(by: Self.idleLimit) {
        lastActivity = now
        if !pendingSecurityLock { requestSecurityLock() }
      }
    }
  }
  private var textEligibility: [UUID: Bool] = [:]
  var file: VaultFile? { selectedID.flatMap { index.byID[$0] } }
  var files: [VaultFile] { index.files }
  nonisolated static let editorLimit = 2_000_000
  var availableTextBytes: Int {
    min(Self.editorLimit, VaultLimits.maximumProjectBytes - index.bytes + (file?.data.count ?? 0))
  }
  var workspaceVisible: Bool { session != nil && !shielded }
  var textIsEditable: Bool {
    guard let file, file.data.count <= Self.editorLimit else { return false }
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
    agent.stop(); agentReview = nil
    cancelAutosave()
    securityGeneration &+= 1
    protectedBuffers.revoke()
    editor.reset(); copyDraft = nil; transfer = nil; incomingPayload = nil; decrypting = false;
    saveFailure = nil
    textEligibility = [:]
    deviceUnlockIssue = nil
    resetNavigation(); navigatorPath = nil; expandedDirectories = []; dragTicket = nil
    session = value; openIDs = []; selectedID = nil; promptSelections = []; promptReview = nil;
    networkEvents = []
    text = ""; selectedRanges = []; notice = ""; inspector = false
    shielded = !(NSApp?.isActive ?? false); dirty = false; lastActivity = .now
    if let first = files.first { open(first) }
    refresh()
  }
  func create(
    name: String, password: String, urls: [URL], remember: Bool, options: ImportOptions = ImportOptions(),
    showsNameWhenLocked: Bool? = nil, passwordHint: String = ""
  ) {
    guard promptReview == nil, !busy, !pendingSecurityLock else { return }
    let showsNameWhenLocked = showsNameWhenLocked ?? urls.isEmpty
    busy = true
    let vaultStore = store
    let progress = operation.begin(.scanningSources)
    Task {
      do {
        let result = try await Task.detached {
          let imported = try FileImporter.load(urls: urls, options: options, progress: progress)
          if !urls.isEmpty && imported.isEmpty { throw ImportIssue.noFiles }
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
    showsNameWhenLocked: Bool = false, passwordHint: String = ""
  ) {
    guard promptReview == nil, !busy, !pendingSecurityLock, save() else { return }
    busy = true
    let vaultStore = store
    let progress = operation.begin(.readingVault)
    Task {
      do {
        let result = try await Task.detached {
          let scoped = url.startAccessingSecurityScopedResource()
          defer { if scoped { url.stopAccessingSecurityScopedResource() } }
          let data = try VaultStore.readPackage(at: url, progress: progress)
          return try vaultStore.importPackage(
            data, password: password, localPassword: localPassword.isEmpty ? nil : localPassword,
            showsNameWhenLocked: showsNameWhenLocked, passwordHint: passwordHint, progress: progress)
        }.value
        if !pendingSecurityLock && session != nil {
          securityGeneration &+= 1
          SecureClipboard.clearOwned()
          session?.clear()
        }
        install(result)
      } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
      busy = false
    }
  }
  func addFiles(_ urls: [URL], into folder: String = "", options: ImportOptions = ImportOptions()) {
    guard promptReview == nil, !busy, !pendingSecurityLock, save(), let current = session else { return }
    busy = true
    let progress = operation.begin(.scanningSources)
    Task {
      defer { busy = false }
      do {
        let (next, imported) = try await Task.detached {
          let sources = try FileImporter.load(urls: urls, options: options, progress: progress)
          return try ImportPlan.add(sources, into: folder, to: current)
        }.value
        try await persist(next, progress: progress)
        session = next
        if selectedID == nil, let first = imported.first { open(first) }
        if let first = imported.first { reveal(first.path) }
        notice = String(
          format: L("Imported %d files. Original files remain in their source location."), imported.count)
      } catch VaultError.duplicatePath {
        error = L("A file or folder already exists here. Choose a different destination and try again.")
      } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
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
  func open(_ file: VaultFile) {
    if let id = selectedID, let view = editor.view { editor.remember(view, id: id) }
    editor.target = nil
    editor.page = editor.positions[file.id]?.page ?? 0; editor.preview = false; editor.closeFind(focus: false)
    selectedID = file.id
    navigatorPath = file.path
    reveal(file.path)
    if !openIDs.contains(file.id) { openIDs.append(file.id) }
    text = file.data.count <= Self.editorLimit ? String(data: file.data, encoding: .utf8) ?? "" : ""
    selectedRanges = []; dirty = false
  }

  func select(_ id: UUID) {
    guard promptReview == nil, copyDraft == nil, !busy, !pendingSecurityLock,
      let target = index.byID[id]
    else { return }
    if id == selectedID { navigatorPath = target.path; reveal(target.path); editor.focus(); return }
    guard save() else { return }
    open(target)
  }

  func closeTab(_ id: UUID) {
    guard !busy, !pendingSecurityLock, promptReview == nil, copyDraft == nil,
      let offset = openIDs.firstIndex(of: id)
    else { return }
    if id == selectedID && !save() { return }
    openIDs.remove(at: offset)
    if id == selectedID {
      editor.target = nil; editor.view = nil; editor.closeFind(focus: false); editor.page = 0;
      editor.preview = false
    }
    editor.positions[id] = nil
    guard id == selectedID else { return }
    if !openIDs.isEmpty, let next = index.byID[openIDs[min(offset, openIDs.count - 1)]] {
      open(next)
    } else {
      selectedID = nil; navigatorPath = nil; text = ""; selectedRanges = []
    }
  }

  func edited(_ newText: String) {
    guard !busy, promptReview == nil, copyDraft == nil, !pendingSecurityLock,
      textIsEditable, !newText.utf8.elementsEqual(text.utf8)
    else { return }
    guard newText.utf8.count <= availableTextBytes else {
      error = L("This edit exceeds the 2 MB text or 128 MiB project limit. Try a smaller edit.")
      return
    }
    text = newText; dirty = true; lastActivity = .now
    if !projectSearch.query.isEmpty { projectSearch.update(self) }
    scheduleSave()
  }

  func cancelAutosave() {
    saveTask?.cancel(); saveTask = nil; saving = false
  }

  // Both background snapshots and synchronous navigation/lock commits use the same FIFO.
  // Cancellation invalidates UI results. An already queued write must finish before any newer one.
  func persist(_ snapshot: VaultSession, progress: ProgressHandler? = nil) async throws {
    let store = store
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      writer.async {
        continuation.resume(with: Result { try store.save(snapshot, progress: progress) })
      }
    }
  }

  func scheduleSave(immediately: Bool = false) {
    guard dirty, !busy, !pendingSecurityLock else { return }
    cancelAutosave()
    saveTask = Task { [weak self] in
      if !immediately { try? await Task.sleep(for: .milliseconds(700)) }
      guard let self, !Task.isCancelled, !busy, dirty, var next = session, let id = selectedID else { return }
      saving = true
      do {
        try next.write(id: id, data: Data(text.utf8))
        try await persist(next)
        guard !Task.isCancelled else { return }
        saved(next)
      } catch {
        guard !Task.isCancelled else { return }
        saveFailure = L(error.localizedDescription)
      }
      saving = false; saveTask = nil
    }
  }

  private func saved(_ snapshot: VaultSession) {
    var updated = cachedIndex
    savingContent = true
    session = snapshot; dirty = false; saveFailure = nil
    savingContent = false
    if let file = snapshot.files.first(where: { $0.id == selectedID }) {
      textEligibility[file.id] = true
      updated?.updateText(file)
      cachedIndex = updated
    }
  }

  @discardableResult func save() -> Bool {
    guard dirty else { return true }
    guard !busy, var next = session, let id = selectedID else { return false }
    cancelAutosave()
    do {
      try next.write(id: id, data: Data(text.utf8))
      try writer.sync { try store.save(next) }
      saved(next)
      return true
    } catch {
      let reason = L(error.localizedDescription)
      saveFailure = reason; self.error = reason
      return false
    }
  }
  @discardableResult func lock() -> Bool {
    agent.stop()
    PreferencePrivacy.shared.purge()
    SecureClipboard.clearOwned()
    if busy { requestSecurityLock(); return false }
    shielded = true
    securityGeneration &+= 1
    promptReview = nil; copyDraft = nil; transfer = nil; incomingPayload = nil; decrypting = false;
    editor.reset()
    guard save() else { pendingSecurityLock = true; shielded = true; return false }
    cancelAutosave()
    textEligibility = [:]
    session?.clear()
    session = nil; selectedID = nil; openIDs = []; text = ""; promptSelections = []; selectedRanges = []
    resetNavigation(); navigatorPath = nil; expandedDirectories = []; dragTicket = nil
    networkEvents = []; notice = ""; error = nil; deviceUnlockIssue = nil;
    shielded = !(NSApp?.isActive ?? false); inspector = false
    pendingSecurityLock = false
    SecureClipboard.clearOwned(); refresh()
    return true
  }
  func requestSecurityLock() {
    agent.stop()
    securityGeneration &+= 1
    pendingSecurityLock = true; transfer = nil; incomingPayload = nil
    shielded = true
    SecureClipboard.clearOwned()
    uploadTask?.cancel()
    broker.cancelAll()
    if !busy { _ = lock() }
  }
  func beginExport(expectedProjectID: UUID, generation: UInt64) -> VaultSession? {
    guard workspaceVisible, promptReview == nil, !busy, !pendingSecurityLock,
      securityGeneration == generation,
      session?.id == expectedProjectID, save()
    else { return nil }
    busy = true
    return session
  }
  func mayFinishExport(projectID: UUID, generation: UInt64) -> Bool {
    workspaceVisible && !pendingSecurityLock && securityGeneration == generation && session?.id == projectID
  }
  func becameActive() {
    if pendingSecurityLock { requestSecurityLock(); return }
    guard acceptInput() else { return }
    shielded = false
    if let intent = agent.takeHandoff() { openAgent(returning: intent) }
  }
  func rememberKey() {
    guard workspaceVisible, promptReview == nil, !busy, !pendingSecurityLock, save(), let session else {
      return
    }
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
    guard workspaceVisible, promptReview == nil, !busy, !pendingSecurityLock, save(), let id = session?.id
    else { return }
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
    guard workspaceVisible, promptReview == nil, !busy, !pendingSecurityLock, save(), let snapshot = session
    else { return }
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
      } catch is CancellationError {
        if !pendingSecurityLock { networkEvents.append(L("Upload canceled before completion.")) }
      } catch {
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
    guard workspaceVisible, promptReview == nil, !busy, !pendingSecurityLock, save(), var next = session
    else { return }
    do {
      guard hosts.count <= 64 else { throw NetworkPolicyError.blockedHost }
      let normalized = try hosts.map { try NetworkPolicy.canonicalHost($0) }
      next.allowedHosts = Array(Set(normalized)).sorted()
      try store.save(next); session = next
    } catch { self.error = importErrorMessage(error, includeLocation: !shielded) }
  }
}
