import ContentTools
import SwiftUI

/// Only the received ciphertext can outlive this sheet while the same project is unlocked.
struct DecryptSheet: View {
  @ObservedObject var model: WorkspaceModel
  @State private var key = ""
  @State private var result: Data?
  @State private var error: String?
  @State private var page = 0
  @Environment(\.dismiss) private var dismiss
  @FocusState private var keyFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 16) {
        Label(L("Decrypt message"), systemImage: "lock.open").font(.system(size: 18, weight: .semibold))
        if let result {
          let pages = TextPages(data: result)
          SourceEditor(
            text: pages.text(page), path: "", readOnly: true, showsLineNumbers: false,
            onChange: { _ in }, onSelection: { _ in }
          )
          .id(page).frame(height: 260).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
          HStack {
            Text(L("Read only. This text is not saved to your project.")).foregroundStyle(.secondary)
            Spacer()
            if pages.count > 1 {
              Button {
                page -= 1
              } label: {
                Image(systemName: "chevron.left")
              }
              .disabled(page == 0).accessibilityLabel(L("Previous page"))
              Text(String(format: L("Page %d of %d"), page + 1, pages.count))
              Button {
                page += 1
              } label: {
                Image(systemName: "chevron.right")
              }
              .disabled(page + 1 >= pages.count).accessibilityLabel(L("Next page"))
            }
          }.font(.callout)
        } else {
          Text(
            L(
              "Paste a Latchphrase message, then enter the key you received separately. Decoding happens on this Mac."
            )
          )
          .fixedSize(horizontal: false, vertical: true)
          HStack {
            Button(L("Paste encrypted message")) {
              key = ""; error = nil; model.incomingPayload = nil
              do { try model.readEncryptedMessage(); keyFocused = true } catch {
                self.error = L("Copy a message beginning with latchphrase:v1: and try again.")
              }
            }
            if model.incomingPayload != nil {
              Label(L("Message ready"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
              Button(L("Clear")) {
                model.incomingPayload = nil; key = ""; error = nil
              }.buttonStyle(.plain)
            }
          }
          SecureField(L("Separate key"), text: $key).focused($keyFocused)
            .textFieldStyle(.roundedBorder).disabled(model.incomingPayload == nil)
          Text(
            L(
              "Switching apps clears the key and preview. The pasted ciphertext stays in memory until you close this dialog or lock."
            )
          )
          .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
          if let error { Text(error).foregroundStyle(.red) }
        }
      }.padding(24)
      Divider()
      HStack {
        Spacer()
        Button(L("Close")) {
          model.incomingPayload = nil; dismiss()
        }.keyboardShortcut(.cancelAction)
        if result == nil {
          Button(L("Decrypt")) {
            guard model.workspaceVisible, let payload = model.incomingPayload else { return }
            do {
              let value = try ChatEnvelope.open(payload: payload, secret: key)
              result = Data(value.utf8); key = ""; model.incomingPayload = nil
            } catch { self.error = L(ContentError.invalidEnvelope.localizedDescription) }
          }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            .disabled(model.incomingPayload == nil || key.isEmpty)
        }
      }.padding(16)
    }.frame(width: 540).font(.system(size: 13))
      .autocorrectionDisabled().writingToolsBehavior(.disabled)
      .onDisappear {
        result = nil; key = ""; error = nil
      }
  }
}
