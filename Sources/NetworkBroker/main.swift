import Foundation
import NetworkBridge
import NetworkPolicy

private final class ReplyBox: @unchecked Sendable {
  let reply: (Int, String?) -> Void
  init(_ reply: @escaping (Int, String?) -> Void) { self.reply = reply }
}

/// Only this isolated process has an outbound network entitlement. It never opens vault files.
private final class Broker: NSObject, NetworkBrokerProtocol, @unchecked Sendable {
  private let gate = NSLock()
  private var busy = false

  func upload(
    _ package: Data, destination: String, allowedHosts: [String],
    withReply reply: @escaping (Int, String?) -> Void
  ) {
    do {
      guard let url = URL(string: destination) else { throw NetworkPolicyError.insecureURL }
      _ = try NetworkPolicy.validate(url, allowedHosts: allowedHosts)
      try NetworkPolicy.validatePackage(package)
      gate.lock()
      guard !busy else {
        gate.unlock()
        reply(0, "Another upload is in progress.")
        return
      }
      busy = true
      gate.unlock()
      let replyBox = ReplyBox(reply)
      let operation = UploadOperation { [weak self] status, error in
        self?.gate.lock()
        self?.busy = false
        self?.gate.unlock()
        replyBox.reply(status, error)
      }
      operation.start(package, to: url)
    } catch {
      reply(0, "The upload was blocked by policy.")
    }
  }
}

private final class UploadOperation: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private var session: URLSession?
  private var status = 0
  private let completion: @Sendable (Int, String?) -> Void

  init(completion: @escaping @Sendable (Int, String?) -> Void) { self.completion = completion }

  func start(_ data: Data, to url: URL) {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
    configuration.timeoutIntervalForRequest = 30
    configuration.timeoutIntervalForResource = 60
    configuration.waitsForConnectivity = false
    configuration.connectionProxyDictionary = [:]
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 1
    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    self.session = session
    var request = URLRequest(url: url)
    request.httpMethod = "PUT"
    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    request.setValue(String(data.count), forHTTPHeaderField: "Content-Length")
    session.uploadTask(with: request, from: data).resume()
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) { completionHandler(nil) }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
  ) {
    status = (response as? HTTPURLResponse)?.statusCode ?? 0
    completionHandler(.allow)
  }

  // Discard response bodies without storing them or letting them grow in memory.
  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {}

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
      completionHandler(.performDefaultHandling, nil)
    } else {
      completionHandler(.cancelAuthenticationChallenge, nil)
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    let accepted = error == nil && (200...299).contains(status)
    completion(status, accepted ? nil : "Upload failed; the encrypted project remains on this Mac.")
    session.finishTasksAndInvalidate()
    self.session = nil
  }
}

private final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
    guard
      let requirement = Bundle.main.object(forInfoDictionaryKey: "LatchphraseClientRequirement") as? String,
      !requirement.isEmpty
    else { return false }
    connection.setCodeSigningRequirement(requirement)
    connection.exportedInterface = NSXPCInterface(with: NetworkBrokerProtocol.self)
    connection.exportedObject = Broker()
    connection.resume()
    return true
  }
}

private let delegate = ListenerDelegate()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
