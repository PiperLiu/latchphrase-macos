import Foundation
import XCTest

@testable import Latchphrase

@MainActor final class PreferencePrivacyTests: XCTestCase {
  func testRemovesNavigationBookmarksButPreservesSettingsAndOtherDomains() throws {
    let domain = "latchphrase.preferences.test." + UUID().uuidString
    let otherDomain = domain + ".other"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
    let other = try XCTUnwrap(UserDefaults(suiteName: otherDomain))
    defer {
      defaults.removePersistentDomain(forName: domain); other.removePersistentDomain(forName: otherDomain)
    }
    let privatePath = Data("synthetic-private-import-folder".utf8)
    for key in PreferencePrivacy.navigationKeys { defaults.set(privatePath, forKey: key) }
    defaults.set("en", forKey: "appLanguage")
    defaults.set("dark", forKey: "appAppearance")
    defaults.set("0 0 1180 760", forKey: "NSWindow Frame workspace")
    other.set(privatePath, forKey: "NSOSPLastRootDirectory")
    let privacy = PreferencePrivacy(defaults: defaults, domain: domain)
    privacy.purge()
    let stored = try XCTUnwrap(defaults.persistentDomain(forName: domain))
    XCTAssertTrue(PreferencePrivacy.navigationKeys.isDisjoint(with: stored.keys))
    XCTAssertEqual(stored["appLanguage"] as? String, "en")
    XCTAssertEqual(stored["appAppearance"] as? String, "dark")
    XCTAssertNotNil(stored["NSWindow Frame workspace"])
    XCTAssertEqual(other.data(forKey: "NSOSPLastRootDirectory"), privatePath)
  }

  func testStartupAndLaterPreferenceNotificationsRemoveHistory() async throws {
    let domain = "latchphrase.preferences.test." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    defaults.set(Data("synthetic-old-bookmark".utf8), forKey: "NSOSPLastRootDirectory")
    let privacy = PreferencePrivacy(defaults: defaults, domain: domain)
    privacy.start()
    defer { privacy.stop() }
    XCTAssertNil(defaults.object(forKey: "NSOSPLastRootDirectory"))
    defaults.set(Data("synthetic-new-bookmark".utf8), forKey: "NSOSPLastRootDirectory")
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertNil(defaults.object(forKey: "NSOSPLastRootDirectory"))
    privacy.start()  // Repeated installation does not accumulate observers.
    defaults.set("zh-Hans", forKey: "appLanguage")
    XCTAssertEqual(defaults.string(forKey: "appLanguage"), "zh-Hans")
  }
}
