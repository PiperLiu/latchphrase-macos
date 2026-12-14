import SwiftUI

struct ProjectSearchPane: View {
  @ObservedObject var model: WorkspaceModel
  @ObservedObject var search: ProjectSearch
  @State private var collapsed: Set<UUID> = []
  @State private var cursor = 0
  private var hits: [SearchResult.Hit] {
    search.result.groups.filter { !collapsed.contains($0.id) }.flatMap(\.hits)
  }
  private func move(_ delta: Int) {
    let list = hits
    guard !list.isEmpty else { return }
    let index = list.firstIndex { $0.id == cursor } ?? (delta > 0 ? -1 : 0)
    cursor = list[(index + delta + list.count) % list.count].id
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 4) {
        FindField(
          value: Binding(get: { search.query }, set: { search.update(model, query: $0) }),
          label: L("Search in files"), focus: model.sidebarFocus,
          submit: { backward in
            if backward { move(-1) }
            if let hit = hits.first(where: { $0.id == cursor }) ?? hits.first {
              cursor = hit.id; model.navigate(to: hit.location)
            }
          },
          close: {
            if search.query.isEmpty { model.showSidebar(.files) } else { search.update(model, query: "") }
          }, move: move)
        Toggle("Aa", isOn: Binding(get: { search.matchCase }, set: { search.update(model, matchCase: $0) }))
          .toggleStyle(.button).controlSize(.small).help(L("Match case")).accessibilityLabel(L("Match case"))
        if !search.query.isEmpty {
          sidebarButton(L("Clear filter"), "xmark.circle.fill") { search.update(model, query: "") }
        }
      }.padding(.horizontal, 9).frame(height: 38)
      if let folder = search.folder {
        HStack(spacing: 6) {
          Image(systemName: "folder")
          Text(folder).lineLimit(1).truncationMode(.middle).help(folder)
          Spacer(minLength: 0)
          sidebarButton(L("Search entire project"), "xmark.circle.fill") { search.scope(model, to: nil) }
        }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 11).padding(.bottom, 5)
      }
      Divider()
      if search.query.isEmpty || search.searching || search.result.groups.isEmpty {
        HStack(spacing: 7) {
          if search.searching { ProgressView().controlSize(.small) }
          Text(
            search.searching
              ? L("Searching…")
              : search.query.isEmpty
                ? (search.folder == nil
                  ? L("Search all text in this project.") : L("Search this folder and its subfolders."))
                : L("No results")
          )
          .font(.callout).foregroundStyle(.secondary)
        }.padding(16)
        Spacer()
      } else {
        HStack {
          Text(String(format: L("%d matches in %d files"), search.result.count, search.result.groups.count))
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          Spacer()
          sidebarButton(
            collapsed.isEmpty ? L("Collapse all") : L("Expand all"),
            collapsed.isEmpty ? "rectangle.compress.vertical" : "rectangle.expand.vertical"
          ) {
            collapsed = collapsed.isEmpty ? Set(search.result.groups.map(\.id)) : []
          }
        }.padding(.horizontal, 10).frame(height: 31)
        if search.result.truncated {
          Text(L("Showing the first 500 matches. Narrow your search."))
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.bottom, 5)
        }
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(spacing: 1) {
              ForEach(search.result.groups) { group in
                section(group)
                if !collapsed.contains(group.id) {
                  ForEach(group.hits) { hit in resultRow(hit).id(hit.id) }
                }
              }
            }.padding(.horizontal, 5).padding(.bottom, 8)
          }
          .onChange(of: cursor) { _, next in proxy.scrollTo(next) }
          .onChange(of: search.result.count) { _, _ in proxy.scrollTo(0) }
        }
      }
    }
    .onChange(of: search.searching) { _, _ in
      cursor = 0; collapsed = []
    }
  }

  private func section(_ group: SearchResult.Group) -> some View {
    let folded = collapsed.contains(group.id)
    let parent = WorkspaceModel.parentPath(group.path)
    return Button {
      if folded { collapsed.remove(group.id) } else { collapsed.insert(group.id) }
    } label: {
      HStack(spacing: 5) {
        Image(systemName: folded ? "chevron.right" : "chevron.down").font(
          .system(size: 10, weight: .semibold)
        )
        .frame(width: 12).foregroundStyle(.secondary)
        Image(systemName: fileSymbol(group.path)).foregroundStyle(Color.accentColor)
        Text((group.path as NSString).lastPathComponent).font(.system(size: 12, weight: .medium))
          .layoutPriority(1)
        if !parent.isEmpty { Text(parent).font(.caption).foregroundStyle(.secondary) }
        Spacer(minLength: 0)
        Text("\(group.hits.count)").font(.caption.monospacedDigit()).padding(.horizontal, 5)
          .background(.quaternary, in: Capsule())
      }.lineLimit(1).truncationMode(.middle).padding(.horizontal, 6).frame(height: 28).contentShape(
        Rectangle())
    }.buttonStyle(.plain).help(group.path)
  }

  private func resultRow(_ hit: SearchResult.Hit) -> some View {
    Button {
      cursor = hit.id; model.navigate(to: hit.location)
    } label: {
      HStack(spacing: 6) {
        Text("\(hit.line)").foregroundStyle(.secondary).font(.caption.monospacedDigit()).frame(
          minWidth: 26, alignment: .trailing)
        Text("\(hit.before)\(Text(hit.match).bold().foregroundStyle(Color.accentColor))\(hit.after)")
          .font(.system(size: 12, design: .monospaced)).lineLimit(1)
        Spacer(minLength: 0)
      }.padding(.horizontal, 6).frame(height: 25)
        .background(
          Color.accentColor.opacity(cursor == hit.id ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 5)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).help(hit.before + hit.match + hit.after)
  }
}
