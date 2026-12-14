import ContentTools
import SwiftUI
import VaultCore

struct DocumentTabs: View {
  @ObservedObject var model: WorkspaceModel
  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 0) {
          ForEach(model.openIDs, id: \.self) { id in
            if let file = model.index.byID[id] {
              tab(file, active: id == model.selectedID).id(id)
              Divider().frame(height: 18)
            }
          }
        }
      }
      .onChange(of: model.selectedID, initial: true) { _, id in
        if let id { proxy.scrollTo(id) }
      }
    }.frame(height: 36).background(Color(nsColor: .windowBackgroundColor))
  }

  private func tab(_ file: VaultFile, active: Bool) -> some View {
    let title = (file.path as NSString).lastPathComponent
    return HStack(spacing: 4) {
      Button {
        model.select(file.id)
      } label: {
        HStack(spacing: 7) {
          Image(systemName: fileSymbol(file.path)).foregroundStyle(active ? Color.accentColor : .secondary)
          Text(title).lineLimit(1).truncationMode(.middle).frame(maxWidth: 155)
          if active && model.dirty { Circle().fill(.orange).frame(width: 6, height: 6) }
        }.font(.system(size: 12, weight: active ? .semibold : .regular))
          .padding(.leading, 13).frame(height: 36).contentShape(Rectangle())
      }.help(file.path).accessibilityAddTraits(active ? .isSelected : [])
      Button {
        model.closeTab(file.id)
      } label: {
        Image(systemName: "xmark").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
          .frame(width: 22, height: 24).contentShape(Rectangle())
      }.help(L("Close tab")).accessibilityLabel(L("Close tab") + " " + title)
    }.padding(.trailing, 4).buttonStyle(.plain)
      .background(active ? Color(nsColor: .textBackgroundColor) : Color.clear)
      .overlay(alignment: .top) { if active { Rectangle().fill(Color.accentColor).frame(height: 2) } }
      .contextMenu {
        Button(L("Reveal in file tree"), systemImage: "scope") { model.revealInTree(file.path) }
        PathCopyMenu(model: model, path: file.path)
        Divider()
        Button(L("Close tab")) { model.closeTab(file.id) }
        Button(L("Close other tabs")) {
          model.select(file.id)
          if model.selectedID == file.id {
            for id in model.openIDs where id != file.id { model.closeTab(id) }
          }
        }.disabled(model.openIDs.count < 2)
      }
  }
}

struct DocumentPane: View {
  @ObservedObject var model: WorkspaceModel
  @ObservedObject var tools: EditorTools
  let file: VaultFile
  @AppStorage("editorFontSize") var fontSize = 14
  @AppStorage("editorWrap") var wraps = true
  @AppStorage("editorNumbers") var numbers = true
  @State private var narrow = false
  private var ext: String { (file.path as NSString).pathExtension.lowercased() }
  private var markdown: Bool { ["md", "markdown"].contains(ext) && model.textIsEditable }
  private var isPreview: Bool { markdown && tools.preview }
  private var large: Bool { file.data.count > WorkspaceModel.editorLimit }
  private var showsText: Bool { model.isTextFile(file) }
  private var isImage: Bool { ["png", "jpg", "jpeg", "heic", "gif", "tiff", "webp", "bmp"].contains(ext) }
  private var isAudio: Bool { ["mp3", "m4a", "wav", "aiff", "aac", "caf"].contains(ext) }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: narrow ? 7 : 12) {
        BreadcrumbBar(path: file.path, model: model)
        Spacer(minLength: 0)
        if markdown && narrow {
          tool(
            isPreview ? L("Source") : L("Preview"),
            isPreview ? "chevron.left.forwardslash.chevron.right" : "eye"
          ) { tools.preview.toggle() }
        } else if markdown {
          Picker(L("View"), selection: $tools.preview) {
            Text(L("Source")).tag(false); Text(L("Preview")).tag(true)
          }.pickerStyle(.segmented).labelsHidden().frame(width: 124)
        }
        if showsText {
          if !isPreview {
            if model.inspector && !large {
              tool(L("Add lines"), "text.badge.plus") { model.addSelection() }
                .disabled(model.selectedRanges.isEmpty)
            }
            tool(L("Encrypt selection…"), "lock.doc") { tools.view?.encryptSelection() }
              .disabled(model.selectedRanges.isEmpty)
            tool(large ? L("Find on page") : L("Find in text"), "magnifyingglass") { tools.showFind() }
          }
          displayOptions
        }
      }.controlSize(.small).buttonStyle(.plain).padding(.horizontal, 14).frame(height: 38)
      Divider()
      if tools.showingFind && showsText && !isPreview {
        PrivateFindBar(tools: tools)
        Divider()
      }
      if showsText {
        if large {
          LargeTextReader(data: file.data, page: $tools.page) { pageText in
            source(pageText, readOnly: true).id(tools.page)
          }
        } else {
          ZStack {
            source(model.text, readOnly: tools.reading || isPreview)
              .opacity(isPreview ? 0 : 1).allowsHitTesting(!isPreview).accessibilityHidden(isPreview)
            if isPreview { MarkdownPreview(source: model.text, fontSize: CGFloat(fontSize)) }
          }
        }
      } else if isImage {
        ImagePreview(data: file.data)
      } else if isAudio {
        AudioPreview(data: file.data, name: (file.path as NSString).lastPathComponent)
      } else {
        ContentUnavailableView(
          L("Stored securely"), systemImage: "doc.zipper",
          description: Text(
            L(
              "This file is included in encrypted exports. A preview is not available for this format or size."
            )))
      }
    }
    .onGeometryChange(for: Bool.self) {
      $0.size.width < 510
    } action: {
      narrow = $0
    }
    .onExitCommand { if tools.showingFind { tools.closeFind() } }
    .onChange(of: tools.preview) { _, preview in
      if preview {
        tools.closeFind(focus: false)
        tools.view?.window?.makeFirstResponder(nil)
        model.selectedRanges = []
      } else {
        if !tools.showingFind { tools.view?.window?.makeFirstResponder(tools.view) }
        if let view = tools.view, let coordinator = view.delegate as? SourceEditor.Coordinator {
          coordinator.publishSelection(view)
        }
      }
    }
    .onChange(of: tools.reading) { _, reading in
      if reading { tools.replacing = false }
    }
    .onChange(of: tools.page) { _, _ in model.selectedRanges = [] }
  }

  private func tool(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).frame(width: 20, height: 26).contentShape(Rectangle())
    }.help(title).accessibilityLabel(title)
  }

  private var displayOptions: some View {
    Menu {
      if !large {
        Toggle(L("Read only"), isOn: $tools.reading)
        Divider()
      }
      Button(L("Larger text"), systemImage: "plus.magnifyingglass") { fontSize += 1 }.disabled(fontSize >= 28)
      Button(L("Smaller text"), systemImage: "minus.magnifyingglass") { fontSize -= 1 }.disabled(
        fontSize <= 11)
      Button(L("Actual size")) { fontSize = 14 }
      Divider()
      Toggle(L("Wrap lines"), isOn: $wraps)
      Toggle(L("Line numbers"), isOn: $numbers).disabled(large)
    } label: {
      Image(systemName: "textformat.size").frame(width: 22, height: 26)
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      .help(L("Text display")).accessibilityLabel(L("Text display"))
  }

  private func source(_ text: String, readOnly: Bool) -> some View {
    SourceEditor(
      text: text, path: file.path,
      readOnly: readOnly || model.busy || model.promptReview != nil || model.copyDraft != nil,
      showsLineNumbers: numbers && !large,
      onChange: { if model.selectedID == file.id && !readOnly { model.edited($0) } },
      onSelection: { ranges in
        if model.selectedID == file.id && !isPreview && model.selectedRanges != ranges {
          model.selectedRanges = ranges
        }
      }, tools: tools, fileID: file.id, workspace: model, fontSize: fontSize, wraps: wraps,
      byteLimit: model.availableTextBytes,
      onEncrypt: { value in model.prepareCopy(value, from: file.id) },
      onLimit: {
        model.error = L("This edit exceeds the 2 MB text or 128 MiB project limit. Try a smaller edit.")
      },
      onCopy: { success in if !success { model.error = L("The clipboard could not be updated.") } })
  }
}

struct TextPages {
  let data: Data
  static let stride = 64 * 1024
  var count: Int { max(1, (data.count + Self.stride - 1) / Self.stride) }
  func text(_ page: Int) -> String {
    func boundary(_ n: Int) -> Int {
      var i = min(n * Self.stride, data.count)
      while i < data.count && data[data.startIndex + i] & 0xc0 == 0x80 { i += 1 }
      if i > 0, i < data.count, data[data.startIndex + i - 1] == 13, data[data.startIndex + i] == 10 {
        i += 1
      }
      return data.startIndex + i
    }
    let n = min(max(0, page), count - 1)
    return String(decoding: data[boundary(n)..<boundary(n + 1)], as: UTF8.self)
  }
}

private struct LargeTextReader<Content: View>: View {
  let data: Data
  @Binding var page: Int
  @ViewBuilder let content: (String) -> Content
  var body: some View {
    let pages = TextPages(data: data)
    VStack(spacing: 0) {
      HStack {
        Label(L("Read only · over 2 MB"), systemImage: "book")
        Spacer()
        Button {
          page -= 1
        } label: {
          Image(systemName: "chevron.left")
        }
        .disabled(page == 0).accessibilityLabel(L("Previous page"))
        Text(String(format: L("Page %d of %d"), page + 1, pages.count)).monospacedDigit()
        Button {
          page += 1
        } label: {
          Image(systemName: "chevron.right")
        }
        .disabled(page + 1 >= pages.count).accessibilityLabel(L("Next page"))
      }.font(.caption).controlSize(.small).padding(8).background(.bar)
      content(pages.text(page))
    }
  }
}

struct CaretStatus: View {
  @ObservedObject var tools: EditorTools
  var body: some View {
    HStack(spacing: 10) {
      Text("UTF-8")
      if tools.reading || tools.preview { Label(L("Read only"), systemImage: "book") }
      if !tools.preview {
        Text(String(format: L("Ln %d, Col %d"), tools.caret.line, tools.caret.column))
          .monospacedDigit()
      }
    }.foregroundStyle(.secondary).lineLimit(1)
  }
}
