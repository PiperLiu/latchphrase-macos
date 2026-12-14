import ContentTools
import SwiftUI

extension AgentAccess {
  var title: String {
    switch phase {
    case .off: L("Agent access")
    case .waiting: L("Waiting for Agent")
    case .pending: L("Review Agent request")
    case .shared: L("One read available")
    case .consumed: L("Access used")
    case .expired: L("Access expired")
    }
  }
}

struct AgentStatus: View {
  @ObservedObject var model: WorkspaceModel
  @ObservedObject var access: AgentAccess

  var body: some View {
    HStack(spacing: 5) {
      Button {
        model.openAgent()
      } label: {
        Label(
          access.phase == .off ? L("Agent") : access.title,
          systemImage: access.active ? "link.circle.fill" : "link"
        )
        .foregroundStyle(access.active ? Color.accentColor : .secondary)
      }
      .disabled(model.busy || model.promptReview != nil || model.copyDraft != nil)
      .help(L("Agent access"))
      if access.active {
        Button {
          access.stop()
        } label: {
          Image(systemName: "stop.circle")
        }
        .help(L("Revoke access")).accessibilityLabel(L("Revoke access"))
      }
    }.buttonStyle(.plain).fixedSize()
  }
}

struct AgentSheet: View {
  @ObservedObject var model: WorkspaceModel
  @ObservedObject var access: AgentAccess
  let review: AgentReview
  let executable: String
  @AppStorage("agentLocalChannel") private var preference = AgentChannel.defaultNumber
  @State private var channel = ""
  @State private var code = ""
  @State private var options: AgentReview.Options
  @State private var cipher = AgentCipher.aes
  @State private var seconds = 60
  @State private var output: AgentReview.Output?
  @State private var page = 0
  @State private var error: String?
  @State private var previewError = false
  @State private var copied = false
  @State private var format = AgentMCP.Configuration.json
  @FocusState private var enteringCode: Bool

  init(model: WorkspaceModel, review: AgentReview, executable: String = Bundle.main.executablePath ?? "") {
    self.model = model
    self.access = model.agent
    self.executable = executable
    self.review = review
    _options = State(initialValue: AgentReview.Options(source: review.initial))
  }

  private var configuration: String? {
    guard let number = AgentChannel.number(channel), !executable.isEmpty else { return nil }
    return try? AgentMCP.configuration(channel: number, executable: executable, format: format)
  }

  private var ready: AgentReview.Output? {
    guard model.workspaceVisible, model.agentReview?.id == review.id,
      access.phase == .pending, let output, output.options == options,
      output.review == review.id
    else { return nil }
    return output
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: access.phase == .shared ? "lock.open.fill" : "link")
          .font(.system(size: 21, weight: .medium)).foregroundStyle(Color.accentColor)
          .frame(width: 34, height: 34).background(
            Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
        VStack(alignment: .leading, spacing: 3) {
          Text(access.title).font(.system(size: 17, weight: .semibold))
          Text(
            access.active
              ? String(format: L("Local channel %d · MCP over stdio"), access.channel)
              : L("Local MCP over stdio · No network port")
          ).font(.callout).foregroundStyle(.secondary)
        }
        Spacer()
        if let deadline = access.deadline {
          TimelineView(.periodic(from: .now, by: 1)) { _ in
            let remaining = max(0, ContinuousClock.now.duration(to: deadline).components.seconds)
            Label(String(format: "%02lld:%02lld", remaining / 60, remaining % 60), systemImage: "timer")
              .font(.body.monospacedDigit()).foregroundStyle(.secondary)
          }
        }
      }.padding(.horizontal, 22).frame(height: 76)
      Divider()
      switch access.phase {
      case .pending: reviewPane
      case .shared: granted
      default: setup
      }
      Divider()
      HStack(spacing: 12) {
        if access.active {
          Button(L("Revoke access"), role: .destructive) {
            access.stop(); model.agentReview = nil
          }
        }
        if let error {
          Text(error).foregroundStyle(.red).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        Button(access.active ? L("Close") : L("Cancel")) { model.agentReview = nil }
          .keyboardShortcut(.cancelAction)
        switch access.phase {
        case .off, .expired, .consumed:
          Button(L("Start pairing")) { start() }.buttonStyle(.borderedProminent)
            .disabled(configuration == nil)
        case .pending:
          Button(L("Allow one read")) { grant() }.buttonStyle(.borderedProminent)
            .disabled(ready == nil || code.count != 8)
        default: EmptyView()
        }
      }.padding(.horizontal, 22).frame(height: 62)
    }
    .frame(width: 770, height: 494)
    .background(Color(nsColor: .windowBackgroundColor))
    .autocorrectionDisabled().writingToolsBehavior(.disabled)
    .onAppear { channel = String(access.active ? access.channel : preference) }
    .onChange(of: format) {
      copied = false; error = nil
    }
    .onChange(of: channel) {
      copied = false; error = nil
    }
    .onChange(of: access.phase) {
      code = ""; error = nil; page = 0
      if access.phase != .pending { output = nil }
    }
    .onChange(of: code) { _, new in
      code = String(new.filter { $0.isASCII && $0.isNumber }.prefix(8))
      error = nil
    }
  }

  private var setup: some View {
    HStack(alignment: .top, spacing: 0) {
      VStack(alignment: .leading, spacing: 14) {
        Text(L("Local channel")).fontWeight(.semibold)
        TextField("1024–65535", text: $channel).font(.system(.body, design: .monospaced))
          .textFieldStyle(.roundedBorder).controlSize(.large).disabled(access.active)
        if AgentChannel.number(channel) == nil {
          Text(L("Choose a number from 1024 to 65535.")).foregroundStyle(.red).font(.callout)
        }
        hint(L("Use the same channel in your MCP client. The number is public and grants no access."))
        Divider()
        Label(L("One-time pairing"), systemImage: "key").fontWeight(.semibold)
        hint(
          L(
            "Start pairing, then ask your Agent to call latchphrase_pair. Return here with its eight-digit code."
          ))
        hint(L("Switching apps hides this sheet. Reopen Agent in the status bar to continue."))
      }.padding(22).frame(width: 296, alignment: .leading)
      Divider()
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Picker(L("MCP client configuration"), selection: $format) {
            Text(verbatim: "MCP · JSON").tag(AgentMCP.Configuration.json)
            Text(verbatim: "Codex · TOML").tag(AgentMCP.Configuration.codex)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 230)
          Spacer()
          Button {
            if let configuration {
              copied = SecureClipboard.copy(configuration)
              if !copied { error = L("Could not copy configuration.") }
            }
          } label: {
            Label(
              copied ? L("Copied") : format == .json ? L("Copy JSON") : L("Copy TOML"),
              systemImage: copied ? "checkmark" : "doc.on.doc")
          }.disabled(configuration == nil)
        }
        ScrollView {
          Text(verbatim: configuration ?? "").font(.system(size: 12, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        }
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
        hint(
          access.phase == .consumed
            ? L("The read was used. Pair again to share another snapshot.")
            : L("Only the app path and channel are copied. This configuration cannot unlock a project."))
      }.padding(22)
    }.frame(maxHeight: .infinity)
  }

  private var reviewPane: some View {
    HStack(alignment: .top, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 11) {
          Text(L("Code shown by your Agent")).fontWeight(.semibold)
          TextField(L("8-digit code"), text: $code)
            .font(.system(size: 17, weight: .medium, design: .monospaced)).tracking(3)
            .textFieldStyle(.roundedBorder).controlSize(.large)
            .focused($enteringCode).onAppear { enteringCode = true }
          Divider()
          Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 11) {
            GridRow {
              Text(L("Share only"))
              Picker(L("Share only"), selection: $options.source) {
                if options.source == .unselected {
                  Text(L("Choose content…")).tag(AgentReview.Source.unselected)
                }
                Text(L("Selected text")).tag(AgentReview.Source.selection).disabled(review.selection == nil)
                Text(L("Current file")).tag(AgentReview.Source.file).disabled(review.file == nil)
                Text(L("Selection list")).tag(AgentReview.Source.basket).disabled(review.basket == nil)
              }.labelsHidden()
            }
            GridRow {
              Text(L("Encryption"))
              Picker(L("Encryption"), selection: $cipher) {
                ForEach(AgentCipher.allCases, id: \.self) { value in Text(value.title).tag(value) }
              }.labelsHidden()
            }
            GridRow {
              Text(L("Expires in"))
              Picker(L("Expires in"), selection: $seconds) {
                ForEach(AgentAccess.lifetimes, id: \.self) { value in
                  Text(String(format: L("%d seconds"), value)).tag(value)
                }
              }.labelsHidden()
            }
          }
          Divider()
          Toggle(L("Rename identifiers to symbol_1, …"), isOn: $options.rename)
          hint(L("Strings, comments and other text may still contain secrets. Check the preview."))
        }.padding(20)
      }.frame(width: 296)
      Divider()
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text(L("What the Agent receives")).fontWeight(.semibold)
          Spacer()
          if let preview = ready?.preview {
            Text(
              String(
                format: L("%d characters · ≈ %d tokens"), preview.characterCount, preview.estimatedTokens)
            )
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          }
        }
        if let preview = ready?.preview {
          SourceEditor(
            text: preview.pages[min(page, preview.pages.count - 1)], path: "", readOnly: true,
            showsLineNumbers: false, onChange: { _ in }, onSelection: { _ in }, fontSize: 13
          )
          .id(page)
          .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
          if preview.pages.count > 1 {
            HStack {
              Text(String(format: L("Page %d of %d"), page + 1, preview.pages.count)).foregroundStyle(
                .secondary)
              Spacer()
              Button {
                page -= 1
              } label: {
                Image(systemName: "chevron.left")
              }
              .disabled(page == 0).accessibilityLabel(L("Previous page"))
              Button {
                page += 1
              } label: {
                Image(systemName: "chevron.right")
              }
              .disabled(page >= preview.pages.count - 1).accessibilityLabel(L("Next page"))
            }
          }
        } else if options.source == .unselected {
          VStack(spacing: 12) {
            Image(systemName: "text.viewfinder").font(.system(size: 26, weight: .light))
            Text(L("Choose what to share")).fontWeight(.medium)
            hint(
              L("Choose a scope on the left, or close this window to select text or build a selection list.")
            )
            .frame(maxWidth: 290).multilineTextAlignment(.center)
          }.foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if previewError || !review.available(options.source) {
          Text(L("Select text, a nonempty file or a valid selection list. The limit is 256 KiB."))
            .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        Label(
          L("All pages go to the client as plaintext. The Agent may store them or send them online."),
          systemImage: "exclamationmark.triangle"
        )
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }.padding(20)
    }.task(id: options) { await compose() }
  }

  private var granted: some View {
    VStack(spacing: 12) {
      Image(systemName: "checkmark.shield").font(.system(size: 42, weight: .light)).foregroundStyle(.tint)
      Text(L("Ask the paired Agent to call latchphrase_read.")).font(.headline)
      Text(
        (access.cipher?.title ?? "") + "  ·  "
          + ByteCountFormatter.string(fromByteCount: Int64(access.byteCount), countStyle: .file)
      )
      .font(.body.monospacedDigit()).foregroundStyle(.secondary)
      hint(
        L(
          "Switching apps keeps this grant active. Reading, locking, revoking or reaching the time limit ends access."
        )
      )
      .frame(maxWidth: 390).multilineTextAlignment(.center)
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func hint(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(.secondary).lineSpacing(2).fixedSize(
      horizontal: false, vertical: true)
  }

  private func start() {
    guard let value = AgentChannel.number(channel), model.agentReview?.id == review.id else { return }
    do {
      try access.start(value, in: model)
      preference = value
    } catch { self.error = L("Channel unavailable. Try a different number.") }
  }

  private func grant() {
    guard let ready else { return }
    do {
      try access.approve(code: code, output: ready, options: options, cipher: cipher, seconds: seconds)
    } catch { self.error = L("Check the code and the access time.") }
  }

  private func compose() async {
    output = nil; previewError = false; page = 0
    guard review.available(options.source), access.phase == .pending else { return }
    let flags = options
    let worker = Task.detached(priority: .userInitiated) { [review] in try review.build(flags) }
    do {
      let value = try await withTaskCancellationHandler {
        try await worker.value
      } onCancel: {
        worker.cancel()
      }
      guard !Task.isCancelled, model.agentReview?.id == review.id, options == flags else { return }
      output = value
    } catch { if !Task.isCancelled { previewError = true } }
  }
}
