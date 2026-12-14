import Foundation

/// Owns an ephemeral session. Cancellation is safe before start and before/after a late callback.
final class UploadOperation: NSObject, UploadTransport, URLSessionDataDelegate, @unchecked Sendable {
  private let gate = NSLock()
  private let configuration: URLSessionConfiguration
  private var session: URLSession?
  private var finished = false
  private var started = false
  private var status = 0
  private var responseBytes = 0
  private let completion: UploadCompletion

  init(configuration: URLSessionConfiguration = .ephemeral, completion: @escaping UploadCompletion) {
    self.configuration = configuration
    self.completion = completion
  }

  func start(_ data: Data, to url: URL) {
    guard gate.withLock({ !finished && !started }) else { return }
    let configuration = configuration.copy() as! URLSessionConfiguration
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
    var request = URLRequest(url: url)
    request.httpMethod = "PUT"
    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    request.setValue(String(data.count), forHTTPHeaderField: "Content-Length")
    let task: URLSessionUploadTask? = gate.withLock {
      guard !finished, !started else { return nil }
      started = true
      self.session = session
      return session.uploadTask(with: request, from: data)
    }
    guard let task else { session.invalidateAndCancel(); return }
    task.resume()
  }

  func cancel() { finish(status: 0, error: "The upload was cancelled.") }

  private func finish(status: Int, error: String?) {
    let outcome: (Bool, URLSession?) = gate.withLock {
      guard !finished else { return (false, nil) }
      finished = true
      let active = session
      session = nil
      return (true, active)
    }
    guard outcome.0 else { return }
    outcome.1?.invalidateAndCancel()
    completion(status, error)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) { completionHandler(nil) }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
  ) {
    gate.withLock { status = (response as? HTTPURLResponse)?.statusCode ?? 0 }
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    let excessive = gate.withLock {
      responseBytes += data.count
      return responseBytes > 64 * 1024
    }
    if excessive { finish(status: 0, error: "The upload response exceeded its limit.") }
  }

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
    let status = gate.withLock { self.status }
    let accepted = error == nil && (200...299).contains(status)
    finish(status: status, error: accepted ? nil : "The upload did not complete.")
  }

  func urlSession(_ session: URLSession, didBecomeInvalidWithError error: Error?) {
    finish(status: 0, error: "The upload session ended.")
  }
}
