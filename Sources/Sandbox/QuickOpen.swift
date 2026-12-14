import ContentTools
import SwiftUI
import VaultCore

struct JumpQuery: Equatable {
  var path = ""
  var line: Int?
  var column: Int?
  var expectsLocation = false
  var valid: Bool { !expectsLocation || (line != nil && column != nil) }

  /// Accept the full-width colon and decimal digits commonly produced by Chinese input methods.
  /// An exact project path takes precedence over interpreting a numeric filename suffix.
  init(_ input: String, lineOnly: Bool = false, exactPath: Bool = false) {
    if !lineOnly && exactPath { path = input; return }
    let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalized = raw.replacingOccurrences(of: "：", with: ":")
    func numeric(_ component: Substring) -> Bool {
      component.trimmingCharacters(in: .whitespaces).allSatisfy { $0.isNumber && $0.wholeNumberValue != nil }
    }
    func positive(_ component: Substring) -> Int? {
      let digits = component.trimmingCharacters(in: .whitespaces)
      guard !digits.isEmpty, digits.count <= 18, numeric(component) else { return nil }
      let value = Int(digits.compactMap(\.wholeNumberValue).map(String.init).joined())
      return value.flatMap { $0 > 0 ? $0 : nil }
    }
    let parts: [Substring]
    if lineOnly || normalized.hasPrefix(":") {
      let suffix = normalized.dropFirst(normalized.hasPrefix(":") ? 1 : 0)
      parts = suffix.split(separator: ":", omittingEmptySubsequences: false)
    } else {
      path = raw
      guard let colon = normalized.lastIndex(of: ":"),
        numeric(normalized[normalized.index(after: colon)...])
      else { return }
      let previous = normalized[..<colon].lastIndex(of: ":")
      var separator = colon
      if let previous, numeric(normalized[normalized.index(after: previous)..<colon]) { separator = previous }
      path = String(raw.prefix(normalized[..<separator].count)).trimmingCharacters(in: .whitespaces)
      parts = normalized[normalized.index(after: separator)...].split(
        separator: ":", omittingEmptySubsequences: false)
    }
    expectsLocation = true
    guard (1...2).contains(parts.count) else { return }
    line = positive(parts[0])
    column = parts.count == 2 ? positive(parts[1]) : 1
  }

  @concurrent static func location(line: Int, column: Int = 1, file: VaultFile, draft: String?) async throws
    -> EditorLocation?
  {
    guard line > 0, column > 0 else { return nil }
    let paged = draft == nil && file.data.count > WorkspaceModel.editorLimit
    let pages = TextPages(data: file.data)
    let count = paged ? pages.count : 1
    var remaining = line, characters = column - 1
    var continuing = false
    for page in 0..<count {
      try Task.checkCancellation()
      let text = draft ?? (paged ? pages.text(page) : String(decoding: file.data, as: UTF8.self))
      var start = 0
      if !continuing {
        let lines = TextLines.Index(text)
        if remaining > lines.starts.count {
          remaining -= lines.starts.count - 1
          continue
        }
        start = lines.starts[remaining - 1]
      }
      var offset = start
      if characters > 0 {
        let rest = text[String.Index(utf16Offset: start, in: text)...]
        let segment = rest.prefix { !$0.isNewline }
        if let index = segment.index(segment.startIndex, offsetBy: characters, limitedBy: segment.endIndex) {
          offset = index.utf16Offset(in: text)
        } else {
          guard segment.endIndex == text.endIndex else { return nil }
          characters -= segment.count
          continuing = true
          continue
        }
      }
      if offset == text.utf16.count && page + 1 < count {
        return EditorLocation(fileID: file.id, page: page + 1, range: NSRange(location: 0, length: 0))
      }
      return EditorLocation(fileID: file.id, page: page, range: NSRange(location: offset, length: 0))
    }
    return nil
  }
}

struct QuickOpen: View {
  let mode: WorkspaceModel.Jump
  @ObservedObject var model: WorkspaceModel
  @State private var input = ""
  @State private var choices: [QuickFile] = []
  @State private var cursor = 0
  @State private var failure: String?
  @State private var loading = false
  @State private var lookup: Task<Void, Never>?
  @State private var resolved: JumpQuery?
  @State private var submitWhenReady: JumpQuery?
  private var query: JumpQuery {
    JumpQuery(input, lineOnly: mode == .line, exactPath: model.index.filePaths.contains(input))
  }
  private var isLine: Bool { query.path.isEmpty && query.expectsLocation }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Image(systemName: isLine ? "number" : "doc.text.magnifyingglass").foregroundStyle(.secondary)
        FindField(
          value: $input,
          label: mode == .line ? L("Line or line:column") : L("File name, file:line:column or :line"),
          focus: 1, submit: { _ in activate() }, close: { model.jump = nil },
          move: { delta in
            if !choices.isEmpty { cursor = (cursor + delta + choices.count) % choices.count }
          })
        sidebarButton(L("Close"), "xmark") { model.jump = nil }
      }.padding(12)
      Divider()
      if isLine {
        if let file = model.file {
          HStack {
            Image(systemName: fileSymbol(file.path))
            Text(file.path).lineLimit(1).truncationMode(.middle)
            Spacer()
            if model.textIsEditable, let view = model.editor.view {
              Text(String(format: L("Lines 1–%d"), view.lines.starts.count)).monospacedDigit()
            }
          }.font(.callout).foregroundStyle(.secondary).padding(14)
        } else {
          Text(L("Choose a text file.")).padding(14)
        }
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(spacing: 1) {
              ForEach(Array(choices.enumerated()), id: \.element.id) { offset, file in
                option(file, index: offset)
              }
            }.padding(6)
            if choices.isEmpty && !loading {
              Text(L("No matching files")).foregroundStyle(.secondary).padding(18)
            }
          }
          .onChange(of: cursor) { _, value in
            if choices.indices.contains(value) { proxy.scrollTo(choices[value].id) }
          }
          .onChange(of: resolved) { _, _ in
            if let first = choices.first { proxy.scrollTo(first.id) }
          }
        }.frame(height: min(306, max(66, CGFloat(choices.count) * 33 + 12)))
      }
      if let failure {
        Label(failure, systemImage: "exclamationmark.circle").foregroundStyle(.red).padding(.horizontal, 14)
          .padding(.bottom, 8)
      }
      Divider()
      HStack {
        Text(isLine ? L("Go to line") : L("Quick Open")).fontWeight(.medium)
        Spacer()
        if !isLine { Text(L("↑↓ Navigate")) }
        if !isLine && query.expectsLocation, let line = query.line {
          Text(String(format: L("Ln %d, Col %d"), line, query.column ?? 1)).monospacedDigit()
        }
        Text(isLine ? L("↵ Go") : L("↵ Open"))
        Text(L("Esc Close"))
      }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14).frame(height: 31)
    }.frame(width: 540).background(Color(nsColor: .windowBackgroundColor))
      .onChange(of: input) { _, _ in
        lookup?.cancel(); failure = nil
      }
      .onDisappear { lookup?.cancel() }
      .task(id: query) {
        let request = query
        if let resolved, resolved.path == request.path, !isLine, !choices.isEmpty {
          self.resolved = request
          if submitWhenReady == request { activate() }
          submitWhenReady = nil
          return
        }
        resolved = nil; loading = true; cursor = 0
        if isLine {
          choices = []
        } else {
          let recent =
            [model.selectedID].compactMap { $0 } + model.openIDs.reversed().filter { $0 != model.selectedID }
          guard
            let results = try? await QuickFile.ranked(
              model.index.quickFiles, query: request.path, recent: recent),
            !Task.isCancelled, model.workspaceVisible, request == query
          else { return }
          choices = results
        }
        resolved = request; loading = false
        if submitWhenReady == request { activate() }
        submitWhenReady = nil
      }
  }

  private func option(_ file: QuickFile, index: Int) -> some View {
    let parent = WorkspaceModel.parentPath(file.path)
    return Button {
      cursor = index; activate()
    } label: {
      HStack(spacing: 9) {
        Image(systemName: fileSymbol(file.path)).foregroundStyle(Color.accentColor).frame(width: 18)
        Text(file.name).fontWeight(.medium).layoutPriority(1)
        if !parent.isEmpty { Text(parent).foregroundStyle(.secondary).font(.callout) }
        Spacer()
        if model.openIDs.contains(file.id) {
          Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(.secondary)
        }
      }.lineLimit(1).truncationMode(.middle).padding(.horizontal, 9).frame(height: 32)
        .background(
          Color.accentColor.opacity(cursor == index ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).help(file.path).disabled(loading)
  }

  private func activate() {
    guard resolved == query else { submitWhenReady = query; return }
    guard query.valid else { failure = L("Enter a positive line number and optional column."); return }
    let id = isLine ? model.selectedID : (choices.indices.contains(cursor) ? choices[cursor].id : nil)
    guard let id, let file = model.index.byID[id] else { return }
    if let line = query.line {
      guard model.index.textIDs.contains(id) else { failure = L("Choose a text file."); return }
      lookup?.cancel()
      let request = query
      lookup = Task {
        let draft = model.selectedID == id && model.dirty ? model.text : nil
        let location = try? await JumpQuery.location(
          line: line, column: request.column ?? 1, file: file, draft: draft)
        guard !Task.isCancelled, model.jump == mode, model.workspaceVisible, query == request else { return }
        guard let location else { failure = L("This line or column is outside the file."); return }
        model.jump = nil; model.navigate(to: location)
      }
    } else {
      model.jump = nil
      model.select(id)
    }
  }
}
