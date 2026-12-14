import AppKit
import Combine
import SwiftUI

struct Caret: Equatable {
  var line = 1
  var column = 1
  var selected = 0
}

@MainActor final class EditorTools: ObservableObject {
  weak var view: PrivateTextView?
  var target: EditorLocation?

  func applyTarget(id: UUID) {
    guard let target, let view, target.fileID == id, view.documentID == id, target.page == view.page,
      !view.hasMarkedText(), NSMaxRange(target.range) <= view.string.utf16.count
    else { return }
    self.target = nil
    view.setSelectedRange(target.range)
    view.scrollRangeToVisible(target.range)
    if view.window?.attachedSheet == nil { view.window?.makeFirstResponder(view) }
  }
  struct Position {
    let range: NSRange
    let origin: NSPoint
    let page: Int
  }
  var positions: [UUID: Position] = [:]
  @Published var caret = Caret()
  @Published var showingFind = false
  @Published var replacing = false
  @Published var findFocus = 0
  @Published var query = "" { didSet { refresh(selectFirst: true) } }
  @Published var replacement = ""
  @Published var matchCase = false { didSet { refresh(selectFirst: true) } }
  private var scan: Task<Void, Never>?
  @Published private(set) var searching = false
  @Published private(set) var matches: [NSRange] = []
  @Published private(set) var current: Int?
  @Published private(set) var overflow = false
  @Published var feedback: String?
  @Published var preview = false
  @Published var reading = false
  @Published var page = 0

  func hide(fileID: UUID?) {
    if let fileID, let view { remember(view, id: fileID) }
    target = nil; view = nil; caret = Caret()
    closeFind(focus: false)
  }

  func reset() {
    target = nil; view = nil; positions = [:]; caret = Caret()
    closeFind(focus: false); preview = false; reading = false; page = 0
  }

  func focus() {
    if let view, !preview, view.window?.attachedSheet == nil { view.window?.makeFirstResponder(view) }
  }

  func showFind(replace: Bool = false) {
    guard let view, !view.hasMarkedText() else { return }
    preview = false
    replacing = replace && view.isEditable
    showingFind = true; findFocus &+= 1
    if let selection = view.selectedText(), selection.utf8.count <= 4096,
      !selection.contains(where: \.isNewline)
    {
      query = selection
    } else {
      refresh()
    }
  }

  func closeFind(focus: Bool = true) {
    showingFind = false; replacing = false; query = ""; replacement = ""; feedback = nil
    if focus, let view { view.window?.makeFirstResponder(view) }
  }

  // Never use NSFindPanel, NSPasteboard.find or a search history.
  func refresh(selectFirst: Bool = false) {
    scan?.cancel(); scan = nil
    feedback = nil; searching = false; matches = []; current = nil; overflow = false
    if let view, !view.hasMarkedText() {
      view.layoutManager?.removeTemporaryAttribute(
        .backgroundColor, forCharacterRange: NSRange(location: 0, length: view.string.utf16.count))
    }
    guard showingFind, !query.isEmpty, let view, !view.hasMarkedText() else { return }
    let text = view.string
    if text.utf8.count < 32_768 {
      display(Self.ranges(in: text, query: query, matchCase: matchCase), selectFirst: selectFirst, view: view)
    } else {
      searching = true
      scan = Task { [weak self, weak view, query, matchCase] in
        try? await Task.sleep(for: .milliseconds(85))
        guard !Task.isCancelled else { return }
        let found = await Self.scanDocument(text, query: query, matchCase: matchCase)
        guard !Task.isCancelled, let self, let view, self.view === view else { return }
        self.searching = false; self.scan = nil
        guard !view.hasMarkedText() else { return }
        self.display(found, selectFirst: selectFirst, view: view)
      }
    }
  }

  @concurrent private static func scanDocument(_ text: String, query: String, matchCase: Bool) async
    -> [NSRange]
  {
    ranges(in: text, query: query, matchCase: matchCase)
  }

  nonisolated private static func ranges(in text: String, query: String, matchCase: Bool) -> [NSRange] {
    let source = text as NSString
    var found: [NSRange] = []
    var offset = 0
    let options: NSString.CompareOptions = matchCase ? [.literal] : [.literal, .caseInsensitive]
    while offset < source.length && found.count <= 10_000 && !Task.isCancelled {
      let match = source.range(
        of: query, options: options, range: NSRange(location: offset, length: source.length - offset))
      guard match.location != NSNotFound, match.length > 0 else { break }
      found.append(match); offset = NSMaxRange(match)
    }
    return found
  }

  private func display(_ results: [NSRange], selectFirst: Bool, view: PrivateTextView) {
    var found = results
    overflow = found.count > 10_000
    if overflow { found.removeLast() }
    matches = found
    let color = NSColor.systemYellow.withAlphaComponent(0.32)
    for range in found.prefix(1000) {
      view.layoutManager?.addTemporaryAttribute(.backgroundColor, value: color, forCharacterRange: range)
    }
    current = found.firstIndex(of: view.selectedRange())
    if selectFirst && !found.isEmpty {
      select(found.firstIndex(where: { $0.location >= view.selectedRange().location }) ?? 0)
    }
  }

  func trackSelection(_ range: NSRange) {
    let active = matches.firstIndex(of: range)
    if current != active { current = active }
  }

  func select(_ index: Int) {
    guard let view, !view.hasMarkedText(), matches.indices.contains(index) else { return }
    let range = matches[index]
    view.setSelectedRange(range)
    view.scrollRangeToVisible(range)
    current = index
  }

  func advance(backward: Bool = false) {
    guard !matches.isEmpty, let view else { return }
    let spot = view.selectedRange()
    if backward {
      select(matches.lastIndex(where: { $0.location < spot.location }) ?? matches.count - 1)
    } else {
      select(matches.firstIndex(where: { $0.location >= NSMaxRange(spot) }) ?? 0)
    }
  }

  func replace(all: Bool) {
    guard let view, view.isEditable, !view.hasMarkedText(), !view.isProcessingInput else { return }
    guard !searching, !matches.isEmpty, !(all && overflow) else { return }
    if !all && current == nil { advance(); return }
    let ranges = all ? matches : [view.selectedRange()]
    let original = view.string as NSString
    var byteCount = view.string.utf8.count
    for range in ranges { byteCount -= original.substring(with: range).utf8.count }
    guard replacement.utf8.count <= (view.byteLimit - byteCount) / ranges.count else {
      feedback = L("Replacement exceeds the size limit."); return
    }
    let target: NSRange
    let value: String
    if all {
      target = NSRange(location: 0, length: original.length)
      var output = "", start = 0
      for range in ranges {
        output += original.substring(with: NSRange(location: start, length: range.location - start))
        output += replacement; start = NSMaxRange(range)
      }
      value = output + original.substring(from: start)
    } else {
      target = ranges[0]; value = replacement
    }
    view.replaceAsSingleEdit(value, in: target)
    refresh(selectFirst: !all)
    feedback = String(format: L("Replaced %d"), ranges.count)
  }

  func remember(_ text: PrivateTextView, id: UUID) {
    guard view === text else { return }
    positions[id] = Position(range: text.selectedRange(), origin: text.visibleRect.origin, page: text.page)
    view = nil
  }
}

struct PrivateFindBar: View {
  @ObservedObject var tools: EditorTools
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 7) {
        Button {
          tools.replacing.toggle()
        } label: {
          Image(systemName: tools.replacing ? "chevron.down" : "chevron.right").frame(width: 14)
        }.disabled(tools.view?.isEditable != true).help(L("Replace")).accessibilityLabel(L("Replace"))
        FindField(
          value: $tools.query, label: L("Find in text"), focus: tools.findFocus,
          submit: { tools.advance(backward: $0) }, close: { tools.closeFind() })
        if tools.searching {
          ProgressView().controlSize(.small)
        } else if !tools.query.isEmpty {
          Text(
            tools.overflow
              ? "10,000+"
              : tools.matches.isEmpty
                ? L("No results") : "\(tools.current.map { String($0 + 1) } ?? "–") / \(tools.matches.count)"
          )
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        Toggle("Aa", isOn: $tools.matchCase).toggleStyle(.button).help(L("Match case")).accessibilityLabel(
          L("Match case"))
        Group {
          Button {
            tools.advance(backward: true)
          } label: {
            Image(systemName: "chevron.up")
          }.accessibilityLabel(L("Previous match"))
          Button {
            tools.advance()
          } label: {
            Image(systemName: "chevron.down")
          }.accessibilityLabel(L("Next match"))
        }.disabled(tools.matches.isEmpty)
        Button {
          tools.closeFind()
        } label: {
          Image(systemName: "xmark")
        }.accessibilityLabel(L("Close"))
      }.buttonStyle(.borderless)
      if tools.replacing {
        HStack(spacing: 7) {
          FindField(
            value: $tools.replacement, label: L("Replace with"), focus: 0,
            submit: { _ in tools.replace(all: false) }, close: { tools.closeFind() })
          Button(L("Replace")) { tools.replace(all: false) }.disabled(tools.matches.isEmpty)
          Button(L("Replace all")) { tools.replace(all: true) }.disabled(
            tools.matches.isEmpty || tools.overflow)
        }.padding(.leading, 21)
      }
      if tools.overflow { Text(L("Showing the first 10,000 matches. Narrow your search.")).font(.caption) }
      if let feedback = tools.feedback { Text(feedback).font(.caption).foregroundStyle(.secondary) }
    }.padding(.horizontal, 12).padding(.vertical, 8).controlSize(.small).background(.bar)
  }
}

/// Reuse the restricted native text view for both fields, including explicit copy and IME handling.
struct FindField: View {
  @Binding var value: String
  let label: String
  let focus: Int
  let submit: (Bool) -> Void
  let close: () -> Void
  var move: ((Int) -> Void)?
  @State private var focused = false
  var body: some View {
    ZStack(alignment: .leading) {
      SourceEditor(
        text: value, path: "", showsLineNumbers: false, onChange: { value = $0 },
        onSelection: { _ in },
        field: .init(
          label: label, focus: focus, submit: submit, close: close, move: move, focusChanged: { focused = $0 }
        ))
      if value.isEmpty {
        Text(label).foregroundStyle(.secondary).font(.system(size: 12)).padding(.leading, 7).allowsHitTesting(
          false)
      }
    }.frame(minWidth: 56, maxWidth: .infinity).frame(height: 24)
      .clipShape(RoundedRectangle(cornerRadius: 5))
      .overlay(
        RoundedRectangle(cornerRadius: 5).strokeBorder(
          focused ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: focused ? 1.5 : 1))
  }
}
