import Foundation

/// Counts always describe this stage, never a fabricated overall completion percentage.
public struct WorkProgress: Sendable, Equatable {
  public enum Stage: Sendable {
    case scanningSources, readingSource, unpackingArchive, readingVault, derivingKey
    case encryptingFiles, decryptingFiles, writingVault, verifyingPackage, waitingForDevice
  }
  public enum Unit: Sendable { case files, bytes, entries }
  public let stage: Stage
  public let completed: Int
  public let total: Int?
  public let unit: Unit
  public let path: String?
  public init(_ stage: Stage, completed: Int = 0, total: Int? = nil, unit: Unit = .files, path: String? = nil)
  {
    self.stage = stage; self.completed = completed; self.total = total; self.unit = unit; self.path = path
  }
  public var fraction: Double? {
    guard let total, total > 0 else { return nil }
    return min(1, max(0, Double(completed) / Double(total)))
  }
}
public typealias ProgressHandler = @Sendable (WorkProgress) -> Void
