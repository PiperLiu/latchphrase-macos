import ContentTools
import NetworkBridge
import NetworkPolicy
import SwiftUI

struct NetworkPanel: View {
  @ObservedObject var model: WorkspaceModel
  @State private var host = ""
  @State private var destination = ""
  @State private var password = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 10) {
        Label(L("Project network"), systemImage: "network.slash")
          .font(.system(size: 13, weight: .semibold))
        Label(L("Editor connections blocked by macOS"), systemImage: "checkmark.shield")
          .font(.system(size: 12)).foregroundStyle(.green)
        Text(
          L(
            "The editor cannot access the network. An isolated service can upload an encrypted package only when you explicitly request it."
          )
        ).font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
          .fixedSize(horizontal: false, vertical: true)
      }.padding(16)
      if let session = model.session {
        Divider()
        ScrollView {
          VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
              sectionTitle(L("Allowed upload destinations"))
              if session.allowedHosts.isEmpty {
                Label(L("No destinations allowed."), systemImage: "minus.circle")
                  .font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 2)
              } else {
                VStack(spacing: 7) {
                  ForEach(session.allowedHosts, id: \.self) { item in
                    HStack(spacing: 8) {
                      Image(systemName: "globe").font(.system(size: 11)).foregroundStyle(.secondary)
                      Text(item).font(.system(size: 12, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle).help(item)
                      Spacer(minLength: 3)
                      Button {
                        model.setHosts(session.allowedHosts.filter { $0 != item })
                      } label: {
                        Image(systemName: "minus.circle").font(.system(size: 12))
                          .frame(width: 20, height: 20).contentShape(Rectangle())
                      }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(model.busy)
                        .help(L("Remove destination"))
                        .accessibilityLabel(L("Remove destination") + ": " + item)
                    }
                  }
                }
              }
              HStack(spacing: 8) {
                TextField("bucket.s3.amazonaws.com", text: $host)
                  .font(.system(size: 12, design: .monospaced))
                  .accessibilityLabel(L("Destination hostname"))
                Button(L("Add")) {
                  model.setHosts(session.allowedHosts + [host]); if model.error == nil { host = "" }
                }.disabled(host.isEmpty || model.busy)
              }
              Text(L("Exact hostnames only. Adding a host does not initiate a connection."))
                .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 10) {
              sectionTitle(L("Upload encrypted snapshot"))
              if !BrokerClient.uploadsEnabled {
                HStack(alignment: .top, spacing: 7) {
                  Image(systemName: "info.circle").foregroundStyle(.secondary)
                  Text(
                    L(
                      "Network uploads require a trusted Developer ID build. This local build remains offline."
                    )
                  )
                  .font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
                  .fixedSize(horizontal: false, vertical: true)
                }
              }
              VStack(alignment: .leading, spacing: 8) {
                TextField(L("Presigned HTTPS PUT URL"), text: $destination)
                  .accessibilityLabel(L("Presigned HTTPS PUT URL"))
                SecureField(L("Snapshot password (12+ characters)"), text: $password)
              }.disabled(!BrokerClient.uploadsEnabled || model.busy)
              Text(
                L(
                  "Use a presigned S3 PUT URL or compatible endpoint. Only ciphertext is sent. Keep the snapshot password to restore it."
                )
              ).font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 9) {
              sectionTitle(L("This session"))
              if model.networkEvents.isEmpty {
                Label(L("No upload requested."), systemImage: "clock")
                  .font(.system(size: 12)).foregroundStyle(.secondary)
              }
              ForEach(Array(model.networkEvents.suffix(4).enumerated()), id: \.offset) { _, entry in
                Text(entry).font(.system(size: 11)).foregroundStyle(.secondary)
                  .fixedSize(horizontal: false, vertical: true)
              }
              Text(L("Activity lists Latchphrase uploads, not system-wide network traffic."))
                .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            }
          }.padding(16)
        }.frame(maxHeight: 440)
        Divider()
        Button {
          upload()
        } label: {
          HStack(spacing: 8) {
            if model.uploadInProgress { ProgressView().controlSize(.small) }
            Label(
              model.uploadInProgress ? L("Uploading…") : L("Upload encrypted snapshot"),
              systemImage: "arrow.up.doc")
          }.font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).controlSize(.regular)
          .tint(BrokerClient.uploadsEnabled ? Color.accentColor : Color.gray)
          .disabled(
            !BrokerClient.uploadsEnabled || model.busy || password.count < 12 || destination.isEmpty
              || session.allowedHosts.isEmpty
          )
          .padding(14)
      } else if !BrokerClient.uploadsEnabled {
        Text(L("Network uploads require a trusted Developer ID build. This local build remains offline."))
          .font(.system(size: 12)).foregroundStyle(.secondary).padding([.horizontal, .bottom], 16)
      }
    }.font(.system(size: 13)).controlSize(.small).textFieldStyle(.roundedBorder)
      .autocorrectionDisabled().writingToolsBehavior(.disabled)
      .onDisappear {
        password = ""; destination = ""; host = ""
      }
  }

  private func sectionTitle(_ key: String) -> some View {
    Text(key).font(.system(size: 12, weight: .semibold))
  }

  func upload() {
    guard let url = URL(string: destination) else { return }
    model.uploadSnapshot(to: url, password: password)
    password = ""; destination = ""
  }
}
