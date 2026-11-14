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
    VStack(alignment: .leading, spacing: 16) {
      Label(L("Project network"), systemImage: "network.slash").font(.title3.bold())
      Label(L("Editor connections blocked by macOS"), systemImage: "checkmark.shield").foregroundStyle(.green)
        .font(.callout)
      Text(
        L(
          "The editor cannot access the network. An isolated service can upload an encrypted package only when you explicitly request it."
        )
      ).font(.caption).foregroundStyle(.secondary)
      if !BrokerClient.uploadsEnabled {
        Text(L("Network uploads require a trusted Developer ID build. This local build remains offline."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if let session = model.session {
        Divider()
        Text(L("Allowed upload destinations")).font(.headline)
        if session.allowedHosts.isEmpty {
          Text(L("No destinations allowed.")).font(.caption).foregroundStyle(.secondary)
        }
        ForEach(session.allowedHosts, id: \.self) { item in
          HStack {
            Text(item).font(.system(.caption, design: .monospaced)); Spacer();
            Button {
              model.setHosts(session.allowedHosts.filter { $0 != item })
            } label: {
              Image(systemName: "minus.circle")
            }.buttonStyle(.plain)
          }
        }
        HStack {
          TextField("bucket.s3.amazonaws.com", text: $host)
          Button(L("Add")) {
            model.setHosts(session.allowedHosts + [host]); if model.error == nil { host = "" }
          }.disabled(host.isEmpty || model.busy)
        }
        Text(L("Exact hostnames only. Adding a host does not initiate a connection.")).font(.caption2)
          .foregroundStyle(.secondary)
        Divider()
        Text(L("Upload encrypted snapshot")).font(.headline)
        TextField(L("Presigned HTTPS PUT URL"), text: $destination)
        SecureField(L("Snapshot password (12+ characters)"), text: $password)
        Text(
          L(
            "Use a presigned S3 PUT URL or compatible endpoint. Only ciphertext is sent. Keep the snapshot password to restore it."
          )
        ).font(.caption).foregroundStyle(.secondary)
        Button {
          upload()
        } label: {
          HStack {
            if model.uploadInProgress { ProgressView().controlSize(.small) };
            Label(L("Upload encrypted snapshot"), systemImage: "arrow.up.doc")
          }
        }
        .disabled(
          !BrokerClient.uploadsEnabled || model.busy || password.count < 12 || destination.isEmpty
            || session.allowedHosts.isEmpty)
        Divider()
        Text(L("This session")).font(.caption.weight(.semibold))
        if model.networkEvents.isEmpty {
          Text(L("No upload requested.")).font(.caption).foregroundStyle(.secondary)
        }
        ForEach(Array(model.networkEvents.suffix(4).enumerated()), id: \.offset) { _, entry in
          Text(entry).font(.caption).foregroundStyle(.secondary)
        }
        Text(L("Activity lists Latchphrase uploads, not system-wide network traffic.")).font(.caption2)
          .foregroundStyle(.tertiary)
      }
    }.padding(22).textFieldStyle(.roundedBorder)
      .onDisappear {
        password = ""; destination = ""; host = ""
      }
  }
  func upload() {
    guard let url = URL(string: destination) else { return }
    model.uploadSnapshot(to: url, password: password)
    password = ""; destination = ""
  }
}
