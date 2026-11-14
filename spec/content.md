# Content, prompt composition, and chat envelopes

Status: implemented in `Sources/ContentTools`, tested in `Tests/ContentToolsTests`.

## Import boundary

`FileImporter.load(urls:limits:)` reads user-selected files and directories. The caller only receives `[ImportedFile]` with relative paths and in-memory `Data`. Import never deletes the source and never creates an extracted plaintext directory. Imported originals remain readable at their original location. The vault owns encryption and persistence.

Directory traversal uses descriptor-relative `openat` with `O_NOFOLLOW`; nested symbolic links, devices, sockets and pipes are rejected. Only regular files are read. Enumeration errors fail the import. Paths reject parent traversal, absolute roots, empty components, backslashes, colons and control characters; names are normalized to Unicode NFC. Case-insensitive duplicate paths and file/directory collisions fail instead of overwriting.

A top-level `.zip` is unpacked in memory with the system zlib. The strict reader supports classic ZIP entries using store or raw DEFLATE, validates local/central header consistency, requires nonoverlapping record ranges, checks declared and actual lengths and CRC32, and rejects encryption, ZIP64, split archives, invalid UTF-8 names, links and other special entries. Unknown archive formats are imported as ordinary opaque files, not extracted. Nested ZIPs inside a directory are likewise retained as files. Empty directories are not represented by the current file-only vault model.

Default bounds: 10,000 entries (including visited directories), 32 MiB per file, 128 MiB total plaintext, 128 MiB archive input, 64 path components, 1,024 UTF-8 bytes per path, and 255 per component. All decompression destinations are bounded before allocation. A file count or size overflow fails the entire import. The UI must not imply large-file streaming; the v1 importer is deliberately in memory.

## Prompt composition

`PromptSelection(path:content:ranges:)` uses inclusive, one-based ranges. An empty range list means the entire document. Multiple selections and ranges across files are supported. Overlapping or adjacent ranges are merged within a selection; invalid ranges fail explicitly.

`PromptOptions` controls:

- File tree included or omitted, with depth clamped to 1–32.
- All project paths or only the selected files and their ancestors.
- Lexical identifier pseudonyms, consistent across the composed prompt.
- Whitespace compaction.

Code fences exceed the longest embedded run of backticks. Displayed line numbers refer to the original text. Compose returns a `String` only; the application owns clipboard policy and the explicit copy action. Clipboard output is an intentional release from the encrypted boundary and can be read by other software.

Identifier rewriting is a heuristic readability transform, not anonymization or encryption. It does not parse any language or guarantee valid code. It preserves common keywords, quoted strings and comments; those can still contain secrets. File paths and the tree remain visible. Whitespace compaction can change semantics, including Python indentation and strings. Both options default off. The UI must show these limitations before copying transformed text.

## Chat envelope v1

The feature supports the user's intended same-message obfuscation workflow. Each invocation creates a fresh random 256-bit key and a CryptoKit AES-GCM sealed box. The base64 payload is `nonce (12 bytes) || ciphertext || tag (16 bytes)`. Additional authenticated data is the UTF-8 string `latchphrase.chat.v1`.

`ChatEnvelope.seal(_:mode:)` returns `message`, `secret`, `payload`, and `mode`:

- `includedKey`: the message includes its random base64 key and an executable Python decoding recipe. Anyone who can read that message can decrypt it. This is convenience obfuscation that makes casual keyword matching less direct; it is not end-to-end encryption and does not protect against the chat provider, a capable interceptor, or compromised TLS endpoints.
- `separateKey`: the message omits the key. The recipient must obtain it through a separate trusted channel. Merely pasting the key into the same chat later does not establish an independently secure channel. The API defaults to this mode, while the UI may deliberately choose included-key mode after explanation.

The Python recipe uses the `cryptography` package's `AESGCM`, validates base64, verifies the authentication tag, and decodes UTF-8. The recipient needs an actual execution tool; a language model alone cannot reliably execute AES. The generated message explicitly says to ask for a readable alternative if execution is unavailable. No network request is made by this feature, and no envelope/key is saved by ContentTools.

An envelope rejects oversized inputs (32 MiB), malformed keys/payloads and authentication failures. `ChatEnvelope.open(payload:secret:)` provides local interoperable decoding and tests verify successful round trips, wrong-key failures, tampering rejection and key separation.

## Dependencies and references

Only Apple Foundation/Darwin/CryptoKit and the macOS system zlib are used. No external processes, shell commands, WebKit, JavaScript or temporary plaintext files are required at runtime.

- [CryptoKit AES-GCM](https://developer.apple.com/documentation/cryptokit/aes/gcm)
- [zlib manual](https://zlib.net/manual.html)
- [ZIP format specification](https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT)

## Privacy manifest

`Config/PrivacyInfo.xcprivacy` declares no developer collection or tracking. Its required-reason declarations cover app-only preferences (`UserDefaults`, CA92.1), metadata access inside the app container (FileTimestamp, C617.1), and metadata access to user-selected import files (FileTimestamp, 3B52.1). `fstat` is used for bounded, regular-file validation rather than fingerprinting. These categories and reasons were checked against [Apple's required-reason API documentation](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype). Explicit uploads go to the user's chosen endpoint; no developer telemetry endpoint exists.
