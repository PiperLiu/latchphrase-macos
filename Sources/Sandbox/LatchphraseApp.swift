import AppKit
import Darwin
import NetworkBridge
import NetworkPolicy
import SwiftUI

@main
struct LatchphraseApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @StateObject private var model = WorkspaceModel.shared
  @AppStorage("appAppearance") private var appearance = "system"
  init() {
    if CommandLine.arguments.contains("--storage-probe") {
      do { try StorageProbe.run(); print("SANDBOX_ENCRYPTED_STORAGE_ROUNDTRIP_PASSED"); exit(0) } catch {
        print("SANDBOX_STORAGE_PROBE_FAILED"); exit(1)
      }
    }
    if CommandLine.arguments.contains("--sandbox-probe") {
      let descriptor = socket(AF_INET, SOCK_STREAM, 0)
      var address = sockaddr_in()
      address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      address.sin_family = sa_family_t(AF_INET)
      address.sin_port = UInt16(9).bigEndian
      address.sin_addr.s_addr = inet_addr("127.0.0.1")
      let result = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
          connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
      }
      let code = errno
      if descriptor >= 0 { close(descriptor) }
      if result == -1 && code == EPERM { print("SANDBOX_NETWORK_DENIED"); exit(0) }
      print("SANDBOX_PROBE_FAILED errno=\(code)"); exit(1)
    }
  }
  var body: some Scene {
    Window("Latchphrase", id: "workspace") {
      WorkspaceView(model: model)
        .autocorrectionDisabled().writingToolsBehavior(.disabled)
        .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) {
          _ in
          model.shielded = true; _ = model.save()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
          _ in model.becameActive()
        }
        .onReceive(
          NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)
        ) { _ in model.requestSecurityLock() }
        .onReceive(
          DistributedNotificationCenter.default().publisher(
            for: Notification.Name("com.apple.screenIsLocked"))
        ) { _ in model.requestSecurityLock() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) {
          _ in model.requestSecurityLock()
        }
        .onReceive(
          NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)
        ) { _ in model.requestSecurityLock() }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
          if Date().timeIntervalSince(model.lastActivity) > 300 { model.requestSecurityLock() }
        }
    }
    .defaultSize(width: 1180, height: 760)
    .windowToolbarStyle(.unifiedCompact(showsTitle: false))
    .commands {
      CommandGroup(replacing: .saveItem) {
        Button(L("Save")) { _ = model.save() }.keyboardShortcut("s").disabled(model.session == nil)
      }
      CommandGroup(after: .pasteboard) {
        Button(L("Add selection to prompt")) { model.addSelection() }.keyboardShortcut(
          "p", modifiers: [.command, .shift]
        ).disabled(
          !model.workspaceVisible || !model.inspector || !model.textIsEditable || model.selectedRanges.isEmpty
            || model.promptReview != nil)
      }
      CommandGroup(replacing: .newItem) {}
    }
    Settings {
      PreferencesView(model: model).preferredColorScheme(
        appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
    }
  }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  var monitor: Any?
  func applicationWillFinishLaunching(_ notification: Notification) { PreferencePrivacy.shared.start() }
  func applicationWillTerminate(_ notification: Notification) { PreferencePrivacy.shared.stop() }
  func applicationDidResignActive(_ notification: Notification) { PreferencePrivacy.shared.purge() }
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApplication.shared.activate(ignoringOtherApps: true)
    for window in NSApplication.shared.windows { configureWindow(window) }
    NotificationCenter.default.addObserver(
      self, selector: #selector(windowBecameKey(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
    NSApplication.shared.disableRelaunchOnLogin()
    UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .scrollWheel]) { event in
      WorkspaceModel.shared.lastActivity = Date(); return event
    }
    if CommandLine.arguments.contains("--broker-probe") {
      Task {
        do {
          _ = try await BrokerClient().upload(
            package: Data(repeating: 0, count: 100), to: URL(string: "https://example.com/upload")!,
            allowedHosts: ["example.com"])
          print("BROKER_PROBE_FAILED"); exit(1)
        } catch NetworkPolicyError.uploadUnavailable {
          if !BrokerClient.uploadsEnabled { print("BROKER_DISABLED_WITHOUT_TRUSTED_SIGNING"); exit(0) }
          print("BROKER_PROBE_FAILED"); exit(1)
        } catch NetworkPolicyError.uploadFailed(0) { print("BROKER_REJECTED_INVALID_PACKAGE"); exit(0) } catch
        { print("BROKER_PROBE_FAILED \(error.localizedDescription)"); exit(1) }
      }
    }
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool { WorkspaceModel.shared.lock() }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    WorkspaceModel.shared.lock() ? .terminateNow : .terminateCancel
  }
  func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
  @objc func windowBecameKey(_ notification: Notification) {
    if let window = notification.object as? NSWindow { configureWindow(window) }
  }
  func configureWindow(_ window: NSWindow) {
    window.isRestorable = false
    window.disableSnapshotRestoration()
    if window.title == "Latchphrase" { window.delegate = self }
  }
}

struct PreferencesView: View {
  @ObservedObject var model: WorkspaceModel
  @AppStorage("appLanguage") private var language = "system"
  @AppStorage("appAppearance") private var appearance = "system"
  var body: some View {
    Form {
      Picker(L("Language"), selection: $language) {
        Text(L("System default")).tag("system"); Text("English").tag("en"); Text("简体中文").tag("zh-Hans")
      }
      Picker(L("Appearance"), selection: $appearance) {
        Text(L("System default")).tag("system"); Text(L("Light")).tag("light"); Text(L("Dark")).tag("dark")
      }
      LabeledContent(L("Security"), value: L("Locks after 5 minutes of inactivity"))
      LabeledContent(L("Privacy"), value: L("Hides the workspace when inactive"))
      if model.session != nil {
        Button(L("Enable device unlock on this Mac")) { model.rememberKey() }
        Button(L("Remove device unlock")) { model.forgetKey() }
      }
      Text(
        L(
          "Device unlock requires macOS Keychain support and a suitable application signing identity. Password unlock is always available."
        )
      ).font(.caption).foregroundStyle(.secondary)
      Text("Latchphrase 0.1.0").foregroundStyle(.secondary)
    }.formStyle(.grouped).frame(width: 540, height: 340).padding(12).id(language)
  }
}
