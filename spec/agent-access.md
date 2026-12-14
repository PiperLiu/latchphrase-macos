# Local Agent access

Latchphrase can hand one reviewed text snapshot to a local MCP client. It starts with access off. The client has no tool for unlocking, browsing, searching, retrieving paths, editing or approving. The application has no HTTP listener. The number in the UI names a Mac-local Unix socket.

## Set up a client

1. Build and open the packaged application. Choose **Agent** in the unlocked status bar or press Control-Option-Command-A. Choose a channel from 1024 through 65535. The initial value is 47291. The last successfully started number is the only saved Agent preference.
2. Copy the JSON configuration, or choose **Codex · TOML** for [Codex MCP configuration](https://developers.openai.com/codex/mcp/). Merge it with the client's own settings. The generated command uses the actual app executable. Copying uses the normal host-only clipboard with conditional cleanup. There is no password, channel secret, project name or path to a project in the configuration. The app's installation path may reveal a local account name.
3. If your client uses another schema, configure a stdio server with the same executable and arguments. Keep a single process alive from pairing through reading. Moving the app or changing the number requires updating the client.

Example for an application installed under `/Applications`

```toml
[mcp_servers.latchphrase]
command = "/Applications/Latchphrase.app/Contents/MacOS/Latchphrase"
args = ["--mcp-stdio", "--channel", "47291"]
```

## Authorize a snapshot

- Click **Start pairing**. Ask the intended client to call `latchphrase_pair` with empty arguments and show the eight digits. Pairing is open for two minutes. A request pins the first client key and starts a two-minute review window. A repeated call by that same client returns the same code without extending the window.
- Switching to the client hides the sheet. Come back to **Review Agent request** in the status bar. For an exact selection, highlight it and use its context menu. For multiple files or line ranges, use **Agent** in the selection list. If no selection is available, choose the source explicitly. Enter the eight digits shown by the trusted client, including any leading zeros. Only enter codes for requests you initiated.
- Review all pages. Individual selections and files contain only their text. The current file option uses the confirmed editor draft. Basket ranges use current one-based line positions, anonymous `item_N` headers, line numbers and fences. No file tree or real path header is added. Identifier replacement defaults on, with a fresh map per output. It preserves strings, comments, many keywords and non-ASCII text. Check for paths, names, credentials and instructions embedded in the selected content.
- The entire reviewed output is limited to 256 KiB of UTF-8. Single-selection and document inputs also have this cap. Oversized output fails without truncation. Previews are paged at 64 KiB. A scope or transformation change disables approval until the matching preview is ready.
- Choose AES-256-GCM or ChaCha20-Poly1305 and a lifetime of 30, 60 or 180 seconds. **Allow one read** seals the exact preview. Ask the paired client to call `latchphrase_read` with empty arguments before expiry. Switching applications keeps the grant available. No later edits are included.
- Revoke from the sheet or the stop button beside the status. A lock request, project replacement, the idle deadline or expiry terminates access. Client traffic never counts as user activity. The app consumes the grant before writing its encrypted response. A disconnected client can lose that read. Pair again if needed.

## Implementation and limits

`LatchphraseEntry` routes `--mcp-stdio --channel N` to `AgentMCP` before SwiftUI initialization. The server handles newline-delimited UTF-8 JSON-RPC, initialization, ping, tool discovery and the two zero-argument tools. Each input line is limited to 64 KiB. Malformed channel arguments and oversized input terminate this mode. The preferred revision is 2025-11-25, with earlier 2025-06-18, 2025-03-26 and 2024-11-05 tool exchanges supported. The implementation follows the [stdio transport](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports), [initialization sequence](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle) and [tool protocol](https://modelcontextprotocol.io/specification/2025-11-25/server/tools).

`AgentChannel` binds an `AF_UNIX` socket under the sandbox's temporary directory with mode 0600. Each side checks the peer UID. The path uses only a validated number. Four-byte length prefixes are bounded before allocation, GUI requests are limited to 33 bytes and I/O uses a two-second deadline. A single serial listener handles requests off the UI thread. Only the main actor can commit a live reply. Listener replacement invalidates outstanding callbacks. Closing unlinks the original socket when its inode matches. A crash can leave an empty socket node. If the channel is busy or stale, choose another number and update the client. No project bytes are written to the socket path as a file.

`AgentPair` uses ephemeral [Curve25519 key agreement](https://developer.apple.com/documentation/cryptokit/curve25519/keyagreement) and [HKDF-SHA256](https://developer.apple.com/documentation/cryptokit/sharedsecret/hkdfderivedsymmetrickey%28using%3Asalt%3Asharedinfo%3Aoutputbytecount%3A%29). The protocol version, channel and ordered public keys bind separate comparison, authentication and payload keys. The verification code is a short human check. The client must also prove possession with HMAC-SHA256 over the session context. A fresh authenticated box uses [AES-GCM](https://developer.apple.com/documentation/cryptokit/aes/gcm) or [ChaChaPoly](https://developer.apple.com/documentation/cryptokit/chachapoly), binding the context and cipher identifier. No vault key or password enters this protocol.

The encrypted hop ends at the local stdio process. The MCP host receives the approved text in plaintext. It can log, cache, share or forward the result outside Latchphrase's network controls. Revocation cannot retract data already committed. The pairing code does not identify a software publisher. A same-user process can race pairing, block a channel or present misleading information. Use an independently trusted client display, reject unsolicited requests and treat tool output as untrusted data. Compromised hosts, privileged UI automation, screen capture and guaranteed memory erasure remain outside the [security model](security.md).
