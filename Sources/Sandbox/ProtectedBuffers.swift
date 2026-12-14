import AppKit
import SwiftUI

extension EnvironmentValues {
  @Entry var protectedBuffers: ProtectedBuffers? = nil
}

/// SwiftUI can keep the outgoing editor and sheets alive until the next display pass.
/// Detach native text storage and responders at the model boundary, even during a failed save.
@MainActor final class ProtectedBuffers {
  private let views = NSHashTable<PrivateTextView>.weakObjects()

  func register(_ view: PrivateTextView) {
    views.add(view)
  }

  func revoke() {
    let current = views.allObjects
    views.removeAllObjects()
    for view in current { view.discardSensitiveContent() }
  }
}

extension PrivateTextView {
  func discardSensitiveContent() {
    guard !revoked else { return }
    revoked = true
    let coordinator = delegate as? SourceEditor.Coordinator
    delegate = nil
    textStorage?.delegate = nil
    field = nil
    onEncrypt = nil
    onCopy = nil
    onLimit = nil
    onInputTransactionEnded = nil
    workspace = nil
    documentID = nil
    lines = .init("")
    inputContext?.discardMarkedText()
    unmarkText()
    isEditable = false
    isSelectable = false
    undoManager?.removeAllActions()
    string = ""
    textStorage?.setAttributedString(NSAttributedString(string: ""))
    coordinator?.clear()
  }
}
