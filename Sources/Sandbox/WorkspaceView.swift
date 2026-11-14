import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VaultCore

struct WorkspaceView: View {
  @ObservedObject var model: WorkspaceModel
  @AppStorage("appLanguage") private var language = "system"
  @State private var sheet: SheetRequest?
  @State private var search = ""
  @State private var preview = false
  @State private var showNetwork = false
  @State private var dropTarget = false
  enum WorkspaceSheet: String, Identifiable {
    case create, unlock, importPackage, exportPackage, newFile; var id: String { rawValue }
  }

  struct SheetRequest: Identifiable {
    let id = UUID()
    let mode: WorkspaceSheet
    var urls: [URL] = []
    var projectID: UUID?
    var packageURL: URL?
  }

  var body: some View {
    VStack(spacing: 0) {
      if model.shielded && model.session != nil {
        VStack(spacing: 14) {
          Image(systemName: "lock.shield").font(.system(size: 42, weight: .light))
          Text(L("Workspace hidden")).font(.title2)
          Text(L("Return to Latchphrase to continue.")).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if model.session != nil {
        workbench
      } else {
        library
      }
      if !model.shielded { statusBar }
    }
    .frame(minWidth: 900, minHeight: 580)
    .background(Color(nsColor: .windowBackgroundColor))
    .toolbar { toolbar }
    .overlay {
      if model.busy {
        ZStack {
          Color.black.opacity(0.12);
          ProgressView(L("Working securely…")).padding(28).background(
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
    .alert(
      L("Unable to complete action"),
      isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
    ) {
      Button(L("OK")) { model.error = nil }
    } message: {
      Text(model.error ?? "")
    }
    .onOpenURL { route([$0]) }
    .onChange(of: model.shielded) { _, hidden in
      if hidden { sheet = nil; showNetwork = false; search = "" }
    }
    .onChange(of: model.session?.id) { _, _ in
      search = ""
    }
    .id(language)
  }

  @ToolbarContentBuilder var toolbar: some ToolbarContent {
    ToolbarItem(placement: .navigation) {
      Button {
        if model.lock() { search = "" }
      } label: {
        Image(systemName: model.session == nil ? "lock.shield" : "square.grid.2x2")
      }
      .help(L("Project library")).disabled(model.busy)
    }
    ToolbarItem(placement: .principal) {
      VStack(spacing: 1) {
        Text(model.shielded ? "Latchphrase" : (model.session?.name ?? "Latchphrase")).font(.headline)
        Text(model.session == nil ? L("Private project workspace") : L("Encrypted workspace")).font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
    ToolbarItemGroup {
      Button {
        openPanel()
      } label: {
        Label(L("Import"), systemImage: "square.and.arrow.down")
      }.help(L("Import files, folders or ZIP archives"))
      if model.workspaceVisible {
        Button {
          sheet = SheetRequest(mode: .newFile)
        } label: {
          Label(L("New file"), systemImage: "doc.badge.plus")
        }
        Button {
          sheet = SheetRequest(mode: .exportPackage)
        } label: {
          Label(L("Export project"), systemImage: "square.and.arrow.up")
        }
        Button {
          _ = model.lock()
        } label: {
          Label(L("Lock"), systemImage: "lock")
        }.keyboardShortcut("l", modifiers: [.command, .shift])
        Button {
          model.inspector.toggle()
        } label: {
          Label(L("Prompt composer"), systemImage: "sidebar.right")
        }
      } else if model.session == nil {
        Button {
          sheet = SheetRequest(mode: .create)
        } label: {
          Label(L("New project"), systemImage: "plus")
        }
      }
    }
  }

  var library: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 20) {
        Label("Latchphrase", systemImage: "lock.square.stack").font(.title2.weight(.semibold))
        Text(L("PROJECT LIBRARY")).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(
          .top, 20)
        Label(L("On this Mac"), systemImage: "internaldrive").font(.headline)
        Text(L("Project names and contents stay encrypted until you unlock them.")).font(.callout)
          .foregroundStyle(.secondary)
        Spacer()
        Label(L("Network blocked"), systemImage: "network.slash").font(.caption).foregroundStyle(.secondary)
      }.padding(28).frame(width: 255).frame(maxHeight: .infinity).background(.ultraThinMaterial)
      Divider()
      VStack(alignment: .leading, spacing: 24) {
        VStack(alignment: .leading, spacing: 7) {
          Text(L("Your private workspace.")).font(.system(size: 30, weight: .semibold))
          Text(L("Open a project, or bring something worth keeping private.")).font(.callout).foregroundStyle(
            .secondary)
        }
        HStack(spacing: 12) {
          Button {
            openPanel()
          } label: {
            Label(L("Import files or folder…"), systemImage: "folder.badge.plus")
          }.buttonStyle(.borderedProminent).controlSize(.large)
          Button {
            sheet = SheetRequest(mode: .create)
          } label: {
            Text(L("New empty project"))
          }.controlSize(.large)
        }
        if model.projects.isEmpty {
          VStack(spacing: 12) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: 38, weight: .light)).foregroundStyle(
              .secondary)
            Text(L("Drop a folder, file or ZIP here")).font(.headline)
            Text(L("Import copies your files into an encrypted project. Originals stay where they are."))
              .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
              RoundedRectangle(cornerRadius: 12).strokeBorder(
                .quaternary, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        } else {
          ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14)], spacing: 14) {
              ForEach(model.projects, id: \.id) { project in
                Button {
                  sheet = SheetRequest(mode: .unlock, projectID: project.id)
                } label: {
                  VStack(alignment: .leading, spacing: 18) {
                    HStack {
                      Image(systemName: "lock.doc").font(.title).foregroundStyle(.blue); Spacer();
                      Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                      Text(L("Locked project") + " · " + project.id.uuidString.prefix(6)).font(.headline)
                      Text(project.modified.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                        .foregroundStyle(.secondary)
                    }
                  }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                      Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                }.buttonStyle(.plain)
              }
            }
          }
        }
      }.padding(38).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  var workbench: some View {
    HSplitView {
      VStack(spacing: 0) {
        HStack {
          Text(L("NAVIGATOR")).font(.caption.weight(.semibold)).foregroundStyle(.secondary); Spacer();
          Text("\(model.files.count)").font(.caption).foregroundStyle(.secondary)
        }.padding(14)
        TextField(L("Filter files"), text: $search).textFieldStyle(.roundedBorder).padding(.horizontal, 10)
          .padding(.bottom, 10)
        Divider()
        ScrollView {
          VStack(alignment: .leading, spacing: 2) {
            FileTree(nodes: tree, model: model)
          }.padding(8)
        }
        Divider()
        HStack {
          Button {
            sheet = SheetRequest(mode: .newFile)
          } label: {
            Image(systemName: "doc.badge.plus")
          }.help(L("New file"))
          Button {
            openPanel()
          } label: {
            Image(systemName: "folder.badge.plus")
          }.help(L("Import"))
          Spacer()
        }.buttonStyle(.borderless).padding(10)
      }.frame(minWidth: 190, idealWidth: 235, maxWidth: 360).background(.ultraThinMaterial)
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
                      Image(systemName: fileSymbol(tab.path)); Text((tab.path as NSString).lastPathComponent);
                      if id == model.selectedID && model.dirty { Circle().frame(width: 5, height: 5) }
                    }
                    .font(.system(size: 12)).padding(.horizontal, 15).frame(height: 36)
                    .background(id == model.selectedID ? Color(nsColor: .textBackgroundColor) : Color.clear)
                  }.buttonStyle(.plain)
                  Divider().frame(height: 22)
                }
              }
            }
          }.background(.bar)
          Divider()
          HStack {
            Label(file.path, systemImage: fileSymbol(file.path)).font(.caption).foregroundStyle(.secondary)
              .lineLimit(1)
            Spacer()
            if ["md", "markdown"].contains((file.path as NSString).pathExtension.lowercased()) {
              Picker(L("View"), selection: $preview) {
                Text(L("Source")).tag(false); Text(L("Preview")).tag(true)
              }.pickerStyle(.segmented).frame(width: 145)
            }
            if model.textIsEditable {
              Button {
                model.addSelection()
              } label: {
                Label(L("Add selection"), systemImage: "text.badge.plus")
              }.buttonStyle(.borderless).font(.caption)
            }
          }.padding(.horizontal, 16).frame(height: 38)
          Divider()
          editor(file).id(file.id)
        } else {
          ContentUnavailableView(
            L("Choose a file"), systemImage: "doc.text",
            description: Text(L("Import files or create a new document to begin.")))
        }
      }.frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity).background(
        Color(nsColor: .textBackgroundColor))
      if model.inspector {
        PromptInspector(model: model).frame(minWidth: 300, idealWidth: 330, maxWidth: 450)
      }
    }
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
          text: model.text, path: file.path, onChange: model.edited,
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
      HStack(spacing: 14) {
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
            systemImage: model.uploadInProgress ? "arrow.up.circle" : "network.slash")
        }.buttonStyle(.plain)
          .popover(isPresented: $showNetwork, arrowEdge: .bottom) {
            NetworkPanel(model: model).frame(width: 390)
          }
      }.font(.system(size: 11)).padding(.horizontal, 14).frame(height: 28).background(.bar)
    }
  }
  var tree: [FileNode] {
    FileNode.build(model.files.filter { search.isEmpty || $0.path.localizedCaseInsensitiveContains(search) })
  }
  func openPanel() {
    let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = true;
    panel.allowsMultipleSelection = true
    panel.prompt = L("Import")
    if panel.runModal() == .OK { route(panel.urls) }
  }
  func route(_ urls: [URL]) {
    guard !model.busy, !model.pendingSecurityLock else { return }
    if let url = urls.first, url.pathExtension == "latchpkg" {
      guard model.lock() else { return }; sheet = SheetRequest(mode: .importPackage, packageURL: url)
    } else if model.session != nil {
      model.addFiles(urls)
    } else {
      sheet = SheetRequest(mode: .create, urls: urls)
    }
  }
  func drop(_ providers: [NSItemProvider]) -> Bool {
    guard !model.busy, !model.pendingSecurityLock, providers.count <= VaultLimits.maximumFiles else {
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

struct FileNode: Identifiable {
  let id: String
  let name: String
  let fileID: UUID?
  var children: [FileNode]
  static func build(_ files: [VaultFile], prefix: String = "") -> [FileNode] {
    var result: [FileNode] = []
    let relevant = files.filter { $0.path.hasPrefix(prefix) }
    let groups = Dictionary(grouping: relevant) {
      String($0.path.dropFirst(prefix.count).split(separator: "/")[0])
    }
    for name in groups.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
      let path = prefix + name
      if let file = groups[name]?.first(where: { $0.path == path }) {
        result.append(FileNode(id: path, name: name, fileID: file.id, children: []))
      } else {
        result.append(
          FileNode(id: path, name: name, fileID: nil, children: build(groups[name] ?? [], prefix: path + "/"))
        )
      }
    }
    return result
  }
}
struct FileTree: View {
  let nodes: [FileNode]
  @ObservedObject var model: WorkspaceModel
  var body: some View {
    ForEach(nodes) { node in
      if let id = node.fileID {
        Button {
          model.select(id)
        } label: {
          Label(node.name, systemImage: fileSymbol(node.name)).font(.system(size: 12))
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(
              .vertical, 6
            )
            .background(
              model.selectedID == id ? Color.accentColor.opacity(0.16) : Color.clear,
              in: RoundedRectangle(cornerRadius: 5))
        }.buttonStyle(.plain)
          .contextMenu {
            Button(L("Add entire file to prompt")) {
              model.select(id); model.addSelection(wholeFile: true)
            }
          }
      } else {
        DisclosureGroup {
          FileTree(nodes: node.children, model: model)
        } label: {
          Label(node.name, systemImage: "folder").font(.system(size: 12)).foregroundStyle(.secondary)
        }.padding(.vertical, 3)
      }
    }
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
