import Foundation
import XCTest

@testable import Latchphrase

final class PersistenceProbeTests: XCTestCase {
  func testProbeDetectsEncodedPasswordsAndRawOrEncodedKeys() throws {
    let text = "synthetic secret 密码 8f3d7a2c"
    let key = Data((0..<32).map { UInt8($0 + 100) })
    let patterns = StorageProbe.leakPatterns(strings: [text], keys: [key])
    let representations = [
      Data(text.utf8), try XCTUnwrap(text.data(using: .utf16LittleEndian)),
      try XCTUnwrap(text.data(using: .utf16BigEndian)), Data(Data(text.utf8).base64EncodedString().utf8),
      key, Data(key.base64EncodedString().utf8), Data(key.map { String(format: "%02x", $0) }.joined().utf8),
    ]
    for value in representations {
      XCTAssertTrue(
        StorageProbe.containsLeak(Data("prefix".utf8) + value + Data("suffix".utf8), patterns: patterns))
    }
    XCTAssertFalse(StorageProbe.containsLeak(Data("unrelated bytes".utf8), patterns: patterns))
  }

  func testPersistenceProbeChecksEveryOutputAfterSaveExportAndImport() throws {
    try StorageProbe.run()
  }
}
