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
      HStack {
        Text(L("PROMPT COMPOSER")).font(.caption.weight(.semibold)); Spacer();
        Button {
          model.inspector = false
        } label: {
          Image(systemName: "xmark")
        }.buttonStyle(.plain).help(L("Close"))
      }.foregroundStyle(.secondary).padding(15)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Text(L("Select lines, then add them here.")).font(.headline)
          Text(L("Add selections across files. Each selection keeps a snapshot until you remove it.")).font(
            .caption
          ).foregroundStyle(.secondary)
          ForEach(Array(model.promptSelections.enumerated()), id: \.offset) { index, selection in
            HStack(alignment: .top) {
              Image(systemName: "text.alignleft").foregroundStyle(.blue)
              VStack(alignment: .leading, spacing: 4) {
                Text(selection.path).font(.caption.weight(.medium)).lineLimit(2)
                Text(selection.ranges.map { "\($0.lowerBound)–\($0.upperBound)" }.joined(separator: ", "))
                  .font(.caption2.monospaced()).foregroundStyle(.secondary)
              }
              Spacer()
              Button {
                model.promptSelections.remove(at: index)
              } label: {
                Image(systemName: "minus.circle")
              }.buttonStyle(.plain).help(L("Remove selection"))
            }.padding(10).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
          }
          if !model.promptSelections.isEmpty {
            Button(L("Clear selections")) { model.promptSelections = [] }.font(.caption)
          }
          Divider()
          Toggle(L("Include file tree"), isOn: $includeTree)
          if includeTree {
            Toggle(L("Only selected files"), isOn: $relatedOnly)
            Stepper(L("Tree depth") + ": \(depth)", value: $depth, in: 1...12)
          }
          Divider()
          Text(L("Text transformations")).font(.headline)
          Toggle(L("Rename identifiers"), isOn: $rename)
          Toggle(L("Compact whitespace"), isOn: $compact)
          if rename || compact {
            Text(
              L(
                "Heuristic transformations can change meaning or break code. They do not remove secrets. Review before copying."
              )
            ).font(.caption).foregroundStyle(.orange)
          }
          if !result.isEmpty {
            Text(L("Preview")).font(.headline)
            ScrollView([.horizontal, .vertical]) {
              Text(result).font(.system(size: 10, design: .monospaced)).frame(
                maxWidth: .infinity, alignment: .leading
              ).padding(10)
            }
            .frame(height: 210).background(
              Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
          }
        }.font(.system(size: 12)).padding(15)
      }
      Divider()
      VStack(alignment: .leading, spacing: 10) {
        Button {
          copied = SecureClipboard.copy(result);
          guard copied else { model.error = L("The clipboard could not be updated."); return };
          model.notice = L("Copied. Clipboard clears after 60 seconds if unchanged.")
        } label: {
          Label(copied ? L("Copied") : L("Copy prompt"), systemImage: "doc.on.doc").frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).disabled(result.isEmpty)
        Button {
          showChat = true
        } label: {
          Label(L("Chat obfuscation…"), systemImage: "text.bubble").frame(maxWidth: .infinity)
        }.disabled(result.isEmpty)
        Text(L("Copying leaves the vault. Other apps may read your clipboard.")).font(.caption2)
          .foregroundStyle(.secondary)
      }.padding(15)
    }.background(.bar)
      .sheet(isPresented: $showChat) { ChatExplanation(source: result) }
      .onChange(of: model.shielded) { _, hidden in if hidden { showChat = false } }
      .onChange(of: result) { _, _ in copied = false }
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
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        Image(systemName: "text.bubble.fill").foregroundStyle(.blue).font(.title);
        Text(L("Chat obfuscation")).font(.title2.bold()); Spacer()
      }
      Text(L("A less readable message in transit.")).font(.headline)
      HStack(spacing: 12) {
        diagramStep("doc.text", L("Your selection"), L("Readable text"))
        Image(systemName: "arrow.right").foregroundStyle(.secondary)
        diagramStep(
          "lock.doc", L("Sealed message"), separateKey ? L("Ciphertext only") : L("Ciphertext + key"))
        Image(systemName: "arrow.right").foregroundStyle(.secondary)
        diagramStep("bubble.left.and.text.bubble.right", L("Chat tool"), L("Runs the decoder"))
      }.padding(.vertical, 12)
      VStack(alignment: .leading, spacing: 10) {
        Text(L("1. Copy the generated message and paste it into your chat."))
        Text(L("2. Ask the chat tool to run the included Python decoder in its code environment."))
        Text(L("3. The decoded selection becomes visible to the chat provider."))
      }.font(.callout)
      Text(
        L(
          "The key travels with the message by default. Anyone who captures the whole message can decode it. This adds friction to direct keyword matching; it does not defeat an active interceptor or make the chat provider unable to read your content. HTTPS already encrypts ordinary traffic in transit."
        )
      ).font(.callout).foregroundStyle(.secondary)
      Text(
        L(
          "Decoding requires a tool that can execute Python with the cryptography package. A chat model cannot reliably decrypt by reading the ciphertext."
        )
      ).font(.caption).foregroundStyle(.secondary)
      Toggle(L("Advanced: keep the key separate"), isOn: $separateKey).onChange(of: separateKey) { _, _ in
        generated = nil; copied = false
      }
      if let generated, separateKey {
        HStack {
          Text(L("Share this key through a separate trusted channel.")).font(.caption); Spacer();
          Button(L("Copy key")) {
            if !SecureClipboard.copy(generated.secret) { failure = L("The clipboard could not be updated.") }
          }
        }
      }
      if let failure { Text(failure).foregroundStyle(.red) }
      HStack {
        Text(copied ? L("Message copied. Paste it into your chat.") : L("Nothing is sent by Latchphrase."))
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button(L("Close")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L("Generate & copy")) {
          failure = nil
          do {
            let value = try ChatEnvelope.seal(source, mode: separateKey ? .separateKey : .includedKey);
            generated = value; copied = SecureClipboard.copy(value.message)
            if !copied { failure = L("The clipboard could not be updated.") }
          } catch { failure = error.localizedDescription }
        }.buttonStyle(.borderedProminent)
      }
    }.padding(28).frame(width: 640)
      .onDisappear {
        generated = nil; failure = nil; copied = false
      }
  }
  func diagramStep(_ icon: String, _ title: String, _ subtitle: String) -> some View {
    VStack(spacing: 10) {
      Image(systemName: icon).font(.system(size: 28, weight: .light)).foregroundStyle(.blue);
      Text(title).font(.callout.weight(.semibold)); Text(subtitle).font(.caption2).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity).padding(.vertical, 20).background(
      .quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
  }
}
