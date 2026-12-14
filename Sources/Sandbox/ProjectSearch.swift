import Combine
import ContentTools
import Foundation
import VaultCore

/// A navigation target uses the same page and UTF-16 coordinate space as the native editor.
struct EditorLocation: Sendable, Equatable {
  let fileID: UUID
  var page = 0
  let range: NSRange
}

struct SearchResult: Sendable {
  struct Hit: Identifiable, Sendable {
    var id: Int
    let location: EditorLocation
    let line: Int
    let before: String
    let match: String
    let after: String
  }
  struct Group: Identifiable, Sendable {
    let id: UUID
    let path: String
    var hits: [Hit]
  }
  var groups: [Group] = []
  var count = 0
  var truncated = false

  // Check cancellation per file, per page and per match. Search never creates a disk index.
  @concurrent static func find(
    _ query: String, matchCase: Bool, files: [VaultFile], textIDs: Set<UUID>,
    draftID: UUID? = nil, draft: String = "", limit: Int = 500, folder: String? = nil
  ) async throws -> Self {
    guard !query.isEmpty, query.utf8.count <= 4096 else { return Self() }
    let prefix = folder.map { $0 + "/" }
    @Sendable func scan(_ range: Range<Int>, _ remaining: Int) throws -> Self {
      try scanFiles(
        query, matchCase: matchCase, files: files[range], textIDs: textIDs,
        draftID: draftID, draft: draft, limit: remaining, prefix: prefix)
    }
    guard files.count > 128 else { return try scan(files.indices, limit) }
    // Bound simultaneous plaintext buffers and stop scheduling work after reaching the cap.
    // Merge in path order, regardless of which worker finishes first.
    let chunk = 128
    var result = Self()
    for start in stride(from: 0, to: files.count, by: chunk * 4) {
      try Task.checkCancellation()
      let remaining = limit - result.count
      let ranges = stride(from: start, to: min(start + chunk * 4, files.count), by: chunk).map {
        $0..<min(files.count, $0 + chunk)
      }
      let parts = try await withThrowingTaskGroup(of: (Int, Self).self) { group in
        for range in ranges { group.addTask { (range.lowerBound, try scan(range, remaining)) } }
        var finished: [(Int, Self)] = []
        for try await part in group { finished.append(part) }
        return finished.sorted { $0.0 < $1.0 }
      }
      for (_, part) in parts {
        for group in part.groups {
          let take = min(limit - result.count, group.hits.count)
          if take > 0 {
            var hits = Array(group.hits.prefix(take))
            for i in hits.indices { hits[i].id = result.count + i }
            result.groups.append(Group(id: group.id, path: group.path, hits: hits))
            result.count += take
          }
          if take < group.hits.count { result.truncated = true; return result }
        }
        if part.truncated { result.truncated = true; return result }
      }
    }
    return result
  }

  private static func scanFiles(
    _ query: String, matchCase: Bool, files: ArraySlice<VaultFile>, textIDs: Set<UUID>,
    draftID: UUID?, draft: String, limit: Int, prefix: String?
  ) throws -> Self {
    var result = Self()
    let options: NSString.CompareOptions = matchCase ? [.literal] : [.literal, .caseInsensitive]
    for file in files where textIDs.contains(file.id) {
      try Task.checkCancellation()
      if let prefix, !file.path.hasPrefix(prefix) { continue }
      let pages = TextPages(data: file.data)
      let paged = file.id != draftID && file.data.count > WorkspaceModel.editorLimit
      let pageCount = paged ? pages.count : 1
      var hits: [Hit] = []
      var firstLine = 1, resume = 0
      var pageText =
        file.id == draftID ? draft : paged ? pages.text(0) : String(decoding: file.data, as: UTF8.self)
      for page in 0..<pageCount {
        try Task.checkCancellation()
        let following = page + 1 < pageCount ? pages.text(page + 1) : ""
        // Read ahead to find a match straddling a page boundary. Only its first page is selected.
        let length = pageText.utf16.count
        let source = (pageText + following) as NSString
        var lines: TextLines.Index?
        var offset = resume
        while offset < length {
          try Task.checkCancellation()
          let range = source.range(
            of: query, options: options, range: NSRange(location: offset, length: source.length - offset))
          guard range.location < length, range.length > 0 else { break }
          if result.count == limit {
            if !hits.isEmpty { result.groups.append(Group(id: file.id, path: file.path, hits: hits)) }
            result.truncated = true
            return result
          }
          if lines == nil { lines = TextLines.Index(pageText) }
          var start = max(0, range.location - 12)
          if start > 0 && (0xdc00...0xdfff).contains(source.character(at: start)) { start -= 1 }
          let before = source.substring(with: NSRange(location: start, length: range.location - start))
          let after = source.substring(
            with: NSRange(location: NSMaxRange(range), length: min(72, source.length - NSMaxRange(range))))
          let snippet = source.substring(
            with: NSRange(location: range.location, length: min(64, range.length)))
          let target = NSRange(location: range.location, length: min(range.length, length - range.location))
          hits.append(
            Hit(
              id: result.count, location: EditorLocation(fileID: file.id, page: page, range: target),
              line: firstLine + (lines?.line(at: range.location) ?? 1) - 1,
              before: (start > 0 && !before.contains(where: \.isNewline) ? "…" : "")
                + String(
                  (before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? "")
                    .drop(while: { $0.isWhitespace })),
              match: snippet, after: String(after.prefix { !$0.isNewline })))
          result.count += 1
          offset = NSMaxRange(range)
        }
        if page + 1 < pageCount {
          firstLine += (lines?.starts.count ?? TextLines.count(pageText)) - 1
          resume = max(0, offset - length)
          pageText = following
        }
      }
      if !hits.isEmpty { result.groups.append(Group(id: file.id, path: file.path, hits: hits)) }
    }
    return result
  }
}

@MainActor final class ProjectSearch: ObservableObject {
  @Published private(set) var folder: String?
  @Published private(set) var query = ""
  @Published private(set) var matchCase = false
  @Published private(set) var result = SearchResult()
  @Published private(set) var searching = false
  private var task: Task<Void, Never>?

  func clear() {
    task?.cancel(); task = nil
    folder = nil; query = ""; matchCase = false; searching = false; result = SearchResult()
  }

  func relocateScope(_ model: WorkspaceModel, to path: String) {
    guard model.workspaceVisible else { return }
    folder = path
    update(model)
  }

  func scope(_ model: WorkspaceModel, to folder: String?, query: String? = nil) {
    guard model.workspaceVisible else { return }
    self.folder = folder
    update(model, query: query)
    model.showSidebar(.search)
  }

  func update(_ model: WorkspaceModel, query: String? = nil, matchCase: Bool? = nil) {
    task?.cancel()
    if let query { self.query = query }
    if let matchCase { self.matchCase = matchCase }
    result = SearchResult()
    guard model.workspaceVisible, !self.query.isEmpty else { searching = false; return }
    searching = true
    task = Task { [weak self, weak model] in
      try? await Task.sleep(for: .milliseconds(150))
      guard !Task.isCancelled, let self, let model, model.workspaceVisible else { return }
      let index = model.index
      guard
        let value = try? await SearchResult.find(
          self.query, matchCase: self.matchCase, files: index.files, textIDs: index.textIDs,
          draftID: model.dirty ? model.selectedID : nil, draft: model.dirty ? model.text : "",
          folder: self.folder
        ), !Task.isCancelled, model.workspaceVisible, model.index.identity == index.identity
      else { return }
      self.result = value; self.searching = false; self.task = nil
    }
  }
}

struct QuickFile: Identifiable, Sendable {
  let id: UUID
  let path: String
  let name: String
  private let folded: String
  private let basename: String

  init(_ file: VaultFile) {
    id = file.id; path = file.path
    name = String(file.path.split(separator: "/").last ?? "")
    folded = file.path.lowercased()
    basename = name.lowercased()
  }

  private func score(_ query: String) -> Int? {
    if folded == query { return -1 }
    if basename == query { return 0 }
    if basename.hasPrefix(query) { return 1 }
    if basename.contains(query) { return 2 }
    if folded.contains(query) { return 3 }
    func gaps(in candidate: String) -> Int? {
      var index = candidate.startIndex, skipped = 0
      for character in query {
        while index < candidate.endIndex, candidate[index] != character {
          candidate.formIndex(after: &index); skipped += 1
        }
        if index == candidate.endIndex { return nil }
        candidate.formIndex(after: &index)
      }
      return skipped
    }
    if let gap = gaps(in: basename) { return 4 + min(gap, 200) }
    return gaps(in: folded).map { 205 + $0 }
  }

  @concurrent static func ranked(_ files: [Self], query: String, recent: [UUID]) async throws -> [Self] {
    let needle = query.lowercased()
    let order = Dictionary(uniqueKeysWithValues: recent.enumerated().map { ($1, $0) })
    var ranked: [(Int, Int, Self)] = []
    for file in files {
      try Task.checkCancellation()
      if let score = needle.isEmpty ? 0 : file.score(needle) {
        ranked.append((score, order[file.id] ?? Int.max, file))
      }
    }
    // Stable ties retain the natural path ordering from ProjectIndex.
    ranked.sort { ($0.0, $0.1) < ($1.0, $1.1) }
    return ranked.prefix(100).map(\.2)
  }
}
