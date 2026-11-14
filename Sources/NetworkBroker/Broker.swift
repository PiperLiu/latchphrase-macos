import Foundation
import NetworkBridge
import NetworkPolicy

typealias UploadCompletion = @Sendable (Int, String?) -> Void

protocol UploadTransport: AnyObject, Sendable {
  func start(_ data: Data, to url: URL)
  func cancel()
}

private final class ReplyBox: @unchecked Sendable {
  let reply: (Int, String?) -> Void
  init(_ reply: @escaping (Int, String?) -> Void) { self.reply = reply }
}

/// Owns exactly one operation per XPC connection and cancels it when the connection goes away.
final class Broker: NSObject, NetworkBrokerProtocol, @unchecked Sendable {
  private let gate = NSLock()
  private var active: (id: UUID, operation: any UploadTransport)?
  private var invalidated = false
  private let makeOperation: @Sendable (@escaping UploadCompletion) -> any UploadTransport

  init(
    makeOperation: @escaping @Sendable (@escaping UploadCompletion) -> any UploadTransport = {
      UploadOperation(completion: $0)
    }
  ) {
    self.makeOperation = makeOperation
  }

  func cancel() {
    let operation = gate.withLock {
      invalidated = true
      let operation = active?.operation
      active = nil
      return operation
    }
    operation?.cancel()
  }

  func upload(
    _ package: Data, destination: String, allowedHosts: [String],
    withReply reply: @escaping (Int, String?) -> Void
  ) {
    guard gate.withLock({ !invalidated && active == nil }) else {
      reply(0, "The upload connection is closed or already busy.")
      return
    }
    do {
      guard let url = URL(string: destination) else { throw NetworkPolicyError.insecureURL }
      _ = try NetworkPolicy.validate(url, allowedHosts: allowedHosts)
      let validated = try NetworkPolicy.validatedPackage(package)
      let id = UUID()
      let replyBox = ReplyBox(reply)
      let operation = makeOperation { [weak self] status, error in
        self?.gate.withLock {
          if self?.active?.id == id { self?.active = nil }
        }
        replyBox.reply(status, error)
      }
      let accepted = gate.withLock {
        guard !invalidated, active == nil else { return false }
        active = (id, operation)
        return true
      }
      guard accepted else {
        reply(0, "The upload connection is closed or already busy.")
        return
      }
      operation.start(validated, to: url)
    } catch {
      reply(0, "The upload was blocked by policy.")
    }
  }
}
