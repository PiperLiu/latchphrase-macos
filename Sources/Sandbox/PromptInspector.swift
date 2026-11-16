import ContentTools
import SwiftUI

/// Collection stage: references only. Review and disclosure controls live in a separate modal.
struct PromptInspector: View {
  @ObservedObject var model: WorkspaceModel

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 7) {
        Image(systemName: "checklist").foregroundStyle(.secondary)
        Text(L("Selection list")).font(.system(size: 13, weight: .semibold))
        Text("\(model.promptSelections.count)").monospacedDigit().foregroundStyle(.secondary)
        Spacer()
        Button {
          model.inspector = false
        } label: {
          Image(systemName: "xmark").frame(width: 22, height: 22).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary)
          .help(L("End multi-select")).accessibilityLabel(L("End multi-select"))
      }.padding(.horizontal, 14).frame(height: 40)
      Divider()
      if model.promptSelections.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          Image(systemName: "text.badge.plus").font(.system(size: 24, weight: .light)).foregroundStyle(
            .secondary)
          Text(L("No selections yet")).fontWeight(.medium)
          Text(L("Select lines and choose Add lines, or add an entire file with its + button."))
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(16)
        Spacer()
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(model.promptSelections) { item in
              HStack(alignment: .top, spacing: 8) {
                Image(systemName: item.ranges.isEmpty ? "doc" : "text.alignleft").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 5) {
                  Text((item.path as NSString).lastPathComponent).fontWeight(.medium)
                    .lineLimit(1).truncationMode(.middle)
                  Text(item.path).font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                  Text(
                    item.ranges.isEmpty
                      ? L("Entire file")
                      : L("Lines") + " "
                        + item.ranges.map {
                          "\($0.lowerBound)–\($0.upperBound)"
                        }.joined(separator: ", ")
                  )
                  .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2)
                }.help(item.path)
                Spacer(minLength: 0)
                Button {
                  model.promptSelections.removeAll { $0.id == item.id }
                } label: {
                  Image(systemName: "minus.circle").frame(width: 22, height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                  .help(L("Remove selection")).accessibilityLabel(L("Remove selection") + ": " + item.path)
              }.padding(14)
              Divider().padding(.leading, 14)
            }
          }
        }
      }
      Divider()
      VStack(alignment: .leading, spacing: 12) {
        Text(
          L(
            "Next reads the latest file contents. Line selections follow line numbers, so check them after editing."
          )
        )
        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
          Button(L("Clear selections")) { model.promptSelections = [] }.buttonStyle(.borderless)
          Spacer()
          Button(L("Next…")) { model.beginPromptReview() }.buttonStyle(.borderedProminent)
        }.disabled(model.promptSelections.isEmpty || model.busy)
      }.padding(14)
    }.font(.system(size: 12)).background(.bar)
  }
}

struct PromptReviewSheet: View {
  @ObservedObject var model: WorkspaceModel
  let snapshot: PromptReview
  @State private var options = PromptOptions()
  @State private var output: PromptPreview?
  @State private var builtOptions: PromptOptions?
  @State private var page = 0
  @State private var failure: String?
  @State private var showChat = false
  @State private var copied = false

  private var ready: Bool {
    output != nil && builtOptions == options && model.promptReview?.id == snapshot.id && !model.shielded
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 6) {
          Text(L("Review & copy")).font(.system(size: 17, weight: .semibold))
          Text(L("Contents are fixed for this review. Go back to edit or change your selection."))
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Spacer()
      }.padding(20)
      Divider()
      HStack(alignment: .top, spacing: 0) {
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
              Text(L("File tree")).fontWeight(.semibold)
              Toggle(L("Include file tree"), isOn: $options.includeTree)
              Toggle(L("Only selected files"), isOn: $options.relatedFilesOnly).disabled(!options.includeTree)
              Stepper(value: $options.treeDepth, in: 1...12) {
                Text(L("Tree depth") + "  \(options.treeDepth)")
              }.disabled(!options.includeTree)
            }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
              Text(L("Text transformations")).fontWeight(.semibold)
              Toggle(L("Rename identifiers"), isOn: $options.renameIdentifiers)
              Toggle(L("Compact whitespace"), isOn: $options.compactWhitespace)
              if options.renameIdentifiers || options.compactWhitespace {
                Label(
                  L(
                    "Heuristic transformations can change meaning or break code. They do not remove secrets. Review before copying."
                  ), systemImage: "exclamationmark.triangle"
                )
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
              }
            }
            Text(L("Token counts are approximate and vary by model and language."))
              .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
          }.padding(18)
        }.frame(width: 230)
        Divider()
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Text(L("Preview")).fontWeight(.semibold)
            Spacer()
            if ready, let output {
              Text(
                String(
                  format: L("%d characters · ≈ %d tokens"), output.characterCount, output.estimatedTokens)
              )
              .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
            }
          }
          if let failure {
            Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
              .fixedSize(horizontal: false, vertical: true)
            Spacer()
          } else if ready, let output {
            SourceEditor(
              text: output.pages[min(page, output.pages.count - 1)], path: "",
              readOnly: true, showsLineNumbers: false, onChange: { _ in }, onSelection: { _ in }
            )
            .id(page)
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
            HStack {
              Text(String(format: L("Page %d of %d"), page + 1, output.pages.count))
                .monospacedDigit().foregroundStyle(.secondary)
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
              .disabled(page + 1 == output.pages.count).accessibilityLabel(L("Next page"))
            }.font(.system(size: 11))
            if output.pages.count > 1 {
              Text(L("The preview is paged for large selections. Copy includes every page."))
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
          } else {
            ProgressView(L("Preparing preview…")).frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
      }.frame(maxHeight: .infinity)
      Divider()
      HStack(spacing: 12) {
        Button(L("Back")) { model.promptReview = nil }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(L("Chat obfuscation…")) { if ready { showChat = true } }.disabled(!ready)
        Button(copied ? L("Copied") : L("Copy prompt")) {
          guard ready, let output else { return }
          copied = SecureClipboard.copy(output.text)
          if !copied {
            failure = L("The clipboard could not be updated.")
          } else {
            model.notice = L("Copied. Clipboard clears after 60 seconds if unchanged.")
          }
        }.buttonStyle(.borderedProminent).disabled(!ready).keyboardShortcut(.defaultAction)
      }.padding(.horizontal, 20).padding(.top, 14)
      Text(L("Copying leaves the vault. Other apps may read your clipboard."))
        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.vertical, 12)
    }.font(.system(size: 12)).frame(width: 840, height: 560)
      .task(id: options) { await compose() }
      .sheet(isPresented: $showChat) {
        if ready, let output { ChatExplanation(source: output.text) }
      }
      .onDisappear {
        output = nil; builtOptions = nil; showChat = false
      }
  }

  private func compose() async {
    output = nil; builtOptions = nil; failure = nil; copied = false; page = 0
    let requested = options
    let task = Task.detached(priority: .userInitiated) {
      let text = try PromptComposer.compose(
        selections: try snapshot.resolve(), allPaths: snapshot.allPaths, options: requested)
      return try PromptPreview(text: text)
    }
    do {
      let result = try await withTaskCancellationHandler {
        try await task.value
      } onCancel: {
        task.cancel()
      }
      try Task.checkCancellation()
      guard model.promptReview?.id == snapshot.id, options == requested, !model.shielded else { return }
      output = result; builtOptions = requested
    } catch is CancellationError {} catch {
      guard !Task.isCancelled, model.promptReview?.id == snapshot.id, options == requested else { return }
      failure = L(error.localizedDescription)
    }
  }
}

struct ChatExplanation: View {
  let source: String
  @Environment(\.dismiss) private var dismiss
  @State private var separateKey = false
  @State private var generated: ChatEnvelopeResult?
  @State private var failure: String?
  @State private var copied = false

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 10) {
        Image(systemName: "text.bubble").foregroundStyle(.secondary).font(.system(size: 22, weight: .regular))
        Text(L("Chat obfuscation")).font(.system(size: 16, weight: .semibold))
        Spacer()
      }
      Text(L("A less readable message in transit.")).font(.system(size: 13, weight: .medium))
      HStack(spacing: 10) {
        diagramStep("doc.text", L("Your selection"), L("Readable text"))
        Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(.tertiary)
        diagramStep(
          "lock.doc", L("Sealed message"), separateKey ? L("Ciphertext only") : L("Ciphertext + key"))
        Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(.tertiary)
        diagramStep("bubble.left.and.text.bubble.right", L("Chat tool"), L("Runs the decoder"))
      }.padding(14).background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
      VStack(alignment: .leading, spacing: 8) {
        Text(L("1. Copy the generated message and paste it into your chat."))
        Text(L("2. Ask the chat tool to run the included Python decoder in its code environment."))
        Text(L("3. The decoded selection becomes visible to the chat provider."))
      }.font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
      Text(
        L(
          "The key travels with the message by default. Anyone who captures the whole message can decode it. This adds friction to direct keyword matching; it does not defeat an active interceptor or make the chat provider unable to read your content. HTTPS already encrypts ordinary traffic in transit."
        )
      ).font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
      Text(
        L(
          "Decoding requires a tool that can execute Python with the cryptography package. A chat model cannot reliably decrypt by reading the ciphertext."
        )
      ).font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
      Text(
        L(
          "The message asks the recipient not to echo decoded text unless you explicitly request it. This is an instruction, not a guarantee; the recipient and its tools may still expose content."
        )
      )
      .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Toggle(L("Advanced: keep the key separate"), isOn: $separateKey).onChange(of: separateKey) { _, _ in
        generated = nil; copied = false
      }
      if let generated, separateKey {
        HStack(spacing: 12) {
          Text(L("Share this key through a separate trusted channel.")).font(.system(size: 12))
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Spacer()
          Button(L("Copy key")) {
            if !SecureClipboard.copy(generated.secret) { failure = L("The clipboard could not be updated.") }
          }
        }
      }
      if let failure { Text(failure).font(.system(size: 12)).foregroundStyle(.red) }
      Divider()
      HStack(spacing: 12) {
        Text(copied ? L("Message copied. Paste it into your chat.") : L("Nothing is sent by Latchphrase."))
          .font(.system(size: 11)).foregroundStyle(.secondary)
        Spacer()
        Button(L("Close")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L("Generate & copy")) {
          failure = nil
          do {
            let value = try ChatEnvelope.seal(source, mode: separateKey ? .separateKey : .includedKey)
            generated = value; copied = SecureClipboard.copy(value.message)
            if !copied { failure = L("The clipboard could not be updated.") }
          } catch { failure = error.localizedDescription }
        }.buttonStyle(.borderedProminent)
      }
    }.font(.system(size: 13)).controlSize(.regular).padding(24).frame(width: 600)
      .onDisappear {
        generated = nil; failure = nil; copied = false
      }
  }

  private func diagramStep(_ icon: String, _ title: String, _ subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Image(systemName: icon).font(.system(size: 17)).foregroundStyle(.secondary)
      Text(title).font(.system(size: 12, weight: .semibold))
      Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
