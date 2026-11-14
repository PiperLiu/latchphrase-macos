import Foundation
import Testing

@testable import NetworkBridge
@testable import NetworkBroker

private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0
  var value: Int { lock.withLock { count } }
  func increment() { lock.withLock { count += 1 } }
}

@Test func cancellationBeforeContinuationAndConnectionRegistrationIsNotLost() async {
  let lifetime = UploadLifetime()
  let invalidations = Counter()
  lifetime.cancel()
  #expect(!lifetime.setInvalidation { invalidations.increment() })
  await #expect(throws: CancellationError.self) {
    try await withCheckedThrowingContinuation { lifetime.install($0) }
  }
  lifetime.finish(.success(200))
  lifetime.cancel()
  #expect(invalidations.value == 1)
}

@Test func competingReplyTimeoutAndCancellationFinishExactlyOnce() async throws {
  let lifetime = UploadLifetime()
  let invalidations = Counter()
  #expect(lifetime.setInvalidation { invalidations.increment() })
  lifetime.finish(.success(204))
  lifetime.cancel()
  lifetime.finish(.failure(CancellationError()))
  let status = try await withCheckedThrowingContinuation { lifetime.install($0) }
  #expect(status == 204)
  #expect(invalidations.value == 1)
}

private final class FakeUpload: UploadTransport, @unchecked Sendable {
  let starts = Counter()
  let cancellations = Counter()
  func start(_ data: Data, to url: URL) { starts.increment() }
  func cancel() { cancellations.increment() }
}

@Test func closedBrokerCancelsActiveOperationAndRejectsFurtherWork() throws {
  let upload = FakeUpload()
  let factories = Counter()
  let replies = Counter()
  let broker = Broker { _ in
    factories.increment(); return upload
  }
  let package = try syntheticPackage()
  broker.upload(package, destination: "https://example.com/upload", allowedHosts: ["example.com"]) { _, _ in
    replies.increment()
  }
  #expect(upload.starts.value == 1)
  broker.cancel()
  broker.cancel()
  #expect(upload.cancellations.value == 1)
  broker.upload(package, destination: "https://example.com/upload", allowedHosts: ["example.com"]) {
    _, error in
    #expect(error != nil)
    replies.increment()
  }
  #expect(upload.starts.value == 1)
  #expect(factories.value == 1)
  #expect(replies.value == 1)
}

@Test func malformedPayloadNeverConstructsATransport() {
  let factories = Counter()
  let replies = Counter()
  let broker = Broker { _ in
    factories.increment(); return FakeUpload()
  }
  broker.upload(
    Data("PRIVATE_PLAINTEXT_MARKER".utf8), destination: "https://example.com/upload",
    allowedHosts: ["example.com"]
  ) { status, error in
    #expect(status == 0 && error != nil)
    replies.increment()
  }
  #expect(factories.value == 0)
  #expect(replies.value == 1)
}

private final class ProtocolProbe: @unchecked Sendable {
  static let shared = ProtocolProbe()
  private let gate = NSLock()
  private var starts: Set<String> = []
  private var stops: Set<String> = []
  func started(_ key: String) { _ = gate.withLock { starts.insert(key) } }
  func stopped(_ key: String) { _ = gate.withLock { stops.insert(key) } }
  func hasStarted(_ key: String) -> Bool { gate.withLock { starts.contains(key) } }
  func hasStopped(_ key: String) -> Bool { gate.withLock { stops.contains(key) } }
}

/// Intercepts every request in its configured session; no DNS or socket operation is performed.
private final class HoldingURLProtocol: URLProtocol, @unchecked Sendable {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() { ProtocolProbe.shared.started(request.url!.path) }
  override func stopLoading() { ProtocolProbe.shared.stopped(request.url!.path) }
}

private func eventually(_ predicate: () -> Bool) async -> Bool {
  for _ in 0..<200 {
    if predicate() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  }
  return predicate()
}

@Test func cancellingTransferInvalidatesTheRealEphemeralURLSession() async throws {
  let configuration = URLSessionConfiguration.ephemeral
  configuration.protocolClasses = [HoldingURLProtocol.self]
  let completions = Counter()
  let operation = UploadOperation(configuration: configuration) { status, error in
    #expect(status == 0 && error != nil)
    completions.increment()
  }
  let key = "/\(UUID().uuidString)"
  let url = try #require(URL(string: "https://example.com\(key)"))
  operation.start(Data("synthetic upload bytes".utf8), to: url)
  #expect(await eventually { ProtocolProbe.shared.hasStarted(key) })
  operation.cancel()
  operation.cancel()
  #expect(await eventually { ProtocolProbe.shared.hasStopped(key) })
  #expect(completions.value == 1)
}

@Test func cancellationBeforeStartCreatesNoURLRequest() async throws {
  let configuration = URLSessionConfiguration.ephemeral
  configuration.protocolClasses = [HoldingURLProtocol.self]
  let completions = Counter()
  let operation = UploadOperation(configuration: configuration) { _, _ in completions.increment() }
  let key = "/\(UUID().uuidString)"
  operation.cancel()
  operation.start(Data("synthetic upload bytes".utf8), to: URL(string: "https://example.com\(key)")!)
  #expect(!ProtocolProbe.shared.hasStarted(key))
  #expect(completions.value == 1)
}

@Test func redirectIsRefusedEvenForAnAllowedHostname() throws {
  let operation = UploadOperation { _, _ in }
  let configuration = URLSessionConfiguration.ephemeral
  configuration.protocolClasses = [HoldingURLProtocol.self]
  let session = URLSession(configuration: configuration)
  defer { session.invalidateAndCancel() }
  let url = URL(string: "https://example.com/upload")!
  let task = session.dataTask(with: url)
  let response = try #require(
    HTTPURLResponse(
      url: url, statusCode: 307, httpVersion: nil, headerFields: ["Location": "https://example.com/redirect"])
  )
  let callbacks = Counter()
  operation.urlSession(
    session, task: task, willPerformHTTPRedirection: response,
    newRequest: URLRequest(url: URL(string: "https://example.com/redirect")!)
  ) { request in
    #expect(request == nil)
    callbacks.increment()
  }
  #expect(callbacks.value == 1)
}
