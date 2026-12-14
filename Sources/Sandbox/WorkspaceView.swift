import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VaultCore

struct WorkspaceView: View {
  @ObservedObject var model: WorkspaceModel
  @AppStorage("appLanguage") private var language = "system"
  @StateObject private var filePanel = FilePanelCoordinator()
  @State private var hostingWindow: NSWindow?
  @State private var sheet: SheetRequest?
  @State private var settings: SettingsRequest?
  @State private var fileAction: FileActionRequest?
  @State private var libraryQuery = ""
  @State private var compact = false
  @State private var showNetwork = false
  @State private var dropTarget = false
  enum WorkspaceSheet: String, Identifiable {
    case create, unlock, importPackage, exportPackage, newFile, importFiles; var id: String { rawValue }
  }

  struct SheetRequest: Identifiable {
    let id = UUID()
    let mode: WorkspaceSheet
    var urls: [URL] = []
    var projectID: UUID?
    var packageURL: URL?
    var exportFileID: UUID?
    var importFolder: String?
  }

  struct SettingsRequest: Identifiable {
    let id: UUID
    let generation: UInt64
  }

  var body: some View {
    VStack(spacing: 0) {
      if let issue = model.deviceUnlockIssue, model.workspaceVisible {
        HStack(alignment: .top, spacing: 12) {
          Label(issue, systemImage: "exclamationmark.triangle")
            .font(.callout).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 8)
          Button(L("Dismiss")) { model.deviceUnlockIssue = nil }
        }.padding(12).background(Color.orange.opacity(0.12))
        Divider()
      }
      if model.shielded && model.session != nil {
        VStack(spacing: 14) {
          Image(systemName: "lock.shield").font(.system(size: 42, weight: .light))
          if model.pendingSecurityLock && model.saveFailure != nil && !model.busy {
            Text(L("Could not save and lock")).font(.title2.bold())
            Text(L("Your changes are still in memory. Check storage and permissions, then retry."))
              .foregroundStyle(.secondary)
            Button(L("Retry save and lock")) { model.requestSecurityLock() }.buttonStyle(.borderedProminent)
          } else {
            Text(L("Workspace hidden")).font(.title2)
            Text(L("Return to Latchphrase to continue.")).foregroundStyle(.secondary)
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if model.session != nil {
        if let failure = model.saveFailure {
          HStack {
            Label(
              L("Save failed. Your edits are still in memory."), systemImage: "exclamationmark.circle.fill")
            Text(failure).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            Button(L("Retry")) { model.scheduleSave(immediately: true) }.disabled(model.busy || model.saving)
          }.padding(12).background(Color.orange.opacity(0.12))
        }
        workbench.id(model.securityGeneration).disabled(
          model.busy || model.promptReview != nil || model.copyDraft != nil || model.agentReview != nil)
      } else {
        library
      }
      if !model.shielded { statusBar }
    }
    .frame(minWidth: 900, minHeight: 580)
    .onGeometryChange(for: Bool.self) {
      $0.size.width < 1020
    } action: {
      compact = $0
    }
    .background(Color(nsColor: .windowBackgroundColor))
    .background(
      HostingWindowReader {
        hostingWindow = $0; model.workspaceWindow = $0
      }
    )
    .toolbar { toolbar }
    .overlay {
      if model.busy && sheet == nil && settings == nil && fileAction == nil {
        ZStack {
          Color.black.opacity(0.12);
          OperationProgressView(monitor: model.operation, showPath: !model.shielded)
            .frame(width: 360).padding(24).background(
              .regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
      }
      if dropTarget {
        RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: 3).padding(6)
          .allowsHitTesting(false)
      }
    }
    .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTarget, perform: drop)
    .sheet(item: $model.jump, onDismiss: { model.editor.focus() }) { mode in
      QuickOpen(mode: mode, model: model)
    }
    .sheet(item: $sheet) { value in
      ProjectSheet(
        mode: value.mode, model: model, urls: value.urls, projectID: value.projectID,
        packageURL: value.packageURL, exportFileID: value.exportFileID, importFolder: value.importFolder)
    }
    .sheet(item: $settings) { request in
      ProjectSettingsSheet(model: model, projectID: request.id, generation: request.generation)
    }
    .sheet(item: $fileAction) { request in FileActionSheet(request: request, model: model) }
    .sheet(item: $model.copyDraft) { draft in
      ChatExplanation(
        model: model, source: draft.text, origin: .draft(draft.id), transferID: draft.resuming,
        clipboardSource: draft.clipboardSource)
    }
    .sheet(isPresented: $model.decrypting) {
      DecryptSheet(model: model)
    }
    .sheet(item: $model.agentReview, onDismiss: { model.editor.focus() }) { review in
      AgentSheet(model: model, review: review)
    }
    .sheet(item: $model.promptReview) { snapshot in
      PromptReviewSheet(model: model, snapshot: snapshot)
    }
    .alert(
      L("Unable to complete action"),
      isPresented: Binding(
        get: {
          model.error != nil && !model.shielded && sheet == nil && fileAction == nil && settings == nil
        }, set: { if !$0 { model.error = nil } })
    ) {
      Button(L("OK")) { model.error = nil }
    } message: {
      Text(model.error ?? "")
    }
    .onOpenURL { route([$0]) }
    .onChange(of: model.securityGeneration) { _, _ in
      filePanel.cancel(); sheet = nil; fileAction = nil; settings = nil; showNetwork = false
      libraryQuery = ""
    }
    .onChange(of: model.session?.id) { _, _ in
      libraryQuery = ""; settings = nil; fileAction = nil; sheet = nil; showNetwork = false
      filePanel.cancel()
    }
    .task(id: model.shielded ? "" : model.notice) {
      guard !model.shielded, !model.notice.isEmpty else { return }
      try? await Task.sleep(for: .seconds(6))
      if !Task.isCancelled { model.notice = "" }
    }
    .onDisappear { filePanel.cancel() }
    .environment(\.protectedBuffers, model.protectedBuffers)
    .id(language)
  }

  @ToolbarContentBuilder var toolbar: some ToolbarContent {
    if model.workspaceVisible {
      ToolbarItemGroup(placement: .navigation) {
        Button {
          model.sidebarHidden.toggle()
        } label: {
          Label(L("Toggle sidebar"), systemImage: "sidebar.left")
        }.help(L("Toggle sidebar") + "  ⌘B")
        Button {
          _ = model.lock()
        } label: {
          Label(L("Project library"), systemImage: "square.grid.2x2")
        }.help(L("Project library")).disabled(model.busy || model.promptReview != nil)
      }
    }
    ToolbarItem(placement: .principal) {
      HStack(spacing: 7) {
        Image(systemName: model.workspaceVisible ? "folder" : "lock.square.stack")
          .font(.system(size: 12)).foregroundStyle(.secondary)
        Text(model.workspaceVisible ? (model.session?.name ?? "Latchphrase") : "Latchphrase")
          .font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
      }
      .frame(maxWidth: 360)
      .help(model.workspaceVisible ? (model.session?.name ?? "Latchphrase") : "Latchphrase")
    }.sharedBackgroundVisibility(.hidden)
    if model.workspaceVisible || model.session == nil {
      ToolbarItemGroup(placement: .primaryAction) {
        Button {
          openPanel()
        } label: {
          Label(L("Import"), systemImage: "square.and.arrow.down")
        }.keyboardShortcut(
          model.workspaceVisible ? "i" : "o",
          modifiers: model.workspaceVisible ? [.command, .shift] : .command
        ).help(L("Import files, folders or ZIP archives")).disabled(
          model.busy || model.promptReview != nil)
        Button {
          if model.workspaceVisible {
            presentFileAction(.newFile, path: model.creationFolder)
          } else {
            sheet = SheetRequest(mode: .create)
          }
        } label: {
          Label(model.workspaceVisible ? L("New file") : L("New project"), systemImage: "plus")
        }.help(model.workspaceVisible ? L("New file") : L("New project"))
          .keyboardShortcut("n").disabled(model.busy || model.promptReview != nil)
        if model.workspaceVisible {
          Button {
            sheet = SheetRequest(mode: .exportPackage)
          } label: {
            Label(L("Export project"), systemImage: "square.and.arrow.up")
          }.keyboardShortcut("e", modifiers: [.command, .option]).help(L("Export project")).disabled(
            model.busy || model.promptReview != nil)
          Button {
            if let id = model.session?.id, !model.pendingSecurityLock {
              settings = SettingsRequest(id: id, generation: model.securityGeneration)
            }
          } label: {
            Label(L("Project settings"), systemImage: "slider.horizontal.3")
          }.help(L("Project settings")).disabled(model.busy || model.promptReview != nil)
        }
      }
    }
    if model.workspaceVisible {
      ToolbarSpacer(.fixed, placement: .primaryAction)
      ToolbarItem(placement: .primaryAction) {
        Button {
          _ = model.lock()
        } label: {
          Label(L("Lock"), systemImage: "lock")
        }
        .help(L("Lock")).keyboardShortcut("l", modifiers: [.command, .shift])
      }
      ToolbarSpacer(.fixed, placement: .primaryAction)
      ToolbarItem(placement: .primaryAction) {
        Toggle(isOn: $model.inspector) {
          Label(L("Multi-select"), systemImage: "checklist")
        }.toggleStyle(.button).help(L("Multi-select"))
      }
    }
  }

  var library: some View {
    VStack(alignment: .leading, spacing: 24) {
      HStack(spacing: 14) {
        Image(systemName: "lock.square.stack.fill").font(.system(size: 34)).foregroundStyle(Color.accentColor)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(L("Project library")).font(.system(size: 24, weight: .semibold))
          Label(L("On this Mac"), systemImage: "internaldrive").font(.callout).foregroundStyle(.secondary)
        }
        Spacer()
        Button {
          openPanel()
        } label: {
          Label(L("Import…"), systemImage: "square.and.arrow.down")
        }
        Button {
          sheet = SheetRequest(mode: .create)
        } label: {
          Label(L("New project"), systemImage: "plus")
        }.buttonStyle(.borderedProminent)
      }.controlSize(.large)
      if model.projects.isEmpty {
        VStack(spacing: 15) {
          Image(systemName: "tray.and.arrow.down").font(.system(size: 42, weight: .light))
            .foregroundStyle(Color.accentColor)
          Text(L("Create your first project")).font(.title2.bold())
          Text(L("Drop files, folders, ZIPs or a single .latchpkg here."))
          Button(L("Import files or folder…")) { openPanel() }.controlSize(.large)
          Text(L("Import copies your files into an encrypted project. Originals stay where they are."))
            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 350)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color.accentColor.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
          .overlay(
            RoundedRectangle(cornerRadius: 16).strokeBorder(
              Color.accentColor.opacity(0.36), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
      } else {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text(
              model.projects.count == 1
                ? L("1 project") : String(format: L("%d projects"), model.projects.count)
            ).font(.headline)
            Spacer()
            HStack {
              Image(systemName: "magnifyingglass")
              TextField(L("Find by name or ID"), text: $libraryQuery).textFieldStyle(.plain)
            }.padding(7).frame(width: 215).background(
              .quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
          }.foregroundStyle(.secondary)
          let filtered = model.projects.filter {
            libraryQuery.isEmpty || ($0.displayName ?? "").localizedCaseInsensitiveContains(libraryQuery)
              || $0.id.uuidString.prefix(6).lowercased().contains(libraryQuery.lowercased())
          }
          ScrollView {
            LazyVStack(spacing: 1) {
              ForEach(filtered, id: \.id) { project in
                Button {
                  sheet = SheetRequest(mode: .unlock, projectID: project.id)
                } label: {
                  HStack(spacing: 14) {
                    Image(systemName: "lock.fill").font(.system(size: 16)).foregroundStyle(.secondary)
                      .frame(width: 36, height: 36).background(
                        .quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 5) {
                      Text(project.displayName ?? L("Locked project")).font(
                        .system(size: 14, weight: .medium)
                      )
                      .lineLimit(1).truncationMode(.middle)
                      Text(String(project.id.uuidString.prefix(6))).font(
                        .system(size: 11, design: .monospaced)
                      ).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(project.modified.formatted(date: .abbreviated, time: .shortened)).font(.callout)
                      .foregroundStyle(.secondary)
                    Label(L("Unlock"), systemImage: "chevron.right").font(.callout.weight(.medium))
                      .foregroundStyle(Color.accentColor)
                  }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor)).contentShape(Rectangle())
                }.buttonStyle(.plain)
              }
            }.background(.separator).clipShape(RoundedRectangle(cornerRadius: 12))
              .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5))
            if filtered.isEmpty { Text(L("No results")).padding(24).foregroundStyle(.secondary) }
          }
        }
      }
      Label(
        L(
          "Project contents stay encrypted. You choose whether names and password hints are visible while locked."
        ),
        systemImage: "lock.shield"
      ).font(.callout).foregroundStyle(.secondary)
    }.padding(.horizontal, 48).padding(.vertical, 34).frame(maxWidth: 960)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .disabled(model.busy)
  }

  var workbench: some View {
    HSplitView {
      if !model.sidebarHidden {
        ProjectSidebar(
          model: model, action: presentFileAction, importFiles: { openPanel(into: $0) },
          exportFile: { id in
            guard model.workspaceVisible, model.index.byID[id] != nil, !model.busy else { return }
            sheet = SheetRequest(mode: .exportPackage, exportFileID: id)
          }
        )
        .frame(
          minWidth: 214, idealWidth: compact && model.inspector ? 222 : 264,
          maxWidth: compact && model.inspector ? 226 : (model.sidebar == .search ? 346 : 284))
      }
      VStack(spacing: 0) {
        if let file = model.file {
          DocumentTabs(model: model)
          Divider()
          DocumentPane(model: model, tools: model.editor, file: file).id(file.id)
        } else {
          emptyEditor
        }
      }.frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity).background(
        Color(nsColor: .textBackgroundColor))
      if model.inspector {
        PromptInspector(model: model).frame(
          minWidth: 250, idealWidth: compact ? 255 : 280, maxWidth: compact ? 258 : 320)
      }
    }
  }

  var emptyEditor: some View {
    VStack(spacing: 20) {
      Image(systemName: model.files.isEmpty ? "doc.badge.plus" : "doc.text")
        .font(.system(size: 40, weight: .light)).foregroundStyle(.secondary)
      VStack(spacing: 8) {
        Text(model.files.isEmpty ? L("Start with a file") : L("Choose a file"))
          .font(.system(size: 20, weight: .semibold))
        Text(
          model.files.isEmpty
            ? L("Create a document, or import files into this project.")
            : L("Select a file in the navigator to begin.")
        )
        .font(.system(size: 13)).foregroundStyle(.secondary)
        .multilineTextAlignment(.center).lineSpacing(3).frame(maxWidth: 310)
      }
      if model.files.isEmpty {
        HStack(spacing: 10) {
          Button {
            presentFileAction(.newFile, path: model.creationFolder)
          } label: {
            Label(L("New file"), systemImage: "plus")
          }
          .buttonStyle(.borderedProminent)
          Button(action: openPanel) { Label(L("Import…"), systemImage: "square.and.arrow.down") }
            .buttonStyle(.bordered)
        }.controlSize(.large).disabled(model.busy || model.promptReview != nil)
        Text(L("You can also drop a folder, file or ZIP here."))
          .font(.system(size: 11)).foregroundStyle(.secondary)
      }
    }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  var statusBar: some View {
    VStack(spacing: 0) {
      Divider()
      HStack(spacing: 12) {
        if model.session == nil {
          Label(L("Locked"), systemImage: "lock.fill").foregroundStyle(.secondary)
        } else {
          Button {
            model.scheduleSave(immediately: true)
          } label: {
            Label(
              model.saving ? L("Saving…") : model.dirty ? L("Unsaved changes") : L("Saved & encrypted"),
              systemImage: model.dirty ? "circle.dotted" : "checkmark.shield.fill"
            )
            .foregroundStyle(model.dirty ? Color.orange : Color.secondary)
          }.buttonStyle(.plain).help(L("Save"))
          if let file = model.file {
            Text(
              ByteCountFormatter.string(
                fromByteCount: Int64(model.dirty ? model.text.utf8.count : file.data.count), countStyle: .file
              )
            )
            .foregroundStyle(.secondary)
            if model.textIsEditable {
              Button {
                model.jump = .line
              } label: {
                CaretStatus(tools: model.editor)
              }
              .buttonStyle(.plain).help(L("Go to line") + "  ⌃G")
            }
          }
          Text(model.notice).lineLimit(1).foregroundStyle(.secondary).layoutPriority(-1)
        }
        Spacer(minLength: 0)
        if let pair = model.transfer {
          Button {
            model.copyDraft = CopyDraft(text: "", resuming: pair.id)
          } label: {
            Label(L("Message & key"), systemImage: "key")
          }.buttonStyle(.borderless)
        }
        if model.workspaceVisible {
          AgentStatus(model: model, access: model.agent)
          Menu {
            Button(L("Encrypt selection…")) { model.editor.view?.encryptSelection() }
              .disabled(model.selectedRanges.isEmpty)
            Button(L("Encrypt clipboard text…")) { model.prepareClipboardCopy() }
            Button(L("Decrypt message…")) { model.decrypting = true }
          } label: {
            Label(L("Clipboard"), systemImage: "clipboard")
          }.menuStyle(.borderlessButton).fixedSize().disabled(model.busy || model.promptReview != nil)
        }
        ClipboardStatus()
        if !model.promptSelections.isEmpty {
          Button {
            model.inspector.toggle()
          } label: {
            Label("\(model.promptSelections.count)", systemImage: "text.badge.checkmark")
          }.buttonStyle(.plain)
        }
        Button {
          showNetwork.toggle()
        } label: {
          Label(
            model.uploadInProgress ? L("Uploading snapshot…") : L("Network blocked"),
            systemImage: model.uploadInProgress ? "arrow.up.circle" : "network.slash"
          )
          .foregroundStyle(.secondary)
        }.buttonStyle(.plain)
          .popover(isPresented: $showNetwork, arrowEdge: .bottom) {
            NetworkPanel(model: model).frame(width: 390)
          }
      }.font(.system(size: 11)).controlSize(.small).padding(.horizontal, 12).frame(height: 29).background(
        .bar)
    }
  }
  func presentFileAction(_ kind: FileActionRequest.Kind, path: String) {
    guard model.workspaceVisible, let id = model.session?.id, !model.busy, model.agentReview == nil,
      model.promptReview == nil,
      !model.pendingSecurityLock
    else { return }
    fileAction = FileActionRequest(
      kind: kind, path: path, projectID: id, generation: model.securityGeneration)
  }
  func openPanel() { openPanel(into: nil) }
  func openPanel(into folder: String?) {
    guard model.agentReview == nil, model.promptReview == nil, !model.busy, !model.pendingSecurityLock,
      !filePanel.isPresented
    else {
      return
    }
    let generation = model.securityGeneration
    let projectID = model.session?.id
    let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = true;
    panel.allowsMultipleSelection = true
    panel.prompt = L("Import")
    if !filePanel.present(
      SystemFilePanel(panel), on: hostingWindow,
      completion: { urls in
        guard let urls, !urls.isEmpty, !model.shielded, model.securityGeneration == generation,
          model.session?.id == projectID, !model.pendingSecurityLock
        else { return }
        route(urls, into: folder)
      })
    {
      model.error = L("Unable to show the file picker. Close other dialogs and try again.")
    }
  }
  func route(_ urls: [URL], into folder: String? = nil) {
    guard !model.shielded, model.agentReview == nil, model.promptReview == nil, !model.decrypting,
      !urls.isEmpty, !model.busy,
      !model.pendingSecurityLock
    else { return }
    guard sheet == nil, fileAction == nil, settings == nil, model.copyDraft == nil else { return }
    do {
      if let url = try ImportPlan.package(in: urls) {
        sheet = SheetRequest(mode: .importPackage, packageURL: url)
      } else {
        sheet = SheetRequest(
          mode: model.session == nil ? .create : .importFiles, urls: urls, importFolder: folder)
      }
    } catch { model.error = error.localizedDescription }
  }
  func drop(_ providers: [NSItemProvider]) -> Bool {
    guard model.agentReview == nil, model.promptReview == nil, !model.busy, !model.pendingSecurityLock,
      providers.count <= VaultLimits.maximumFiles
    else {
      return false
    }
    let generation = model.securityGeneration; let projectID = model.session?.id
    Task { @MainActor in
      var urls: [URL] = []
      for provider in providers {
        let url: URL? = await withCheckedContinuation { continuation in
          _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
        if let url { urls.append(url) }
      }
      guard generation == model.securityGeneration, projectID == model.session?.id, !model.shielded else {
        return
      }
      guard urls.count == providers.count else {
        model.error = ImportIssue.unreadableDrop.localizedDescription; return
      }
      route(urls)
    }
    return true
  }
}

func fileSymbol(_ path: String) -> String {
  switch (path as NSString).pathExtension.lowercased() {
  case "md", "markdown": "doc.richtext"
  case "png", "jpg", "jpeg", "heic", "gif": "photo"
  case "mp3", "wav", "m4a": "waveform"
  case "swift", "py", "js", "ts", "rs", "c", "cpp", "json": "chevron.left.forwardslash.chevron.right"
  default: "doc.text"
  }
}
