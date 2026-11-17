import SwiftUI
import VaultCore

struct ProjectDisclosureFields: View {
  @Binding var showsName: Bool
  @Binding var hint: String
  var hintError: String? {
    do { try VaultProjectMetadata.validateHint(hint); return nil } catch {
      return L(error.localizedDescription)
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Toggle(L("Show project name when locked"), isOn: $showsName).toggleStyle(.checkbox)
      VStack(alignment: .leading, spacing: 6) {
        Text(L("Password hint (optional)")).font(.system(size: 12, weight: .medium))
        TextField(L("A few keywords to help you remember"), text: $hint)
          .accessibilityLabel(L("Password hint (optional)"))
          .overlay {
            if hintError != nil {
              RoundedRectangle(cornerRadius: 5).strokeBorder(.red, lineWidth: 1).allowsHitTesting(false)
            }
          }
        if let hintError {
          Label(hintError, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red).font(.callout)
        }
      }
      Text(
        L(
          "Visible names and password hints are stored unencrypted on this Mac. Do not include your password or sensitive information. They are not included in exported packages."
        )
      )
      .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct ProjectSettingsSheet: View {
  @ObservedObject var model: WorkspaceModel
  let projectID: UUID
  let generation: UInt64
  @Environment(\.dismiss) private var dismiss
  @FocusState private var focused: Bool
  @State private var name = ""
  @State private var showsName = true
  @State private var hint = ""
  @State private var touched = false
  @State private var failure: String?
  private var nameError: String? {
    do { try VaultProjectMetadata.validateName(name); return nil } catch {
      return L(error.localizedDescription)
    }
  }
  private var valid: Bool {
    nameError == nil && (try? VaultProjectMetadata.validateHint(hint)) != nil
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 20) {
        Label(L("Project settings"), systemImage: "slider.horizontal.3")
          .font(.system(size: 17, weight: .semibold))
        VStack(alignment: .leading, spacing: 6) {
          Text(L("Project name")).font(.system(size: 12, weight: .medium))
          TextField("", text: $name).focused($focused).accessibilityLabel(L("Project name"))
            .overlay {
              if touched && nameError != nil {
                RoundedRectangle(cornerRadius: 5).strokeBorder(.red, lineWidth: 1).allowsHitTesting(false)
              }
            }
          if touched, let nameError {
            Label(nameError, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red).font(.callout)
          }
        }
        ProjectDisclosureFields(showsName: $showsName, hint: $hint)
        if let failure {
          Label(failure, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red).font(.callout)
        }
        if model.busy { OperationProgressView(monitor: model.operation, showPath: false) }
      }.padding(24).disabled(model.busy)
      Divider()
      HStack {
        Spacer()
        Button(L("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L("Save changes")) { save() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          .disabled(!valid)
      }.padding(16).disabled(model.busy)
    }.frame(width: 520).font(.system(size: 13)).textFieldStyle(.roundedBorder)
      .autocorrectionDisabled().writingToolsBehavior(.disabled).interactiveDismissDisabled(model.busy)
      .onAppear {
        name = model.session?.name ?? ""; showsName = model.session?.showsNameWhenLocked ?? true
        hint = model.session?.passwordHint ?? ""; focused = true
      }
      .onChange(of: name) { _, _ in
        touched = true; failure = nil
      }
      .onChange(of: model.error) { _, value in if let value { failure = value; model.error = nil } }
      .onDisappear {
        name = ""; hint = ""; failure = nil
      }
  }
  private func save() {
    guard valid, model.session?.id == projectID, model.securityGeneration == generation else { return }
    Task {
      if await model.performFileOperation(
        .properties(
          name: name.trimmingCharacters(in: .whitespaces),
          showsName: showsName, hint: hint.trimmingCharacters(in: .whitespaces)))
      {
        dismiss()
      }
    }
  }
}
