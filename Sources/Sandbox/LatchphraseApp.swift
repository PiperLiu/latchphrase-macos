import AppKit
import Darwin
import NetworkBridge
import NetworkPolicy
import SwiftUI
import VaultCore

@main
enum LatchphraseEntry {
  static let version =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"

  @MainActor static func main() {
    let arguments = CommandLine.arguments
    if arguments.contains("--mcp-stdio") { exit(AgentMCP.run(arguments: arguments)) }
    LatchphraseApp.main()
  }
}

struct LatchphraseApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @StateObject private var model = WorkspaceModel.shared
  @AppStorage("appAppearance") private var appearance = "system"
  @AppStorage("editorWrap") private var wordWrap = true
  @AppStorage("editorFontSize") private var editorFontSize = 14
  init() {
    // Run diagnostics before SwiftUI opens a library window or activates the application.
    if CommandLine.arguments.contains("--device-preflight") {
      // Use a fresh account and request attributes only. Do not open a vault or invoke authentication.
      switch VaultKeychain.availability(projectID: UUID()) {
      case .notEnrolled:
        print("DEVICE_PREFLIGHT_QUERY_PASSED")
        exit(0)
      case .unavailable(let status):
        print("DEVICE_PREFLIGHT_UNAVAILABLE \(status)")
      default:
        print("DEVICE_PREFLIGHT_INCONCLUSIVE")
      }
      exit(1)
    }
    if CommandLine.arguments.contains("--device-unlock-probe") {
      let reason = L("Verify device unlock using a temporary Latchphrase test key")
      Task.detached {
        do {
          try VaultKeychain.verifyUserPresence(reason: reason)
          print("DEVICE_PRESENCE_AND_CLEANUP_PASSED")
          exit(0)
        } catch is VaultKeychain.DiagnosticCleanupError {
          print("DEVICE_PROBE_CLEANUP_UNCONFIRMED")
        } catch let failure as VaultKeychainError {
          print("DEVICE_PROBE_KEYCHAIN_STATUS \(failure.status)")
        } catch {
          print("DEVICE_PROBE_FAILED")
        }
        exit(1)
      }
      dispatchMain()
    }
    if CommandLine.arguments.contains("--broker-probe") {
      Task.detached {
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
      dispatchMain()
    }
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
        .task { await model.monitorIdleTime() }
    }
    .defaultSize(width: 1180, height: 760)
    .windowToolbarStyle(.unifiedCompact(showsTitle: false))
    .commands {
      CommandGroup(replacing: .saveItem) {
        Button(L("Save")) { model.scheduleSave(immediately: true) }.keyboardShortcut("s")
          .disabled(!model.workspaceVisible || !model.dirty || model.busy || model.saving)
        Button(L("Close tab")) { if let id = model.selectedID { model.closeTab(id) } }
          .keyboardShortcut("w", modifiers: [.command, .option])
          .disabled(!model.workspaceVisible || model.selectedID == nil || model.busy)
      }
      CommandGroup(after: .pasteboard) {
        Group {
          Button(L("Find in text")) { model.editor.showFind() }.keyboardShortcut("f")
          Button(L("Find and replace")) { model.editor.showFind(replace: true) }.keyboardShortcut(
            "f", modifiers: [.command, .option])
          Button(L("Next match")) { model.editor.advance() }.keyboardShortcut("g")
          Button(L("Previous match")) { model.editor.advance(backward: true) }.keyboardShortcut(
            "g", modifiers: [.command, .shift])
          Button(L("Encrypt selection…")) { model.editor.view?.encryptSelection() }
            .keyboardShortcut("c", modifiers: [.command, .shift]).disabled(model.selectedRanges.isEmpty)
        }.disabled(
          !model.workspaceVisible || model.file.map { !model.isTextFile($0) } != false || model.busy
            || model.agentReview != nil || model.promptReview != nil || model.copyDraft != nil)
        Button(L("Add selection to prompt")) { model.addSelection() }.keyboardShortcut(
          "p", modifiers: [.command, .shift]
        ).disabled(
          !model.workspaceVisible || !model.textIsEditable || model.selectedRanges.isEmpty
            || model.agentReview != nil || model.promptReview != nil)
      }
      CommandMenu(L("Navigate")) {
        Group {
          Button(L("Quick Open")) { model.jump = .file }.keyboardShortcut("p")
          if model.workspaceVisible {
            Button(L("Open project file…")) { model.jump = .file }.keyboardShortcut("o")
          }
          Button(L("Go to line")) { model.jump = .line }.keyboardShortcut("g", modifiers: .control)
            .disabled(model.file.map { !model.isTextFile($0) } != false)
          Divider()
          Button(L("Files")) { model.showSidebar(.files) }.keyboardShortcut(
            "e", modifiers: [.command, .shift])
          Button(L("Search in files")) { model.projectSearch.scope(model, to: nil) }.keyboardShortcut(
            "f", modifiers: [.command, .shift])
          Button(L("Browse containing folder")) { model.breadcrumbFocus &+= 1 }
            .keyboardShortcut(".", modifiers: [.command, .shift]).disabled(model.file == nil)
          Button(L("Reveal active file")) {
            if let file = model.file { model.revealInTree(file.path) }
          }.disabled(model.file == nil)
          Button(L("Toggle sidebar")) { model.sidebarHidden.toggle() }.keyboardShortcut("b")
          Divider()
          Button(L("Previous tab")) { model.cycleTab(-1) }.keyboardShortcut(
            "[", modifiers: [.command, .shift])
          Button(L("Next tab")) { model.cycleTab(1) }.keyboardShortcut("]", modifiers: [.command, .shift])
        }.disabled(
          !model.workspaceVisible || model.busy || model.jump != nil || model.agentReview != nil
            || model.promptReview != nil
            || model.copyDraft != nil || model.decrypting)
      }
      CommandGroup(after: .toolbar) {
        Button(L("Agent access")) { model.openAgent() }
          .keyboardShortcut("a", modifiers: [.control, .option, .command])
          .disabled(
            !model.workspaceVisible || model.busy || model.agentReview != nil || model.promptReview != nil)
        Toggle(L("Wrap lines"), isOn: $wordWrap).keyboardShortcut("z", modifiers: .option)
          .disabled(!model.workspaceVisible)
        Button(L("Larger text")) { editorFontSize += 1 }.keyboardShortcut("+")
          .disabled(!model.workspaceVisible || editorFontSize >= 28)
        Button(L("Smaller text")) { editorFontSize -= 1 }.keyboardShortcut("-")
          .disabled(!model.workspaceVisible || editorFontSize <= 11)
        Button(L("Actual size")) { editorFontSize = 14 }.keyboardShortcut("0")
          .disabled(!model.workspaceVisible)
      }
      CommandGroup(replacing: .newItem) {}
      CommandGroup(replacing: .printItem) {}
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
    monitor = NSEvent.addLocalMonitorForEvents(matching: [
      .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel,
    ]) { event in
      let model = WorkspaceModel.shared
      guard model.acceptInput() else { return nil }
      if event.type == .keyDown, let window = event.window, window === model.workspaceWindow,
        window.attachedSheet == nil, model.workspaceVisible, !model.busy,
        model.selectedID != nil, model.jump == nil, model.agentReview == nil, model.promptReview == nil,
        model.copyDraft == nil,
        !model.decrypting, (window.firstResponder as? NSTextView)?.hasMarkedText() != true
      {
        let modifiers = event.modifierFlags.intersection([.control, .option, .command, .shift])
        if event.charactersIgnoringModifiers == "w", modifiers == .command, let id = model.selectedID {
          model.closeTab(id); return nil
        }
        if event.keyCode == 48 && (modifiers == .control || modifiers == [.control, .shift]) {
          model.cycleTab(modifiers.contains(.shift) ? -1 : 1); return nil
        }
      }
      return event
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
      if model.workspaceVisible { DeviceUnlockSettings(model: model).id(model.session?.id) }
      HStack {
        Text(verbatim: "Latchphrase \(LatchphraseEntry.version)").foregroundStyle(.secondary)
        Spacer()
        let chinese =
          language == "zh-Hans"
          || (language == "system" && Locale.preferredLanguages.first?.hasPrefix("zh") == true)
        let locale = chinese ? "zh" : "en"
        if let url = URL(string: "https://latchphrase.birdybank.top/\(locale)/privacy/") {
          Link(L("Privacy policy (opens in browser)"), destination: url)
        }
      }
    }.formStyle(.grouped).frame(width: 580, height: 440).padding(12).id(language)
  }
}
