import SwiftUI
import VaultCore

struct FileActionSheet: View {
  let request: FileActionRequest
  @ObservedObject var model: WorkspaceModel
  @Environment(\.dismiss) private var dismiss
  @FocusState private var focused: Bool
  @State private var name = ""
  @State private var destination: String? = ""
  @State private var filter = ""
  @State private var failure: String?
  @State private var touched = false

  private var title: String {
    switch request.kind {
    case .newFile: L("New file")
    case .newFolder: L("New folder")
    case .rename: L("Rename")
    case .duplicate: L("Duplicate file")
    case .move: L("Move to folder")
    }
  }
  private var parent: String {
    request.kind == .rename || request.kind == .duplicate
      ? WorkspaceModel.parentPath(request.path) : request.path
  }
  private var proposed: ProjectFileOperation? {
    let target: String
    if request.kind == .move {
      guard let destination else { return nil }
      target = (destination.isEmpty ? "" : destination + "/") + (request.path as NSString).lastPathComponent
    } else {
      guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
      if request.kind == .rename && name.contains("/") { return nil }
      target = ((parent.isEmpty ? "" : parent + "/") + name).precomposedStringWithCanonicalMapping
    }
    switch request.kind {
    case .newFile: return .newFile(target)
    case .newFolder: return .newFolder(target)
    case .duplicate: return .duplicate(request.path, target)
    case .rename, .move: return target == request.path ? nil : .relocate(request.path, target)
    }
  }
  private var validation: String? {
    if request.kind == .rename && name.contains("/") {
      return L("Use a name without /. Use Move to change folders.")
    }
    guard let action = proposed, var session = model.session else { return nil }
    do { try action.apply(to: &session); return nil } catch { return L(error.localizedDescription) }
  }
  private var folders: [String] {
    ([""] + model.directories).filter {
      $0 != request.path && !$0.hasPrefix(request.path + "/")
        && (filter.isEmpty || $0.localizedCaseInsensitiveContains(filter))
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 18) {
        Label(
          title,
          systemImage: request.kind == .newFolder
            ? "folder.badge.plus"
            : request.kind == .move ? "folder" : request.kind == .duplicate ? "doc.on.doc" : "pencil"
        )
        .font(.system(size: 17, weight: .semibold))
        if request.kind == .move {
          Text(request.path).font(.callout).foregroundStyle(.secondary).lineLimit(2)
          TextField(L("Filter folders"), text: $filter).focused($focused)
          List(selection: $destination) {
            ForEach(folders, id: \.self) { folder in
              Label(folder.isEmpty ? L("Project root") : folder, systemImage: "folder")
                .font(.system(size: 12)).lineLimit(2).tag(folder)
            }
          }.frame(height: 220).listStyle(.bordered)
        } else {
          VStack(alignment: .leading, spacing: 7) {
            Text(L("Name")).font(.system(size: 12, weight: .medium))
            TextField(request.kind == .newFolder ? "folder" : "untitled.md", text: $name)
              .focused($focused).accessibilityLabel(L("Name"))
              .overlay {
                if touched && validation != nil {
                  RoundedRectangle(cornerRadius: 5).strokeBorder(Color.red, lineWidth: 1)
                    .allowsHitTesting(false)
                }
              }
          }
          Label(parent.isEmpty ? L("Project root") : parent, systemImage: "folder")
            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
        }
        if let message = failure ?? (touched ? validation : nil) {
          Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
        if model.busy { OperationProgressView(monitor: model.operation, showPath: !model.shielded) }
      }.padding(22).disabled(model.busy)
      Divider()
      HStack {
        Spacer()
        Button(L("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(title) { submit() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          .disabled(proposed == nil || validation != nil)
      }.padding(16).disabled(model.busy)
    }.frame(width: 460).textFieldStyle(.roundedBorder).controlSize(.regular)
      .autocorrectionDisabled().writingToolsBehavior(.disabled)
      .interactiveDismissDisabled(model.busy)
      .onAppear {
        if request.kind == .duplicate {
          let original = (request.path as NSString).lastPathComponent as NSString
          let suffix = original.pathExtension.isEmpty ? "" : "." + original.pathExtension
          name = original.deletingPathExtension + " " + L("Copy suffix") + suffix
        }
        if request.kind == .rename { name = (request.path as NSString).lastPathComponent }
        destination = WorkspaceModel.parentPath(request.path); focused = true
      }
      .onChange(of: name) { _, _ in
        touched = true; failure = nil
      }
      .onChange(of: destination) { _, _ in
        touched = true; failure = nil
      }
      .onChange(of: model.error) { _, value in if let value { failure = value; model.error = nil } }
      .onDisappear {
        name = ""; filter = ""; destination = nil; failure = nil
      }
  }
  private func submit() {
    guard let action = proposed, validation == nil, !model.busy,
      model.session?.id == request.projectID, model.securityGeneration == request.generation,
      !model.pendingSecurityLock
    else { return }
    failure = nil; model.error = nil
    Task { if await model.performFileOperation(action) { dismiss() } }
  }
}
