import Foundation

/// Covers cancellation before registration, timeout, interruption, and a late reply exactly once.
final class UploadLifetime: @unchecked Sendable {
  private let gate = NSLock()
  private var continuation: CheckedContinuation<Int, Error>?
  private var result: Result<Int, Error>?
  private var invalidate: (@Sendable () -> Void)?

  var isFinished: Bool {
    gate.lock()
    defer { gate.unlock() }
    return result != nil
  }

  func setInvalidation(_ action: @escaping @Sendable () -> Void) -> Bool {
    gate.lock()
    let active = result == nil
    if active { invalidate = action }
    gate.unlock()
    if !active { action() }
    return active
  }

  func install(_ continuation: CheckedContinuation<Int, Error>) {
    gate.lock()
    let completed = result
    if completed == nil { self.continuation = continuation }
    gate.unlock()
    if let completed { continuation.resume(with: completed) }
  }

  func cancel() { finish(.failure(CancellationError())) }

  func finish(_ outcome: Result<Int, Error>) {
    gate.lock()
    guard result == nil else { gate.unlock(); return }
    result = outcome
    let pending = continuation
    continuation = nil
    let action = invalidate
    invalidate = nil
    gate.unlock()
    action?()
    pending?.resume(with: outcome)
  }
}
