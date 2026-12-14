import SwiftUI
import VaultCore

struct FileNode: Identifiable, Sendable {
  let id: String
  let name: String
  let fileID: UUID?
  var isText = false
  var children: [FileNode]
  static func build(_ files: [VaultFile], directories: [String] = [], textIDs: Set<UUID>, prefix: String = "")
    -> [FileNode]
  {
    let relevant = files.filter { $0.path.hasPrefix(prefix) }
    let folders = directories.filter { $0.hasPrefix(prefix) && $0 != String(prefix.dropLast()) }
    func component(_ path: String) -> String {
      String(path.dropFirst(prefix.count).split(separator: "/")[0])
    }
    let fileGroups = Dictionary(grouping: relevant) { component($0.path) }
    let folderGroups = Dictionary(grouping: folders, by: component)
    let names = Set(fileGroups.keys).union(folderGroups.keys)
    let result = names.map { name -> FileNode in
      let path = prefix + name
      let childFiles = fileGroups[name] ?? []
      if let file = childFiles.first(where: { $0.path == path }) {
        return FileNode(
          id: path, name: name, fileID: file.id, isText: textIDs.contains(file.id), children: [])
      }
      return FileNode(
        id: path, name: name, fileID: nil,
        children: build(
          childFiles, directories: folderGroups[name] ?? [], textIDs: textIDs, prefix: path + "/"))
    }
    return result.sorted {
      if ($0.fileID == nil) != ($1.fileID == nil) { return $0.fileID == nil }
      return $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
  }
}

struct TreeRow: Identifiable, Sendable {
  static let height: CGFloat = 27
  let node: FileNode
  let depth: Int
  let expanded: Bool
  var id: String { node.id }

  /// Visit only visible branches in normal browsing. Filtering indexes no new tree and
  /// has an independent collapse set, so clearing it restores the previous layout.
  static func visible(
    _ nodes: [FileNode], expanded: Set<String>, filter: String = "", folded: Set<String> = []
  ) throws -> [TreeRow] {
    var rows: [TreeRow] = []
    func append(_ node: FileNode, depth: Int, matchedParent: Bool) throws {
      try Task.checkCancellation()
      let matched =
        matchedParent || node.name.localizedCaseInsensitiveContains(filter)
        || (filter.contains("/") && node.id.localizedCaseInsensitiveContains(filter))
      let open =
        node.fileID == nil && (filter.isEmpty ? expanded.contains(node.id) : !folded.contains(node.id))
      let start = rows.count
      rows.append(TreeRow(node: node, depth: depth, expanded: open))
      if open || !matched {
        for child in node.children { try append(child, depth: depth + 1, matchedParent: matched) }
      }
      if !matched && rows.count == start + 1 {
        rows.removeLast()
      } else if !open && rows.count > start + 1 {
        rows.removeSubrange((start + 1)...)
      }
    }
    for node in nodes { try append(node, depth: 0, matchedParent: filter.isEmpty) }
    return rows
  }

  @concurrent static func filter(_ nodes: [FileNode], query: String, folded: Set<String>) async throws
    -> [TreeRow]
  {
    try visible(nodes, expanded: [], filter: query, folded: folded)
  }
}

struct ProjectSidebar: View {
  @ObservedObject var model: WorkspaceModel
  let action: (FileActionRequest.Kind, String) -> Void
  let importFiles: (String) -> Void
  let exportFile: (UUID) -> Void
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        mode(.files, L("Files"), "doc.on.doc", "⇧⌘E")
        mode(.search, L("Search"), "magnifyingglass", "⇧⌘F")
        Spacer(minLength: 0)
        Button {
          model.jump = .file
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "doc.text.magnifyingglass")
            Text("⌘P").font(.system(size: 11))
          }.font(.system(size: 12)).padding(.horizontal, 5).frame(height: 22)
            .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
        }.buttonStyle(.plain).foregroundStyle(.secondary)
          .help(L("Quick Open") + "  ⌘P").accessibilityLabel(L("Quick Open"))
      }.padding(.horizontal, 12).frame(height: 36)
      Divider()
      if model.sidebar == .files {
        FileTree(model: model, action: action, importFiles: importFiles, exportFile: exportFile)
      } else {
        ProjectSearchPane(model: model, search: model.projectSearch)
      }
    }.background(Color(nsColor: .windowBackgroundColor).overlay(Color.primary.opacity(0.026)))
  }

  private func mode(_ section: WorkspaceModel.Sidebar, _ title: String, _ icon: String, _ shortcut: String)
    -> some View
  {
    let active = model.sidebar == section
    return Button {
      model.showSidebar(section)
    } label: {
      HStack(spacing: 5) {
        Image(systemName: icon)
        Text(title)
      }.font(.system(size: 12, weight: active ? .semibold : .regular))
        .foregroundStyle(active ? Color.primary : Color.secondary)
        .frame(height: 36).contentShape(Rectangle())
        .overlay(alignment: .bottom) { if active { Rectangle().fill(Color.accentColor).frame(height: 2) } }
    }.buttonStyle(.plain).help(title + "  " + shortcut).accessibilityAddTraits(active ? .isSelected : [])
  }
}

@MainActor func sidebarButton(_ title: String, _ icon: String, _ perform: @escaping () -> Void) -> some View {
  Button(action: perform) {
    Image(systemName: icon).font(.system(size: 12, weight: .medium))
      .frame(width: 22, height: 24).contentShape(Rectangle())
  }.buttonStyle(.plain).foregroundStyle(.secondary).help(title).accessibilityLabel(title)
}

struct FileTree: View {
  @ObservedObject var model: WorkspaceModel
  let action: (FileActionRequest.Kind, String) -> Void
  let importFiles: (String) -> Void
  let exportFile: (UUID) -> Void
  @State private var rows: [TreeRow] = []
  @State private var query = ""
  @State private var folded: Set<String> = []
  @State private var rootTargeted = false
  @State private var pending = false
  @State private var openFirst = false
  @FocusState private var focused: Bool
  @State private var filterRoot = true
  private var rootOpen: Bool {
    get { query.isEmpty ? model.rootExpanded : filterRoot }
    nonmutating set {
      if query.isEmpty { model.rootExpanded = newValue } else { filterRoot = newValue }
    }
  }

  private struct Layout: Equatable {
    let id: UUID
    let expanded: Set<String>
    let root: Bool
    let query: String
    let folded: Set<String>
  }
  private var layout: Layout {
    Layout(
      id: model.index.identity, expanded: model.expandedDirectories, root: rootOpen, query: query,
      folded: folded)
  }
  private var path: String { model.navigatorPath ?? "" }
  private var selected: Int? { rows.firstIndex { $0.id == path } }
  private var empty: Bool { model.index.tree.isEmpty }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 5) {
        FindField(
          value: $query, label: L("Filter files"), focus: 0,
          submit: { _ in
            if pending { openFirst = true } else { chooseMatch() }
          },
          close: {
            openFirst = false; query = ""; focused = true
          }, move: move)
        if !query.isEmpty {
          sidebarButton(L("Clear filter"), "xmark.circle.fill") { query = "" }
        } else {
          Text("\(model.files.count)").monospacedDigit().font(.caption).foregroundStyle(.secondary)
            .help(L("Files"))
        }
      }.padding(.horizontal, 10).frame(height: 38)
      Divider()
      root
      ScrollViewReader { proxy in
        GeometryReader { viewport in
          ScrollView {
            VStack(spacing: 0) {
              LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                  FileTreeRow(
                    row: row, selected: path == row.id, inspector: model.inspector,
                    model: model, action: action, select: { activate(row) }, importFiles: importFiles,
                    exportFile: exportFile)
                }
              }.padding(.horizontal, 5)
              if rootOpen && rows.isEmpty && !pending {
                VStack(spacing: 7) {
                  Text(empty ? L("No files yet") : L("No matching files")).font(.callout)
                  if empty { Button(L("Import…")) { importFiles("") } }
                }.foregroundStyle(.secondary).padding(.vertical, 26)
                  .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
                  .contentShape(Rectangle()).contextMenu { rootMenu }
              } else {
                // ScrollView proposes an unbounded height. Cover all the space below the final row.
                Color.clear.frame(maxWidth: .infinity)
                  .frame(height: max(24, viewport.size.height - CGFloat(rows.count) * TreeRow.height))
                  .contentShape(Rectangle())
                  .onTapGesture {
                    model.navigatorPath = nil; focused = true
                  }
                  .contextMenu { rootMenu }
              }
            }
          }
          .focusable().focusEffectDisabled().focused($focused)
          .onMoveCommand(perform: navigate)
          .onKeyPress(keys: [.return, .space]) { _ in
            if let selected { activate(rows[selected]) } else { toggleRoot() }
            return .handled
          }
          .onKeyPress(KeyEquivalent(Character(UnicodeScalar(NSF2FunctionKey)!))) {
            guard let selected, !pending, model.workspaceVisible, !model.busy else { return .ignored }
            action(.rename, rows[selected].id)
            return .handled
          }
          .onKeyPress(.escape) {
            query = ""; model.editor.focus(); return .handled
          }
          .onChange(of: model.sidebarFocus, initial: true) { _, value in
            if value > 0 { focused = true }
          }
          .onChange(of: model.navigatorPath) { _, path in
            if let path { proxy.scrollTo(path) }
          }
          .onChange(of: model.revealRequest) { _, _ in
            query = ""; focused = true; proxy.scrollTo(path, anchor: .center)
          }
          .onChange(of: model.selectedID) { _, _ in query = "" }
          .onChange(of: query) { _, _ in
            folded = []
            filterRoot = true
          }
          .task(id: layout) {
            pending = true
            let tree = model.index.tree
            if !rootOpen {
              rows = []
            } else if query.isEmpty {
              rows = (try? TreeRow.visible(tree, expanded: model.expandedDirectories)) ?? []
            } else {
              try? await Task.sleep(for: .milliseconds(80))
              guard !Task.isCancelled,
                let matches = try? await TreeRow.filter(tree, query: query, folded: folded),
                !Task.isCancelled
              else { return }
              rows = matches
            }
            pending = false
            if openFirst { openFirst = false; chooseMatch(); return }
            await Task.yield()
            if !Task.isCancelled, let target = query.isEmpty ? model.navigatorPath : rows.first?.id {
              proxy.scrollTo(target)
            }
          }
        }
      }
    }
  }

  private var root: some View {
    HStack(spacing: 1) {
      Button(action: toggleRoot) {
        HStack(spacing: 5) {
          Image(systemName: rootOpen ? "chevron.down" : "chevron.right")
            .font(.system(size: 10, weight: .bold)).frame(width: 12)
          Text(model.session?.name ?? L("Project root")).font(.system(size: 12, weight: .semibold))
            .lineLimit(1).truncationMode(.middle)
        }.padding(.leading, 5).frame(maxWidth: .infinity, alignment: .leading).frame(height: 27)
          .background(
            rootTargeted || (path.isEmpty && focused) ? Color.accentColor.opacity(0.14) : Color.clear,
            in: RoundedRectangle(cornerRadius: 5)
          )
          .contentShape(Rectangle())
      }.buttonStyle(.plain).help(L("Project root")).accessibilityLabel(L("Project root"))
        .overlay {
          ProjectDragSurface(
            path: nil, destination: "", model: model, select: toggleRoot, targeted: $rootTargeted)
        }
        .contextMenu { rootMenu }
      sidebarButton(L("New file"), "doc.badge.plus") { action(.newFile, model.creationFolder) }
      sidebarButton(L("New folder"), "folder.badge.plus") { action(.newFolder, model.creationFolder) }
      sidebarButton(L("Reveal active file"), "scope") {
        if let file = model.file { model.revealInTree(file.path) }
      }.disabled(model.file == nil)
      sidebarButton(L("Collapse all"), "rectangle.compress.vertical") { collapseAll() }
    }.padding(.horizontal, 5).frame(height: 33)
  }

  @ViewBuilder private var rootMenu: some View {
    Button(L("New file"), systemImage: "doc.badge.plus") { action(.newFile, "") }
    Button(L("New folder"), systemImage: "folder.badge.plus") { action(.newFolder, "") }
    Button(L("Import files or folder…"), systemImage: "square.and.arrow.down") { importFiles("") }
    Divider()
    Button(L("Quick Open"), systemImage: "doc.text.magnifyingglass") { model.jump = .file }
    Button(L("Search entire project"), systemImage: "magnifyingglass") {
      model.projectSearch.scope(model, to: nil)
    }
    Button(L("Reveal active file"), systemImage: "scope") {
      if let file = model.file { model.revealInTree(file.path) }
    }.disabled(model.file == nil)
    Divider()
    Button(L("Expand all"), systemImage: "rectangle.expand.vertical") { expandAll() }
    Button(L("Collapse all"), systemImage: "rectangle.compress.vertical") { collapseAll() }
  }

  private func chooseMatch() {
    if let selected {
      activate(rows[selected])
    } else if let row = rows.first(where: { $0.node.fileID != nil }) ?? rows.first {
      activate(row)
    }
  }

  private func toggleRoot() {
    model.navigatorPath = nil; rootOpen.toggle(); focused = true
  }

  private func collapseAll() {
    rootOpen = true; model.navigatorPath = nil; focused = true
    if query.isEmpty { model.expandedDirectories = [] } else { folded = Set(model.directories) }
  }

  private func expandAll() {
    rootOpen = true
    if query.isEmpty { model.expandedDirectories = Set(model.directories) } else { folded = [] }
  }

  private func activate(_ row: TreeRow) {
    if let id = row.node.fileID {
      query = ""; model.select(id); model.editor.focus()
    } else {
      model.navigatorPath = row.id; focused = true
      let recursive = NSEvent.modifierFlags.contains(.option)
      let paths: Set<String> =
        recursive ? Set(model.directories.filter { $0 == row.id || $0.hasPrefix(row.id + "/") }) : [row.id]
      if !query.isEmpty {
        if row.expanded { folded.formUnion(paths) } else { folded.subtract(paths) }
      } else if row.expanded {
        model.expandedDirectories.subtract(paths)
      } else {
        model.expandedDirectories.formUnion(paths)
      }
    }
  }

  private func move(_ step: Int) {
    guard !rows.isEmpty else { return }
    let next = (selected ?? (step > 0 ? -1 : rows.count)) + step
    model.navigatorPath = next < 0 ? nil : rows[min(next, rows.count - 1)].id
  }
  private func navigate(_ direction: MoveCommandDirection) {
    switch direction {
    case .up: move(-1)
    case .down: move(1)
    case .left:
      guard let selected else { rootOpen = false; return }
      let row = rows[selected]
      if row.expanded {
        activate(row)
      } else {
        model.navigatorPath = row.depth == 0 ? nil : WorkspaceModel.parentPath(row.id)
      }
    case .right:
      guard let selected else {
        if rootOpen { move(1) } else { rootOpen = true }
        return
      }
      let row = rows[selected]
      if row.node.fileID == nil {
        if !row.expanded { activate(row) } else if !row.node.children.isEmpty { move(1) }
      }
    default: break
    }
  }
}

/// The live grant is keyed by file identity. Sorting, filtering and renaming cannot move its
/// indicator to a different file that happens to reuse a path.
private struct AgentFileBadge: View {
  @ObservedObject var access: AgentAccess
  let id: UUID
  let open: () -> Void

  var body: some View {
    if access.phase == .shared, let coverage = access.coverage[id] {
      let whole = coverage == .whole
      let detail =
        whole
        ? L("Agent can read one snapshot of this file. View or revoke access.")
        : L("Agent can read one snapshot of an excerpt. View or revoke access.")
      Button(action: open) {
        HStack(spacing: 3) {
          Image(systemName: "link")
          Text(whole ? L("File") : L("Excerpt"))
        }
        .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.accentColor)
        .fixedSize().padding(.horizontal, 6).padding(.vertical, 2)
        .background(Color.accentColor.opacity(0.12), in: Capsule())
      }.buttonStyle(.plain).help(detail).accessibilityLabel(detail).padding(.trailing, 5)
    }
  }
}

private struct FileTreeRow: View {
  let row: TreeRow
  let selected: Bool
  let inspector: Bool
  let model: WorkspaceModel
  let action: (FileActionRequest.Kind, String) -> Void
  let select: () -> Void
  let importFiles: (String) -> Void
  let exportFile: (UUID) -> Void
  @State private var targeted = false
  @State private var hovered = false
  private var node: FileNode { row.node }
  private var folder: Bool { node.fileID == nil }
  var body: some View {
    HStack(spacing: 0) {
      Button(action: select) {
        HStack(spacing: 5) {
          Group {
            if folder {
              Image(systemName: row.expanded ? "chevron.down" : "chevron.right")
            } else {
              Color.clear
            }
          }.font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).frame(
            width: 12, height: 14)
          Image(systemName: folder ? (row.expanded ? "folder.fill" : "folder") : fileSymbol(node.name))
            .foregroundStyle(folder ? Color.accentColor : (selected ? Color.primary : Color.secondary)).frame(
              width: 16)
          Text(node.name).lineLimit(1).truncationMode(.middle)
        }.font(.system(size: 13))
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.leading, 6 + CGFloat(min(7, row.depth)) * 15).padding(.trailing, 5).frame(
            height: TreeRow.height
          )
          .overlay(alignment: .leading) {
            if row.depth > 0 {
              Rectangle().fill(.separator.opacity(0.7)).frame(width: 1).padding(
                .leading, 12 + CGFloat(min(7, row.depth) - 1) * 15)
            }
          }.contentShape(Rectangle())
      }.buttonStyle(.plain).help(node.id).accessibilityAddTraits(selected ? .isSelected : [])
        .overlay {
          ProjectDragSurface(
            path: node.id, destination: folder ? node.id : nil, model: model, select: select,
            targeted: $targeted)
        }
        .contextMenu { itemMenu }
      if let id = node.fileID {
        AgentFileBadge(access: model.agent, id: id) { model.openAgent() }
      }
      if let id = node.fileID, inspector && node.isText {
        sidebarButton(L("Add entire file to prompt"), "plus.circle") {
          model.addSelection(wholeFile: true, fileID: id)
        }
      }
    }
    .background(
      targeted || selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(hovered ? 0.06 : 0),
      in: RoundedRectangle(cornerRadius: 5)
    )
    .overlay { if targeted { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor) } }
    .onHover { hovered = $0 }
  }

  @ViewBuilder private var itemMenu: some View {
    let destination = folder ? node.id : WorkspaceModel.parentPath(node.id)
    if let id = node.fileID {
      Button(L("Open file"), systemImage: "doc") { select() }
      if node.isText {
        Button(L("Go to line"), systemImage: "number") {
          select()
          if model.selectedID == id { model.jump = .line }
        }
        Button(L("Add entire file to prompt"), systemImage: "text.badge.plus") {
          model.addSelection(wholeFile: true, fileID: id)
        }
      }
      Button(L("Export encrypted file…"), systemImage: "lock.doc") { exportFile(id) }
    } else {
      Button(
        row.expanded ? L("Collapse folder") : L("Expand folder"),
        systemImage: row.expanded ? "chevron.down" : "chevron.right"
      ) { select() }
      Button(L("Find in folder…"), systemImage: "magnifyingglass") {
        model.projectSearch.scope(model, to: node.id)
      }
      Button(L("Import into folder…"), systemImage: "square.and.arrow.down") { importFiles(node.id) }
    }
    Divider()
    Button(L("New file"), systemImage: "doc.badge.plus") { action(.newFile, destination) }
    Button(L("New folder"), systemImage: "folder.badge.plus") { action(.newFolder, destination) }
    if !folder {
      Button(L("Duplicate file…"), systemImage: "plus.square.on.square") { action(.duplicate, node.id) }
    }
    Button(L("Rename…"), systemImage: "pencil") { action(.rename, node.id) }
    Button(L("Move to…"), systemImage: "folder") { action(.move, node.id) }
    Divider()
    PathCopyMenu(model: model, path: node.id)
  }
}

struct PathCopyMenu: View {
  let model: WorkspaceModel
  let path: String
  var body: some View {
    Button(L("Copy name"), systemImage: "doc.on.doc") { model.copyPath(path, nameOnly: true) }
    Button(L("Copy relative path"), systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
      model.copyPath(path)
    }
  }
}
