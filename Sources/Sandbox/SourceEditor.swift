import AppKit
import SwiftUI

struct SourceEditor: NSViewRepresentable {
  var text: String
  var path: String
  var readOnly = false
  var showsLineNumbers = true
  var onChange: (String) -> Void
  var onSelection: ([ClosedRange<Int>]) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSScrollView { makeScrollView(coordinator: context.coordinator) }
  func makeScrollView(coordinator: Coordinator) -> NSScrollView {
    let scroll = NSScrollView()
    let view = PrivateTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
    view.isRichText = false
    view.writingToolsBehavior = .none
    view.usesFindPanel = false
    view.usesFindBar = false
    view.isIncrementalSearchingEnabled = false
    view.isAutomaticSpellingCorrectionEnabled = false
    view.isContinuousSpellCheckingEnabled = false
    view.isGrammarCheckingEnabled = false
    view.isAutomaticTextCompletionEnabled = false
    view.isAutomaticQuoteSubstitutionEnabled = false
    view.isAutomaticDashSubstitutionEnabled = false
    view.isAutomaticTextReplacementEnabled = false
    view.isAutomaticLinkDetectionEnabled = false
    view.isAutomaticDataDetectionEnabled = false
    view.smartInsertDeleteEnabled = false
    view.allowsUndo = !readOnly
    view.isEditable = !readOnly
    view.layoutManager?.allowsNonContiguousLayout = true
    view.isVerticallyResizable = true
    view.isHorizontallyResizable = false
    view.autoresizingMask = [.width]
    view.textContainer?.widthTracksTextView = true
    view.textContainerInset = NSSize(width: 20, height: 18)
    view.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    view.backgroundColor = .textBackgroundColor
    view.textColor = .textColor
    view.delegate = coordinator
    view.onInputTransactionEnded = { [weak coordinator] view in coordinator?.inputDidFinish(view) }
    view.string = text
    view.setAccessibilityLabel(readOnly ? L("Prompt preview") : L("Source editor"))
    scroll.documentView = view
    scroll.hasVerticalScroller = true
    if showsLineNumbers {
      scroll.verticalRulerView = LineNumberRuler(textView: view, scrollView: scroll)
      scroll.hasVerticalRuler = true
      scroll.rulersVisible = true
    }
    scroll.autohidesScrollers = true
    coordinator.highlight(view)
    return scroll
  }
  static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
    if let view = scroll.documentView as? PrivateTextView {
      view.delegate = nil
      view.onInputTransactionEnded = nil
      view.inputContext?.discardMarkedText()
      view.unmarkText()
      view.undoManager?.removeAllActions()
      view.string = ""
      view.textStorage?.setAttributedString(NSAttributedString(string: ""))
    }
    scroll.documentView = nil
    scroll.verticalRulerView?.clientView = nil
    scroll.verticalRulerView = nil
    coordinator.clear()
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    context.coordinator.update(self, in: scroll)
  }
  @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: SourceEditor
    var highlighting = false
    private(set) var lastPublishedText: String
    init(_ parent: SourceEditor) { self.parent = parent; lastPublishedText = parent.text }
    func clear() {
      parent = SourceEditor(text: "", path: "", onChange: { _ in }, onSelection: { _ in })
      lastPublishedText = ""
    }
    func update(_ source: SourceEditor, in scroll: NSScrollView) {
      let changedLanguage = parent.path != source.path
      parent = source
      guard let view = scroll.documentView as? PrivateTextView else { return }
      // SwiftUI can refresh for selection, status, or toolbar changes while the model still
      // contains committed text. AppKit owns the in-progress composition and its selection.
      guard !view.hasMarkedText(), !view.isProcessingInput else { return }
      view.isEditable = !source.readOnly
      if view.string != source.text {
        view.undoManager?.removeAllActions()
        view.string = source.text
        lastPublishedText = source.text
        highlight(view)
      } else if changedLanguage {
        highlight(view)
      }
    }
    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? PrivateTextView else { return }
      inputDidFinish(view)
    }
    func inputDidFinish(_ view: PrivateTextView) {
      guard !highlighting, !view.isProcessingInput else { return }
      view.enclosingScrollView?.verticalRulerView?.needsDisplay = true
      guard !view.hasMarkedText() else { parent.onSelection([]); return }
      if view.string != lastPublishedText {
        lastPublishedText = view.string
        parent.onChange(view.string)
      }
      highlight(view)
      updateSelection(view)
    }
    func textViewDidChangeSelection(_ notification: Notification) {
      guard !highlighting, let view = notification.object as? PrivateTextView,
        !view.isProcessingInput, !view.hasMarkedText()
      else { return }
      updateSelection(view)
    }
    private func updateSelection(_ view: NSTextView) {
      let source = view.string as NSString
      let ranges = view.selectedRanges.compactMap { value -> ClosedRange<Int>? in
        let range = value.rangeValue
        guard range.length > 0, NSMaxRange(range) <= source.length else { return nil }
        let first = source.substring(to: range.location).components(separatedBy: "\n").count
        let end = max(range.location, NSMaxRange(range) - 1)
        let last = source.substring(to: end).components(separatedBy: "\n").count
        return first...max(first, last)
      }
      parent.onSelection(ranges)
    }
    func highlight(_ view: NSTextView) {
      guard !view.hasMarkedText(), (view as? PrivateTextView)?.isProcessingInput != true,
        let storage = view.textStorage, let layout = view.layoutManager
      else { return }
      highlighting = true
      defer { highlighting = false }
      let whole = NSRange(location: 0, length: storage.length)
      // Syntax is presentation only. Never replace text-storage attributes that belong to
      // the input method (marked clauses, underline, selection) or register undo edits.
      layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: whole)
      if !parent.readOnly && storage.length < 500_000 {
        let ext = (parent.path as NSString).pathExtension.lowercased()
        let isMarkdown = ["md", "markdown"].contains(ext)
        let patterns: [(String, NSColor)] =
          isMarkdown
          ? [
            ("(?m)^#{1,6} .+$", .systemBlue), ("`[^`]+`", .systemPink), ("\\*\\*[^*]+\\*\\*", .systemPurple),
          ]
          : [
            (
              "\\b(func|let|var|class|struct|enum|protocol|import|return|if|else|for|while|switch|case|guard|throw|throws|try|async|await|public|private|static|final|def|from|as|in|with|lambda|pass|None|True|False|const|function|export|default|new|null|true|false|fn|impl|use|pub|mut|match|int|void|double|float|char|include)\\b",
              .systemPurple
            ),
            ("\\b[0-9]+(?:\\.[0-9]+)?\\b", .systemOrange),
            ("\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'", .systemRed),
            ("(?m)(//.*$|#.*$)", .secondaryLabelColor),
          ]
        for (pattern, color) in patterns {
          if let regex = try? NSRegularExpression(pattern: pattern) {
            for match in regex.matches(in: view.string, range: whole) {
              layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: match.range)
            }
          }
        }
      }
    }
  }
}

final class PrivateTextView: NSTextView {
  private var inputDepth = 0
  var isProcessingInput: Bool { inputDepth > 0 }
  var onInputTransactionEnded: ((PrivateTextView) -> Void)?

  // AppKit can notify delegates before a nested insert/unmark operation has finished.
  // Publish only after the outermost native operation, preserving the native IME lifecycle.
  private func endInputTransaction() {
    inputDepth -= 1
    if inputDepth == 0 { onInputTransactionEnded?(self) }
  }
  override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    inputDepth += 1
    defer { endInputTransaction() }
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
  }
  override func insertText(_ string: Any, replacementRange: NSRange) {
    inputDepth += 1
    defer { endInputTransaction() }
    super.insertText(string, replacementRange: replacementRange)
  }
  override func unmarkText() {
    inputDepth += 1
    defer { endInputTransaction() }
    super.unmarkText()
  }
  // Cocoa's shared Find pasteboard and service/print/speech actions bypass our explicit copy policy.
  override func performFindPanelAction(_ sender: Any?) {}
  override func startSpeaking(_ sender: Any?) {}
  override func printView(_ sender: Any?) {}
  override func validRequestor(
    forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?
  ) -> Any? { nil }
  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = NSMenu()
    for (title, action) in [
      (L("Cut"), #selector(cut(_:))), (L("Copy"), #selector(copy(_:))), (L("Paste"), #selector(paste(_:))),
      (L("Select all"), #selector(selectAll(_:))),
    ] {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
      item.target = self; menu.addItem(item)
    }
    return menu
  }

  override func paste(_ sender: Any?) { insertPlainText(from: .general) }

  @discardableResult
  func insertPlainText(from pasteboard: NSPasteboard) -> Bool {
    guard isEditable, let value = pasteboard.string(forType: .string) else { return false }
    insertText(value, replacementRange: selectedRange())
    return true
  }
  override func pasteAsPlainText(_ sender: Any?) { paste(sender) }

  override func copy(_ sender: Any?) { _ = copySelection() }
  private func copySelection() -> Bool {
    let source = string as NSString
    let selection = selectedRanges.map { source.substring(with: $0.rangeValue) }.joined(separator: "\n")
    return SecureClipboard.copy(selection)
  }
  override func cut(_ sender: Any?) { if isEditable && copySelection() { delete(sender) } }
  override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
    guard type == .string else { return false }
    return insertPlainText(from: pboard)
  }
  override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
    false
  }
}

@MainActor final class LineNumberRuler: NSRulerView {
  weak var editor: NSTextView?
  init(textView: NSTextView, scrollView: NSScrollView) {
    editor = textView
    super.init(scrollView: scrollView, orientation: .verticalRuler)
    clientView = textView
    ruleThickness = 46
  }
  required init(coder: NSCoder) { fatalError("LineNumberRuler is created programmatically") }
  override func drawHashMarksAndLabels(in rect: NSRect) {
    guard let editor, let layout = editor.layoutManager, let container = editor.textContainer else { return }
    NSColor.textBackgroundColor.setFill()
    bounds.fill()
    let string = editor.string as NSString
    let visible = editor.visibleRect
    let glyphs = layout.glyphRange(
      forBoundingRect: visible.offsetBy(dx: -editor.textContainerOrigin.x, dy: -editor.textContainerOrigin.y),
      in: container)
    let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    var index = min(characters.location, string.length)
    var line = string.substring(to: index).components(separatedBy: "\n").count
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
      .foregroundColor: NSColor.tertiaryLabelColor,
    ]
    while index < min(string.length, NSMaxRange(characters) + 1) {
      let lineRange = string.lineRange(for: NSRange(location: index, length: 0))
      let glyph = layout.glyphIndexForCharacter(at: lineRange.location)
      let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
      let point = convert(NSPoint(x: 0, y: fragment.minY + editor.textContainerOrigin.y), from: editor)
      let label = "\(line)" as NSString
      label.draw(
        at: NSPoint(x: ruleThickness - label.size(withAttributes: attributes).width - 10, y: point.y + 2),
        withAttributes: attributes)
      index = NSMaxRange(lineRange); line += 1
    }
    if string.length == 0 { ("1" as NSString).draw(at: NSPoint(x: 28, y: 20), withAttributes: attributes) }
  }
}
