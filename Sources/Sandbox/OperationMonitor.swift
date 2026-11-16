import Combine
import ContentTools
import Foundation
import OperationSupport
import SwiftUI

@MainActor final class OperationMonitor: ObservableObject {
  @Published private(set) var status: WorkProgress?
  @Published private(set) var startedAt = Date()
  private var consumer: Task<Void, Never>?
  private var continuation: AsyncStream<WorkProgress>.Continuation?
  private var generation = UUID()

  func begin(_ stage: WorkProgress.Stage) -> ProgressHandler {
    finish()
    let identity = UUID(); generation = identity
    startedAt = Date(); status = WorkProgress(stage)
    let stream = AsyncStream<WorkProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
    continuation = stream.continuation
    consumer = Task { [weak self] in
      for await update in stream.stream {
        guard !Task.isCancelled, let self, self.generation == identity else { return }
        self.status = update
        try? await Task.sleep(for: .milliseconds(50))
      }
    }
    return { update in stream.continuation.yield(update) }
  }
  func finish() {
    generation = UUID(); continuation?.finish(); continuation = nil
    consumer?.cancel(); consumer = nil; status = nil
  }
}

struct OperationProgressView: View {
  @ObservedObject var monitor: OperationMonitor
  var showPath = true

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(title).font(.system(size: 13, weight: .medium))
        Spacer()
        TimelineView(.periodic(from: monitor.startedAt, by: 1)) { context in
          Text(
            String(format: L("Elapsed: %d s"), max(0, Int(context.date.timeIntervalSince(monitor.startedAt))))
          )
          .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
        }
      }
      if let fraction = monitor.status?.fraction {
        ProgressView(value: fraction).progressViewStyle(.linear)
        HStack {
          Text(counts)
          Spacer()
          Text("\(Int(fraction * 100))%")
        }.font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
      } else {
        ProgressView().progressViewStyle(.linear)
        Text(hint).font(.system(size: 11)).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      if showPath, let path = monitor.status?.path {
        Text(path).font(.system(size: 11)).foregroundStyle(.secondary)
          .lineLimit(2).truncationMode(.middle).help(path)
      }
    }.accessibilityElement(children: .contain)
  }
  private var title: String {
    switch monitor.status?.stage {
    case .scanningSources: L("Scanning files…")
    case .readingSource: L("Reading current file…")
    case .unpackingArchive: L("Unpacking ZIP…")
    case .readingVault: L("Reading encrypted project…")
    case .derivingKey: L("Deriving password key…")
    case .encryptingFiles: L("Encrypting files…")
    case .decryptingFiles: L("Decrypting files…")
    case .writingVault: L("Saving encrypted project…")
    case .verifyingPackage: L("Checking encrypted package…")
    case .waitingForDevice: L("Waiting for device authentication…")
    case nil: L("Working securely…")
    }
  }
  private var counts: String {
    guard let status = monitor.status, let total = status.total else { return "" }
    switch status.unit {
    case .bytes:
      return String(
        format: L("Current file: %@ / %@"),
        ByteCountFormatter.string(fromByteCount: Int64(status.completed), countStyle: .file),
        ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file))
    case .files: return String(format: L("This stage: %d / %d files"), status.completed, total)
    case .entries: return String(format: L("This stage: %d / %d entries"), status.completed, total)
    }
  }
  private var hint: String {
    switch monitor.status?.stage {
    case .derivingKey: L("Password key derivation deliberately takes time. Duration depends on this Mac.")
    case .waitingForDevice: L("Complete or cancel the macOS authentication prompt to continue.")
    case .scanningSources:
      String(format: L("Examined %d entries. The total is not known yet."), monitor.status?.completed ?? 0)
    default: L("This stage has no reliable percentage. Please keep the app open.")
    }
  }
}

func importErrorMessage(_ error: Error, includeLocation: Bool = true) -> String {
  guard let failure = error as? ImportFailure else { return L(error.localizedDescription) }
  let reason =
    failure.symbolicLink ? L("Symbolic links are not imported.") : L(failure.reason.localizedDescription)
  return includeLocation ? reason + "\n" + L("Location:") + " " + failure.location : reason
}
