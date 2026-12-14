import Combine
import ContentTools
import Foundation
import VaultCore

/// A new request captures only the local choices for a single visible review. Changing the
/// selected source or its transformation invalidates the previous output.
struct AgentReview: Identifiable, Sendable {
  enum Source: Sendable { case unselected, selection, file, basket }
  struct Options: Hashable, Sendable {
    var source: Source
    var rename = true
  }
  struct Output: Sendable {
    let review: UUID
    let options: Options
    let preview: PromptPreview
  }

  let id = UUID()
  let generation: UInt64
  let fileID: UUID?
  let selectionRange: NSRange?
  let selection: String?
  let file: String?
  let basket: PromptReview?
  let initial: Source

  func available(_ source: Source) -> Bool {
    switch source {
    case .unselected: false
    case .selection: selection != nil
    case .file: file != nil
    case .basket: basket != nil
    }
  }

  enum Coverage { case excerpt, whole }

  func coverage(for source: Source) -> [UUID: Coverage] {
    guard available(source) else { return [:] }
    switch source {
    case .selection, .file:
      guard let fileID else { return [:] }
      return [fileID: source == .file ? .whole : .excerpt]
    case .basket:
      var files: [UUID: Coverage] = [:]
      for item in basket?.items ?? [] where files[item.fileID] != .whole {
        files[item.fileID] = item.ranges.isEmpty ? .whole : .excerpt
      }
      return files
    case .unselected: return [:]
    }
  }

  func build(_ options: Options) throws -> Output {
    let body: String
    switch options.source {
    case .unselected: throw AgentChannel.Failure.invalid
    case .selection, .file:
      guard let raw = options.source == .selection ? selection : file, !raw.isEmpty,
        raw.utf8.count <= AgentChannel.maximumText
      else { throw AgentChannel.Failure.invalid }
      body = options.rename ? try PromptComposer.renamingIdentifiers(in: raw) : raw
    case .basket:
      guard let basket else { throw AgentChannel.Failure.invalid }
      var items = try basket.resolve()
      // Never add real paths, language hints or the project tree to the wire format.
      for index in items.indices { items[index].path = "item_\(index + 1)" }
      body = try PromptComposer.compose(
        selections: items, allPaths: [],
        options: PromptOptions(includeTree: false, renameIdentifiers: options.rename))
    }
    guard !body.isEmpty, body.utf8.count <= AgentChannel.maximumText else {
      throw AgentChannel.Failure.invalid
    }
    return try Output(review: id, options: options, preview: PromptPreview(text: body))
  }
}

@MainActor final class AgentAccess: ObservableObject {
  enum Phase { case off, waiting, pending, shared, consumed, expired }
  static let lifetimes = [30, 60, 180]
  @Published private(set) var phase = Phase.off
  @Published private(set) var channel = AgentChannel.defaultNumber
  @Published private(set) var deadline: ContinuousClock.Instant?
  // These local badges describe the frozen output. No path or identifier enters the tool response.
  private(set) var coverage: [UUID: AgentReview.Coverage] = [:]
  private(set) var cipher: AgentCipher?
  private var resume: ReturnPoint?
  private var configuredReview: UUID?

  func configurationCopied(in review: AgentReview) {
    if !active { configuredReview = review.id }
  }

  struct ReturnPoint {
    let file: UUID?
    let selection: NSRange?
    let basket: Bool
  }

  func rememberHandoff(_ review: AgentReview?) {
    guard let review, phase == .waiting || phase == .pending || configuredReview == review.id else { return }
    resume = ReturnPoint(
      file: review.fileID, selection: review.selectionRange, basket: review.initial == .basket)
  }

  func takeHandoff() -> ReturnPoint? {
    defer { resume = nil; configuredReview = nil }
    guard let resume else { return nil }
    if !active, configuredReview != nil { return resume }
    guard valid(), phase == .waiting || phase == .pending else { return nil }
    return resume
  }
  private(set) var byteCount = 0
  private var listener: AgentChannel.Listener?
  private var identity = UUID()
  private var clientKey: Data?
  private var serverKey: Data?
  private var pair: AgentPair?
  private var ciphertext: Data?
  private var timeout: Task<Void, Never>?
  private weak var workspace: WorkspaceModel?
  private var project: UUID?

  var active: Bool { phase == .waiting || phase == .pending || phase == .shared }

  func start(_ channel: Int, in model: WorkspaceModel) throws {
    guard !active, model.workspaceVisible, !model.pendingSecurityLock, !model.busy,
      let id = model.session?.id,
      ContinuousClock.now < model.lastActivity.advanced(by: WorkspaceModel.idleLimit)
    else { throw AgentChannel.Failure.unavailable }
    stop()
    let token = identity
    listener = try AgentChannel.Listener(channel: channel) { [weak self] request in
      guard let self, self.identity == token else { return nil }
      return self.respond(request)
    }
    workspace = model
    project = id
    self.channel = channel
    expire(after: 120)
    phase = .waiting
  }

  private func valid() -> Bool {
    guard active, let workspace, !workspace.pendingSecurityLock, project == workspace.session?.id,
      let deadline, ContinuousClock.now < deadline,
      ContinuousClock.now < workspace.lastActivity.advanced(by: WorkspaceModel.idleLimit)
    else {
      if active { stop(.expired) }
      return false
    }
    return true
  }

  /// Called only for an explicit button press. The client has no approval operation.
  func approve(
    code: String, output: AgentReview.Output, options: AgentReview.Options, cipher: AgentCipher,
    seconds: Int
  ) throws {
    guard valid(), phase == .pending, let workspace, workspace.workspaceVisible, !workspace.busy,
      let review = workspace.agentReview, review.id == output.review,
      review.generation == workspace.securityGeneration, options == output.options,
      Self.lifetimes.contains(seconds), let pair, pair.code == code
    else {
      throw AgentChannel.Failure.invalid
    }
    let sealed = try pair.seal(output.preview.text, cipher: cipher)
    guard valid() else { throw AgentChannel.Failure.unavailable }
    let granted = review.coverage(for: options.source)
    guard !granted.isEmpty else { throw AgentChannel.Failure.invalid }
    coverage = granted
    resume = nil
    ciphertext = sealed
    self.cipher = cipher
    byteCount = output.preview.text.utf8.count
    expire(after: seconds)
    phase = .shared
  }

  private func respond(_ request: Data) -> Data? {
    guard valid(), request.count == 33 else { return nil }
    if request.first == AgentPair.hello {
      let pub = Data(request.dropFirst())
      if phase == .pending, pub == clientKey { return serverKey }
      guard phase == .waiting else { return nil }
      let key = AgentPair.PrivateKey()
      guard let session = try? AgentPair(key: key, peer: pub, channel: channel, server: true) else {
        return nil
      }
      clientKey = pub
      serverKey = key.publicKey.rawRepresentation
      pair = session
      expire(after: 120)
      phase = .pending
      return serverKey
    }
    guard phase == .shared, let pair, pair.accepts(request), let ciphertext else { return nil }
    // Commit once, before handing sealed bytes to the I/O queue. A failed delivery cannot be retried.
    stop(.consumed)
    return ciphertext
  }

  private func expire(after seconds: Int) {
    timeout?.cancel()
    let end = ContinuousClock.now.advanced(by: .seconds(seconds))
    deadline = end
    timeout = Task { [weak self] in
      do { try await Task.sleep(until: end, clock: .continuous) } catch { return }
      guard !Task.isCancelled, self?.deadline == end else { return }
      self?.stop(.expired)
    }
  }

  func stop(_ reason: Phase = .off) {
    timeout?.cancel()
    timeout = nil
    identity = UUID()
    configuredReview = nil
    listener = nil
    deadline = nil
    pair = nil
    clientKey = nil
    serverKey = nil
    ciphertext = nil
    coverage = [:]
    resume = nil
    cipher = nil
    byteCount = 0
    workspace = nil
    project = nil
    phase = reason
  }
}

extension WorkspaceModel {
  func openAgent(source: AgentReview.Source? = nil, returning: AgentAccess.ReturnPoint? = nil) {
    guard workspaceVisible, !pendingSecurityLock, !busy, agentReview == nil, jump == nil,
      promptReview == nil, copyDraft == nil, !decrypting, let session
    else { return }
    if agent.phase == .shared {
      agentReview = AgentReview(
        generation: securityGeneration, fileID: nil, selectionRange: nil, selection: nil, file: nil,
        basket: nil, initial: .unselected)
      return
    }
    // Returning to a pairing flow rebuilds the preview from a visible editor. Never retain text
    // across a shield or replace an unavailable selection with an entire file.
    var selection: String?
    var range: NSRange?
    if let returning {
      if returning.file == selectedID, textIsEditable, let original = returning.selection,
        original.location >= 0, original.length > 0, original.location <= text.utf16.count,
        original.length <= text.utf16.count - original.location
      {
        selection = (text as NSString).substring(with: original)
        range = original
      }
    } else if let view = editor.view, view.activeWorkspace === self {
      selection = view.selectedText()
      if selection != nil, textIsEditable, view.selectedRanges.count == 1,
        view.string.utf8.elementsEqual(text.utf8)
      {
        range = view.selectedRange()
      }
    }
    if source == .selection && selection == nil { return }
    let fileText = textIsEditable && !text.isEmpty ? text : nil
    var basket: PromptReview?
    if !promptSelections.isEmpty {
      let ids = Set(promptSelections.map(\.fileID))
      var files = session.files.filter { ids.contains($0.id) }
      if dirty, let index = files.firstIndex(where: { $0.id == selectedID }) {
        files[index] = VaultFile(id: files[index].id, path: files[index].path, data: Data(text.utf8))
      }
      basket = PromptReview(items: promptSelections, files: files, allPaths: [])
    }
    let initial =
      source
      ?? (returning?.basket == true && basket != nil ? .basket : selection != nil ? .selection : .unselected)
    agentReview = AgentReview(
      generation: securityGeneration, fileID: selectedID, selectionRange: range, selection: selection,
      file: fileText,
      basket: basket, initial: initial)
  }
}
