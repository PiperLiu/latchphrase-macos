import AppKit
import ContentTools
import SwiftUI

struct SourceEditor: NSViewRepresentable {
  var text: String
  var path: String
  var readOnly = false
  var showsLineNumbers = true
  var onChange: (String) -> Void
  var onSelection: ([ClosedRange<Int>]) -> Void

  struct Field {
    let label: String
    let focus: Int
    let submit: (Bool) -> Void
    let close: () -> Void
    var move: ((Int) -> Void)?
    var focusChanged: ((Bool) -> Void)?
  }
  var field: Field?
  var tools: EditorTools?
  var fileID: UUID?
  var workspace: WorkspaceModel?
  var fontSize = 14
  var wraps = true
  var byteLimit = 2_000_000
  var onEncrypt: ((String) -> Void)?
  var onLimit: (() -> Void)?
  var onCopy: ((Bool) -> Void)?

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSScrollView {
    makeScrollView(coordinator: context.coordinator, buffers: context.environment.protectedBuffers)
  }
  func makeScrollView(coordinator: Coordinator, buffers: ProtectedBuffers? = nil) -> NSScrollView {
    let scroll = EditorScrollView()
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
    scroll.clipsToBounds = true
    view.isVerticallyResizable = true
    view.minSize = NSSize(width: 0, height: field == nil ? 100 : 22)
    view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    view.textContainerInset = field == nil ? NSSize(width: 14, height: 18) : NSSize(width: 2, height: 4)
    view.font =
      field == nil
      ? NSFont.monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
      : NSFont.systemFont(ofSize: 12)
    if field == nil {
      let style = NSMutableParagraphStyle()
      style.lineSpacing = 4
      view.defaultParagraphStyle = style
      view.typingAttributes[.paragraphStyle] = style
    }
    view.backgroundColor = .textBackgroundColor
    view.textColor = .textColor
    view.onInputTransactionEnded = { [weak coordinator] view in coordinator?.inputDidFinish(view) }
    view.string = text
    view.setSelectedRange(NSRange(location: 0, length: 0))
    view.lines = TextLines.Index(text)
    view.page = tools?.page ?? 0
    view.delegate = coordinator
    view.textStorage?.delegate = coordinator
    view.setAccessibilityLabel(field?.label ?? (readOnly ? L("Prompt preview") : L("Source editor")))
    scroll.documentView = view
    scroll.hasVerticalScroller = field == nil
    scroll.autohidesScrollers = true
    (workspace?.protectedBuffers ?? buffers)?.register(view)
    coordinator.configure(view, scroll: scroll, initial: true)
    coordinator.highlight(view)
    return scroll
  }
  static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
    if let view = scroll.documentView as? PrivateTextView {
      if let id = coordinator.parent.fileID { coordinator.parent.tools?.remember(view, id: id) }
      view.discardSensitiveContent()
    }
    scroll.documentView = nil
    scroll.verticalRulerView?.clientView = nil
    scroll.verticalRulerView = nil
    coordinator.clear()
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    context.coordinator.update(self, in: scroll)
  }
  @MainActor final class Coordinator: NSObject, NSTextViewDelegate, @MainActor NSTextStorageDelegate {
    private var edit: (range: NSRange, delta: Int)?
    private var editCount = 0
    func textStorage(
      _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
      range editedRange: NSRange, changeInLength delta: Int
    ) {
      guard editedMask.contains(.editedCharacters), !highlighting else { return }
      editCount += 1
      edit = (editedRange, delta)
    }
    private func resetEdits() { edit = nil; editCount = 0 }

    var parent: SourceEditor
    var highlighting = false
    private(set) var lastPublishedText: String
    init(_ parent: SourceEditor) { self.parent = parent; lastPublishedText = parent.text }
    func clear() {
      parent = SourceEditor(text: "", path: "", onChange: { _ in }, onSelection: { _ in })
      lastPublishedText = ""; resetEdits()
    }
    func configure(_ view: PrivateTextView, scroll: NSScrollView, initial: Bool) {
      view.byteLimit = parent.field == nil ? parent.byteLimit : 4096
      view.onEncrypt = parent.onEncrypt; view.onLimit = parent.onLimit; view.onCopy = parent.onCopy
      let previousFocus = view.field?.focus
      view.field = parent.field
      view.workspace = parent.workspace; view.documentID = parent.fileID
      if let focus = parent.field?.focus, focus > 0, focus != previousFocus {
        Task { @MainActor [weak view] in
          guard let view, view.field?.focus == focus else { return }
          view.window?.makeFirstResponder(view); view.selectAll(nil)
        }
      }
      if parent.field == nil && view.font?.pointSize != CGFloat(parent.fontSize) {
        view.font = .monospacedSystemFont(ofSize: CGFloat(parent.fontSize), weight: .regular)
      }
      if initial || scroll.hasVerticalRuler != parent.showsLineNumbers {
        if parent.showsLineNumbers {
          scroll.verticalRulerView = LineNumberRuler(textView: view, scrollView: scroll)
        }
        scroll.hasVerticalRuler = parent.showsLineNumbers; scroll.rulersVisible = parent.showsLineNumbers
        if !parent.showsLineNumbers { scroll.verticalRulerView = nil }
      }
      let wrap = parent.field == nil && parent.wraps
      if initial || view.isHorizontallyResizable == wrap {
        scroll.hasHorizontalScroller = !wrap && parent.field == nil
        view.isHorizontallyResizable = !wrap
        view.autoresizingMask = wrap ? [.width] : []
        view.textContainer?.widthTracksTextView = wrap
        let width = max(1, scroll.contentSize.width)
        view.setFrameSize(NSSize(width: width, height: view.frame.height))
        view.textContainer?.containerSize = NSSize(
          width: wrap ? max(1, width - 2 * view.textContainerInset.width) : CGFloat.greatestFiniteMagnitude,
          height: CGFloat.greatestFiniteMagnitude)
      }
      if initial, let tools = parent.tools, let id = parent.fileID {
        Task { @MainActor [weak view, weak tools] in
          guard let view, view.delegate != nil, let tools else { return }
          tools.view = view
          if let position = tools.positions[id], position.page == view.page,
            NSMaxRange(position.range) <= view.string.utf16.count
          {
            view.setSelectedRange(position.range)
            view.scroll(position.origin)
          }
          tools.applyTarget(id: id)
          self.publishSelection(view)
          tools.refresh()
          if !tools.showingFind && !tools.preview && view.window?.attachedSheet == nil {
            view.window?.makeFirstResponder(view)
          }
        }
      }
    }

    func update(_ source: SourceEditor, in scroll: NSScrollView) {
      guard let view = scroll.documentView as? PrivateTextView, !view.revoked else { return }
      let changedLanguage = parent.path != source.path
      parent = source
      // SwiftUI can refresh for selection, status, or toolbar changes while the model still
      // contains committed text. AppKit owns the in-progress composition and its selection.
      guard !view.hasMarkedText(), !view.isProcessingInput else { return }
      if view.isEditable == source.readOnly {
        view.isEditable = !source.readOnly
        if !source.readOnly { view.allowsUndo = true }
      }
      configure(view, scroll: scroll, initial: false)
      if !view.string.utf8.elementsEqual(source.text.utf8) {
        view.undoManager?.removeAllActions()
        highlighting = true
        view.string = source.text
        view.lines = TextLines.Index(source.text)
        highlighting = false
        lastPublishedText = source.text; resetEdits()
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
      let text = view.string
      defer { resetEdits() }
      if !text.utf8.elementsEqual(lastPublishedText.utf8) {
        var changed: NSRange?
        if editCount == 1, let edit, text.utf16.count - lastPublishedText.utf16.count == edit.delta {
          changed = view.lines.update(text, edited: edit.range, changeInLength: edit.delta)
          if (text.utf16.count < 500_000) != (lastPublishedText.utf16.count < 500_000) { changed = nil }
        } else {
          view.lines = .init(text)
        }
        lastPublishedText = text
        parent.onChange(text)
        if parent.field == nil { highlight(view, changed: changed) }
        if parent.tools?.showingFind == true { parent.tools?.refresh() }
      }
      publishSelection(view)
    }
    func textViewDidChangeSelection(_ notification: Notification) {
      guard !highlighting, let view = notification.object as? PrivateTextView,
        !view.isProcessingInput, !view.hasMarkedText()
      else { return }
      publishSelection(view)
    }
    func publishSelection(_ view: PrivateTextView) {
      guard parent.field == nil else { return }
      let range = view.selectedRange()
      let line = view.lines.line(at: range.location)
      let source = view.string as NSString
      let ranges = view.selectedRanges.compactMap { value -> ClosedRange<Int>? in
        let range = value.rangeValue
        guard range.length > 0, NSMaxRange(range) <= source.length else { return nil }
        return view.lines.line(at: range.location)...view.lines.line(at: NSMaxRange(range) - 1)
      }
      if let tools = parent.tools, tools.view === view {
        let start = min(source.length, view.lines.starts[line - 1])
        let column =
          source.substring(
            with: NSRange(location: start, length: max(0, min(range.location, source.length) - start))
          ).count + 1
        let caret = Caret(
          line: line, column: column, selected: view.selectedRanges.reduce(0) { $0 + $1.rangeValue.length })
        if caret != tools.caret { tools.caret = caret }
        if tools.showingFind { tools.trackSelection(range) }
      }
      parent.onSelection(ranges)
    }

    private static var expressions: [String: NSRegularExpression] = [:]
    func highlight(_ view: NSTextView, changed: NSRange? = nil) {
      guard !view.hasMarkedText(), (view as? PrivateTextView)?.isProcessingInput != true,
        let storage = view.textStorage, let layout = view.layoutManager
      else { return }
      highlighting = true
      defer { highlighting = false }
      let region = changed ?? NSRange(location: 0, length: storage.length)
      // Syntax is presentation only. Never replace text-storage attributes that belong to
      // the input method (marked clauses, underline, selection) or register undo edits.
      layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: region)
      if !parent.readOnly && parent.field == nil && storage.length < 500_000,
        PromptComposer.language(for: parent.path) != "text"
      {
        let ext = (parent.path as NSString).pathExtension.lowercased()
        let isMarkdown = ["md", "markdown"].contains(ext)
        let patterns: [(String, NSColor)] =
          isMarkdown
          ? [
            ("(?m)^#{1,6} .+$", .systemBlue), ("`[^`\r\n]+`", .systemPink),
            ("\\*\\*[^*\r\n]+\\*\\*", .systemPurple),
          ]
          : [
            (
              "\\b(func|let|var|class|struct|enum|protocol|import|return|if|else|for|while|switch|case|guard|throw|throws|try|async|await|public|private|static|final|def|from|as|in|with|lambda|pass|None|True|False|const|function|export|default|new|null|true|false|fn|impl|use|pub|mut|match|int|void|double|float|char|include)\\b",
              .systemPurple
            ),
            ("\\b[0-9]+(?:\\.[0-9]+)?\\b", .systemOrange),
            ("\"(?:[^\"\\\\\r\n]|\\\\.)*\"|'(?:[^'\\\\\r\n]|\\\\.)*'", .systemRed),
            ("(?m)(//.*$|#.*$)", .secondaryLabelColor),
          ]
        for (pattern, color) in patterns {
          if let regex = Self.expressions[pattern] ?? (try? NSRegularExpression(pattern: pattern)) {
            Self.expressions[pattern] = regex
            var remaining = 20_000
            regex.enumerateMatches(in: view.string, range: region) { match, _, stop in
              guard let match else { return }
              layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: match.range)
              remaining -= 1
              if remaining == 0 { stop.pointee = true }
            }
          }
        }
      }
    }
  }
}

final class PrivateTextView: NSTextView {
  var revoked = false
  weak var workspace: WorkspaceModel?
  var documentID: UUID?
  var lines = TextLines.Index("")
  var page = 0
  var byteLimit = 2_000_000
  var onLimit: (() -> Void)?
  var onCopy: ((Bool) -> Void)?
  var onEncrypt: ((String) -> Void)?
  var field: SourceEditor.Field?
  private let privateUndo = UndoManager()
  override var undoManager: UndoManager? { privateUndo }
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
    guard !revoked else { return }
    inputDepth += 1
    defer { endInputTransaction() }
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
  }
  override func insertText(_ string: Any, replacementRange: NSRange) {
    guard !revoked else { return }
    inputDepth += 1
    defer { endInputTransaction() }
    super.insertText(string, replacementRange: replacementRange)
  }
  override func unmarkText() {
    inputDepth += 1
    defer { endInputTransaction() }
    super.unmarkText()
  }
  override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
    if let replacementString, !allowsReplacement([affectedCharRange], [replacementString]) { return false }
    return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
  }

  override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
    if let replacementStrings, !allowsReplacement(affectedRanges.map(\.rangeValue), replacementStrings) {
      return false
    }
    return super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
  }

  private func allowsReplacement(_ ranges: [NSRange], _ strings: [String]) -> Bool {
    guard ranges.count == strings.count else { return false }
    let old = string as NSString
    var count = string.utf8.count
    for (range, new) in zip(ranges, strings) {
      guard range.location <= old.length, range.length <= old.length - range.location else { return false }
      count += new.utf8.count - old.substring(with: range).utf8.count
    }
    if count > byteLimit && count >= string.utf8.count {
      if let onLimit { onLimit() } else { NSSound.beep() }
      return false
    }
    return true
  }

  func replaceAsSingleEdit(_ value: String, in range: NSRange) {
    breakUndoCoalescing()
    // Make programmatic replacements separate even when two commands arrive in one run-loop pass.
    let automatic = privateUndo.groupsByEvent
    privateUndo.groupsByEvent = false
    privateUndo.beginUndoGrouping()
    insertText(value, replacementRange: range)
    breakUndoCoalescing()
    privateUndo.endUndoGrouping()
    privateUndo.groupsByEvent = automatic
  }

  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted, field != nil { Task { @MainActor [weak self] in self?.field?.focusChanged?(true) } }
    return accepted
  }

  override func resignFirstResponder() -> Bool {
    let accepted = super.resignFirstResponder()
    if accepted, field != nil { Task { @MainActor [weak self] in self?.field?.focusChanged?(false) } }
    return accepted
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if window?.firstResponder === self, event.modifierFlags.contains(.command), handleLineCommand(event) {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func keyDown(with event: NSEvent) {
    if let field, !hasMarkedText() {
      switch event.keyCode {
      case 36, 76: field.submit(event.modifierFlags.contains(.shift)); return
      case 53: field.close(); return
      case 125, 126:
        if let move = field.move { move(event.keyCode == 125 ? 1 : -1); return }
      case 48: window?.selectNextKeyView(self); return
      default: break
      }
    }
    if handleLineCommand(event) { return }
    super.keyDown(with: event)
  }

  // Cocoa's shared Find pasteboard and service/print/speech actions bypass our explicit copy policy.
  override func performFindPanelAction(_ sender: Any?) {}
  override func performTextFinderAction(_ sender: Any?) {}
  override func dragSelection(with event: NSEvent, offset: NSSize, slideBack: Bool) -> Bool { false }
  override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool { false }
  override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [] }

  // These AppKit commands can share a process-wide kill buffer between text responders.
  // Keep ordinary deletion and undo in the current view's input transaction.
  override func yank(_ sender: Any?) {}
  override func deleteToEndOfParagraph(_ sender: Any?) {
    erase(extend: moveToEndOfParagraphAndModifySelection, includeNextBreak: true)
  }
  override func deleteToBeginningOfParagraph(_ sender: Any?) {
    erase(extend: moveToBeginningOfParagraphAndModifySelection)
  }
  override func deleteToEndOfLine(_ sender: Any?) {
    erase(extend: moveToEndOfLineAndModifySelection)
  }
  override func deleteToBeginningOfLine(_ sender: Any?) {
    erase(extend: moveToBeginningOfLineAndModifySelection)
  }
  override func deleteWordBackward(_ sender: Any?) {
    erase(extend: moveWordBackwardAndModifySelection)
  }
  override func deleteWordForward(_ sender: Any?) {
    erase(extend: moveWordForwardAndModifySelection)
  }

  private func erase(extend: (Any?) -> Void, includeNextBreak: Bool = false) {
    guard !revoked, isEditable, !hasMarkedText(), !isProcessingInput, selectedRanges.count == 1 else {
      return
    }
    if selectedRange().length == 0 { extend(nil) }
    if includeNextBreak, selectedRange().length == 0 { moveForwardAndModifySelection(nil) }
    if selectedRange().length > 0 { replaceAsSingleEdit("", in: selectedRange()) }
  }
  override func startSpeaking(_ sender: Any?) {}
  override func printView(_ sender: Any?) {}
  override func validRequestor(
    forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?
  ) -> Any? { nil }
  override func menu(for event: NSEvent) -> NSMenu? {
    guard !revoked, !hasMarkedText(), !isProcessingInput else { return nil }
    let point = convert(event.locationInWindow, from: nil)
    window?.makeFirstResponder(self)
    if !selectionContains(point) {
      let location = characterIndexForInsertion(at: point)
      prepareMenu(at: location == NSNotFound ? string.utf16.count : location)
    }
    return editMenu()
  }

  override func paste(_ sender: Any?) { insertPlainText(from: .general) }

  @discardableResult
  func insertPlainText(from pasteboard: NSPasteboard) -> Bool {
    guard !revoked, isEditable, let value = pasteboard.string(forType: .string) else { return false }
    insertText(value, replacementRange: selectedRange())
    return true
  }
  override func pasteAsPlainText(_ sender: Any?) { paste(sender) }

  override func copy(_ sender: Any?) { _ = copySelection() }
  func selectedText() -> String? {
    guard !revoked, !isProcessingInput, !hasMarkedText() else { return nil }
    let source = string as NSString
    let ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
    guard !ranges.isEmpty,
      ranges.allSatisfy({ $0.location <= source.length && $0.length <= source.length - $0.location })
    else { return nil }
    return ranges.map { source.substring(with: $0) }.joined(separator: "\n")
  }

  @objc func encryptSelection() {
    guard let selection = selectedText() else { return }
    onEncrypt?(selection)
  }
  private func copySelection() -> Bool {
    guard documentID == nil || activeWorkspace != nil, let selection = selectedText() else { return false }
    let result = SecureClipboard.copy(selection)
    onCopy?(result)
    return result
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
  weak var editor: PrivateTextView?
  init(textView: PrivateTextView, scrollView: NSScrollView) {
    editor = textView
    super.init(scrollView: scrollView, orientation: .verticalRuler)
    clientView = textView
    ruleThickness = 54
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
    var line = editor.lines.line(at: min(characters.location, string.length))
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
      .foregroundColor: NSColor.secondaryLabelColor,
    ]
    while line <= editor.lines.starts.count {
      let index = editor.lines.starts[line - 1]
      guard index <= NSMaxRange(characters) else { break }
      let fragment =
        index == string.length
        ? layout.extraLineFragmentRect
        : layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: index), effectiveRange: nil)
      let point = convert(NSPoint(x: 0, y: fragment.minY + editor.textContainerOrigin.y), from: editor)
      let label = "\(line)" as NSString
      label.draw(
        at: NSPoint(x: ruleThickness - label.size(withAttributes: attributes).width - 10, y: point.y + 2),
        withAttributes: attributes)
      line += 1
    }

  }
}
