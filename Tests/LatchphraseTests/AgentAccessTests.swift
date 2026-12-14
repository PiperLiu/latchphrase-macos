import AppKit
import ContentTools
import VaultCore
import XCTest

@testable import Latchphrase

@MainActor final class AgentAccessTests: XCTestCase {
  private func workspace() throws -> (WorkspaceModel, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = WorkspaceModel(rootURL: root)
    let files = [
      VaultFile(path: "private/source.swift", data: Data("let secretBird = 42\nprint(secretBird)".utf8)),
      VaultFile(path: "hidden.md", data: Data("unselected sentinel".utf8)),
    ]
    let project = try model.store.create(name: "Fixture", password: "temporary example", files: files)
    model.install(project)
    model.shielded = false
    model.open(try XCTUnwrap(project.files.first(where: { $0.path.hasSuffix(".swift") })))
    return (model, root)
  }

  private func connect(_ model: WorkspaceModel, channel: Int) async throws -> AgentPair {
    let key = AgentPair.PrivateKey()
    let request = Data([AgentPair.hello]) + key.publicKey.rawRepresentation
    let peer = try await Task.detached { try AgentChannel.exchange(request, channel: channel) }.value
    XCTAssertEqual(model.agent.phase, .pending)
    return try AgentPair(key: key, peer: peer, channel: channel, server: false)
  }

  private func approve(_ model: WorkspaceModel, pair: AgentPair, cipher: AgentCipher = .aes) throws {
    model.openAgent(source: .file)
    let review = try XCTUnwrap(model.agentReview)
    let options = AgentReview.Options(source: .file)
    let output = try review.build(options)
    try model.agent.approve(code: pair.code, output: output, options: options, cipher: cipher, seconds: 60)
    model.agentReview = nil
  }

  private func denied(_ request: Data, _ channel: Int) async {
    let result = await Task.detached { try? AgentChannel.exchange(request, channel: channel) }.value
    XCTAssertNil(result)
  }

  func testBothCiphersAndChannelBinding() throws {
    let client = AgentPair.PrivateKey()
    let host = AgentPair.PrivateKey()
    let a = try AgentPair(key: host, peer: client.publicKey.rawRepresentation, channel: 6184, server: true)
    let b = try AgentPair(key: client, peer: host.publicKey.rawRepresentation, channel: 6184, server: false)
    let other = try AgentPair(
      key: client, peer: host.publicKey.rawRepresentation, channel: 6185, server: false)
    XCTAssertEqual(a.code, b.code)
    XCTAssertEqual(a.code.count, 8)
    XCTAssertTrue(a.accepts(b.request))
    XCTAssertFalse(a.accepts(other.request))
    for cipher in AgentCipher.allCases {
      let text = "snapshot 秘密\n" + String(repeating: "z", count: 1000)
      let box = try a.seal(text, cipher: cipher)
      XCTAssertNil(box.range(of: Data(text.utf8)))
      XCTAssertEqual(try b.open(box), text)
      XCTAssertThrowsError(try other.open(box))
      for offset in [0, 5, box.count - 1] {
        var forged = box
        forged[offset] ^= 3
        XCTAssertThrowsError(try b.open(forged))
      }
    }
    XCTAssertThrowsError(try a.seal("", cipher: .aes))
    XCTAssertThrowsError(
      try a.seal(String(repeating: "a", count: AgentChannel.maximumText + 1), cipher: .aes))
  }

  func testScopedBasketIncludesDraftWithoutOtherFilesOrPaths() throws {
    let (model, root) = try workspace()
    defer { try? FileManager.default.removeItem(at: root) }
    model.openAgent()
    XCTAssertEqual(model.agentReview?.initial, .unselected)
    XCTAssertThrowsError(try model.agentReview?.build(.init(source: .unselected)))
    model.agentReview = nil
    model.text = "let realName = 1\nprint(realName)\nline three"
    model.dirty = true
    model.selectedRanges = [1...2]
    model.addSelection()
    model.openAgent(source: .basket)
    let review = try XCTUnwrap(model.agentReview)
    let output = try review.build(.init(source: .basket)).preview.text
    XCTAssertTrue(output.contains("let symbol_1 = 1\nprint(symbol_1)"))
    for hidden in ["private", "source.swift", "hidden", "unselected", "line three", "realName"] {
      XCTAssertFalse(output.contains(hidden))
    }
    XCTAssertThrowsError(try review.build(.init(source: .selection)))
    XCTAssertEqual(try review.build(.init(source: .file, rename: false)).preview.text, model.text)
    model.shielded = true
    XCTAssertNil(model.agentReview)
    XCTAssertEqual(model.agent.phase, .off)
  }

  func testNoDisclosureUntilCorrectReviewThenOnlyOnce() async throws {
    let (model, root) = try workspace()
    defer { try? FileManager.default.removeItem(at: root) }
    let channel = Int.random(in: 12000...19000)
    try model.agent.start(channel, in: model)
    defer { model.agent.stop() }
    XCTAssertThrowsError(try AgentChannel.Listener(channel: channel) { _ in nil })
    let pair = try await connect(model, channel: channel)
    await denied(pair.request, channel)
    await denied(Data([AgentPair.hello]) + AgentPair.PrivateKey().publicKey.rawRepresentation, channel)
    model.openAgent()
    let review = try XCTUnwrap(model.agentReview)
    let options = AgentReview.Options(source: .file)
    let output = try review.build(options)
    func submit(_ code: String, _ flags: AgentReview.Options) throws {
      try model.agent.approve(code: code, output: output, options: flags, cipher: .chacha, seconds: 30)
    }
    XCTAssertThrowsError(try submit("wrong", options))
    XCTAssertThrowsError(try submit(pair.code, .init(source: .file, rename: false)))
    model.shielded = true
    model.shielded = false
    model.openAgent()
    XCTAssertThrowsError(try submit(pair.code, options))
    model.agentReview = nil
    try approve(model, pair: pair, cipher: .chacha)
    model.text = "later edit"
    model.shielded = true
    await denied(Data(repeating: 2, count: 33), channel)
    let previous = model.lastActivity
    let encrypted = try await Task.detached { try AgentChannel.exchange(pair.request, channel: channel) }
      .value
    XCTAssertEqual(try pair.open(encrypted), output.preview.text)
    XCTAssertEqual(model.lastActivity, previous)
    XCTAssertEqual(model.agent.phase, .consumed)
    await denied(pair.request, channel)
  }

  func testRevocationIdleExpiryReinstallAndPendingLock() async throws {
    let (model, root) = try workspace()
    defer { model.agent.stop(); try? FileManager.default.removeItem(at: root) }
    let channel = Int.random(in: 21000...29000)
    for attempt in 0..<4 {
      try model.agent.start(channel, in: model)
      let pair = try await connect(model, channel: channel)
      try approve(model, pair: pair)
      switch attempt {
      case 0: model.agent.stop()
      case 1: model.lastActivity = .now.advanced(by: .seconds(-301))
      case 2:
        model.install(try XCTUnwrap(model.session))
        model.shielded = false
      default:
        model.busy = true
        model.requestSecurityLock()
        XCTAssertTrue(model.pendingSecurityLock)
      }
      await denied(pair.request, channel)
      XCTAssertFalse(model.agent.active)
      model.lastActivity = .now
    }
  }

  func testMCPToolsRequireSameClientAndReturnReviewedBytes() async throws {
    let (model, root) = try workspace()
    defer { model.agent.stop(); try? FileManager.default.removeItem(at: root) }
    let channel = Int.random(in: 30000...37000)
    let client = MCPTestClient(channel)
    let second = MCPTestClient(channel)
    let before = try await client.call("latchphrase_pair")
    XCTAssertTrue(before.failed)
    try model.agent.start(channel, in: model)
    let pairing = try await client.call("latchphrase_pair")
    XCTAssertFalse(pairing.failed)
    let duplicate = try await client.call("latchphrase_pair")
    XCTAssertEqual(pairing.text, duplicate.text)
    let other = try await second.call("latchphrase_pair")
    XCTAssertTrue(other.failed)
    let denied = try await client.call("latchphrase_read")
    XCTAssertTrue(denied.failed)
    let code = String(try XCTUnwrap(pairing.text.split(separator: "\n").first).suffix(8))
    model.openAgent(source: .file)
    let options = AgentReview.Options(source: .file)
    let output = try XCTUnwrap(model.agentReview).build(options)
    try model.agent.approve(code: code, output: output, options: options, cipher: .aes, seconds: 60)
    model.shielded = true
    let foreign = try await second.call("latchphrase_read")
    XCTAssertTrue(foreign.failed)
    let received = try await client.call("latchphrase_read")
    XCTAssertFalse(received.failed)
    XCTAssertEqual(Data(received.text.utf8), Data(output.preview.text.utf8))
    let again = try await client.call("latchphrase_read")
    XCTAssertTrue(again.failed)
    XCTAssertEqual(model.agent.phase, .consumed)
  }

  func testCodexConfigurationQuotesPathsAndRejectsControlCharacters() throws {
    let path = #"/Applications/Test "fixture"\App"#
    let toml = try AgentMCP.configuration(channel: 60123, executable: path, format: .codex)
    let lines = toml.split(separator: "\n")
    XCTAssertEqual(lines.count, 3)
    XCTAssertEqual(lines.first, "[mcp_servers.latchphrase]")
    XCTAssertEqual(lines[1], #"command = "/Applications/Test \"fixture\"\\App""#)
    XCTAssertEqual(lines[2], #"args = ["--mcp-stdio","--channel","60123"]"#)
    XCTAssertThrowsError(try AgentMCP.configuration(channel: 1024, executable: "/a\nb", format: .codex))
    XCTAssertThrowsError(try AgentMCP.configuration(channel: 65536, executable: "/Applications/Test"))
  }

  func testConfigurationAndRPCValidation() throws {
    let example = try AgentMCP.configuration(channel: 1122, executable: "/Applications/Example App")
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(example.utf8)) as? [String: Any])
    let servers = try XCTUnwrap(object["mcpServers"] as? [String: [String: Any]])
    XCTAssertEqual(servers["latchphrase"]?["args"] as? [String], ["--mcp-stdio", "--channel", "1122"])
    XCTAssertEqual(servers["latchphrase"]?.count, 2)
    for value in ["1023", "65536", "-1", "１２３４", "../1234", "000012"] {
      XCTAssertNil(AgentChannel.number(value))
    }
    var server = AgentMCP(channel: 1234)
    func invoke(_ method: String, params: [String: Any] = [:]) throws -> [String: Any] {
      let line = try JSONSerialization.data(withJSONObject: [
        "jsonrpc": "2.0", "id": "demo", "method": method, "params": params,
      ])
      let data = try XCTUnwrap(server.respond(line))
      let response = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
      XCTAssertEqual(response["id"] as? String, "demo")
      return response
    }
    XCTAssertNotNil(try invoke("tools/list")["error"])
    XCTAssertNotNil(try invoke("initialize", params: ["protocolVersion": "2025-11-25"])["result"])
    XCTAssertNotNil(try invoke("tools/list")["error"])
    XCTAssertNil(server.respond(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)))
    let answer = try XCTUnwrap(try invoke("tools/list")["result"] as? [String: Any])
    let tools = try XCTUnwrap(answer["tools"] as? [[String: Any]])
    XCTAssertEqual(tools.compactMap { $0["name"] as? String }, ["latchphrase_pair", "latchphrase_read"])
    for method in ["resources/read", "resources/list", "files/list", "vault/unlock"] {
      XCTAssertNotNil(try invoke(method)["error"])
    }
    XCTAssertNotNil(
      try invoke("tools/call", params: ["name": "latchphrase_read", "arguments": ["path": "private"]])[
        "error"])
    XCTAssertNotNil(try invoke("tools/call", params: ["name": "vault_write"])["error"])
    let read = try XCTUnwrap(
      try invoke("tools/call", params: ["name": "latchphrase_read"])["result"] as? [String: Any])
    XCTAssertEqual(read["isError"] as? Bool, true)
  }
}

private actor MCPTestClient {
  private var server: AgentMCP
  init(_ number: Int) {
    var server = AgentMCP(channel: number)
    _ = server.respond(
      Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#.utf8))
    _ = server.respond(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8))
    self.server = server
  }

  func call(_ name: String) throws -> (failed: Bool, text: String) {
    let request = try JSONSerialization.data(withJSONObject: [
      "jsonrpc": "2.0", "id": UUID().uuidString, "method": "tools/call", "params": ["name": name],
    ])
    let data = try XCTUnwrap(server.respond(request))
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let result = try XCTUnwrap(object["result"] as? [String: Any])
    let body = try XCTUnwrap(result["content"] as? [[String: String]])
    return (try XCTUnwrap(result["isError"] as? Bool), try XCTUnwrap(body.first?["text"]))
  }
}
