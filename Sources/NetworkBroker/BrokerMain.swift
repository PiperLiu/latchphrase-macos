import Foundation
import NetworkBridge

private final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
    guard Bundle.main.object(forInfoDictionaryKey: "LatchphraseNetworkUploadsEnabled") as? Bool == true,
      let requirement = Bundle.main.object(forInfoDictionaryKey: "LatchphraseClientRequirement") as? String,
      requirement != "never", requirement.contains("anchor apple generic"),
      requirement.contains("certificate leaf[subject.OU]")
    else { return false }
    connection.setCodeSigningRequirement(requirement)
    connection.exportedInterface = NSXPCInterface(with: NetworkBrokerProtocol.self)
    let broker = Broker()
    connection.exportedObject = broker
    connection.invalidationHandler = { broker.cancel() }
    connection.interruptionHandler = { broker.cancel() }
    connection.resume()
    return true
  }
}

@main enum NetworkBrokerMain {
  static func main() {
    let delegate = ListenerDelegate()
    let listener = NSXPCListener.service()
    listener.delegate = delegate
    withExtendedLifetime(delegate) { listener.resume() }
  }
}
