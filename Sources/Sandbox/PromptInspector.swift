import ContentTools
import SwiftUI

struct PromptInspector: View {
  @ObservedObject var model: WorkspaceModel
  @State private var includeTree = true
  @State private var relatedOnly = true
  @State private var depth = 4
  @State private var rename = false
  @State private var compact = false
  @State private var showChat = false
  @State private var copied = false

  var result: String {
    (try? PromptComposer.compose(
      selections: model.promptSelections, allPaths: model.files.map(\.path),
      options: PromptOptions(
        includeTree: includeTree, treeDepth: depth, relatedFilesOnly: relatedOnly, renameIdentifiers: rename,
        compactWhitespace: compact))) ?? ""
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 7) {
        Image(systemName: "text.badge.plus").foregroundStyle(.secondary)
        Text(L("Prompt composer")).font(.system(size: 13, weight: .semibold))
        Spacer()
        Button {
          model.inspector = false
        } label: {
          Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
            .frame(width: 22, height: 22).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary)
          .help(L("Close")).accessibilityLabel(L("Close"))
      }.padding(.horizontal, 14).frame(height: 40)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          selections
          VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L("File tree"))
            Toggle(L("Include file tree"), isOn: $includeTree)
            if includeTree {
              VStack(alignment: .leading, spacing: 10) {
                Toggle(L("Only selected files"), isOn: $relatedOnly)
                Stepper(value: $depth, in: 1...12) {
                  HStack {
                    Text(L("Tree depth"))
                    Spacer()
                    Text("\(depth)").monospacedDigit().foregroundStyle(.secondary)
                  }
                }
              }.padding(.leading, 18)
            }
          }
          VStack(alignment: .leading, spacing: 10) {
            sectionTitle(L("Text transformations"))
            Toggle(L("Rename identifiers"), isOn: $rename)
            Toggle(L("Compact whitespace"), isOn: $compact)
            if rename || compact {
              HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                Text(
                  L(
                    "Heuristic transformations can change meaning or break code. They do not remove secrets. Review before copying."
                  )
                ).font(.system(size: 12)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
              }.padding(10).background(Color.orange.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
            }
          }
          if !result.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
              sectionTitle(L("Preview"))
              ScrollView([.horizontal, .vertical]) {
                Text(result).font(.system(size: 11, design: .monospaced)).lineSpacing(2)
                  .frame(maxWidth: .infinity, alignment: .leading).padding(10)
              }.frame(height: 200)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator.opacity(0.4)))
            }
          }
        }.padding(14)
      }
      Divider()
      VStack(alignment: .leading, spacing: 10) {
        Button {
          copied = SecureClipboard.copy(result)
          guard copied else { model.error = L("The clipboard could not be updated."); return }
          model.notice = L("Copied. Clipboard clears after 60 seconds if unchanged.")
        } label: {
          Label(copied ? L("Copied") : L("Copy prompt"), systemImage: copied ? "checkmark" : "doc.on.doc")
            .font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).controlSize(.regular)
          .tint(result.isEmpty ? Color.gray : Color.accentColor).disabled(result.isEmpty)
        Button {
          showChat = true
        } label: {
          Label(L("Chat obfuscation…"), systemImage: "text.bubble")
            .font(.system(size: 12)).frame(maxWidth: .infinity)
        }.buttonStyle(.borderless).disabled(result.isEmpty)
        Text(L("Copying leaves the vault. Other apps may read your clipboard."))
          .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(2)
          .fixedSize(horizontal: false, vertical: true)
      }.padding(14)
    }.font(.system(size: 13)).controlSize(.small).background(.bar)
      .sheet(isPresented: $showChat) { ChatExplanation(source: result) }
      .onChange(of: model.shielded) { _, hidden in if hidden { showChat = false } }
      .onChange(of: result) { _, _ in copied = false }
  }

  private var selections: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 6) {
        sectionTitle(L("Selections"))
        Text("\(model.promptSelections.count)").font(.system(size: 11)).monospacedDigit()
          .foregroundStyle(.secondary)
        Spacer()
        if !model.promptSelections.isEmpty {
          Button(L("Clear selections")) { model.promptSelections = [] }
            .font(.system(size: 11)).buttonStyle(.borderless)
        }
      }
      if model.promptSelections.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          Image(systemName: "text.alignleft").font(.system(size: 24, weight: .light))
            .foregroundStyle(.tertiary).padding(.bottom, 2)
          Text(L("No selections yet")).font(.system(size: 13, weight: .medium))
          Text(L("Select lines in the editor, then choose Add selection."))
            .font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
          Text("⇧⌘P").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 4))
            .accessibilityLabel(L("Add selection to prompt"))
        }.padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
      } else {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(Array(model.promptSelections.enumerated()), id: \.offset) { index, selection in
            HStack(alignment: .top, spacing: 8) {
              Image(systemName: "doc.text").font(.system(size: 13)).foregroundStyle(.secondary)
                .padding(.top, 1)
              VStack(alignment: .leading, spacing: 4) {
                Text((selection.path as NSString).lastPathComponent)
                  .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(selection.path).font(.system(size: 11)).foregroundStyle(.secondary)
                  .lineLimit(1).truncationMode(.middle)
                Text(
                  L("Lines") + " "
                    + selection.ranges.map { "\($0.lowerBound)–\($0.upperBound)" }.joined(separator: ", ")
                )
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2)
              }.help(selection.path)
              Spacer(minLength: 2)
              Button {
                model.promptSelections.remove(at: index)
              } label: {
                Image(systemName: "minus.circle").font(.system(size: 12))
                  .frame(width: 20, height: 20).contentShape(Rectangle())
              }.buttonStyle(.plain).foregroundStyle(.secondary)
                .help(L("Remove selection")).accessibilityLabel(L("Remove selection") + ": " + selection.path)
            }
          }
        }
        Text(L("Add selections across files. Each selection keeps a snapshot until you remove it."))
          .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func sectionTitle(_ key: String) -> some View {
    Text(key).font(.system(size: 12, weight: .semibold))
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
