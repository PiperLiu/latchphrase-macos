import SwiftUI
import VaultCore

struct DeviceUnlockExplanation: View {
  let availability: DeviceUnlockAvailability?
  var projectIsOpen = false
  var body: some View {
    Text(message).font(.callout).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }
  private var message: String {
    switch availability {
    case nil: L("Checking device unlock…")
    case .readyToEnroll:
      L("Uses Touch ID or your Mac login when supported. Keep your project password for recovery.")
    case .notEnrolled:
      projectIsOpen
        ? L(
          "No device key is saved for this project. Enable device unlock to save a protected key on this Mac."
        )
        : L(
          "No device key is saved for this project. Unlock with your project password, then enable device unlock in Settings."
        )
    case .enrolled: L("Device unlock is enabled. Your Mac will ask you to authenticate each time.")
    case .unavailable(let status): L(VaultKeychainError(status: status).localizedDescription)
    }
  }
}

struct DeviceUnlockSettings: View {
  @ObservedObject var model: WorkspaceModel
  @State private var availability: DeviceUnlockAvailability?
  @State private var refreshID = UUID()
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      DeviceUnlockExplanation(availability: availability, projectIsOpen: true)
      HStack {
        Button(L("Enable device unlock on this Mac")) { model.rememberKey() }
          .disabled(availability?.canEnroll != true || availability == .enrolled || model.busy)
        Button(L("Remove device unlock")) { model.forgetKey() }
          .disabled(availability != .enrolled || model.busy)
        Button(L("Check again")) { refreshID = UUID() }.disabled(model.busy)
      }
      if let issue = model.deviceUnlockIssue {
        Text(issue).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
      }
    }
    .task(id: "\(model.session?.id.uuidString ?? "")-\(model.busy)-\(refreshID)") {
      guard !model.busy, let id = model.session?.id else { availability = nil; return }
      availability = nil
      let result = await Task.detached { VaultKeychain.availability(projectID: id) }.value
      guard !Task.isCancelled else { return }
      availability = result
    }
  }
}
