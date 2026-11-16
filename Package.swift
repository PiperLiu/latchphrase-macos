// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "LatchphraseMacOS",
  defaultLocalization: "en",
  platforms: [.macOS("26.0")],
  products: [
    .executable(name: "Latchphrase", targets: ["Latchphrase"]),
    .executable(name: "NetworkBroker", targets: ["NetworkBroker"]),
  ],
  targets: [
    .systemLibrary(name: "CZlib", path: "Sources/CZlib"),
    .target(name: "OperationSupport"),
    .target(name: "ContentTools", dependencies: ["CZlib", "OperationSupport"]),
    .target(
      name: "CArgon2", path: "Vendor/Argon2", exclude: ["LICENSE", "PROVENANCE.md"],
      sources: [
        "src/argon2.c", "src/core.c", "src/encoding.c", "src/ref.c", "src/thread.c", "src/blake2/blake2b.c",
      ], publicHeadersPath: "include", cSettings: [.headerSearchPath("src")]),
    .target(name: "VaultCore", dependencies: ["CArgon2", "OperationSupport"]),
    .target(name: "NetworkPolicy"),
    .target(name: "NetworkBridge", dependencies: ["NetworkPolicy"]),
    .executableTarget(name: "NetworkBroker", dependencies: ["NetworkBridge", "NetworkPolicy"]),
    .executableTarget(
      name: "Latchphrase",
      dependencies: ["VaultCore", "ContentTools", "NetworkBridge", "NetworkPolicy", "OperationSupport"],
      path: "Sources/Sandbox", resources: [.process("Resources")]),
    .testTarget(name: "LatchphraseTests", dependencies: ["Latchphrase"]),
    .testTarget(name: "VaultCoreTests", dependencies: ["VaultCore"]),
    .testTarget(name: "ContentToolsTests", dependencies: ["ContentTools"]),
    .testTarget(
      name: "NetworkPolicyTests",
      dependencies: ["NetworkPolicy", "NetworkBridge", "NetworkBroker", "VaultCore"]),
  ],
  swiftLanguageModes: [.v6]
)
