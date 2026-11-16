import CZlib
import Darwin
import Foundation
import OperationSupport

public struct ImportedFile: Sendable, Equatable {
  public var path: String
  public var data: Data

  public init(path: String, data: Data) {
    self.path = path
    self.data = data
  }
}

public struct ImportLimits: Sendable {
  public var maximumFiles: Int
  public var maximumFileBytes: Int
  public var maximumTotalBytes: Int
  public var maximumArchiveBytes: Int

  public static let `default` = ImportLimits()

  public init(
    maximumFiles: Int = 10_000, maximumFileBytes: Int = 32 * 1_024 * 1_024,
    maximumTotalBytes: Int = 128 * 1_024 * 1_024, maximumArchiveBytes: Int = 128 * 1_024 * 1_024
  ) {
    self.maximumFiles = maximumFiles
    self.maximumFileBytes = maximumFileBytes
    self.maximumTotalBytes = maximumTotalBytes
    self.maximumArchiveBytes = maximumArchiveBytes
  }
}

public enum ContentError: Error, LocalizedError, Equatable {
  case unsafePath
  case unsupportedFile
  case unreadableFile
  case cloudFileUnavailable
  case sourcePermissionDenied
  case sourceMissing
  case sourceChanged
  case duplicatePath
  case limitExceeded
  case invalidArchive
  case unsupportedArchive
  case invalidSelection
  case invalidIgnoreRules
  case ignoreWorkLimit
  case invalidEnvelope

  public var errorDescription: String? {
    switch self {
    case .unsafePath: "A file path is unsafe or contains a symbolic link."
    case .ignoreWorkLimit:
      "The .gitignore rules are too expensive to match. Simplify them or turn off .gitignore filtering."
    case .invalidIgnoreRules:
      "A .gitignore file is invalid, unsupported, or exceeds the rule limit. Edit it or turn off .gitignore filtering."
    case .unsupportedFile: "Only regular files and folders can be imported."
    case .unreadableFile: "A source file could not be read. Check that it opens in Finder, then retry."
    case .cloudFileUnavailable:
      "Some selected files are cloud placeholders. Download the entire folder in Finder before importing."
    case .sourcePermissionDenied:
      "Access to a source file was denied. Check its permissions and select the file or folder again."
    case .sourceMissing: "A source file was moved or deleted. Select the file or folder again."
    case .sourceChanged:
      "A source file changed during import. Wait for changes or syncing to finish, then retry."
    case .duplicatePath: "Two imported items use the same path. Rename one before importing."
    case .limitExceeded: "The import exceeds the file count or memory limit."
    case .invalidArchive: "The ZIP archive is damaged or contains inconsistent entries."
    case .unsupportedArchive:
      "Use a standard ZIP with stored or deflated files. ZIP64 and encrypted ZIPs are not supported."
    case .invalidSelection: "A selected line range is outside its document."
    case .invalidEnvelope: "The encrypted message or its key is invalid."
    }
  }
}

public enum FileImporter {
  private struct PathRegistry {
    var directories = Set<String>()
    var files = Set<String>()
    var explicit = Set<String>()

    mutating func register(_ path: String, directory: Bool, maximumNodes: Int) throws {
      let key = path.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        .precomposedStringWithCanonicalMapping
      guard explicit.insert(key).inserted else { throw ContentError.duplicatePath }
      let components = key.split(separator: "/")
      for count in 1..<components.count {
        let ancestor = components.prefix(count).joined(separator: "/")
        guard !files.contains(ancestor) else { throw ContentError.duplicatePath }
        directories.insert(ancestor)
        guard directories.count + files.count <= maximumNodes else { throw ContentError.limitExceeded }
      }
      if directory {
        guard !files.contains(key) else { throw ContentError.duplicatePath }
        directories.insert(key)
      } else {
        guard !directories.contains(key) else { throw ContentError.duplicatePath }
        files.insert(key)
      }
      guard directories.count + files.count <= maximumNodes else { throw ContentError.limitExceeded }
    }
  }

  private struct Budget {
    var entries = 0
    var bytes = 0

    mutating func visit(limits: ImportLimits) throws {
      guard entries < limits.maximumFiles else { throw ContentError.limitExceeded }
      entries += 1
    }

    mutating func reserve(_ count: Int, limits: ImportLimits) throws {
      guard count >= 0, count <= limits.maximumFileBytes,
        count <= limits.maximumTotalBytes - bytes
      else { throw ContentError.limitExceeded }
      bytes += count
    }
  }

  private struct ZIPEntry {
    var path: String
    var directory: Bool
    var method: Int
    var checksum: UInt32
    var size: Int
    var payload: Range<Int>
    var record: Range<Int>
  }

  private static func validate(_ limits: ImportLimits) throws {
    let hard = ImportLimits.default
    guard (0...hard.maximumFiles).contains(limits.maximumFiles),
      (0...hard.maximumFileBytes).contains(limits.maximumFileBytes),
      (0...hard.maximumTotalBytes).contains(limits.maximumTotalBytes),
      (0...hard.maximumArchiveBytes).contains(limits.maximumArchiveBytes)
    else { throw ContentError.limitExceeded }
  }

  /// Import is all-or-nothing. Only bounded, in-memory results leave this method.
  public static func load(
    urls: [URL], limits: ImportLimits = .default,
    options: ImportOptions = ImportOptions(), progress: ProgressHandler? = nil
  ) throws -> [ImportedFile] {
    try validate(limits)
    guard urls.count <= limits.maximumFiles else { throw ContentError.limitExceeded }
    var imported: [ImportedFile] = []
    var registry = PathRegistry()
    var budget = Budget()
    var ignoreBudget = GitIgnoreBudget()
    progress?(WorkProgress(.scanningSources, unit: .entries))
    for url in urls {
      do {
        guard url.isFileURL, !url.path.utf8.contains(0) else { throw ContentError.unsafePath }
        let path = try safePath(url.lastPathComponent)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if let link = firstSymlink(in: sourcePath(url)) {
          throw ImportFailure(.unsafePath, location: diagnosticPath(link, selected: url), symbolicLink: true)
        }
        var selectedMetadata = stat()
        guard lstat(sourcePath(url), &selectedMetadata) == 0 else { throw sourceReadError(errno) }
        if selectedMetadata.st_mode & S_IFMT == S_IFLNK {
          throw ImportFailure(.unsafePath, location: url.path, symbolicLink: true)
        }
        try requireLocalContent(selectedMetadata)
        // O_NOFOLLOW alone covers only the final component. This rejects symlinks in every ancestor.
        let descriptor = open(sourcePath(url), O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
          let code = errno
          if code == ELOOP {
            throw ImportFailure(
              .unsafePath,
              location: diagnosticPath(firstSymlink(in: sourcePath(url)) ?? url.path, selected: url),
              symbolicLink: true)
          }
          throw sourceReadError(code)
        }
        defer { close(descriptor) }
        try budget.visit(limits: limits)
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else { throw sourceReadError(errno) }
        try requireLocalContent(metadata)
        switch metadata.st_mode & S_IFMT {
        case S_IFDIR:
          try registry.register(path, directory: true, maximumNodes: limits.maximumFiles)
          try walk(
            descriptor: descriptor, prefix: path, limits: limits, files: &imported,
            registry: &registry, budget: &budget, options: options, rules: GitIgnoreRules(),
            ignoreBase: path, sourceBase: url.deletingLastPathComponent().path,
            ignoreBudget: &ignoreBudget, progress: progress)
        case S_IFREG:
          if url.pathExtension.lowercased() == "zip" {
            let data = try readFile(
              descriptor: descriptor, maximumBytes: limits.maximumArchiveBytes, path: path, progress: progress
            )
            let unpacked = try readArchive(
              data, limits: limits, registry: &registry, budget: &budget,
              source: url.path, progress: progress)
            imported += try ArchiveIgnoreFilter.apply(
              unpacked, options: options, source: url.path, budget: &ignoreBudget)
          } else {
            try registry.register(path, directory: false, maximumNodes: limits.maximumFiles)
            let data = try readFile(
              descriptor: descriptor,
              maximumBytes: min(limits.maximumFileBytes, limits.maximumTotalBytes - budget.bytes), path: path,
              progress: progress)
            try budget.reserve(data.count, limits: limits)
            imported.append(ImportedFile(path: path, data: data))
          }
        default:
          throw ContentError.unsupportedFile
        }
        progress?(WorkProgress(.scanningSources, completed: budget.entries, unit: .entries))
      } catch { throw ImportFailure.contextualize(error, at: url.path) }
    }
    return imported.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
  }

  // Metadata preflight avoids asking the file provider to materialize known placeholders.
  // Descriptor opens still enforce no-follow rules after this advisory check.
  static func requireLocalContent(_ metadata: stat) throws {
    if metadata.st_mode & S_IFMT == S_IFLNK { throw ContentError.unsafePath }
    if metadata.st_flags & UInt32(SF_DATALESS) != 0 { throw ContentError.cloudFileUnavailable }
  }

  static func sourceReadError(_ code: Int32) -> ContentError {
    switch code {
    case ELOOP: .unsafePath
    case EACCES, EPERM: .sourcePermissionDenied
    case ENOENT, ENOTDIR: .sourceMissing
    default: .unreadableFile
    }
  }

  // Foundation may retain these root-owned macOS aliases even after resolvingSymlinksInPath.
  // Expand only the three fixed system aliases; never resolve user-controlled path components.
  private static func sourcePath(_ url: URL) -> String {
    let path = url.path
    for alias in ["/var", "/tmp", "/etc"] {
      if path == alias || path.hasPrefix(alias + "/") { return "/private" + path }
    }
    return path
  }

  private static func diagnosticPath(_ path: String, selected url: URL) -> String {
    if sourcePath(url) == "/private" + url.path, path.hasPrefix("/private/") {
      return String(path.dropFirst("/private".count))
    }
    return path
  }

  private static func firstSymlink(in path: String) -> String? {
    var prefix = ""
    for component in path.split(separator: "/") {
      prefix += "/" + component
      var metadata = stat()
      guard lstat(prefix, &metadata) == 0 else { return nil }
      if metadata.st_mode & S_IFMT == S_IFLNK { return prefix }
    }
    return nil
  }

  public static func readZIP(_ data: Data, limits: ImportLimits = .default) throws -> [ImportedFile] {
    try validate(limits)
    var registry = PathRegistry()
    var budget = Budget()
    return try readArchive(data, limits: limits, registry: &registry, budget: &budget)
  }

  /// Preflight all paths, sizes, records and descriptors before allocating decompression output.
  private static func readArchive(
    _ data: Data, limits: ImportLimits, registry: inout PathRegistry, budget: inout Budget,
    source: String? = nil, progress: ProgressHandler? = nil
  ) throws -> [ImportedFile] {
    guard data.count >= 22, data.count <= limits.maximumArchiveBytes else {
      throw ContentError.invalidArchive
    }
    let bytes = [UInt8](data)
    func u16(_ offset: Int) throws -> Int {
      guard offset >= 0, offset <= bytes.count - 2 else { throw ContentError.invalidArchive }
      return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
    }
    func u32(_ offset: Int) throws -> Int { try u16(offset) | (u16(offset + 2) << 16) }
    func validateExtra(_ range: Range<Int>, name: Data) throws {
      var cursor = range.lowerBound
      var seen = Set<Int>()
      while cursor < range.upperBound {
        guard cursor + 4 <= range.upperBound else { throw ContentError.invalidArchive }
        let kind = try u16(cursor)
        let length = try u16(cursor + 2)
        let start = cursor + 4
        guard length <= range.upperBound - start, seen.insert(kind).inserted else {
          throw ContentError.invalidArchive
        }
        if kind == 0x0001 { throw ContentError.unsupportedArchive }
        if kind == 0x7075 {
          guard length >= 5, bytes[start] == 1,
            try u32(start + 1) == Int(crc(name)),
            Data(bytes[(start + 5)..<(start + length)]) == name
          else { throw ContentError.unsafePath }
        }
        cursor = start + length
      }
    }
    var end: Int?
    for index in stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1) {
      if try u32(index) == 0x0605_4b50, try index + 22 + u16(index + 20) == bytes.count {
        end = index
        break
      }
    }
    guard let end else { throw ContentError.invalidArchive }
    let count = try u16(end + 10)
    guard try u16(end + 4) == 0, try u16(end + 6) == 0,
      try u16(end + 8) == count, count != 0xffff
    else { throw ContentError.unsupportedArchive }
    guard count <= limits.maximumFiles - budget.entries else { throw ContentError.limitExceeded }
    let directorySize = try u32(end + 12)
    var cursor = try u32(end + 16)
    let directoryStart = cursor
    guard directorySize <= end, cursor + directorySize == end else {
      throw ContentError.invalidArchive
    }
    var entries: [ZIPEntry] = []
    progress?(WorkProgress(.unpackingArchive, completed: 0, total: count, unit: .entries))
    for entryIndex in 0..<count {
      var diagnostic = (source ?? "ZIP") + " → #" + String(entryIndex + 1)
      do {
        guard cursor + 46 <= end, try u32(cursor) == 0x0201_4b50 else {
          throw ContentError.invalidArchive
        }
        let version = try u16(cursor + 6)
        let flags = try u16(cursor + 8)
        let method = try u16(cursor + 10)
        let checksum = UInt32(try u32(cursor + 16))
        let compressedSize = try u32(cursor + 20)
        let size = try u32(cursor + 24)
        let nameSize = try u16(cursor + 28)
        let extraSize = try u16(cursor + 30)
        let commentSize = try u16(cursor + 32)
        let attributes = try u32(cursor + 38)
        let local = try u32(cursor + 42)
        guard version <= 20, flags & ~0x080e == 0, [0, 8].contains(method),
          method == 8 || flags & 6 == 0,
          size != 0xffff_ffff, compressedSize != 0xffff_ffff, local != 0xffff_ffff,
          try u16(cursor + 34) == 0
        else { throw ContentError.unsupportedArchive }
        let extraStart = cursor + 46 + nameSize
        let entryEnd = extraStart + extraSize + commentSize
        guard nameSize > 0, entryEnd <= end else { throw ContentError.invalidArchive }
        let rawName = Data(bytes[(cursor + 46)..<extraStart])
        guard let name = String(data: rawName, encoding: .utf8) else { throw ContentError.unsafePath }
        diagnostic = (source ?? "ZIP") + " → " + name
        let directory = name.hasSuffix("/")
        let path = try safePath(directory ? String(name.dropLast()) : name)
        try validateExtra(extraStart..<(extraStart + extraSize), name: rawName)
        try budget.visit(limits: limits)
        try registry.register(path, directory: directory, maximumNodes: limits.maximumFiles)
        let unixType = (attributes >> 16) & 0xf000
        guard unixType == 0 || unixType == 0x8000 || (directory && unixType == 0x4000),
          attributes & 0x10 == 0 || directory
        else {
          if source != nil {
            throw ImportFailure(.unsafePath, location: diagnostic, symbolicLink: unixType == 0xa000)
          }
          throw ContentError.unsafePath
        }
        if directory {
          guard size == 0 else { throw ContentError.invalidArchive }
        } else {
          try budget.reserve(size, limits: limits)
        }
        guard local + 30 <= directoryStart,
          try u32(local) == 0x0403_4b50, try u16(local + 4) == version,
          try u16(local + 6) == flags, try u16(local + 8) == method
        else { throw ContentError.invalidArchive }
        let localNameSize = try u16(local + 26)
        let localExtraSize = try u16(local + 28)
        let localExtraStart = local + 30 + localNameSize
        let payloadStart = localExtraStart + localExtraSize
        guard payloadStart <= directoryStart, compressedSize <= directoryStart - payloadStart,
          localNameSize == nameSize,
          Data(bytes[(local + 30)..<localExtraStart]) == rawName
        else { throw ContentError.invalidArchive }
        try validateExtra(localExtraStart..<payloadStart, name: rawName)
        var recordEnd = payloadStart + compressedSize
        if flags & 8 == 0 {
          guard try u32(local + 14) == Int(checksum), try u32(local + 18) == compressedSize,
            try u32(local + 22) == size
          else { throw ContentError.invalidArchive }
        } else {
          guard try [0, Int(checksum)].contains(u32(local + 14)),
            try [0, compressedSize].contains(u32(local + 18)),
            try [0, size].contains(u32(local + 22))
          else { throw ContentError.invalidArchive }
          // Both classic descriptor encodings are valid, including a CRC equal to the signature.
          let candidates = [recordEnd, recordEnd + 4]
          var descriptorEnd: Int?
          for start in candidates {
            guard start + 12 <= directoryStart,
              try start == recordEnd || u32(recordEnd) == 0x0807_4b50
            else { continue }
            if try u32(start) == Int(checksum), try u32(start + 4) == compressedSize,
              try u32(start + 8) == size
            {
              descriptorEnd = start + 12
              break
            }
          }
          guard let descriptorEnd else { throw ContentError.invalidArchive }
          recordEnd = descriptorEnd
        }
        entries.append(
          ZIPEntry(
            path: path, directory: directory, method: method, checksum: checksum, size: size,
            payload: payloadStart..<(payloadStart + compressedSize), record: local..<recordEnd))
        cursor = entryEnd
      } catch {
        if source != nil { throw ImportFailure.contextualize(error, at: diagnostic) }
        throw error
      }
    }
    guard cursor == end else { throw ContentError.invalidArchive }
    let ordered = entries.sorted { $0.record.lowerBound < $1.record.lowerBound }
    for index in 1..<max(1, ordered.count) {
      guard ordered[index - 1].record.upperBound <= ordered[index].record.lowerBound else {
        throw ContentError.invalidArchive
      }
    }
    var files: [ImportedFile] = []
    for (index, entry) in entries.enumerated() {
      do {
        let content: Data
        if entry.method == 0 {
          guard entry.payload.count == entry.size else { throw ContentError.invalidArchive }
          content = Data(bytes[entry.payload])
        } else {
          var output = [UInt8](repeating: 0, count: max(1, entry.size))
          let result = bytes.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { buffer in
              sandbox_inflate(
                input.baseAddress?.advanced(by: entry.payload.lowerBound), UInt32(entry.payload.count),
                buffer.baseAddress, UInt32(entry.size))
            }
          }
          guard result == Z_OK else { throw ContentError.invalidArchive }
          content = Data(output.prefix(entry.size))
        }
        guard crc(content) == entry.checksum else { throw ContentError.invalidArchive }
        if !entry.directory { files.append(ImportedFile(path: entry.path, data: content)) }
        progress?(
          WorkProgress(
            .unpackingArchive, completed: index + 1, total: entries.count, unit: .entries,
            path: ImportFailure.displayPath(entry.path)))
      } catch {
        if let source { throw ImportFailure.contextualize(error, at: source + " → " + entry.path) }
        throw error
      }
    }
    return files.sorted { $0.path < $1.path }
  }

  private static func crc(_ data: Data) -> UInt32 {
    data.withUnsafeBytes { buffer in
      sandbox_crc32(buffer.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count))
    }
  }

  public static func safePath(_ path: String) throws -> String {
    guard path.utf8.count <= 1_024 else { throw ContentError.unsafePath }
    let normalized = path.precomposedStringWithCanonicalMapping
    guard !normalized.isEmpty, normalized.utf8.count <= 1_024, !normalized.hasPrefix("/"),
      !normalized.contains("\\"), !normalized.contains(":"),
      !normalized.unicodeScalars.contains(where: {
        CharacterSet.controlCharacters.contains($0)
          || (0x202a...0x202e).contains($0.value) || (0x2066...0x2069).contains($0.value)
      })
    else { throw ContentError.unsafePath }
    let components = normalized.split(separator: "/", omittingEmptySubsequences: false)
    guard components.count <= 64,
      components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 })
    else { throw ContentError.unsafePath }
    return normalized
  }

  private static func walk(
    descriptor: Int32, prefix: String, limits: ImportLimits, files: inout [ImportedFile],
    registry: inout PathRegistry, budget: inout Budget, options: ImportOptions,
    rules inheritedRules: GitIgnoreRules, ignoreBase: String, sourceBase: String,
    ignoreBudget: inout GitIgnoreBudget, progress: ProgressHandler?
  ) throws {
    var rules = inheritedRules
    var ruleData: Data?
    let relativeDirectory = prefix == ignoreBase ? "" : String(prefix.dropFirst(ignoreBase.count + 1))
    if options.respectGitignore {
      do {
        var metadata = stat()
        if fstatat(descriptor, ".gitignore", &metadata, AT_SYMLINK_NOFOLLOW) == 0 {
          if metadata.st_mode & S_IFMT == S_IFLNK {
            throw ImportFailure(
              .unsafePath, location: sourceBase + "/" + prefix + "/.gitignore", symbolicLink: true)
          }
          try requireLocalContent(metadata)
          let ruleFile = openat(descriptor, ".gitignore", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
          guard ruleFile >= 0 else { throw sourceReadError(errno) }
          defer { close(ruleFile) }
          ruleData = try readFile(descriptor: ruleFile, maximumBytes: GitIgnoreBudget.maximumFileBytes)
          try rules.append(ruleData!, base: relativeDirectory, budget: &ignoreBudget)
        } else if errno != ENOENT {
          throw sourceReadError(errno)
        }
      } catch { throw ImportFailure.contextualize(error, at: sourceBase + "/" + prefix + "/.gitignore") }
    }
    progress?(
      WorkProgress(
        .scanningSources, completed: budget.entries, unit: .entries,
        path: ImportFailure.displayPath(prefix)))
    let copy = fcntl(descriptor, F_DUPFD_CLOEXEC, 0)
    guard copy >= 0 else { throw sourceReadError(errno) }
    guard let directory = fdopendir(copy) else {
      let code = errno
      close(copy)
      throw sourceReadError(code)
    }
    defer { closedir(directory) }
    while true {
      errno = 0
      guard let entry = readdir(directory) else {
        if errno != 0 { throw sourceReadError(errno) }
        break
      }
      let decodedName = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
          String(validatingCString: $0)
        }
      }
      guard let name = decodedName else {
        throw ImportFailure(.unsafePath, location: sourceBase + "/" + prefix + " / <invalid UTF-8 entry>")
      }
      if name == "." || name == ".." { continue }
      do {
        try budget.visit(limits: limits)
        let path = try safePath(prefix + "/" + name)
        var childMetadata = stat()
        guard fstatat(descriptor, name, &childMetadata, AT_SYMLINK_NOFOLLOW) == 0 else {
          throw sourceReadError(errno)
        }
        let isDirectory = childMetadata.st_mode & S_IFMT == S_IFDIR
        let relative = String(path.dropFirst(ignoreBase.count + 1))
        if options.excludeGitMetadata && name == ".git" { continue }
        if try options.respectGitignore
          && (rules.excludes(relative, directory: isDirectory, budget: &ignoreBudget))
        {
          continue
        }
        if childMetadata.st_mode & S_IFMT == S_IFLNK {
          throw ImportFailure(.unsafePath, location: sourceBase + "/" + path, symbolicLink: true)
        }
        try requireLocalContent(childMetadata)
        let child = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard child >= 0 else { throw sourceReadError(errno) }
        defer { close(child) }
        var metadata = stat()
        guard fstat(child, &metadata) == 0 else { throw sourceReadError(errno) }
        try requireLocalContent(metadata)
        switch metadata.st_mode & S_IFMT {
        case S_IFDIR:
          try registry.register(path, directory: true, maximumNodes: limits.maximumFiles)
          try walk(
            descriptor: child, prefix: path, limits: limits, files: &files,
            registry: &registry, budget: &budget, options: options, rules: rules, ignoreBase: ignoreBase,
            sourceBase: sourceBase, ignoreBudget: &ignoreBudget, progress: progress)
        case S_IFREG:
          try registry.register(path, directory: false, maximumNodes: limits.maximumFiles)
          let data = try readFile(
            descriptor: child,
            maximumBytes: min(limits.maximumFileBytes, limits.maximumTotalBytes - budget.bytes), path: path,
            progress: progress)
          if name == ".gitignore", let ruleData, data != ruleData { throw ContentError.sourceChanged }
          try budget.reserve(data.count, limits: limits)
          files.append(ImportedFile(path: path, data: data))
        default:
          throw ContentError.unsupportedFile
        }
      } catch { throw ImportFailure.contextualize(error, at: sourceBase + "/" + prefix + "/" + name) }
    }
  }

  private static func readFile(
    descriptor: Int32, maximumBytes: Int, path: String? = nil,
    progress: ProgressHandler? = nil
  ) throws -> Data {
    var before = stat()
    guard fstat(descriptor, &before) == 0 else { throw sourceReadError(errno) }
    try requireLocalContent(before)
    guard before.st_mode & S_IFMT == S_IFREG else {
      throw ContentError.unsupportedFile
    }
    guard before.st_size >= 0, before.st_size <= maximumBytes else {
      throw ContentError.limitExceeded
    }
    progress?(
      WorkProgress(
        .readingSource, completed: 0, total: Int(before.st_size), unit: .bytes,
        path: path.map(ImportFailure.displayPath)))
    var data = Data()
    var chunk = [UInt8](repeating: 0, count: 64 * 1_024)
    while true {
      let count = read(descriptor, &chunk, chunk.count)
      if count == 0 { break }
      if count < 0 {
        if errno == EINTR { continue }
        throw sourceReadError(errno)
      }
      guard count <= maximumBytes - data.count else { throw ContentError.limitExceeded }
      data.append(contentsOf: chunk.prefix(count))
      progress?(
        WorkProgress(
          .readingSource, completed: data.count, total: Int(before.st_size), unit: .bytes,
          path: path.map(ImportFailure.displayPath)))
    }
    var after = stat()
    guard fstat(descriptor, &after) == 0 else { throw sourceReadError(errno) }
    guard before.st_size == after.st_size,
      Int64(data.count) == before.st_size,
      before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
      before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
      before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
      before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec
    else { throw ContentError.sourceChanged }
    return data
  }
}
