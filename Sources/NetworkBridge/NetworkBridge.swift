import Foundation
import NetworkPolicy

@objc public protocol NetworkBrokerProtocol {
  func upload(
    _ package: Data, destination: String, allowedHosts: [String],
    withReply reply: @escaping (Int, String?) -> Void)
}

/// The UI process never creates a URLSession and never receives a network entitlement.
public final class BrokerClient: @unchecked Sendable {
  public static let serviceName = "dev.piperliu.latchphrase.NetworkBroker"
  public static var uploadsEnabled: Bool {
    Bundle.main.object(forInfoDictionaryKey: "LatchphraseNetworkUploadsEnabled") as? Bool == true
  }
  private let gate = NSLock()
  private var requests: [UUID: UploadLifetime] = [:]

  public init() {}

  /// Immediately invalidates this client's outstanding connections. The helper cancels their transfers.
  public func cancelAll() {
    gate.lock()
    let active = Array(requests.values)
    gate.unlock()
    active.forEach { $0.cancel() }
  }

  public func upload(package: Data, to url: URL, allowedHosts: [String]) async throws -> UploadReceipt {
    let id = UUID()
    let lifetime = UploadLifetime()
    gate.withLock { requests[id] = lifetime }
    defer {
      lifetime.cancel()
      _ = gate.withLock { requests.removeValue(forKey: id) }
    }
    return try await withTaskCancellationHandler {
      try Task.checkCancellation()
      guard Self.uploadsEnabled else { throw NetworkPolicyError.uploadUnavailable }
      let host = try NetworkPolicy.validate(url, allowedHosts: allowedHosts)
      let validated = try NetworkPolicy.validatedPackage(package)
      try Task.checkCancellation()
      guard !lifetime.isFinished else { throw CancellationError() }
      let service = Bundle.main.bundleURL.appendingPathComponent(
        "Contents/XPCServices/NetworkBroker.xpc")
      let requirement = try PeerIdentity.requirement(for: service)
      let connection = NSXPCConnection(serviceName: Self.serviceName)
      connection.setCodeSigningRequirement(requirement)
      connection.remoteObjectInterface = NSXPCInterface(with: NetworkBrokerProtocol.self)
      let handle = ConnectionHandle(connection)
      guard lifetime.setInvalidation({ handle.invalidate() }) else { throw CancellationError() }
      let status: Int = try await withCheckedThrowingContinuation { continuation in
        lifetime.install(continuation)
        guard !lifetime.isFinished else { return }
        connection.invalidationHandler = {
          lifetime.finish(.failure(NetworkPolicyError.brokerUnavailable))
        }
        connection.interruptionHandler = {
          lifetime.finish(.failure(NetworkPolicyError.brokerUnavailable))
        }
        connection.resume()
        guard !lifetime.isFinished,
          let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
            lifetime.finish(.failure(NetworkPolicyError.brokerUnavailable))
          }) as? NetworkBrokerProtocol
        else {
          lifetime.finish(.failure(NetworkPolicyError.brokerUnavailable))
          return
        }
        proxy.upload(validated, destination: url.absoluteString, allowedHosts: allowedHosts) {
          status, error in
          lifetime.finish(error == nil ? .success(status) : .failure(NetworkPolicyError.uploadFailed(status)))
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 75) {
          lifetime.finish(.failure(NetworkPolicyError.brokerUnavailable))
        }
      }
      try Task.checkCancellation()
      return UploadReceipt(host: host, byteCount: validated.count, statusCode: status)
    } onCancel: {
      lifetime.cancel()
    }
  }
}

/// NSXPCConnection supports invalidation from another thread; confine this unchecked bridge to that operation.
private final class ConnectionHandle: @unchecked Sendable {
  private let connection: NSXPCConnection
  init(_ connection: NSXPCConnection) { self.connection = connection }
  func invalidate() { connection.invalidate() }
}
