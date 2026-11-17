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
  @State private var rootTargeted = false
  @State private var search = ""
  @State private var preview = false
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
          Text(L("Workspace hidden")).font(.title2)
          Text(L("Return to Latchphrase to continue.")).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if model.session != nil {
        workbench.disabled(model.busy || model.promptReview != nil)
      } else {
        library
      }
      if !model.shielded { statusBar }
    }
    .frame(minWidth: 900, minHeight: 580)
    .background(Color(nsColor: .windowBackgroundColor))
    .background(HostingWindowReader { hostingWindow = $0 })
    .toolbar { toolbar }
    .overlay {
      if model.busy {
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
    .sheet(item: $sheet) { value in
      ProjectSheet(
        mode: value.mode, model: model, urls: value.urls, projectID: value.projectID,
        packageURL: value.packageURL)
    }
    .sheet(item: $settings) { request in
      ProjectSettingsSheet(model: model, projectID: request.id, generation: request.generation)
    }
    .sheet(item: $fileAction) { request in FileActionSheet(request: request, model: model) }
    .sheet(item: $model.promptReview) { snapshot in
      PromptReviewSheet(model: model, snapshot: snapshot)
    }
    .alert(
      L("Unable to complete action"),
      isPresented: Binding(
        get: { model.error != nil && !model.shielded }, set: { if !$0 { model.error = nil } })
    ) {
      Button(L("OK")) { model.error = nil }
    } message: {
      Text(model.error ?? "")
    }
    .onOpenURL { route([$0]) }
    .onChange(of: model.shielded) { _, hidden in
      if hidden {
        filePanel.cancel(); sheet = nil; fileAction = nil; settings = nil; showNetwork = false; search = ""
      }
    }
    .onChange(of: model.session?.id) { _, _ in
      search = ""; settings = nil
    }
    .onDisappear { filePanel.cancel() }
    .id(language)
  }

  @ToolbarContentBuilder var toolbar: some ToolbarContent {
    if model.workspaceVisible {
      ToolbarItem(placement: .navigation) {
        Button {
          if model.lock() { search = "" }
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
        }.help(L("Import files, folders or ZIP archives")).disabled(model.busy || model.promptReview != nil)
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
          }.help(L("Export project")).disabled(model.busy || model.promptReview != nil)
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
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 20) {
        Label("Latchphrase", systemImage: "lock.square.stack")
          .font(.system(size: 16, weight: .semibold)).padding(.bottom, 14)
        Text(L("Project library")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
        Label(L("On this Mac"), systemImage: "internaldrive")
          .font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
          .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
        Text(
          L(
            "Project contents stay encrypted. You choose whether names and password hints are visible while locked."
          )
        )
        .font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(3)
        Spacer()
        Label(L("Private project workspace"), systemImage: "lock.shield")
          .font(.system(size: 11)).foregroundStyle(.secondary)
      }.padding(22).frame(width: 240).frame(maxHeight: .infinity).background(.bar)
      Divider()
      VStack(alignment: .leading, spacing: 22) {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 7) {
            Text(L("Project library")).font(.system(size: 24, weight: .semibold))
            Text(L("Unlock a project, or import files to start a new one."))
              .font(.system(size: 13)).foregroundStyle(.secondary)
          }
          Spacer(minLength: 16)
          Button {
            sheet = SheetRequest(mode: .create)
          } label: {
            Label(L("New project"), systemImage: "plus")
          }.controlSize(.regular)
        }
        if model.projects.isEmpty {
          VStack(spacing: 18) {
            Image(systemName: "folder.badge.plus").font(.system(size: 42, weight: .light))
              .foregroundStyle(.secondary).padding(.bottom, 4)
            VStack(spacing: 8) {
              Text(L("Create your first project")).font(.system(size: 20, weight: .semibold))
              Text(L("Drop a folder, file or ZIP here")).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            Button {
              openPanel()
            } label: {
              Label(L("Import files or folder…"), systemImage: "square.and.arrow.down")
            }.buttonStyle(.borderedProminent).controlSize(.large)
            Text(L("Import copies your files into an encrypted project. Originals stay where they are."))
              .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
              .lineSpacing(3).frame(maxWidth: 330)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
              ForEach(model.projects, id: \.id) { project in
                Button {
                  sheet = SheetRequest(mode: .unlock, projectID: project.id)
                } label: {
                  HStack(spacing: 12) {
                    Image(systemName: "lock.doc").font(.system(size: 22, weight: .regular)).foregroundStyle(
                      .secondary)
                    VStack(alignment: .leading, spacing: 5) {
                      Text(
                        project.displayName ?? (L("Locked project") + " · " + project.id.uuidString.prefix(6))
                      )
                      .font(.system(size: 13, weight: .medium)).lineLimit(2).truncationMode(.middle)
                      if project.displayName != nil {
                        Text(String(project.id.uuidString.prefix(6))).font(.system(size: 10).monospaced())
                          .foregroundStyle(.tertiary)
                      }
                      Text(project.modified.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                      .foregroundStyle(.tertiary)
                  }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                      Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary, lineWidth: 0.5))
                }.buttonStyle(.plain)
              }
            }
          }
        }
      }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  var workbench: some View {
    HSplitView {
      navigator
      VStack(spacing: 0) {
        if let file = model.file {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
              ForEach(model.openIDs, id: \.self) { id in
                if let tab = model.files.first(where: { $0.id == id }) {
                  Button {
                    model.select(id)
                  } label: {
                    HStack(spacing: 7) {
                      Image(systemName: fileSymbol(tab.path)).foregroundStyle(.secondary);
                      Text((tab.path as NSString).lastPathComponent);
                      if id == model.selectedID && model.dirty { Circle().frame(width: 5, height: 5) }
                    }
                    .font(.system(size: 12, weight: id == model.selectedID ? .medium : .regular))
                    .lineLimit(1).truncationMode(.middle).padding(.horizontal, 14).frame(height: 32)
                    .background(id == model.selectedID ? Color(nsColor: .textBackgroundColor) : Color.clear)
                  }.buttonStyle(.plain)
                  Divider().frame(height: 18)
                }
              }
            }
          }.background(.bar)
          Divider()
          HStack {
            Label(file.path, systemImage: fileSymbol(file.path)).font(.caption).foregroundStyle(.secondary)
              .lineLimit(1).truncationMode(.middle).help(file.path)
            Spacer()
            if ["md", "markdown"].contains((file.path as NSString).pathExtension.lowercased()) {
              Picker(L("View"), selection: $preview) {
                Text(L("Source")).tag(false); Text(L("Preview")).tag(true)
              }.pickerStyle(.segmented).labelsHidden().frame(width: 140)
            }
            if model.textIsEditable && model.inspector {
              Button {
                model.addSelection()
              } label: {
                Label(L("Add lines"), systemImage: "text.badge.plus")
              }.buttonStyle(.borderless).font(.system(size: 12))
                .disabled(model.selectedRanges.isEmpty)
                .help(L("Add lines")).accessibilityLabel(L("Add lines"))
            }
          }.controlSize(.small).padding(.horizontal, 14).frame(height: 32)
          Divider()
          editor(file).id(file.id)
        } else {
          emptyEditor
        }
      }.frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity).background(
        Color(nsColor: .textBackgroundColor))
      if model.inspector {
        PromptInspector(model: model).frame(minWidth: 280, idealWidth: 320, maxWidth: 360)
      }
    }
  }

  var navigator: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Text(L("Files")).font(.system(size: 12, weight: .semibold))
        Text("\(model.files.count)").font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
        Spacer()
        Menu {
          Button(L("New file"), systemImage: "doc.badge.plus") {
            presentFileAction(.newFile, path: model.creationFolder)
          }
          Button(L("New folder"), systemImage: "folder.badge.plus") {
            presentFileAction(.newFolder, path: model.creationFolder)
          }
          Divider()
          Button(L("Import files or folder…"), systemImage: "square.and.arrow.down", action: openPanel)
        } label: {
          Image(systemName: "plus").font(.system(size: 12))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help(L("Add files")).accessibilityLabel(L("Add files")).disabled(
          model.busy || model.promptReview != nil)
      }.foregroundStyle(.secondary).padding(.horizontal, 14).frame(height: 38)
      if !model.files.isEmpty || !model.directories.isEmpty {
        HStack(spacing: 6) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField(L("Filter files"), text: $search).textFieldStyle(.plain)
          if !search.isEmpty {
            Button {
              search = ""
            } label: {
              Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain).help(L("Clear filter")).accessibilityLabel(L("Clear filter"))
          }
        }.font(.system(size: 12)).padding(.horizontal, 8).frame(height: 27)
          .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
          .padding(.horizontal, 10).padding(.bottom, 9)
      }
      Divider()
      Button {
        model.navigatorPath = nil
      } label: {
        Label(L("Project root"), systemImage: "folder")
          .font(.system(size: 11, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 10).frame(height: 30)
          .background(rootTargeted ? Color.accentColor.opacity(0.18) : Color.clear)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).foregroundStyle(.secondary)
        .overlay {
          ProjectDragSurface(
            path: nil, destination: "", model: model,
            select: { model.navigatorPath = nil }, targeted: $rootTargeted)
        }
        .contextMenu {
          Button(L("New file")) { presentFileAction(.newFile, path: "") }
          Button(L("New folder")) { presentFileAction(.newFolder, path: "") }
        }
      if model.files.isEmpty && model.directories.isEmpty {
        VStack(spacing: 6) {
          Text(L("No files yet")).font(.system(size: 12, weight: .medium))
          Text(L("Your files will appear here.")).font(.system(size: 11)).foregroundStyle(.secondary)
        }.foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 28)
        Spacer()
      } else if tree.isEmpty {
        Text(L("No matching files")).font(.system(size: 12)).foregroundStyle(.secondary)
          .padding(.top, 28)
        Spacer()
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 1) {
            FileTree(nodes: tree, model: model, action: presentFileAction)
          }
          .padding(.horizontal, 6).padding(.vertical, 8)
        }
      }
    }.frame(minWidth: 200, idealWidth: 240, maxWidth: 260).background(.bar)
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

  @ViewBuilder func editor(_ file: VaultFile) -> some View {
    let ext = (file.path as NSString).pathExtension.lowercased()
    if ["png", "jpg", "jpeg", "heic", "gif", "tiff", "webp", "bmp"].contains(ext) {
      ImagePreview(data: file.data)
    } else if ["mp3", "m4a", "wav", "aiff", "aac", "caf"].contains(ext) {
      AudioPreview(data: file.data, name: (file.path as NSString).lastPathComponent)
    } else if model.textIsEditable {
      if preview && ["md", "markdown"].contains(ext) {
        MarkdownPreview(source: model.text)
      } else {
        SourceEditor(
          text: model.text, path: file.path, readOnly: model.busy, onChange: model.edited,
          onSelection: { model.selectedRanges = $0 }
        ).id(file.id)
      }
    } else {
      ContentUnavailableView(
        L("Stored securely"), systemImage: "doc.zipper",
        description: Text(
          L("This file is included in encrypted exports. A preview is not available for this format or size.")
        ))
    }
  }

  var statusBar: some View {
    VStack(spacing: 0) {
      Divider()
      HStack(spacing: 12) {
        Label(
          model.session == nil ? L("Locked") : (model.dirty ? L("Unsaved changes") : L("Encrypted")),
          systemImage: model.session == nil ? "lock.fill" : "checkmark.shield"
        )
        .foregroundStyle(model.dirty ? .orange : .secondary)
        if let file = model.file {
          Text(ByteCountFormatter.string(fromByteCount: Int64(file.data.count), countStyle: .file))
            .foregroundStyle(.secondary);
          Text("UTF-8").foregroundStyle(.tertiary).opacity(model.textIsEditable ? 1 : 0)
        }
        Text(model.notice).lineLimit(1).foregroundStyle(.secondary)
        Spacer()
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
      }.font(.system(size: 11)).controlSize(.small).padding(.horizontal, 12).frame(height: 26).background(
        .bar)
    }
  }
  var tree: [FileNode] {
    let files = model.files.filter { search.isEmpty || $0.path.localizedCaseInsensitiveContains(search) }
    let textIDs = Set(files.filter { model.isTextFile($0) }.map(\.id))
    let directories = model.directories.filter {
      search.isEmpty || $0.localizedCaseInsensitiveContains(search)
    }
    return FileNode.build(files, directories: directories, textIDs: textIDs)
  }
  func presentFileAction(_ kind: FileActionRequest.Kind, path: String) {
    guard let id = model.session?.id, !model.busy, model.promptReview == nil, !model.pendingSecurityLock
    else { return }
    fileAction = FileActionRequest(
      kind: kind, path: path, projectID: id, generation: model.securityGeneration)
  }
  func openPanel() {
    guard model.promptReview == nil, !model.busy, !model.pendingSecurityLock, !filePanel.isPresented else {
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
        guard let urls, !urls.isEmpty, model.securityGeneration == generation,
          model.session?.id == projectID, !model.pendingSecurityLock
        else { return }
        route(urls)
      })
    {
      model.error = L("Unable to show the file picker. Close other dialogs and try again.")
    }
  }
  func route(_ urls: [URL]) {
    guard model.promptReview == nil, !urls.isEmpty, !model.busy, !model.pendingSecurityLock else { return }
    if let url = urls.first, url.pathExtension == "latchpkg" {
      guard model.lock() else { return }; sheet = SheetRequest(mode: .importPackage, packageURL: url)
    } else if model.session != nil {
      sheet = SheetRequest(mode: .importFiles, urls: urls)
    } else {
      sheet = SheetRequest(mode: .create, urls: urls)
    }
  }
  func drop(_ providers: [NSItemProvider]) -> Bool {
    guard model.promptReview == nil, !model.busy, !model.pendingSecurityLock,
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
      if !urls.isEmpty, generation == model.securityGeneration, projectID == model.session?.id { route(urls) }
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
