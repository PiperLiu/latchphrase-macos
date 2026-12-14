import Foundation
import VaultCore

enum ProjectFileOperation: Sendable {
  case newFile(String)
  case newFolder(String)
  case duplicate(String, String)
  case relocate(String, String)
  case properties(name: String, showsName: Bool, hint: String)

  var opensNewFile: Bool {
    switch self {
    case .newFile, .duplicate: true
    default: false
    }
  }

  var destination: String {
    switch self {
    case .newFile(let path), .newFolder(let path): path
    case .relocate(_, let path), .duplicate(_, let path): path
    case .properties: ""
    }
  }

  func apply(to session: inout VaultSession) throws {
    switch self {
    case .newFile(let path): try session.add(path: path, data: Data())
    case .newFolder(let path): try session.addDirectory(path: path)
    case .duplicate(let path, let target):
      guard let file = session.files.first(where: { $0.path == path }) else { throw VaultError.missingFile }
      try session.add(path: target, data: file.data)
    case .relocate(let path, let target): try session.relocate(path: path, to: target)
    case .properties(let name, let showsName, let hint):
      try VaultProjectMetadata.validateName(name)
      try VaultProjectMetadata.validateHint(hint)
      session.name = name; session.showsNameWhenLocked = showsName; session.passwordHint = hint
    }
  }
}

struct FileActionRequest: Identifiable {
  enum Kind { case newFile, newFolder, rename, move, duplicate }
  let id = UUID()
  let kind: Kind
  let path: String
  let projectID: UUID
  let generation: UInt64
}

struct ProjectDragTicket {
  let id = UUID()
  let path: String
  let projectID: UUID
  let generation: UInt64
}

extension WorkspaceModel {
  var directories: [String] { index.directories }

  func copyPath(
    _ path: String, nameOnly: Bool = false, to clipboard: ClipboardController = SecureClipboard.controller
  ) {
    guard workspaceVisible, !busy, !pendingSecurityLock, promptReview == nil, copyDraft == nil,
      index.filePaths.contains(path) || directories.contains(path)
    else { return }
    let value = nameOnly ? (path as NSString).lastPathComponent : path
    if clipboard.copy(value) {
      notice = nameOnly ? L("Name copied.") : L("Relative path copied.")
    } else {
      error = L("The clipboard could not be updated.")
    }
  }

  var creationFolder: String {
    guard let navigatorPath else { return "" }
    return directories.contains(navigatorPath) ? navigatorPath : Self.parentPath(navigatorPath)
  }

  static func parentPath(_ path: String) -> String {
    path.split(separator: "/").dropLast().joined(separator: "/")
  }

  func reveal(_ path: String) {
    if !rootExpanded { rootExpanded = true }
    let parts = path.split(separator: "/")
    for count in 1..<max(1, parts.count) {
      expandedDirectories.insert(parts.prefix(count).joined(separator: "/"))
    }
  }

  /// One encrypted commit contains both pending editor edits and the tree mutation.
  @discardableResult
  func performFileOperation(_ action: ProjectFileOperation) async -> Bool {
    guard workspaceVisible, promptReview == nil, !busy, !pendingSecurityLock, var candidate = session else {
      return false
    }
    do {
      if dirty, let selectedID { try candidate.write(id: selectedID, data: Data(text.utf8)) }
      try action.apply(to: &candidate)
    } catch { self.error = importErrorMessage(error, includeLocation: !shielded); return false }
    cancelAutosave()
    busy = true; dragTicket = nil
    let progress = operation.begin(.encryptingFiles)
    do {
      try await persist(candidate, progress: progress)
      session = candidate; dirty = false; saveFailure = nil
      if case .relocate(let old, let new) = action, let scope = projectSearch.folder,
        scope == old || scope.hasPrefix(old + "/")
      {
        projectSearch.relocateScope(self, to: new + scope.dropFirst(old.count))
      }
      let byID = Dictionary(uniqueKeysWithValues: candidate.files.map { ($0.id, $0.path) })
      for index in promptSelections.indices {
        if let path = byID[promptSelections[index].fileID] { promptSelections[index].path = path }
      }
      if !pendingSecurityLock {
        if case .properties = action {
          notice = L("Project settings saved.")
        } else {
          navigatorPath = action.destination; reveal(action.destination)
          expandedDirectories.formIntersection(candidate.allDirectories)
          notice = L("Project files saved.")
        }
        if action.opensNewFile,
          let file = candidate.files.first(where: { $0.path == action.destination })
        {
          open(file)
        }
      }
      refresh()
      busy = false
      return true
    } catch {
      self.error = importErrorMessage(error, includeLocation: !shielded)
      busy = false
      return false
    }
  }

  func beginProjectDrag(path: String) -> UUID? {
    guard workspaceVisible, !busy, promptReview == nil, !pendingSecurityLock, let session,
      session.files.contains(where: { $0.path == path }) || directories.contains(path)
    else { return nil }
    let ticket = ProjectDragTicket(path: path, projectID: session.id, generation: securityGeneration)
    dragTicket = ticket
    return ticket.id
  }

  func dragDestination(folder: String) -> String? {
    guard workspaceVisible, !busy, promptReview == nil, !pendingSecurityLock,
      let ticket = dragTicket, ticket.projectID == session?.id, ticket.generation == securityGeneration,
      folder.isEmpty || directories.contains(folder), folder != ticket.path,
      !folder.hasPrefix(ticket.path + "/"), Self.parentPath(ticket.path) != folder
    else { return nil }
    return (folder.isEmpty ? "" : folder + "/") + (ticket.path as NSString).lastPathComponent
  }

  @discardableResult
  func finishProjectDrag(token: UUID, into folder: String) async -> Bool {
    guard let action = takeProjectDrop(token: token, into: folder) else { return false }
    return await performFileOperation(action)
  }

  func takeProjectDrop(token: UUID, into folder: String) -> ProjectFileOperation? {
    guard let ticket = dragTicket, ticket.id == token, let target = dragDestination(folder: folder) else {
      return nil
    }
    dragTicket = nil
    return .relocate(ticket.path, target)
  }
}
