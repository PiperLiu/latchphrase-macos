import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VaultCore

struct ProjectSheet: View {
  let mode: WorkspaceView.WorkspaceSheet
  @ObservedObject var model: WorkspaceModel
  let urls: [URL]
  let projectID: UUID?
  let packageURL: URL?
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var password = ""
  @State private var confirmation = ""
  @State private var localPassword = ""
  @State private var remember = false
  @State private var processing = false
  @State private var failure: String?
  @FocusState private var focused: Bool
  var title: String {
    switch mode {
    case .create: L("New encrypted project")
    case .unlock: L("Unlock project")
    case .importPackage: L("Import encrypted project")
    case .exportPackage: L("Export encrypted project")
    case .newFile: L("New file")
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 12) {
        Image(systemName: mode == .newFile ? "doc.badge.plus" : "lock.square.stack").font(
          .system(size: 32, weight: .light)
        ).foregroundStyle(.blue)
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.title2.bold()); Text("Latchphrase").font(.caption).foregroundStyle(.secondary)
        }
      }
      if mode == .create {
        TextField(L("Project name"), text: $name).focused($focused)
        if !urls.isEmpty {
          Text(urls.map(\.lastPathComponent).joined(separator: ", ")).font(.caption).lineLimit(3)
            .foregroundStyle(.secondary)
        }
      }
      if mode == .newFile {
        TextField(L("Relative path, e.g. notes/ideas.md"), text: $name).focused($focused)
        Text(L("Use / to create folders. Your new document is encrypted immediately.")).font(.caption)
          .foregroundStyle(.secondary)
      } else {
        SecureField(mode == .exportPackage ? L("Export password") : L("Password"), text: $password).focused(
          $focused)
        if mode == .create || mode == .exportPackage {
          SecureField(L("Confirm password"), text: $confirmation)
        }
        if mode == .create || mode == .exportPackage {
          Text(L("Use at least 12 characters. A long, unique passphrase works best.")).font(.caption)
            .foregroundStyle(.secondary)
        }
        if mode == .create {
          Toggle(L("Enable device unlock on this Mac"), isOn: $remember)
          Text(L("Uses Touch ID or your Mac login when supported. Keep your project password for recovery."))
            .font(.caption).foregroundStyle(.secondary)
          Text(L("Import copies files. It does not remove the original files.")).font(.caption)
            .foregroundStyle(.secondary)
        }
        if mode == .importPackage {
          SecureField(L("New local password (optional)"), text: $localPassword)
          Text(L("Leave blank to use the package password for this local project.")).font(.caption)
            .foregroundStyle(.secondary)
        }
        if mode == .exportPackage {
          Label(L("There is no password reset for an exported package."), systemImage: "exclamationmark.lock")
            .font(.callout).foregroundStyle(.orange)
          Text(
            L(
              "The export has a fresh encryption key. Device unlock and the original project password cannot recover it."
            )
          ).font(.caption).foregroundStyle(.secondary)
        }
        if mode == .unlock, let id = projectID {
          Button {
            model.unlock(id, password: "", useDevice: true)
          } label: {
            Label(L("Unlock with Touch ID or Mac login"), systemImage: "touchid")
          }
          .disabled(!VaultKeychain.isAvailable(projectID: id) || model.busy)
        }
      }
      if let failure { Text(failure).foregroundStyle(.red).font(.callout) }
      if processing || model.busy { ProgressView().controlSize(.small) }
      HStack {
        Spacer()
        Button(L("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction).disabled(processing || model.busy)
        Button(actionLabel, action: submit).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          .disabled(!valid || processing || model.busy)
      }
    }.textFieldStyle(.roundedBorder).padding(28).frame(width: 440)
      .interactiveDismissDisabled(processing || model.busy)
      .onAppear {
        name =
          mode == .newFile ? "untitled.md" : (urls.first?.deletingPathExtension().lastPathComponent ?? "");
        focused = true
      }
      .onDisappear {
        password = ""; confirmation = ""; localPassword = ""; name = ""; failure = nil
      }
      .onChange(of: model.session?.id) { _, value in
        if value != nil && [.create, .unlock, .importPackage].contains(mode) { dismiss() }
      }
      .onChange(of: model.error) { _, value in if let value { failure = value; model.error = nil } }
  }
  var actionLabel: String {
    switch mode {
    case .create: L("Create project");
    case .unlock: L("Unlock");
    case .importPackage: L("Import");
    case .exportPackage: L("Export…");
    case .newFile: L("Create file")
    }
  }
  var valid: Bool {
    switch mode {
    case .newFile: !name.trimmingCharacters(in: .whitespaces).isEmpty
    case .create:
      !name.trimmingCharacters(in: .whitespaces).isEmpty && password.count >= 12 && password == confirmation
    case .exportPackage: password.count >= 12 && password == confirmation
    case .unlock: !password.isEmpty
    case .importPackage: !password.isEmpty && (localPassword.isEmpty || localPassword.count >= 12)
    }
  }
  func submit() {
    failure = nil
    switch mode {
    case .create: model.create(name: name, password: password, urls: urls, remember: remember)
    case .unlock: if let projectID { model.unlock(projectID, password: password) }
    case .importPackage:
      if let packageURL {
        model.importPackage(url: packageURL, password: password, localPassword: localPassword)
      }
    case .newFile:
      model.newFile(path: name)
      if model.error == nil { dismiss() }
    case .exportPackage:
      guard !model.busy, model.save(), let projectID = model.session?.id else { return }
      let generation = model.securityGeneration
      let panel = NSSavePanel()
      panel.nameFieldStringValue = "Latchphrase-export.latchpkg"
      panel.allowedContentTypes = [UTType(filenameExtension: "latchpkg") ?? .data]
      guard panel.runModal() == .OK, let url = panel.url else { return }
      guard let session = model.beginExport(expectedProjectID: projectID, generation: generation) else {
        return
      }
      processing = true
      let store = model.store; let exportPassword = password
      Task {
        do {
          let data = try await Task.detached { try store.exportPackage(session, password: exportPassword) }
            .value
          let scoped = url.startAccessingSecurityScopedResource()
          defer { if scoped { url.stopAccessingSecurityScopedResource() } }
          guard model.mayFinishExport(projectID: projectID, generation: generation) else {
            throw CancellationError()
          }
          try VaultStore.writePackage(data: data, to: url)
          model.notice = L("Encrypted package exported."); dismiss()
        } catch { failure = L(error.localizedDescription) }
        processing = false; model.busy = false
      }
    }
  }
}
