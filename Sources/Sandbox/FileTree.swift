import SwiftUI
import VaultCore

struct FileNode: Identifiable {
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

struct FileTree: View {
  let nodes: [FileNode]
  @ObservedObject var model: WorkspaceModel
  let action: (FileActionRequest.Kind, String) -> Void
  var body: some View {
    ForEach(nodes) { node in FileTreeRow(node: node, model: model, action: action) }
  }
}

private struct FileTreeRow: View {
  let node: FileNode
  @ObservedObject var model: WorkspaceModel
  let action: (FileActionRequest.Kind, String) -> Void
  @State private var targeted = false
  private var selected: Bool { model.navigatorPath == node.id }
  private var expanded: Binding<Bool> {
    Binding(
      get: { model.expandedDirectories.contains(node.id) },
      set: {
        if $0 { model.expandedDirectories.insert(node.id) } else { model.expandedDirectories.remove(node.id) }
      })
  }
  var body: some View {
    if let id = node.fileID {
      HStack(spacing: 2) {
        Button {
          model.select(id); model.navigatorPath = node.id
        } label: {
          rowLabel(symbol: fileSymbol(node.name))
        }.buttonStyle(.plain)
          .overlay {
            ProjectDragSurface(
              path: node.id, destination: nil, model: model,
              select: {
                model.select(id); model.navigatorPath = node.id
              }, targeted: $targeted)
          }
          .contextMenu { itemMenu }
        if model.inspector, node.isText {
          Button {
            model.addSelection(wholeFile: true, fileID: id)
          } label: {
            Image(systemName: "plus.circle").frame(width: 22, height: 22).contentShape(Rectangle())
          }.buttonStyle(.plain).foregroundStyle(.secondary)
            .help(L("Add entire file to prompt")).accessibilityLabel(
              L("Add entire file to prompt") + ": " + node.name)
        }
      }.padding(.leading, 14)
    } else {
      DisclosureGroup(isExpanded: expanded) {
        FileTree(nodes: node.children, model: model, action: action)
          .padding(.leading, 16)
      } label: {
        rowLabel(symbol: "folder")
          .onTapGesture {
            model.navigatorPath = node.id; expanded.wrappedValue.toggle()
          }
          .overlay {
            ProjectDragSurface(
              path: node.id, destination: node.id, model: model,
              select: {
                model.navigatorPath = node.id; expanded.wrappedValue.toggle()
              }, targeted: $targeted)
          }
          .contextMenu { itemMenu }
      }.padding(.vertical, 1)
    }
  }
  private func rowLabel(symbol: String) -> some View {
    Label(node.name, systemImage: symbol).font(.system(size: 12))
      .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 7).padding(.vertical, 5)
      .foregroundStyle(node.fileID == nil && !selected ? Color.secondary : Color.primary)
      .background(
        targeted || selected ? Color.accentColor.opacity(0.16) : Color.clear,
        in: RoundedRectangle(cornerRadius: 5)
      )
      .overlay {
        if targeted { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 1) }
      }
      .contentShape(Rectangle()).help(node.id)
  }
  @ViewBuilder private var itemMenu: some View {
    Button(L("New file"), systemImage: "doc.badge.plus") {
      action(.newFile, node.fileID == nil ? node.id : WorkspaceModel.parentPath(node.id))
    }
    Button(L("New folder"), systemImage: "folder.badge.plus") {
      action(.newFolder, node.fileID == nil ? node.id : WorkspaceModel.parentPath(node.id))
    }
    Divider()
    Button(L("Rename…"), systemImage: "pencil") { action(.rename, node.id) }
    Button(L("Move to…"), systemImage: "folder") { action(.move, node.id) }
    if let id = node.fileID, node.isText {
      Divider()
      Button(L("Add entire file to prompt")) { model.addSelection(wholeFile: true, fileID: id) }
    }
  }
}
