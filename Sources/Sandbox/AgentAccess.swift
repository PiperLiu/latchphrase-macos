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
  private(set) var cipher: AgentCipher?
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
    listener = nil
    deadline = nil
    pair = nil
    clientKey = nil
    serverKey = nil
    ciphertext = nil
    cipher = nil
    byteCount = 0
    workspace = nil
    project = nil
    phase = reason
  }
}

extension WorkspaceModel {
  func openAgent(source: AgentReview.Source? = nil) {
    guard workspaceVisible, !pendingSecurityLock, !busy, agentReview == nil, jump == nil,
      promptReview == nil, copyDraft == nil, !decrypting, let session
    else { return }
    if agent.phase == .shared {
      agentReview = AgentReview(
        generation: securityGeneration, selection: nil, file: nil, basket: nil, initial: .unselected)
      return
    }
    let selection = editor.view.flatMap { view in
      view.activeWorkspace === self ? view.selectedText() : nil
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
    let initial = source ?? (selection != nil ? .selection : .unselected)
    agentReview = AgentReview(
      generation: securityGeneration, selection: selection, file: fileText,
      basket: basket, initial: initial)
  }
}
