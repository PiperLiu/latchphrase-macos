import ContentTools
import SwiftUI

struct CopyDraft: Identifiable {
  let id = UUID()
  let text: String
  var resuming: UUID?
  var clipboardSource = false
}

enum CopyOrigin {
  case draft(UUID)
  case review(UUID)
}

struct EncryptedTransfer: Identifiable {
  let id = UUID()
  let envelope: ChatEnvelopeResult
}

extension WorkspaceModel {
  func prepareClipboardCopy(using clipboard: ClipboardController = SecureClipboard.controller) {
    guard workspaceVisible, !pendingSecurityLock, !busy, promptReview == nil, copyDraft == nil else { return }
    guard let text = clipboard.board.string(forType: .string), !text.isEmpty,
      text.utf8.count <= WorkspaceModel.editorLimit
    else {
      error = L("Copy some plain text first, up to 2 MB."); return
    }
    copyDraft = CopyDraft(text: text, clipboardSource: true)
  }

  func readEncryptedMessage(using clipboard: ClipboardController = SecureClipboard.controller) throws {
    guard workspaceVisible, !pendingSecurityLock, !busy, decrypting,
      let message = clipboard.board.string(forType: .string)
    else { throw ContentError.invalidEnvelope }
    incomingPayload = try ChatEnvelope.compactPayload(message)
  }

  func prepareCopy(_ text: String, from fileID: UUID) {
    guard workspaceVisible, !pendingSecurityLock, !busy, selectedID == fileID,
      promptReview == nil, copyDraft == nil, !text.isEmpty
    else { return }
    copyDraft = CopyDraft(text: text)
  }

  func copyEnvelope(
    _ result: ChatEnvelopeResult, from origin: CopyOrigin,
    using clipboard: ClipboardController = SecureClipboard.controller
  ) -> Bool {
    guard workspaceVisible, !pendingSecurityLock, !busy else { return false }
    switch origin {
    case .draft(let id):
      guard copyDraft?.id == id, copyDraft?.resuming == nil else { return false }
    case .review(let id):
      guard promptReview?.id == id else { return false }
    }
    guard clipboard.copy(result.message) else { return false }
    if result.mode == .separateKey { transfer = EncryptedTransfer(envelope: result) }
    return true
  }

  func copyPart(of id: UUID, key: Bool, using clipboard: ClipboardController = SecureClipboard.controller)
    -> Bool
  {
    guard workspaceVisible, !pendingSecurityLock, !busy, let transfer, transfer.id == id else { return false }
    return clipboard.copy(key ? transfer.envelope.secret : transfer.envelope.message)
  }
}

struct ClipboardStatus: View {
  @ObservedObject var controller = SecureClipboard.controller
  var body: some View {
    if let expires = controller.expires {
      TimelineView(.periodic(from: Date(), by: 1)) { context in
        if controller.ownedChange == controller.board.changeCount {
          Button {
            controller.clearOwned()
          } label: {
            Label(
              String(format: L("Clear · %d s"), max(0, Int(ceil(expires.timeIntervalSince(context.date))))),
              systemImage: "clipboard")
          }.buttonStyle(.plain).monospacedDigit().help(L("Clear clipboard now"))
        }
      }
    }
  }
}

struct ChatExplanation: View {
  @ObservedObject var model: WorkspaceModel
  let source: String
  let origin: CopyOrigin
  @State var transferID: UUID?
  var clipboardSource = false
  @State var chatFormat = false
  @State private var includeKey = false
  @State private var copiedMessage = false
  @State private var copiedKey = false
  @State private var failure = false
  @Environment(\.dismiss) private var dismiss

  private var current: EncryptedTransfer? {
    guard let transfer = model.transfer, transfer.id == transferID else { return nil }
    return transfer
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 16) {
        Label(L("Encrypt & copy"), systemImage: "lock.doc").font(.system(size: 18, weight: .semibold))
        if let current {
          Label(L("Message and key are separate"), systemImage: "checkmark.shield.fill")
            .foregroundStyle(.green).font(.headline)
          if current.envelope.message.hasPrefix("latchphrase:") {
            Text(L("The recipient can open this message in Latchphrase using Clipboard → Decrypt message."))
          }
          Text(L("Paste the encrypted message first. Copying the key replaces the message on the clipboard."))
          HStack {
            Button(L("Copy message again")) { copy(current, key: false) }
            Button(L("Copy key")) { copy(current, key: true) }.buttonStyle(.borderedProminent)
          }
          Text(
            L(
              "Send the key through a different trusted channel. Anyone who gets both parts can read the text."
            ))
          Text(L("After switching apps, reopen Message & key in the status bar. Locking discards the pair."))
            .foregroundStyle(.secondary)
        } else {
          HStack(spacing: 12) {
            step("text.alignleft", String(format: L("%d characters"), source.count))
            Image(systemName: "arrow.right").foregroundStyle(.tertiary)
            step("lock.shield", "AES-256-GCM")
            Image(systemName: "arrow.right").foregroundStyle(.tertiary)
            step("clipboard", includeKey ? L("Ciphertext + key") : L("Ciphertext only"))
          }.padding(14).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 9))
          if clipboardSource {
            Text(L("Clipboard preview")).font(.headline)
            SourceEditor(
              text: source, path: "", readOnly: true, showsLineNumbers: false,
              onChange: { _ in }, onSelection: { _ in }
            ).frame(height: 82)
              .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
          }
          Picker(L("Message format"), selection: $chatFormat) {
            Text("Latchphrase").tag(false)
            Text(L("Chat with Python")).tag(true)
          }.pickerStyle(.segmented).onChange(of: chatFormat) { _, _ in
            includeKey = false; copiedMessage = false; failure = false
          }
          if chatFormat {
            Text(
              L(
                "The message includes a Python decoder. The recipient needs Python and cryptography. Anyone who decrypts it, including a chat service, can read the text."
              ))
            Toggle(L("Include the key in the same message"), isOn: $includeKey)
              .toggleStyle(.checkbox).onChange(of: includeKey) { _, _ in
                copiedMessage = false; failure = false
              }
          } else {
            Text(L("The recipient can open this message in Latchphrase using Clipboard → Decrypt message."))
          }
          if includeKey {
            Label(
              L("Anyone who sees the message can decrypt it. This only disguises the text."),
              systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.orange)
          } else {
            Text(L("Copy the encrypted message, then send its key through a separate trusted channel."))
            if model.transfer != nil {
              Label(
                L("This will replace your previous message and key."), systemImage: "exclamationmark.triangle"
              )
              .foregroundStyle(.orange)
            }
          }
        }
        Text(
          L(
            "Other apps may read the clipboard. Latchphrase clears its unchanged copy after 60 seconds or when locked."
          )
        )
        .font(.callout).foregroundStyle(.secondary)
        if failure { Text(L("The clipboard could not be updated.")).foregroundStyle(.red) }
      }.lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(24)
      Divider()
      HStack {
        if current != nil {
          Button(L("Forget pair"), role: .destructive) {
            if current != nil { model.transfer = nil; SecureClipboard.clearOwned() }
            dismiss()
          }
        }
        if copiedKey || copiedMessage {
          Text(copiedKey ? L("Key copied") : L("Message copied")).foregroundStyle(.secondary)
        }
        Spacer()
        Button(L("Close")) { dismiss() }.keyboardShortcut(.cancelAction)
        if current == nil && !source.isEmpty {
          Button(includeKey ? L("Copy with key") : L("Copy encrypted message")) {
            guard model.workspaceVisible else { return }
            do {
              let value = try ChatEnvelope.seal(
                source, mode: includeKey && chatFormat ? .includedKey : .separateKey, compact: !chatFormat)
              copiedMessage = model.copyEnvelope(value, from: origin)
              failure = !copiedMessage
              if copiedMessage && !includeKey { transferID = model.transfer?.id }
            } catch { failure = true }
          }.buttonStyle(.borderedProminent).tint(includeKey ? Color.orange : Color.accentColor)
        }
      }.padding(.horizontal, 22).padding(.vertical, 16)
    }.font(.system(size: 13)).frame(width: 530).disabled(!model.workspaceVisible)
  }

  private func copy(_ pair: EncryptedTransfer, key: Bool) {
    let success = model.copyPart(of: pair.id, key: key)
    copiedMessage = success && !key; copiedKey = success && key; failure = !success
  }

  private func step(_ icon: String, _ title: String) -> some View {
    VStack(spacing: 7) {
      Image(systemName: icon).font(.system(size: 18)).foregroundStyle(Color.accentColor)
      Text(title).font(.system(size: 12, weight: .medium))
    }.frame(maxWidth: .infinity)
  }
}
