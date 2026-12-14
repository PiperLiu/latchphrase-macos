import Darwin
import Foundation

/// A private, bounded local stream. No TCP fallback, path arguments or project identifiers.
enum AgentChannel {
  static let defaultNumber = 47_291
  static let numbers = 1024...65535
  static let maximumText = 256 * 1024
  static let maximumFrame = maximumText + 64

  enum Failure: Error { case unavailable, invalid }

  static func number(_ text: String) -> Int? {
    guard text.utf8.count <= 5, let value = Int(text), String(value) == text, numbers.contains(value)
    else { return nil }
    return value
  }

  private static func path(_ number: Int) throws -> String {
    guard numbers.contains(number) else { throw Failure.invalid }
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("lp\(number)").path
    guard path.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else {
      throw Failure.unavailable
    }
    return path
  }

  private static func socketDescriptor() throws -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw Failure.unavailable }
    do { try configure(fd); return fd } catch { close(fd); throw error }
  }

  private static func configure(_ fd: Int32) throws {
    var yes: Int32 = 1
    guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
      setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout.size(ofValue: yes))) == 0
    else { throw Failure.unavailable }
  }

  private static func atAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32)
    -> Int32
  {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    return withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
  }

  private static func checkPeer(_ fd: Int32) throws {
    var uid: uid_t = 0
    var gid: gid_t = 0
    guard getpeereid(fd, &uid, &gid) == 0, uid == geteuid() else { throw Failure.unavailable }
  }

  /// Never wait for I/O on the UI thread. Bound the entire frame, including short reads and writes.
  private struct Stream {
    let fd: Int32
    let deadline = ContinuousClock.now.advanced(by: .seconds(2))

    func wait(_ events: Int32) throws {
      let remaining = ContinuousClock.now.duration(to: deadline).components
      let ms = remaining.seconds * 1000 + remaining.attoseconds / 1_000_000_000_000_000
      var item = pollfd(fd: fd, events: Int16(events), revents: 0)
      guard ms > 0, poll(&item, 1, Int32(ms)) == 1, item.revents & Int16(events) != 0 else {
        throw Failure.unavailable
      }
    }

    func sendFrame(_ data: Data) throws {
      guard !data.isEmpty, data.count <= maximumFrame else { throw Failure.invalid }
      var length = UInt32(data.count).bigEndian
      let frame = withUnsafeBytes(of: &length) { Data($0) } + data
      try frame.withUnsafeBytes { buffer in
        var offset = 0
        while offset < buffer.count {
          try wait(POLLOUT)
          let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
          guard count > 0 else { throw Failure.unavailable }
          offset += count
        }
      }
    }

    func receive(limit: Int) throws -> Data {
      let size = try read(4).reduce(0) { ($0 << 8) | Int($1) }
      guard size > 0, size <= limit else { throw Failure.invalid }
      return try read(size)
    }

    private func read(_ size: Int) throws -> Data {
      var result = Data(count: size)
      try result.withUnsafeMutableBytes { buffer in
        var offset = 0
        while offset < size {
          try wait(POLLIN)
          let count = Darwin.read(fd, buffer.baseAddress!.advanced(by: offset), size - offset)
          guard count > 0 else { throw Failure.unavailable }
          offset += count
        }
      }
      return result
    }
  }

  static func exchange(_ request: Data, channel: Int) throws -> Data {
    let path = try path(channel)
    let fd = try socketDescriptor()
    defer { close(fd) }
    let stream = Stream(fd: fd)
    if atAddress(path, { connect(fd, $0, $1) }) != 0 {
      guard errno == EINPROGRESS else { throw Failure.unavailable }
      try stream.wait(POLLOUT)
    }
    try checkPeer(fd)
    try stream.sendFrame(request)
    return try stream.receive(limit: maximumFrame)
  }

  /// Only remove the socket created by this instance. A second workspace cannot take over a channel.
  final class Listener {
    private let source: DispatchSourceRead
    private let path: String
    private let node: ino_t

    init(channel: Int, respond: @escaping @MainActor @Sendable (Data) -> Data?) throws {
      let location = try AgentChannel.path(channel)
      let fd = try socketDescriptor()
      var info = stat()
      guard atAddress(location, { bind(fd, $0, $1) }) == 0, lstat(location, &info) == 0 else {
        close(fd); throw Failure.unavailable
      }
      guard fchmodat(AT_FDCWD, location, 0o600, AT_SYMLINK_NOFOLLOW) == 0, listen(fd, 4) == 0 else {
        close(fd); unlink(location); throw Failure.unavailable
      }
      path = location
      node = info.st_ino
      let queue = DispatchQueue(label: "Latchphrase.AgentChannel")
      source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
      source.setCancelHandler { close(fd) }
      source.setEventHandler {
        let peer = accept(fd, nil, nil)
        guard peer >= 0 else { return }
        defer { close(peer) }
        do {
          try checkPeer(peer)
          try configure(peer)
          let stream = Stream(fd: peer)
          let request = try stream.receive(limit: 33)
          guard let reply = DispatchQueue.main.sync(execute: { respond(request) }) else { return }
          try stream.sendFrame(reply)
        } catch { return }
      }
      source.resume()
    }

    deinit {
      source.cancel()
      var info = stat()
      if lstat(path, &info) == 0, info.st_ino == node, info.st_mode & S_IFMT == S_IFSOCK {
        unlink(path)
      }
    }
  }
}
