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
  var exportFileID: UUID?
  var importFolder: String?
  @Environment(\.dismiss) private var dismiss
  @StateObject private var filePanel = FilePanelCoordinator()
  @State private var hostingWindow: NSWindow?
  @State private var name = ""
  @State private var folder = ""
  @State private var selectedExportID: UUID?
  private var onlyFileID: UUID? { exportFileID ?? selectedExportID }
  @State private var showFilters = false
  @State private var contentHeight: CGFloat = 420
  @State private var chooseFolder = false
  @State private var folderQuery = ""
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
    case .exportPackage: exportFileID == nil ? L("Export encrypted project") : L("Export encrypted file")
    case .newFile: L("New file")
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if mode == .unlock {
            unlockForm.disabled(processing || model.busy)
          } else {
            HStack(spacing: 12) {
              Image(systemName: symbol).font(.system(size: 25, weight: .regular))
                .foregroundStyle(.secondary).frame(width: 32)
                .accessibilityHidden(true)
              Text(title).font(.system(size: 17, weight: .semibold))
            }
          }
          if mode == .importPackage, let packageURL {
            VStack(alignment: .leading, spacing: 8) {
              Label(packageURL.lastPathComponent, systemImage: "lock.doc").lineLimit(2).truncationMode(
                .middle)
              Text(
                model.session == nil
                  ? L("Creates a new local project. The package stays unchanged.")
                  : L(
                    "This creates a new local project. Your current project will close only after import succeeds."
                  )
              )
              .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
          }
          if mode == .exportPackage {
            exportScope.disabled(processing || model.busy)
          }
          if mode != .unlock {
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
                    Text(
                      urls.prefix(8).map(\.lastPathComponent).joined(separator: ", ")
                        + (urls.count > 8 ? "…" : "")
                    )
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                  }
                }
              }
              if mode == .importFiles {
                formRow(L("Destination")) {
                  HStack {
                    TextField(L("Project root"), text: $folder).accessibilityLabel(L("Destination"))
                    Button {
                      chooseFolder = true
                    } label: {
                      Image(systemName: "folder")
                    }
                    .accessibilityLabel(L("Choose folder")).help(L("Choose folder"))
                    .popover(isPresented: $chooseFolder) {
                      VStack {
                        TextField(L("Filter folders"), text: $folderQuery)
                        ScrollView {
                          LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(
                              ([""] + model.directories).filter {
                                folderQuery.isEmpty || $0.localizedCaseInsensitiveContains(folderQuery)
                              }, id: \.self
                            ) { path in
                              Button {
                                folder = path; chooseFolder = false
                              } label: {
                                Label(path.isEmpty ? L("Project root") : path, systemImage: "folder")
                                  .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                                  .padding(5).contentShape(Rectangle())
                              }.buttonStyle(.plain)
                            }
                          }
                        }
                      }.padding(12).frame(width: 310, height: 255)
                        .onDisappear { folderQuery = "" }
                    }
                  }
                }
                if let folderError {
                  Text(folderError).font(.callout).foregroundStyle(.red).padding(.leading, 134)
                } else {
                  fieldHelp(
                    L(
                      "Enter a folder path or leave blank for the project root. Existing files will not be overwritten."
                    ))
                }
              }
              if mode == .newFile {
                formRow(L("File path"), field: .name) {
                  TextField("notes/ideas.md", text: $name).focused($focused, equals: .name)
                    .accessibilityLabel(L("File path"))
                }
                fieldHelp(L("Use / to create folders. Your new document is encrypted immediately."))
              } else if mode != .importFiles {
                formRow(passwordLabel, field: .password) {
                  SecureField("", text: $password).focused($focused, equals: .password)
                    .accessibilityLabel(passwordLabel)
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
                  if localPassword.isEmpty {
                    fieldHelp(L("Leave blank to use the package password for this local project."))
                  } else {
                    formRow(L("Confirm password"), field: .confirmation) {
                      SecureField("", text: $confirmation).focused($focused, equals: .confirmation)
                        .accessibilityLabel(L("Confirm password"))
                    }
                  }
                }
              }
            }.disabled(processing || model.busy)

          }
          if [.create, .importFiles].contains(mode), !urls.isEmpty {
            if urls.contains(where: { $0.hasDirectoryPath || $0.pathExtension.lowercased() == "zip" }) {
              DisclosureGroup(L("Folder and ZIP filters"), isExpanded: $showFilters) {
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
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
              }.disabled(processing || model.busy)
              if !showFilters && (respectGitignore || excludeGitMetadata) {
                Text(
                  [
                    respectGitignore ? L("Skip files matched by .gitignore") : nil,
                    excludeGitMetadata ? L("Skip .git metadata") : nil,
                  ].compactMap { $0 }.joined(separator: " · ")
                )
                .font(.callout).foregroundStyle(.secondary)
              }
            }
            Label(L("Import copies files. It does not remove the original files."), systemImage: "doc.on.doc")
              .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
          }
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
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
          .onGeometryChange(for: CGFloat.self) {
            $0.size.height
          } action: {
            contentHeight = $0
          }
      }.scrollBounceBehavior(.basedOnSize)
        .frame(height: min(contentHeight, processing || model.busy || failure != nil ? 420 : 550))
      if let failure {
        ScrollView {
          Label(failure, systemImage: "exclamationmark.circle.fill")
            .font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: 56).padding(.horizontal, 24)
      }
      if processing || model.busy {
        OperationProgressView(monitor: model.operation, showPath: !model.shielded)
          .padding(.horizontal, 24).padding(.bottom, 16)
      }

      Divider()
      HStack(spacing: 10) {
        Spacer(minLength: 16)
        Button(L("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
          .buttonStyle(.bordered).disabled(processing || model.busy)
        Button(actionLabel, action: submit).buttonStyle(.borderedProminent)
          .keyboardShortcut(.defaultAction).disabled(!valid || processing || model.busy)
          .help(valid ? actionLabel : L("Complete the required fields to continue."))
      }.controlSize(mode == .unlock ? .large : .regular).padding(.horizontal, 24).padding(.vertical, 16)
    }
    .font(.system(size: 13)).controlSize(.regular).textFieldStyle(.roundedBorder)
    .autocorrectionDisabled().writingToolsBehavior(.disabled)
    .frame(width: mode == .unlock ? 432 : 540).background(Color(nsColor: .windowBackgroundColor))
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
      if mode == .importPackage || !urls.isEmpty { showsNameWhenLocked = false }
      folder = importFolder ?? model.creationFolder
      showFilters = mode == .importFiles
      focused = mode == .create || mode == .newFile ? .name : (mode == .importFiles ? nil : .password)
    }
    .onChange(of: name) { _, _ in touched.insert(.name) }
    .onChange(of: password) { _, _ in
      touched.insert(.password)
      if mode == .unlock { failure = nil }
    }
    .onChange(of: confirmation) { _, _ in touched.insert(.confirmation) }
    .onChange(of: localPassword) { _, value in
      touched.insert(.localPassword)
      if value.isEmpty { confirmation = ""; touched.remove(.confirmation) }
    }
    .onChange(of: focused) { previous, _ in
      if let previous, mode != .unlock || !password.isEmpty { touched.insert(previous) }
    }
    .onDisappear {
      filePanel.cancel()
      password = ""; confirmation = ""; localPassword = ""; name = ""; passwordHint = ""; failure = nil;
      folder = ""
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
    .onChange(of: model.error) { _, value in
      if let value {
        failure = value; model.error = nil
        if mode == .unlock || mode == .importPackage { focused = .password }
      }
    }
  }

  private var unlockForm: some View {
    let project = model.projects.first(where: { $0.id == projectID })
    let validation = fieldError(.password)
    return VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 12) {
        Image(systemName: "lock.fill").font(.system(size: 21, weight: .medium))
          .foregroundStyle(Color.accentColor).frame(width: 44, height: 44)
          .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(.system(size: 18, weight: .semibold))
          if let project {
            Text(project.displayName ?? (L("Locked project") + " · " + project.id.uuidString.prefix(6)))
              .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      VStack(alignment: .leading, spacing: 8) {
        Text(passwordLabel).font(.system(size: 13, weight: .medium))
          .foregroundStyle(validation == nil ? Color.primary : Color.red)
        SecureField("", text: $password).focused($focused, equals: .password)
          .controlSize(.large).accessibilityLabel(passwordLabel).accessibilityHint(validation ?? "")
          .overlay {
            if validation != nil {
              RoundedRectangle(cornerRadius: 7).strokeBorder(Color.red, lineWidth: 1)
            }
          }
        if let validation {
          Label(validation, systemImage: "exclamationmark.circle.fill")
            .foregroundStyle(.red).font(.callout)
        }
        if let hint = project?.passwordHint, !hint.isEmpty {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Label(L("Password hint"), systemImage: "lightbulb").foregroundStyle(.secondary).fixedSize()
            Text(hint).fixedSize(horizontal: false, vertical: true)
          }.font(.callout)
        }
      }
      if let id = projectID {
        VStack(alignment: .leading, spacing: 8) {
          Button {
            model.unlock(id, password: "", useDevice: true)
          } label: {
            Label(L("Unlock with Touch ID or Mac login"), systemImage: "touchid")
              .frame(maxWidth: .infinity)
          }.buttonStyle(.bordered).controlSize(.large)
            .disabled(deviceAvailability != .enrolled || model.busy)
          DeviceUnlockExplanation(availability: deviceAvailability)
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private var passwordLabel: String {
    if mode == .exportPackage { return L("Export password") }
    if mode == .importPackage { return L("Package password") }
    return L("Password")
  }
  private var folderError: String? {
    if folder.isEmpty { return nil }
    guard (try? FileImporter.safePath(folder)) != nil else {
      return L("Enter a relative folder path without . or .. components.")
    }
    if model.files.contains(where: { $0.path == folder }) {
      return L("A file or folder already exists at this path.")
    }
    return nil
  }
  private var exportScope: some View {
    VStack(alignment: .leading, spacing: 9) {
      if exportFileID == nil, let file = model.file {
        Picker(L("Export scope"), selection: $selectedExportID) {
          Text(L("Entire project")).tag(nil as UUID?)
          Text(L("Current file only")).tag(Optional(file.id))
        }.pickerStyle(.segmented).labelsHidden()
      }
      if let id = onlyFileID, let file = model.index.byID[id] {
        Label(file.path, systemImage: "doc")
          .lineLimit(1).truncationMode(.middle)
        Text(L("Only this file and its filename are included. Parent folders and project name are omitted."))
          .font(.callout).foregroundStyle(.secondary)
      } else {
        Label(model.session?.name ?? "", systemImage: "folder").lineLimit(1).truncationMode(.middle)
        Text(
          String(
            format: L("%d files · %@ · encrypted .latchpkg"), model.files.count,
            ByteCountFormatter.string(
              fromByteCount: Int64(
                model.index.bytes + (model.dirty ? model.text.utf8.count - (model.file?.data.count ?? 0) : 0)),
              countStyle: .file))
        )
        .font(.callout).foregroundStyle(.secondary)
      }
    }.fixedSize(horizontal: false, vertical: true)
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
      if password.utf8.count > 4096 { return L("Use at most 4,096 UTF-8 bytes.") }
      if mode == .create || mode == .exportPackage {
        return password.count < 12
          ? String(format: L("Use at least 12 characters (%d more needed)."), 12 - password.count) : nil
      }
      return password.isEmpty ? L("Enter your password.") : nil
    case .confirmation:
      if confirmation.isEmpty { return L("Enter the password again.") }
      return !confirmation.utf8.elementsEqual((mode == .importPackage ? localPassword : password).utf8)
        ? L("Passwords do not match.") : nil
    case .localPassword:
      if localPassword.utf8.count > 4096 { return L("Use at most 4,096 UTF-8 bytes.") }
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
    case .importFiles: !urls.isEmpty && folderError == nil
    case .newFile: !name.trimmingCharacters(in: .whitespaces).isEmpty
    case .create:
      (try? VaultProjectMetadata.validateName(name)) != nil
        && (try? VaultProjectMetadata.validateHint(passwordHint)) != nil
        && password.count >= 12 && password.utf8.count <= 4096
        && password.utf8.elementsEqual(confirmation.utf8)
    case .exportPackage:
      password.count >= 12 && password.utf8.count <= 4096 && password.utf8.elementsEqual(confirmation.utf8)
    case .unlock: !password.isEmpty && password.utf8.count <= 4096
    case .importPackage:
      !password.isEmpty && password.utf8.count <= 4096
        && (localPassword.isEmpty
          || (localPassword.count >= 12 && localPassword.utf8.count <= 4096
            && localPassword.utf8.elementsEqual(confirmation.utf8)))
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
        urls, into: folder,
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
      panel.nameFieldStringValue =
        onlyFileID == nil ? "Latchphrase-export.latchpkg" : "Latchphrase-file.latchpkg"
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
    let store = model.store; let exportPassword = password, scope = onlyFileID
    let progress = model.operation.begin(.derivingKey)
    Task {
      do {
        let data = try await Task.detached {
          try store.exportPackage(
            session.exportSnapshot(only: scope), password: exportPassword, progress: progress)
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
      } catch {
        if !model.pendingSecurityLock, model.session?.id == projectID, model.securityGeneration != generation
        {
          model.notice = L("Export stopped when the workspace was hidden. Export again to save the package.")
        } else {
          failure = L(error.localizedDescription)
        }
      }
      processing = false; model.busy = false
    }
  }
}
