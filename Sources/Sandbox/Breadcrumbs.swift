import SwiftUI

struct BreadcrumbTarget: Identifiable, Equatable {
  let folder: String
  let highlighted: String
  var id: String { folder }

  static func trail(for path: String) -> [Self] {
    var parent = ""
    return path.split(separator: "/").map { component in
      let child = parent.isEmpty ? String(component) : parent + "/" + component
      defer { parent = child }
      return Self(folder: parent, highlighted: child)
    }
  }
}

struct BreadcrumbBar: View {
  let path: String
  @ObservedObject var model: WorkspaceModel
  @State private var target: BreadcrumbTarget?
  @State private var hover: String?

  var body: some View {
    let trail = BreadcrumbTarget.trail(for: path)
    let file = trail.last
    HStack(spacing: 4) {
      if let root = trail.first {
        Button {
          target = root
        } label: {
          Image(systemName: "folder").frame(width: 19, height: 24).contentShape(Rectangle())
        }.help(L("Project root")).accessibilityLabel(L("Project root"))
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 3) {
          ForEach(trail.indices, id: \.self) { i in
            let segment = trail[i]
            separator
            component(segment.highlighted, opens: i + 1 < trail.count ? trail[i + 1] : segment)
          }
        }.fixedSize()
        if let file {
          HStack(spacing: 3) {
            if trail.count > 1 {
              Menu {
                ForEach(trail.dropLast(), id: \.highlighted) { segment in
                  Button(segment.highlighted) {
                    target = BreadcrumbTarget(folder: segment.highlighted, highlighted: "")
                  }
                }
              } label: {
                Image(systemName: "ellipsis")
              }
              .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
              .help(L("Parent folders")).accessibilityLabel(L("Parent folders"))
            }
            separator
            component(path, opens: file)
          }
        }
      }
    }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
      .popover(item: $target, arrowEdge: .bottom) { route in
        BreadcrumbBrowser(model: model, route: route, close: { target = nil })
      }
      .onChange(of: path) { _, _ in target = nil }
      .onChange(of: model.breadcrumbFocus) { _, _ in target = file }
  }

  private var separator: some View {
    Image(systemName: "chevron.right").font(.system(size: 9, weight: .medium)).foregroundStyle(.tertiary)
  }

  private func component(_ location: String, opens route: BreadcrumbTarget) -> some View {
    Button {
      target = route
    } label: {
      HStack(spacing: 4) {
        if location == path { Image(systemName: fileSymbol(path)) }
        Text((location as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
      }.padding(.horizontal, 4).frame(height: 23)
        .background(
          Color.primary.opacity(hover == location ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 4)
        )
        .contentShape(Rectangle())
    }.help(location == path ? location + "  ⇧⌘." : location).onHover { hover = $0 ? location : nil }
      .contextMenu {
        Button(L("Reveal in file tree"), systemImage: "scope") { model.revealInTree(location) }
        if location != path {
          Button(L("Find in folder…"), systemImage: "magnifyingglass") {
            model.projectSearch.scope(model, to: location)
          }
        }
        Divider()
        PathCopyMenu(model: model, path: location)
      }
  }
}

struct BreadcrumbBrowser: View {
  @ObservedObject var model: WorkspaceModel
  let close: () -> Void
  @State private var route: BreadcrumbTarget
  @State private var query = ""
  @State private var cursor = 0
  @State private var focus = 1

  init(model: WorkspaceModel, route: BreadcrumbTarget, close: @escaping () -> Void) {
    self.model = model; self.close = close
    _route = State(initialValue: route)
  }

  private var children: [FileNode] {
    let nodes = model.index.children[route.folder] ?? []
    return query.isEmpty ? nodes : nodes.filter { $0.name.localizedCaseInsensitiveContains(query) }
  }

  var body: some View {
    let nodes = children
    VStack(spacing: 8) {
      HStack(spacing: 6) {
        sidebarButton(L("Parent folder"), "arrow.up") {
          browse(WorkspaceModel.parentPath(route.folder), highlight: route.folder)
        }.disabled(route.folder.isEmpty)
        Text(route.folder.isEmpty ? L("Project root") : route.folder)
          .font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle).help(route.folder)
        Spacer(minLength: 0)
        sidebarButton(L("Reveal in file tree"), "scope") {
          close(); model.revealInTree(route.folder)
        }
      }
      FindField(
        value: $query, label: L("Filter files"), focus: focus,
        submit: { _ in if nodes.indices.contains(cursor) { activate(nodes[cursor]) } },
        close: { if query.isEmpty { close() } else { query = "" } },
        move: { delta in if !nodes.isEmpty { cursor = (cursor + delta + nodes.count) % nodes.count } })
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 1) {
            ForEach(nodes.enumerated(), id: \.element.id) { offset, node in
              Button {
                activate(node)
              } label: {
                HStack(spacing: 7) {
                  Image(systemName: node.fileID == nil ? "folder" : fileSymbol(node.name))
                    .foregroundStyle(node.fileID == nil ? Color.accentColor : Color.secondary)
                    .frame(width: 17)
                  Text(node.name).lineLimit(1).truncationMode(.middle)
                  Spacer(minLength: 0)
                  if node.fileID == nil {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                  } else if node.fileID == model.selectedID {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                  }
                }.padding(.horizontal, 7).frame(height: 27)
                  .background(
                    Color.accentColor.opacity(cursor == offset ? 0.17 : 0),
                    in: RoundedRectangle(cornerRadius: 5)
                  )
                  .contentShape(Rectangle())
              }.buttonStyle(.plain).help(node.id)
            }
          }
          if nodes.isEmpty {
            Text(query.isEmpty ? L("No files yet") : L("No matching files")).foregroundStyle(.secondary)
              .padding()
          }
        }
        .onChange(of: route, initial: true) { _, route in
          cursor = nodes.firstIndex { $0.id == route.highlighted } ?? 0
          if nodes.indices.contains(cursor) { proxy.scrollTo(nodes[cursor].id, anchor: .center) }
        }
        .onChange(of: query) { _, _ in
          cursor = 0; if let first = nodes.first { proxy.scrollTo(first.id) }
        }
        .onChange(of: cursor) { _, n in if nodes.indices.contains(n) { proxy.scrollTo(nodes[n].id) } }
      }.frame(height: min(280, max(62, CGFloat(nodes.count) * 28)))
    }.padding(12).frame(width: 320)
      .onChange(of: model.shielded) { _, hidden in if hidden { close() } }
      .onExitCommand(perform: close)
  }

  private func browse(_ path: String, highlight: String = "") {
    query = ""; route = BreadcrumbTarget(folder: path, highlighted: highlight); focus &+= 1
  }

  private func activate(_ node: FileNode) {
    guard model.workspaceVisible, !model.busy else { return }
    if let id = node.fileID {
      close(); model.select(id)
    } else {
      browse(node.id)
    }
  }
}
