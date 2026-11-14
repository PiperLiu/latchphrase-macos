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
  public init() {}

  public func upload(package: Data, to url: URL, allowedHosts: [String]) async throws -> UploadReceipt {
    let host = try NetworkPolicy.validate(url, allowedHosts: allowedHosts)
    guard !package.isEmpty, package.count <= NetworkPolicy.maxPackageBytes else {
      throw NetworkPolicyError.invalidPackage
    }
    let service = Bundle.main.bundleURL.appendingPathComponent(
      "Contents/XPCServices/NetworkBroker.xpc")
    let requirement = try PeerIdentity.requirement(for: service)
    let connection = NSXPCConnection(serviceName: Self.serviceName)
    connection.setCodeSigningRequirement(requirement)
    connection.remoteObjectInterface = NSXPCInterface(with: NetworkBrokerProtocol.self)
    connection.resume()
    defer { connection.invalidate() }
    let status: Int = try await withCheckedThrowingContinuation { continuation in
      let completion = OneShotReply(continuation)
      connection.invalidationHandler = { completion.finish(.failure(NetworkPolicyError.brokerUnavailable)) }
      connection.interruptionHandler = { completion.finish(.failure(NetworkPolicyError.brokerUnavailable)) }
      guard
        let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
          completion.finish(.failure(NetworkPolicyError.brokerUnavailable))
        }) as? NetworkBrokerProtocol
      else {
        completion.finish(.failure(NetworkPolicyError.brokerUnavailable))
        return
      }
      proxy.upload(package, destination: url.absoluteString, allowedHosts: allowedHosts) { status, error in
        if error != nil {
          completion.finish(.failure(NetworkPolicyError.uploadFailed(status)))
        } else {
          completion.finish(.success(status))
        }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + 75) {
        completion.finish(.failure(NetworkPolicyError.brokerUnavailable))
      }
    }
    return UploadReceipt(host: host, byteCount: package.count, statusCode: status)
  }
}

private final class OneShotReply: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Int, Error>?
  init(_ continuation: CheckedContinuation<Int, Error>) { self.continuation = continuation }
  func finish(_ result: Result<Int, Error>) {
    lock.lock()
    let pending = continuation
    continuation = nil
    lock.unlock()
    pending?.resume(with: result)
  }
}
