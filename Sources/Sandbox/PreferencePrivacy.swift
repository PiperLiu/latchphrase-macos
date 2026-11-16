import Foundation

/// Removes observed AppKit navigation history from this app's preference domain only.
/// This is cleanup, not a guarantee that the OS never wrote a path before notification.
@MainActor final class PreferencePrivacy {
  static let shared = PreferencePrivacy(
    defaults: .standard, domain: Bundle.main.bundleIdentifier ?? "dev.piperliu.latchphrase")
  static let navigationKeys: Set<String> = [
    "NSOSPLastRootDirectory", "NSNavLastRootDirectory", "NSNavRecentPlaces",
  ]
  private let defaults: UserDefaults
  private let domain: String
  private var observer: NSObjectProtocol?
  private var purging = false

  init(defaults: UserDefaults, domain: String) { self.defaults = defaults; self.domain = domain }

  func start() {
    purge()
    guard observer == nil else { return }
    observer = NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification, object: defaults, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.purge() }
    }
  }

  func purge() {
    guard !purging else { return }
    purging = true
    defer { purging = false }
    let ownedKeys = Set(defaults.persistentDomain(forName: domain)?.keys.map { $0 } ?? [])
    for key in Self.navigationKeys.intersection(ownedKeys) { defaults.removeObject(forKey: key) }
  }

  func stop() {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    purge()
  }
}
