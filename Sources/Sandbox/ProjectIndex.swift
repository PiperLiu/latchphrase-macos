import ContentTools
import Foundation
import VaultCore

/// Reuse the navigation tree while typing, moving the cursor or changing the inspector.
struct ProjectIndex {
  private(set) var files: [VaultFile]
  private(set) var byID: [UUID: VaultFile]
  let directories: [String]
  private(set) var bytes: Int
  let identity = UUID()
  let textIDs: Set<UUID>
  let filePaths: Set<String>
  let quickFiles: [QuickFile]
  let tree: [FileNode]
  let children: [String: [FileNode]]

  mutating func updateText(_ file: VaultFile) {
    guard let i = files.firstIndex(where: { $0.id == file.id }) else { return }
    bytes += file.data.count - files[i].data.count
    byID[file.id] = file
    files[i] = file
  }

  init(session: VaultSession?, isText: (VaultFile) -> Bool) {
    files = session?.files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending } ?? []
    byID = Dictionary(uniqueKeysWithValues: files.map { ($0.id, $0) })
    directories = session?.allDirectories ?? []
    bytes = files.reduce(0) { $0 + $1.data.count }
    filePaths = Set(files.map(\.path))
    textIDs = Set(files.filter(isText).map(\.id))
    quickFiles = files.map(QuickFile.init)
    tree = FileNode.build(files, directories: directories, textIDs: textIDs)
    var branches: [String: [FileNode]] = ["": tree]
    func record(_ nodes: [FileNode]) {
      for folder in nodes where folder.fileID == nil {
        branches[folder.id] = folder.children
        record(folder.children)
      }
    }
    record(tree)
    children = branches
  }
}

enum ImportIssue: LocalizedError {
  case noFiles, mixedPackage, unreadableDrop
  var errorDescription: String? {
    switch self {
    case .noFiles: L("No files to import. Check the folder and skip options.")
    case .mixedPackage: L("Open one .latchpkg at a time, separately from other files.")
    case .unreadableDrop: L("Some dropped items could not be read. Select them again using Import.")
    }
  }
}

enum ImportPlan {
  static func package(in urls: [URL]) throws -> URL? {
    guard !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { throw ImportIssue.unreadableDrop }
    guard
      let package = urls.first(where: { $0.pathExtension.lowercased() == "latchpkg" && !$0.hasDirectoryPath })
    else { return nil }
    guard urls.count == 1 else { throw ImportIssue.mixedPackage }
    return package
  }

  static func add(_ files: [ImportedFile], into folder: String, to current: VaultSession) throws
    -> (VaultSession, [VaultFile])
  {
    guard !files.isEmpty else { throw ImportIssue.noFiles }
    let prefix = folder.isEmpty ? "" : try FileImporter.safePath(folder) + "/"
    let added = files.map { VaultFile(path: prefix + $0.path, data: $0.data) }
    var next = current
    next.files.append(contentsOf: added)
    // Validate the combined tree once, including all cross-project collisions, before any write.
    try VaultLimits.validate(files: next.files, directories: next.directories)
    return (next, added)
  }
}

extension VaultSession {
  func exportSnapshot(only fileID: UUID?) throws -> VaultSession {
    guard let fileID else { return self }
    guard var file = files.first(where: { $0.id == fileID }) else { throw VaultError.missingFile }
    file.path = (file.path as NSString).lastPathComponent
    var snapshot = self
    snapshot.files = [file]; snapshot.directories = []; snapshot.name = "Latchphrase"
    snapshot.passwordHint = ""; snapshot.showsNameWhenLocked = false; snapshot.allowedHosts = []
    return snapshot
  }
}
