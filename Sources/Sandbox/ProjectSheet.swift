import AppKit
import ContentTools
import OperationSupport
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
  @StateObject private var filePanel = FilePanelCoordinator()
  @State private var hostingWindow: NSWindow?
  @State private var name = ""
  @State private var password = ""
  @State private var confirmation = ""
  @State private var localPassword = ""
  @State private var deviceAvailability: DeviceUnlockAvailability?
  @State private var remember = false
  @State private var showsNameWhenLocked = true
  @State private var passwordHint = ""
  @State private var processing = false
  @State private var respectGitignore = true
  @State private var excludeGitMetadata = true
  @State private var submittedImport = false
  @State private var failure: String?
  private enum Field: Hashable { case name, password, confirmation, localPassword }
  @State private var touched: Set<Field> = []
  @FocusState private var focused: Field?
  var title: String {
    switch mode {
    case .importFiles: L("Import files")
    case .create: L("New encrypted project")
    case .unlock: L("Unlock project")
    case .importPackage: L("Import encrypted project")
    case .exportPackage: L("Export encrypted project")
    case .newFile: L("New file")
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 25, weight: .regular))
              .foregroundStyle(.secondary).frame(width: 32)
              .accessibilityHidden(true)
            Text(title).font(.system(size: 17, weight: .semibold))
          }

          if mode == .unlock, let project = model.projects.first(where: { $0.id == projectID }) {
            VStack(alignment: .leading, spacing: 8) {
              Text(project.displayName ?? (L("Locked project") + " · " + project.id.uuidString.prefix(6)))
                .font(.headline).fixedSize(horizontal: false, vertical: true)
              if let hint = project.passwordHint {
                Text(L("Password hint")).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Text(hint).fixedSize(horizontal: false, vertical: true)
              }
            }
          }
          VStack(alignment: .leading, spacing: 14) {
            if mode == .create || mode == .importFiles {
              if mode == .create {
                formRow(L("Project name"), field: .name) {
                  TextField("", text: $name).focused($focused, equals: .name)
                    .accessibilityLabel(L("Project name"))
                }
              }
              if !urls.isEmpty {
                formRow(L("Import")) {
                  Text(urls.map(\.lastPathComponent).joined(separator: ", "))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
            }
            if mode == .newFile {
              formRow(L("File path"), field: .name) {
                TextField("notes/ideas.md", text: $name).focused($focused, equals: .name)
                  .accessibilityLabel(L("File path"))
              }
              fieldHelp(L("Use / to create folders. Your new document is encrypted immediately."))
            } else if mode != .importFiles {
              formRow(mode == .exportPackage ? L("Export password") : L("Password"), field: .password) {
                SecureField("", text: $password).focused($focused, equals: .password)
                  .accessibilityLabel(mode == .exportPackage ? L("Export password") : L("Password"))
              }
              if mode == .create || mode == .exportPackage {
                formRow(L("Confirm password"), field: .confirmation) {
                  SecureField("", text: $confirmation).focused($focused, equals: .confirmation)
                    .accessibilityLabel(L("Confirm password"))
                }
                if fieldError(.password) == nil {
                  fieldHelp(L("Use at least 12 characters. A long, unique passphrase works best."))
                }
              }
              if mode == .importPackage {
                formRow(L("New local password (optional)"), field: .localPassword) {
                  SecureField("", text: $localPassword).focused($focused, equals: .localPassword)
                    .accessibilityLabel(L("New local password (optional)"))
                }
                fieldHelp(L("Leave blank to use the package password for this local project."))
              }
            }
          }.disabled(processing || model.busy)

          if mode == .create {
            VStack(alignment: .leading, spacing: 6) {
              Toggle(L("Enable device unlock on this Mac"), isOn: $remember).toggleStyle(.checkbox)
                .disabled(deviceAvailability?.canEnroll != true || model.busy)
              DeviceUnlockExplanation(availability: deviceAvailability)
                .padding(.leading, 20)
            }.frame(maxWidth: .infinity, alignment: .leading).disabled(processing || model.busy)
          }
          if mode == .create || mode == .importPackage {
            Divider()
            ProjectDisclosureFields(showsName: $showsNameWhenLocked, hint: $passwordHint)
              .disabled(processing || model.busy)
          }
          if [.create, .importFiles].contains(mode), !urls.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 9) {
              Toggle(L("Skip files matched by .gitignore"), isOn: $respectGitignore)
              Toggle(L("Skip .git metadata"), isOn: $excludeGitMetadata)
              Text(
                L(
                  "Uses .gitignore files inside selected folders or ZIPs. Git's tracked-file status and global ignore settings are not used. ZIPs are validated before filtering."
                )
              )
              .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
            }.disabled(processing || model.busy)
            Label(L("Import copies files. It does not remove the original files."), systemImage: "doc.on.doc")
              .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
          }
          if mode == .exportPackage {
            HStack(alignment: .top, spacing: 10) {
              Image(systemName: "exclamationmark.lock").foregroundStyle(.orange)
                .font(.system(size: 17)).accessibilityHidden(true)
              VStack(alignment: .leading, spacing: 6) {
                Text(L("There is no password reset for an exported package.")).font(.callout.weight(.medium))
                Text(
                  L(
                    "The export has a fresh encryption key. Device unlock and the original project password cannot recover it."
                  )
                )
                .font(.callout).foregroundStyle(.secondary)
              }.fixedSize(horizontal: false, vertical: true)
            }
          }
          if mode == .unlock, let id = projectID {
            VStack(alignment: .leading, spacing: 8) {
              Button {
                model.unlock(id, password: "", useDevice: true)
              } label: {
                Label(L("Unlock with Touch ID or Mac login"), systemImage: "touchid")
              }.buttonStyle(.bordered)
                .disabled(deviceAvailability != .enrolled || model.busy)
              DeviceUnlockExplanation(availability: deviceAvailability)
            }
          }
          if let failure {
            ScrollView {
              Label(failure, systemImage: "exclamationmark.circle.fill")
                .font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 120)
          }
          if processing || model.busy {
            OperationProgressView(monitor: model.operation, showPath: !model.shielded)
          }
        }.padding(24)
      }.scrollBounceBehavior(.basedOnSize).frame(maxHeight: 620)

      Divider()
      HStack(spacing: 10) {
        Spacer(minLength: 16)
        Button(L("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
          .buttonStyle(.bordered).disabled(processing || model.busy)
        Button(actionLabel, action: submit).buttonStyle(.borderedProminent)
          .keyboardShortcut(.defaultAction).disabled(!valid || processing || model.busy)
          .help(valid ? actionLabel : L("Complete the required fields to continue."))
      }.padding(.horizontal, 24).padding(.vertical, 16)
    }
    .font(.system(size: 13)).controlSize(.regular).textFieldStyle(.roundedBorder)
    .autocorrectionDisabled().writingToolsBehavior(.disabled)
    .frame(width: 520).background(Color(nsColor: .windowBackgroundColor))
    .background(HostingWindowReader { hostingWindow = $0 })
    .interactiveDismissDisabled(processing || model.busy)
    .task(id: model.busy) {
      guard !model.busy, mode == .create || mode == .unlock else { return }
      let id = projectID
      let status = await Task.detached { VaultKeychain.availability(projectID: id) }.value
      guard !Task.isCancelled else { return }
      deviceAvailability = status
      if !status.canEnroll { remember = false }
    }
    .onAppear {
      name = mode == .newFile ? "untitled.md" : (urls.first?.deletingPathExtension().lastPathComponent ?? "")
      focused = mode == .create || mode == .newFile ? .name : .password
    }
    .onChange(of: name) { _, _ in touched.insert(.name) }
    .onChange(of: password) { _, _ in touched.insert(.password) }
    .onChange(of: confirmation) { _, _ in touched.insert(.confirmation) }
    .onChange(of: localPassword) { _, _ in touched.insert(.localPassword) }
    .onChange(of: focused) { previous, _ in
      if let previous { touched.insert(previous) }
    }
    .onDisappear {
      filePanel.cancel()
      password = ""; confirmation = ""; localPassword = ""; name = ""; passwordHint = ""; failure = nil
    }
    .onChange(of: model.session?.id) { _, value in
      if value != nil && [.create, .unlock, .importPackage].contains(mode) { dismiss() }
    }
    .onChange(of: model.busy) { _, busy in
      if !busy && submittedImport {
        submittedImport = false
        if model.error == nil && failure == nil { dismiss() }
      }
    }
    .onChange(of: model.error) { _, value in if let value { failure = value; model.error = nil } }
  }

  private var symbol: String {
    switch mode {
    case .importFiles: "square.and.arrow.down"
    case .create: "folder.badge.plus"
    case .unlock: "lock"
    case .importPackage: "square.and.arrow.down"
    case .exportPackage: "square.and.arrow.up"
    case .newFile: "doc.badge.plus"
    }
  }

  private func fieldError(_ field: Field) -> String? {
    guard touched.contains(field) else { return nil }
    switch field {
    case .name:
      if mode == .create {
        do { try VaultProjectMetadata.validateName(name); return nil } catch {
          return L(error.localizedDescription)
        }
      }
      guard name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
      return mode == .newFile ? L("Enter a file path.") : L("Enter a project name.")
    case .password:
      if mode == .create || mode == .exportPackage {
        return password.count < 12
          ? String(format: L("Use at least 12 characters (%d more needed)."), 12 - password.count) : nil
      }
      return password.isEmpty ? L("Enter your password.") : nil
    case .confirmation:
      if confirmation.isEmpty { return L("Enter the password again.") }
      return confirmation != password ? L("Passwords do not match.") : nil
    case .localPassword:
      return !localPassword.isEmpty && localPassword.count < 12
        ? String(format: L("Use at least 12 characters (%d more needed)."), 12 - localPassword.count) : nil
    }
  }

  private func formRow<Content: View>(
    _ label: String, field: Field? = nil, @ViewBuilder content: () -> Content
  ) -> some View {
    let error = field.flatMap { fieldError($0) }
    return VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline, spacing: 14) {
        Text(label).frame(width: 120, alignment: .trailing)
          .fixedSize(horizontal: false, vertical: true)
          .foregroundStyle(error == nil ? Color.primary : Color.red)
        content().frame(maxWidth: .infinity, alignment: .leading)
          .overlay {
            if error != nil {
              RoundedRectangle(cornerRadius: 5).strokeBorder(Color.red, lineWidth: 1)
                .allowsHitTesting(false).accessibilityHidden(true)
            }
          }
          .accessibilityHint(error ?? "")
      }
      if let error {
        Label(error, systemImage: "exclamationmark.circle.fill")
          .font(.callout).foregroundStyle(.red)
          .fixedSize(horizontal: false, vertical: true).padding(.leading, 134)
      }
    }
  }

  private func fieldHelp(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true).padding(.leading, 134)
  }

  var actionLabel: String {
    switch mode {
    case .importFiles: L("Import");
    case .create: L("Create project");
    case .unlock: L("Unlock");
    case .importPackage: L("Import");
    case .exportPackage: L("Export…");
    case .newFile: L("Create file")
    }
  }
  var valid: Bool {
    switch mode {
    case .importFiles: !urls.isEmpty
    case .newFile: !name.trimmingCharacters(in: .whitespaces).isEmpty
    case .create:
      (try? VaultProjectMetadata.validateName(name)) != nil
        && (try? VaultProjectMetadata.validateHint(passwordHint)) != nil
        && password.count >= 12 && password == confirmation
    case .exportPackage: password.count >= 12 && password == confirmation
    case .unlock: !password.isEmpty
    case .importPackage:
      !password.isEmpty && (localPassword.isEmpty || localPassword.count >= 12)
        && (try? VaultProjectMetadata.validateHint(passwordHint)) != nil
    }
  }
  func submit() {
    guard valid, !processing, !model.busy else { return }
    failure = nil
    switch mode {
    case .importFiles:
      submittedImport = true
      model.addFiles(
        urls,
        options: ImportOptions(respectGitignore: respectGitignore, excludeGitMetadata: excludeGitMetadata))
    case .create:
      model.create(
        name: name, password: password, urls: urls, remember: remember,
        options: ImportOptions(respectGitignore: respectGitignore, excludeGitMetadata: excludeGitMetadata),
        showsNameWhenLocked: showsNameWhenLocked, passwordHint: passwordHint)
    case .unlock: if let projectID { model.unlock(projectID, password: password) }
    case .importPackage:
      if let packageURL {
        model.importPackage(
          url: packageURL, password: password, localPassword: localPassword,
          showsNameWhenLocked: showsNameWhenLocked, passwordHint: passwordHint)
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
      guard !filePanel.isPresented else { return }
      if !filePanel.present(
        SystemFilePanel(panel), on: hostingWindow,
        completion: { urls in
          guard let url = urls?.first else { return }
          finishExport(to: url, projectID: projectID, generation: generation)
        })
      {
        failure = L("Unable to show the file picker. Close other dialogs and try again.")
      }
    }
  }
  private func finishExport(to url: URL, projectID: UUID, generation: UInt64) {
    guard let session = model.beginExport(expectedProjectID: projectID, generation: generation) else {
      return
    }
    processing = true
    let store = model.store; let exportPassword = password
    let progress = model.operation.begin(.derivingKey)
    Task {
      do {
        let data = try await Task.detached {
          try store.exportPackage(session, password: exportPassword, progress: progress)
        }
        .value
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard model.mayFinishExport(projectID: projectID, generation: generation) else {
          throw CancellationError()
        }
        progress(WorkProgress(.writingVault))
        try VaultStore.writePackage(data: data, to: url)
        model.notice = L("Encrypted package exported."); dismiss()
      } catch { failure = L(error.localizedDescription) }
      processing = false; model.busy = false
    }
  }
}
