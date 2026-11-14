import CZlib
import Darwin
import Foundation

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
  case duplicatePath
  case limitExceeded
  case invalidArchive
  case unsupportedArchive
  case invalidSelection
  case invalidEnvelope

  public var errorDescription: String? {
    switch self {
    case .unsafePath: "A file path is unsafe or contains a symbolic link."
    case .unsupportedFile: "Only regular files and folders can be imported."
    case .unreadableFile: "A source file could not be read. Download cloud files before importing."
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
  /// Source files remain at their original locations. No extracted file is written to disk.
  public static func load(urls: [URL], limits: ImportLimits = .default) throws -> [ImportedFile] {
    var imported: [ImportedFile] = []
    var paths = Set<String>()
    var totalBytes = 0
    var visitedItems = 0
    for url in urls {
      guard url.isFileURL else { throw ContentError.unsafePath }
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
      guard descriptor >= 0 else { throw ContentError.unreadableFile }
      defer { close(descriptor) }
      let path = try safePath(url.lastPathComponent)
      var metadata = stat()
      guard fstat(descriptor, &metadata) == 0 else { throw ContentError.unreadableFile }
      if metadata.st_mode & S_IFMT == S_IFDIR {
        try walk(
          descriptor: descriptor, prefix: path, limits: limits, files: &imported,
          paths: &paths, totalBytes: &totalBytes, visitedItems: &visitedItems)
      } else if metadata.st_mode & S_IFMT == S_IFREG {
        if url.pathExtension.lowercased() == "zip" {
          let data = try readFile(descriptor: descriptor, maximumBytes: limits.maximumArchiveBytes)
          for file in try readZIP(data, limits: limits) {
            try append(file, limits: limits, files: &imported, paths: &paths, totalBytes: &totalBytes)
          }
        } else {
          let data = try readFile(descriptor: descriptor, maximumBytes: limits.maximumFileBytes)
          try append(
            ImportedFile(path: path, data: data), limits: limits, files: &imported,
            paths: &paths, totalBytes: &totalBytes)
        }
      } else {
        throw ContentError.unsupportedFile
      }
    }
    return imported.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
  }

  /// Strict ZIP reader; central-directory metadata is checked before any decompression.
  public static func readZIP(_ data: Data, limits: ImportLimits = .default) throws -> [ImportedFile] {
    guard data.count >= 22, data.count <= limits.maximumArchiveBytes else {
      throw ContentError.invalidArchive
    }
    let bytes = [UInt8](data)
    func u16(_ offset: Int) throws -> Int {
      guard offset >= 0, offset <= bytes.count - 2 else { throw ContentError.invalidArchive }
      return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
    }
    func u32(_ offset: Int) throws -> Int {
      try u16(offset) | (u16(offset + 2) << 16)
    }
    var end: Int?
    for index in stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1) {
      if try u32(index) == 0x0605_4b50,
        try index + 22 + u16(index + 20) == bytes.count
      {
        end = index
        break
      }
    }
    guard let end else { throw ContentError.invalidArchive }
    let count = try u16(end + 10)
    guard try u16(end + 4) == 0, try u16(end + 6) == 0,
      try u16(end + 8) == count, count != 0xffff
    else { throw ContentError.unsupportedArchive }
    guard count <= limits.maximumFiles else { throw ContentError.limitExceeded }
    let directorySize = try u32(end + 12)
    var cursor = try u32(end + 16)
    let directoryStart = cursor
    guard cursor >= 0, directorySize <= end, cursor + directorySize == end else {
      throw ContentError.invalidArchive
    }
    var files: [ImportedFile] = []
    var paths = Set<String>()
    var allPaths = Set<String>()
    var totalBytes = 0
    var ranges: [Range<Int>] = []
    for _ in 0..<count {
      guard cursor + 46 <= end, try u32(cursor) == 0x0201_4b50 else {
        throw ContentError.invalidArchive
      }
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
      guard flags & 0x2041 == 0, [0, 8].contains(method),
        size != 0xffff_ffff, compressedSize != 0xffff_ffff, local != 0xffff_ffff,
        try u16(cursor + 34) == 0
      else { throw ContentError.unsupportedArchive }
      let entryEnd = cursor + 46 + nameSize + extraSize + commentSize
      guard nameSize > 0, entryEnd <= end else { throw ContentError.invalidArchive }
      let rawName = Data(bytes[(cursor + 46)..<(cursor + 46 + nameSize)])
      guard let name = String(data: rawName, encoding: .utf8) else { throw ContentError.unsafePath }
      let directory = name.hasSuffix("/")
      let path = try safePath(directory ? String(name.dropLast()) : name)
      guard allPaths.insert(path.lowercased()).inserted else { throw ContentError.duplicatePath }
      let unixType = (attributes >> 16) & 0xf000
      guard unixType == 0 || unixType == 0x8000 || (directory && unixType == 0x4000) else {
        throw ContentError.unsafePath
      }
      guard size <= limits.maximumFileBytes,
        size <= limits.maximumTotalBytes - totalBytes
      else { throw ContentError.limitExceeded }
      guard local >= 0, local + 30 <= directoryStart,
        try u32(local) == 0x0403_4b50, try u16(local + 6) == flags,
        try u16(local + 8) == method
      else { throw ContentError.invalidArchive }
      let localNameSize = try u16(local + 26)
      let localExtraSize = try u16(local + 28)
      let payloadStart = local + 30 + localNameSize + localExtraSize
      guard payloadStart <= directoryStart, compressedSize <= directoryStart - payloadStart,
        localNameSize == nameSize,
        Data(bytes[(local + 30)..<(local + 30 + localNameSize)]) == rawName
      else { throw ContentError.invalidArchive }
      if flags & 8 == 0 {
        guard try u32(local + 14) == Int(checksum), try u32(local + 18) == compressedSize,
          try u32(local + 22) == size
        else { throw ContentError.invalidArchive }
      }
      let entryRange = local..<(payloadStart + compressedSize)
      guard !ranges.contains(where: { $0.overlaps(entryRange) }) else {
        throw ContentError.invalidArchive
      }
      ranges.append(entryRange)
      let compressed = Array(bytes[payloadStart..<(payloadStart + compressedSize)])
      let content: Data
      if method == 0 {
        guard compressedSize == size else { throw ContentError.invalidArchive }
        content = Data(compressed)
      } else {
        // One extra byte permits zlib to finish an empty raw stream.
        var output = [UInt8](repeating: 0, count: max(1, size))
        let result = compressed.withUnsafeBufferPointer { input in
          output.withUnsafeMutableBufferPointer { buffer in
            sandbox_inflate(input.baseAddress, UInt32(compressedSize), buffer.baseAddress, UInt32(size))
          }
        }
        guard result == Z_OK else { throw ContentError.invalidArchive }
        content = Data(output.prefix(size))
      }
      let actualCRC = content.withUnsafeBytes { buffer in
        sandbox_crc32(buffer.bindMemory(to: UInt8.self).baseAddress, UInt32(content.count))
      }
      guard actualCRC == checksum else { throw ContentError.invalidArchive }
      if directory {
        guard size == 0 else { throw ContentError.invalidArchive }
      } else {
        try append(
          ImportedFile(path: path, data: content), limits: limits, files: &files,
          paths: &paths, totalBytes: &totalBytes)
      }
      cursor = entryEnd
    }
    guard cursor == end else { throw ContentError.invalidArchive }
    return files.sorted { $0.path < $1.path }
  }

  public static func safePath(_ path: String) throws -> String {
    guard !path.isEmpty, path.utf8.count <= 1_024, !path.hasPrefix("/"),
      !path.contains("\\"), !path.contains(":"),
      !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    else { throw ContentError.unsafePath }
    let components = path.split(separator: "/", omittingEmptySubsequences: false)
    guard components.count <= 64,
      components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 })
    else { throw ContentError.unsafePath }
    return path.precomposedStringWithCanonicalMapping
  }

  private static func append(
    _ file: ImportedFile, limits: ImportLimits, files: inout [ImportedFile],
    paths: inout Set<String>, totalBytes: inout Int
  ) throws {
    let normalized = try safePath(file.path).lowercased()
    guard !paths.contains(normalized),
      !paths.contains(where: { $0.hasPrefix(normalized + "/") || normalized.hasPrefix($0 + "/") })
    else { throw ContentError.duplicatePath }
    guard files.count < limits.maximumFiles, file.data.count <= limits.maximumFileBytes,
      file.data.count <= limits.maximumTotalBytes - totalBytes
    else { throw ContentError.limitExceeded }
    paths.insert(normalized)
    totalBytes += file.data.count
    files.append(ImportedFile(path: try safePath(file.path), data: file.data))
  }

  private static func walk(
    descriptor: Int32, prefix: String, limits: ImportLimits,
    files: inout [ImportedFile], paths: inout Set<String>, totalBytes: inout Int,
    visitedItems: inout Int
  ) throws {
    let copy = dup(descriptor)
    guard copy >= 0 else { throw ContentError.unreadableFile }
    guard let directory = fdopendir(copy) else {
      close(copy)
      throw ContentError.unreadableFile
    }
    defer { closedir(directory) }
    while true {
      errno = 0
      guard let entry = readdir(directory) else {
        if errno != 0 { throw ContentError.unreadableFile }
        break
      }
      let decodedName = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
          String(validatingCString: $0)
        }
      }
      guard let name = decodedName else { throw ContentError.unsafePath }
      if name == "." || name == ".." { continue }
      visitedItems += 1
      guard visitedItems <= limits.maximumFiles else { throw ContentError.limitExceeded }
      let path = try safePath(prefix + "/" + name)
      let child = openat(descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
      guard child >= 0 else { throw ContentError.unsafePath }
      defer { close(child) }
      var metadata = stat()
      guard fstat(child, &metadata) == 0 else { throw ContentError.unreadableFile }
      switch metadata.st_mode & S_IFMT {
      case S_IFDIR:
        try walk(
          descriptor: child, prefix: path, limits: limits, files: &files,
          paths: &paths, totalBytes: &totalBytes, visitedItems: &visitedItems)
      case S_IFREG:
        let data = try readFile(descriptor: child, maximumBytes: limits.maximumFileBytes)
        try append(
          ImportedFile(path: path, data: data), limits: limits, files: &files,
          paths: &paths, totalBytes: &totalBytes)
      default:
        throw ContentError.unsupportedFile
      }
    }
  }

  private static func readFile(descriptor: Int32, maximumBytes: Int) throws -> Data {
    var metadata = stat()
    guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG else {
      throw ContentError.unsupportedFile
    }
    guard metadata.st_size >= 0, metadata.st_size <= maximumBytes else {
      throw ContentError.limitExceeded
    }
    var data = Data()
    var chunk = [UInt8](repeating: 0, count: 64 * 1_024)
    while true {
      let count = read(descriptor, &chunk, chunk.count)
      if count == 0 { break }
      if count < 0 {
        if errno == EINTR { continue }
        throw ContentError.unreadableFile
      }
      guard count <= maximumBytes - data.count else { throw ContentError.limitExceeded }
      data.append(contentsOf: chunk.prefix(count))
    }
    return data
  }
}
