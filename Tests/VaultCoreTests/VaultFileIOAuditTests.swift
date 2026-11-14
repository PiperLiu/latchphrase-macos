import Darwin
import Foundation
import XCTest

@testable import VaultCore

final class VaultFileIOAuditTests: XCTestCase {
  private func withDirectory(_ action: (URL) throws -> Void) throws {
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try action(root)
  }

  func testAtomicWriteRemainsAnchoredWhenParentPathIsReplaced() throws {
    try withDirectory { root in
      let original = root.appendingPathComponent("original")
      let moved = root.appendingPathComponent("moved")
      let outside = root.appendingPathComponent("outside")
      try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
      let sentinel = Data([1, 2, 3, 4])
      try sentinel.write(to: outside.appendingPathComponent("export.latchpkg"))
      let descriptor = try VaultFileIO.openDirectory(at: original, create: false)
      defer { close(descriptor) }
      try FileManager.default.moveItem(at: original, to: moved)
      try FileManager.default.createSymbolicLink(at: original, withDestinationURL: outside)
      let sealedBytes = Data([8, 9, 10, 11])
      try VaultFileIO.atomicWrite(sealedBytes, directory: descriptor, name: "export.latchpkg")
      XCTAssertEqual(try Data(contentsOf: moved.appendingPathComponent("export.latchpkg")), sealedBytes)
      XCTAssertEqual(try Data(contentsOf: outside.appendingPathComponent("export.latchpkg")), sentinel)
    }
  }

  func testExportRefusesSymlinkTargetAndLeavesExistingBytesUntouched() throws {
    try withDirectory { root in
      let target = root.appendingPathComponent("important")
      let link = root.appendingPathComponent("output.latchpkg")
      let original = Data([1, 2, 3])
      try original.write(to: target)
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
      let descriptor = try VaultFileIO.openDirectory(at: root, create: false)
      defer { close(descriptor) }
      XCTAssertThrowsError(
        try VaultFileIO.atomicWrite(Data([9]), directory: descriptor, name: link.lastPathComponent))
      XCTAssertEqual(try Data(contentsOf: target), original)
      XCTAssertEqual(
        try FileManager.default.contentsOfDirectory(atPath: root.path).sorted(),
        ["important", "output.latchpkg"])
    }
  }

  func testPackageReadAndStoreRejectAncestorSymlinks() throws {
    try withDirectory { root in
      let real = root.appendingPathComponent("real")
      let link = root.appendingPathComponent("link")
      try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
      try Data([1, 2, 3]).write(to: real.appendingPathComponent("example.latchpkg"))
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
      XCTAssertThrowsError(try VaultStore.readPackage(at: link.appendingPathComponent("example.latchpkg")))
      XCTAssertThrowsError(try VaultStore(rootURL: link.appendingPathComponent("Vaults")).list())
      XCTAssertFalse(FileManager.default.fileExists(atPath: real.appendingPathComponent("Vaults").path))
    }
  }

  func testAtomicWriteUsesPrivatePermissionsAndReplacesHardLinkOnly() throws {
    try withDirectory { root in
      let original = root.appendingPathComponent("original")
      let output = root.appendingPathComponent("output")
      try Data([1, 2, 3]).write(to: original)
      XCTAssertEqual(link(original.path, output.path), 0)
      let descriptor = try VaultFileIO.openDirectory(at: root, create: false)
      defer { close(descriptor) }
      try VaultFileIO.atomicWrite(Data([4, 5, 6]), directory: descriptor, name: output.lastPathComponent)
      XCTAssertEqual(try Data(contentsOf: original), Data([1, 2, 3]))
      XCTAssertEqual(try Data(contentsOf: output), Data([4, 5, 6]))
      var metadata = stat()
      XCTAssertEqual(lstat(output.path, &metadata), 0)
      XCTAssertEqual(metadata.st_mode & 0o777, 0o600)
      XCTAssertEqual(
        try FileManager.default.contentsOfDirectory(atPath: root.path).sorted(), ["original", "output"])
    }
  }

  func testMacOSTemporaryAliasRemainsUsable() throws {
    let root = URL(fileURLWithPath: "/tmp/LatchphraseAudit-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VaultStore(rootURL: root)
    XCTAssertTrue(try store.list().isEmpty)
    let source = root.appendingPathComponent("sample.latchpkg")
    try Data([1, 2, 3]).write(to: source)
    XCTAssertEqual(try VaultStore.readPackage(at: source), Data([1, 2, 3]))
  }

  func testPublicExportRoundTripAndInvalidPayloadPreserveDestination() throws {
    try withDirectory { root in
      let store = VaultStore(rootURL: root.appendingPathComponent("Vaults"))
      let password = "unique audit export passphrase"
      let session = try store.create(name: "Protected", password: password)
      let package = try store.exportPackage(session, password: password)
      let output = root.appendingPathComponent("output.latchpkg")
      try VaultStore.writePackage(data: package, to: output)
      XCTAssertEqual(try VaultStore.readPackage(at: output), package)
      XCTAssertThrowsError(try VaultStore.writePackage(data: Data("plain text".utf8), to: output))
      XCTAssertEqual(try Data(contentsOf: output), package)
      XCTAssertEqual(
        try store.importPackage(VaultStore.readPackage(at: output), password: password).name, "Protected")
    }
  }

  func testPermissionFailurePreservesPreviousOutputAndLeavesNoTemporaryFile() throws {
    try withDirectory { root in
      let output = root.appendingPathComponent("output.latchpkg")
      let original = Data([1, 2, 3])
      try original.write(to: output)
      let descriptor = try VaultFileIO.openDirectory(at: root, create: false)
      defer { close(descriptor) }
      XCTAssertEqual(chmod(root.path, 0o500), 0)
      defer { _ = chmod(root.path, 0o700) }
      XCTAssertThrowsError(
        try VaultFileIO.atomicWrite(Data([9]), directory: descriptor, name: output.lastPathComponent))
      XCTAssertEqual(try Data(contentsOf: output), original)
      XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["output.latchpkg"])
    }
  }

  func testSeparateStagingDirectoryCommitsWithoutSiblingTemporaryFile() throws {
    try withDirectory { root in
      let destination = root.appendingPathComponent("destination")
      let stagingURL = root.appendingPathComponent("staging")
      try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: stagingURL, withIntermediateDirectories: true)
      let directory = try VaultFileIO.openDirectory(at: destination, create: false)
      let staging = try VaultFileIO.openDirectory(at: stagingURL, create: false)
      defer { close(directory); close(staging) }
      let bytes = Data([4, 3, 2, 1])
      try VaultFileIO.atomicWrite(
        bytes, directory: directory, name: "export.latchpkg", stagingDirectory: staging)
      XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("export.latchpkg")), bytes)
      XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: stagingURL.path).isEmpty)
      XCTAssertEqual(
        try FileManager.default.contentsOfDirectory(atPath: destination.path), ["export.latchpkg"])
    }
  }

  func testSeparateStagingFailedCommitPreservesOutputAndCleansOnlyOwnFile() throws {
    try withDirectory { root in
      let destination = root.appendingPathComponent("destination")
      let stagingURL = root.appendingPathComponent("staging")
      try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: stagingURL, withIntermediateDirectories: true)
      let original = Data([1, 2, 3])
      try original.write(to: destination.appendingPathComponent("export.latchpkg"))
      try original.write(to: stagingURL.appendingPathComponent("unrelated"))
      let directory = try VaultFileIO.openDirectory(at: destination, create: false)
      let staging = try VaultFileIO.openDirectory(at: stagingURL, create: false)
      defer { close(directory); close(staging) }
      XCTAssertEqual(chmod(destination.path, 0o500), 0)
      defer { _ = chmod(destination.path, 0o700) }
      XCTAssertThrowsError(
        try VaultFileIO.atomicWrite(
          Data([9]), directory: directory, name: "export.latchpkg", stagingDirectory: staging))
      XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("export.latchpkg")), original)
      XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: stagingURL.path), ["unrelated"])
      VaultFileIO.removeEmptyDirectory(at: stagingURL, matching: staging)
      XCTAssertEqual(try Data(contentsOf: stagingURL.appendingPathComponent("unrelated")), original)
    }
  }

}
