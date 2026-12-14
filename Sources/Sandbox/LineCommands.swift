import AppKit

extension PrivateTextView {
  enum LineCommand {
    case select, moveUp, moveDown, copyUp, copyDown, indent, outdent
  }

  /// All transformations go through the native input transaction, byte budget and private undo stack.
  func run(_ command: LineCommand) {
    guard field == nil, !hasMarkedText(), !isProcessingInput, selectedRanges.count == 1,
      isEditable || command == .select
    else { return }
    let source = string as NSString
    let selection = selectedRange()
    let starts = lines.starts
    let first = lines.line(at: selection.location) - 1
    let last = lines.line(at: max(selection.location, NSMaxRange(selection) - 1)) - 1
    func start(_ line: Int) -> Int { line < starts.count ? starts[line] : source.length }
    func end(_ line: Int) -> Int {
      guard line + 1 < starts.count else { return source.length }
      let limit = start(line + 1)
      return limit
        - (limit >= 2 && source.character(at: limit - 1) == 10 && source.character(at: limit - 2) == 13
          ? 2 : 1)
    }
    func slice(_ lower: Int, _ upper: Int) -> String {
      source.substring(with: NSRange(location: lower, length: upper - lower))
    }
    let lower = start(first), upper = end(last)
    guard lower <= upper, upper <= source.length else { return }
    if command == .select {
      setSelectedRange(NSRange(location: lower, length: start(last + 1) - lower))
      return
    }
    let block = slice(lower, upper)
    var target = NSRange(location: lower, length: upper - lower)
    let output: String
    var cursor = selection
    switch command {
    case .select: return
    case .copyDown, .copyUp:
      let newline =
        last + 1 < starts.count
        ? slice(upper, start(last + 1))
        : first > 0 ? slice(end(first - 1), lower) : "\n"
      output = block + newline + block
      if command == .copyDown { cursor.location += block.utf16.count + newline.utf16.count }
    case .moveUp:
      guard first > 0 else { return }
      target.location = start(first - 1)
      target.length = upper - target.location
      output = block + slice(end(first - 1), lower) + slice(target.location, end(first - 1))
      cursor.location -= lower - target.location
    case .moveDown:
      guard last + 1 < starts.count else { return }
      let nextEnd = end(last + 1)
      target.length = nextEnd - lower
      output = slice(start(last + 1), nextEnd) + slice(upper, start(last + 1)) + block
      cursor.location += nextEnd - upper
    case .indent, .outdent:
      var buffer = ""
      for index in first...last {
        let line = slice(start(index), index == last ? upper : start(index + 1))
        let removed =
          command == .indent
          ? 0 : line.hasPrefix("\t") ? 1 : line.prefix(2).prefix(while: { $0 == " " }).count
        let prefix = command == .indent ? (line.hasPrefix("\t") ? "\t" : "  ") : ""
        buffer += prefix + line.dropFirst(removed)
        if selection.length == 0 {
          cursor.location = max(lower, cursor.location - removed) + prefix.utf16.count
        }
      }
      output = buffer
      if selection.length > 0 { cursor = NSRange(location: lower, length: buffer.utf16.count) }
    }
    if source.substring(with: target).utf8.elementsEqual(output.utf8) {
      if command == .outdent { return }
    } else {
      let expected = source.length - target.length + output.utf16.count
      replaceAsSingleEdit(output, in: target)
      guard (string as NSString).length == expected else { return }
    }
    let length = string.utf16.count
    cursor.location = min(length, cursor.location)
    cursor.length = min(length - cursor.location, cursor.length)
    setSelectedRange(cursor); scrollRangeToVisible(cursor)
  }

  func handleLineCommand(_ event: NSEvent) -> Bool {
    guard field == nil, !hasMarkedText(), !isProcessingInput else { return false }
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
    if modifiers == .command && event.charactersIgnoringModifiers == "l" {
      run(.select); return true
    }
    guard isEditable else { return false }
    switch event.keyCode {
    case 125, 126:
      if modifiers == .option { run(event.keyCode == 125 ? .moveDown : .moveUp); return true }
      if modifiers == [.option, .shift] { run(event.keyCode == 125 ? .copyDown : .copyUp); return true }
    case 48:
      if modifiers == .shift { run(.outdent); return true }
      if modifiers.isEmpty && selectedRange().length > 0 { run(.indent); return true }
    default: break
    }
    if modifiers == .command, let key = event.charactersIgnoringModifiers, key == "[" || key == "]" {
      run(key == "[" ? .outdent : .indent); return true
    }
    return false
  }
}
