import AppKit
import SwiftUI

enum ProjectDrag {
  static let type = NSPasteboard.PasteboardType("dev.piperliu.latchphrase.internal-move")
  static func item(token: UUID) -> NSPasteboardItem {
    let item = NSPasteboardItem()
    item.setData(Data(token.uuidString.utf8), forType: type)
    return item
  }
}

/// Native drag handling keeps source identity available at the destination.
struct ProjectDragSurface: NSViewRepresentable {
  let path: String?
  let destination: String?
  let model: WorkspaceModel
  let select: () -> Void
  @Binding var targeted: Bool

  func makeNSView(context: Context) -> ProjectDragView {
    let view = ProjectDragView()
    view.registerForDraggedTypes([ProjectDrag.type])
    view.setAccessibilityElement(false)
    return view
  }
  func updateNSView(_ view: ProjectDragView, context: Context) {
    view.path = path; view.destination = destination; view.model = model
    view.select = select; view.highlight = { targeted = $0 }
  }
  static func dismantleNSView(_ view: ProjectDragView, coordinator: ()) {
    view.endDrag()
    view.unregisterDraggedTypes(); view.model = nil; view.select = nil; view.highlight = nil
    view.path = nil; view.destination = nil; view.downEvent = nil
  }
}

final class ProjectDragView: NSView, NSDraggingSource {
  var path: String?
  var destination: String?
  weak var model: WorkspaceModel?
  var select: (() -> Void)?
  var highlight: ((Bool) -> Void)?
  var downEvent: NSEvent?
  private var token: UUID?
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? {
    // Keep SwiftUI's native context menu and accessibility button underneath.
    if let event = NSApp.currentEvent,
      event.type == .rightMouseDown || event.type == .rightMouseUp
        || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
    {
      return nil
    }
    return super.hitTest(point)
  }
  override func mouseDown(with event: NSEvent) { downEvent = event }
  override func mouseUp(with event: NSEvent) {
    if downEvent != nil { downEvent = nil; select?() }
  }
  override func mouseDragged(with event: NSEvent) {
    guard let downEvent,
      hypot(
        event.locationInWindow.x - downEvent.locationInWindow.x,
        event.locationInWindow.y - downEvent.locationInWindow.y) >= 3
    else { return }
    guard
      let image = NSImage(
        systemSymbolName: destination == nil ? "doc" : "folder", accessibilityDescription: nil)
    else { return }
    guard let payload = prepareDragItem() else { return }
    self.downEvent = nil
    let item = NSDraggingItem(pasteboardWriter: payload)
    let point = convert(event.locationInWindow, from: nil)
    item.setDraggingFrame(NSRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24), contents: image)
    beginDraggingSession(with: [item], event: event, source: self)
  }
  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
    -> NSDragOperation
  {
    context == .withinApplication ? .move : []
  }
  func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation)
  {
    endDrag()
  }
  func prepareDragItem() -> NSPasteboardItem? {
    guard let path, let token = model?.beginProjectDrag(path: path) else { return nil }
    self.token = token
    return ProjectDrag.item(token: token)
  }
  func endDrag() {
    if model?.dragTicket?.id == token { model?.dragTicket = nil }
    token = nil; downEvent = nil
  }
  private func acceptedToken(_ sender: NSDraggingInfo) -> UUID? {
    guard let model, let source = sender.draggingSource as? ProjectDragView, source.model === model else {
      return nil
    }
    return acceptedToken(source: source, data: sender.draggingPasteboard.data(forType: ProjectDrag.type))
  }
  func acceptedToken(source: Any?, data: Data?) -> UUID? {
    guard let model, let destination,
      let source = source as? ProjectDragView, source.model === model,
      let data, data.count == 36,
      let token = UUID(uuidString: String(decoding: data, as: UTF8.self)),
      token == source.token, token == model.dragTicket?.id,
      model.dragDestination(folder: destination) != nil
    else { return nil }
    return token
  }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    let valid = acceptedToken(sender) != nil
    highlight?(valid); return valid ? .move : []
  }
  override func draggingExited(_ sender: NSDraggingInfo?) { highlight?(false) }
  override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { acceptedToken(sender) != nil }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    highlight?(false)
    guard let model, let destination, let token = acceptedToken(sender),
      let action = model.takeProjectDrop(token: token, into: destination)
    else { return false }
    let generation = model.securityGeneration, projectID = model.session?.id
    Task { @MainActor in
      guard model.securityGeneration == generation, model.session?.id == projectID else { return }
      await model.performFileOperation(action)
    }
    return true
  }
}
