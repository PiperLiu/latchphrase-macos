import ContentTools
import NetworkBridge
import NetworkPolicy
import SwiftUI

struct NetworkPanel: View {
  @ObservedObject var model: WorkspaceModel
  @State private var host = ""
  @State private var destination = ""
  @State private var password = ""
  @State private var uploading = false
  @State private var failure: String?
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
          }.disabled(host.isEmpty || uploading)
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
        if let failure { Text(failure).font(.caption).foregroundStyle(.red) }
        Button {
          upload()
        } label: {
          HStack {
            if uploading { ProgressView().controlSize(.small) };
            Label(L("Upload encrypted snapshot"), systemImage: "arrow.up.doc")
          }
        }
        .disabled(uploading || password.count < 12 || destination.isEmpty || session.allowedHosts.isEmpty)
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
  }
  func upload() {
    guard model.save(), let session = model.session, let url = URL(string: destination) else { return }
    do { _ = try NetworkPolicy.validate(url, allowedHosts: session.allowedHosts) } catch {
      failure = L(error.localizedDescription); return
    }
    uploading = true; model.busy = true; model.uploadInProgress = true; failure = nil
    let store = model.store; let secret = password
    model.networkEvents.append(L("Upload requested") + " · " + (url.host ?? ""))
    Task {
      do {
        let package = try await Task.detached { try store.exportPackage(session, password: secret) }.value
        let receipt = try await BrokerClient().upload(
          package: package, to: url, allowedHosts: session.allowedHosts)
        model.networkEvents.append(
          L("Uploaded") + " · \(receipt.host) · \(receipt.byteCount) bytes · HTTP \(receipt.statusCode)")
        destination = ""; password = ""
      } catch {
        failure = L(error.localizedDescription)
        model.networkEvents.append(L("Upload failed") + " · " + (url.host ?? ""))
      }
      uploading = false; model.uploadInProgress = false; model.busy = false
    }
  }
}
