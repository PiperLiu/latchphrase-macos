import AppKit
import Combine
import SwiftUI

@MainActor
protocol FilePanelPresenting: AnyObject {
  func begin(on window: NSWindow, completion: @escaping @MainActor ([URL]?) -> Void)
  func cancel()
}

@MainActor
final class SystemFilePanel: FilePanelPresenting {
  let panel: NSSavePanel
  init(_ panel: NSSavePanel) { self.panel = panel }
  func begin(on window: NSWindow, completion: @escaping @MainActor ([URL]?) -> Void) {
    PreferencePrivacy.shared.purge()
    panel.beginSheetModal(for: window) { [self] response in
      defer { PreferencePrivacy.shared.purge() }
      guard response == .OK else { completion(nil); return }
      completion((panel as? NSOpenPanel)?.urls ?? panel.url.map { [$0] })
    }
  }
  func cancel() { panel.cancel(nil); PreferencePrivacy.shared.purge() }
}

/// Owns one asynchronous system panel. Cancel invalidates callbacks before touching AppKit.
@MainActor
final class FilePanelCoordinator: ObservableObject {
  @Published private(set) var isPresented = false
  private var panel: (any FilePanelPresenting)?
  private var requestID: UUID?
  private var completion: (@MainActor ([URL]?) -> Void)?

  @discardableResult
  func present(
    _ panel: any FilePanelPresenting, on window: NSWindow?,
    completion: @escaping @MainActor ([URL]?) -> Void
  ) -> Bool {
    guard !isPresented, let window, window.attachedSheet == nil else { return false }
    let id = UUID()
    self.panel = panel; self.completion = completion; requestID = id; isPresented = true
    panel.begin(on: window) { [weak self] urls in
      guard let self, self.requestID == id else { return }
      let callback = self.completion
      self.clear()
      callback?(urls)
    }
    return true
  }

  func cancel() {
    let current = panel
    let callback = completion
    clear()
    current?.cancel()
    callback?(nil)
  }

  private func clear() {
    requestID = nil; panel = nil; completion = nil; isPresented = false
  }
}

/// Resolves the window hosting this specific view, including a SwiftUI form sheet.
struct HostingWindowReader: NSViewRepresentable {
  var onChange: @MainActor (NSWindow?) -> Void
  func makeNSView(context: Context) -> WindowView {
    let view = WindowView(); view.onChange = onChange; return view
  }
  func updateNSView(_ nsView: WindowView, context: Context) { nsView.onChange = onChange }
  final class WindowView: NSView {
    var onChange: (@MainActor (NSWindow?) -> Void)?
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      // Resolve after SwiftUI's current update rather than publishing state during it.
      Task { @MainActor [weak self] in
        guard let self else { return }
        onChange?(window)
      }
    }
  }
}
