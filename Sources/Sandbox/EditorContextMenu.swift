import AppKit

/// Forward a secondary click below the text canvas to the same restricted editor menu.
final class EditorScrollView: NSScrollView {
  override func menu(for event: NSEvent) -> NSMenu? {
    (documentView as? PrivateTextView)?.menu(for: event)
  }
}

extension PrivateTextView {
  enum MenuCommand: Int {
    case undo = 1, redo, cut, copy, paste, selectAll, encrypt, prompt, find, replace, search, line, reveal,
      quickOpen
    case selectLine, moveUp, moveDown, copyUp, copyDown, indent, outdent, save, agent
  }

  var activeWorkspace: WorkspaceModel? {
    guard let workspace, workspace.workspaceVisible, !workspace.busy, !workspace.pendingSecurityLock,
      workspace.promptReview == nil, workspace.copyDraft == nil, !workspace.decrypting,
      workspace.jump == nil, workspace.agentReview == nil, workspace.editor.view === self,
      !workspace.editor.preview,
      workspace.selectedID == documentID
    else { return nil }
    return workspace
  }

  /// Hit-test the glyph before asking for an insertion point. The trailing half of the
  /// last selected character otherwise resolves to the first position outside the selection.
  func selectionContains(_ point: NSPoint) -> Bool {
    guard selectedRanges.contains(where: { $0.rangeValue.length > 0 }),
      let layoutManager, let textContainer
    else { return false }
    let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
    let glyph = layoutManager.glyphIndex(for: local, in: textContainer)
    guard glyph < layoutManager.numberOfGlyphs,
      layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
        .contains(local)
    else { return false }
    let index = layoutManager.characterIndexForGlyph(at: glyph)
    return selectedRanges.contains { NSLocationInRange(index, $0.rangeValue) }
  }

  /// Keep a selection under the pointer. A click elsewhere must not act on unrelated text.
  func prepareMenu(at position: Int) {
    guard !hasMarkedText(), !isProcessingInput else { return }
    let index = min(max(0, position), string.utf16.count)
    if !selectedRanges.contains(where: { NSLocationInRange(index, $0.rangeValue) }) {
      setSelectedRange(NSRange(location: index, length: 0))
    }
  }

  private var searchableSelection: String? {
    guard selectedRanges.count == 1, (1...4096).contains(selectedRange().length),
      let text = selectedText(), text.utf8.count <= 4096, !text.contains(where: \.isNewline)
    else { return nil }
    return text
  }

  func editMenu() -> NSMenu? {
    guard !revoked, !hasMarkedText(), !isProcessingInput, documentID == nil || activeWorkspace != nil else {
      return nil
    }
    let menu = NSMenu()
    menu.autoenablesItems = false
    let selected = selectedRanges.contains { $0.rangeValue.length > 0 }
    func add(
      _ command: MenuCommand, _ title: String, icon: String? = nil, key: String = "",
      flags: NSEvent.ModifierFlags = .command, enabled: Bool = true, to parent: NSMenu? = nil
    ) {
      let item = NSMenuItem(title: title, action: #selector(performMenuCommand(_:)), keyEquivalent: key)
      item.tag = command.rawValue
      item.target = self; item.isEnabled = enabled
      item.keyEquivalentModifierMask = flags
      if let icon { item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
      (parent ?? menu).addItem(item)
    }
    if isEditable {
      add(.undo, L("Undo"), icon: "arrow.uturn.backward", key: "z", enabled: undoManager?.canUndo == true)
      add(
        .redo, L("Redo"), icon: "arrow.uturn.forward", key: "z", flags: [.command, .shift],
        enabled: undoManager?.canRedo == true)
      menu.addItem(.separator())
      add(.cut, L("Cut"), icon: "scissors", key: "x", enabled: selected)
    }
    add(.copy, L("Copy"), icon: "doc.on.doc", key: "c", enabled: selected)
    if isEditable { add(.paste, L("Paste"), icon: "doc.on.clipboard", key: "v") }
    add(.selectAll, L("Select all"), key: "a", enabled: !string.isEmpty)
    guard let workspace = activeWorkspace else { return menu }
    menu.addItem(.separator())
    if selected {
      add(.encrypt, L("Encrypt selection…"), icon: "lock.doc", key: "c", flags: [.command, .shift])
      add(.agent, L("Share selection with Agent…"), icon: "link")
      if workspace.textIsEditable {
        add(
          .prompt, L("Add selection to prompt"), icon: "text.badge.plus", key: "p", flags: [.command, .shift])
      }
      if searchableSelection != nil {
        add(.search, L("Find selection in project"), icon: "doc.text.magnifyingglass")
      }
      menu.addItem(.separator())
    }
    add(
      .find, workspace.textIsEditable ? L("Find in text") : L("Find on page"), icon: "magnifyingglass",
      key: "f")
    if isEditable { add(.replace, L("Find and replace"), key: "f", flags: [.command, .option]) }
    add(.line, L("Go to line"), icon: "number", key: "g", flags: .control)
    if isEditable && selectedRanges.count == 1 {
      let lines = NSMenu()
      lines.autoenablesItems = false
      let root = NSMenuItem(title: L("Line actions"), action: nil, keyEquivalent: "")
      root.submenu = lines
      root.image = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: nil)
      menu.addItem(root)
      let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
      let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
      add(.selectLine, L("Select line"), key: "l", to: lines)
      add(.moveUp, L("Move line up"), key: up, flags: .option, to: lines)
      add(.moveDown, L("Move line down"), key: down, flags: .option, to: lines)
      add(.copyUp, L("Duplicate line above"), key: up, flags: [.option, .shift], to: lines)
      add(.copyDown, L("Duplicate line below"), key: down, flags: [.option, .shift], to: lines)
      add(.indent, L("Indent"), key: "]", to: lines)
      add(.outdent, L("Outdent"), key: "[", to: lines)
    }
    menu.addItem(.separator())
    add(.quickOpen, L("Quick Open"), icon: "doc.text.magnifyingglass", key: "p")
    add(.reveal, L("Reveal in file tree"), icon: "scope")
    if isEditable {
      add(.save, L("Save"), icon: "checkmark.shield", key: "s", enabled: workspace.dirty && !workspace.saving)
    }
    return menu
  }

  @objc func performMenuCommand(_ sender: NSMenuItem) {
    guard delegate != nil, sender.isEnabled, !hasMarkedText(), !isProcessingInput,
      let command = MenuCommand(rawValue: sender.tag), documentID == nil || activeWorkspace != nil
    else { return }
    switch command {
    case .copy: copy(nil)
    case .selectAll: selectAll(nil)
    case .cut: if isEditable { cut(nil) }
    case .paste: if isEditable { paste(nil) }
    case .undo: if isEditable { undoManager?.undo() }
    case .redo: if isEditable { undoManager?.redo() }
    case .encrypt: encryptSelection()
    case .prompt:
      if let model = activeWorkspace, model.textIsEditable, selectedText() != nil {
        (delegate as? SourceEditor.Coordinator)?.publishSelection(self)
        model.addSelection()
      }
    case .agent: activeWorkspace?.openAgent(source: .selection)
    case .find: activeWorkspace?.editor.showFind()
    case .replace: if isEditable { activeWorkspace?.editor.showFind(replace: true) }
    case .search:
      if let model = activeWorkspace, let query = searchableSelection {
        model.projectSearch.scope(model, to: nil, query: query)
      }
    case .line: activeWorkspace?.jump = .line
    case .quickOpen: activeWorkspace?.jump = .file
    case .reveal:
      if let model = activeWorkspace, let file = model.file { model.revealInTree(file.path) }
    case .save: activeWorkspace?.scheduleSave(immediately: true)
    case .selectLine: run(.select)
    case .moveUp: run(.moveUp)
    case .moveDown: run(.moveDown)
    case .copyUp: run(.copyUp)
    case .copyDown: run(.copyDown)
    case .indent: run(.indent)
    case .outdent: run(.outdent)
    }
  }
}
