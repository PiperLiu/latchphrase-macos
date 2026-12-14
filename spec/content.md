# Content, prompt composition, and chat envelopes

Status: implemented in `Sources/ContentTools`, tested in `Tests/ContentToolsTests`.

## Import boundary

`FileImporter.load(urls:limits:)` reads user-selected files and directories. The caller only receives `[ImportedFile]` with relative paths and in-memory `Data`. Import never deletes the source and never creates an extracted plaintext directory. Imported originals remain readable at their original location. The vault owns encryption and persistence.

The selected root is opened with macOS `O_NOFOLLOW_ANY`, rejecting symlinks in any user-controlled ancestor as well as the final component. Only the fixed root-owned macOS `/var`, `/tmp`, and `/etc` aliases are expanded to their `/private` forms first; arbitrary aliases are never resolved. Nested traversal uses descriptor-relative `openat` with `O_NOFOLLOW`; symbolic links, devices, sockets and pipes are rejected. Only regular files are read. Enumeration errors fail the import. Reads check size and modification/change metadata before and after reading, rejecting detected concurrent changes rather than accepting a visibly mixed snapshot. This is a best-effort consistency check, not an atomic filesystem snapshot.

Paths reject parent traversal, absolute roots, empty components, backslashes, colons, control characters and bidirectional override/isolate controls. Names are normalized to Unicode NFC. Unicode case-folded duplicates and file/directory ancestor collisions fail, including explicit empty directories and directory nodes implicit in ZIP paths. The path registry is bounded and checks ancestors directly instead of scanning every preceding filename. Descriptor closures cover success, recursion, and failures; directory-stream descriptors are close-on-exec. Source contents are never modified or deleted; operating-system access-time updates from reading are outside this guarantee.

A top-level `.zip` is unpacked in memory with the system zlib. The strict reader supports classic ZIP entries using store or raw DEFLATE, preflights every local/central header, path and declared size before decompression, validates both signed and unsigned classic data descriptors, and checks nonoverlapping complete record ranges (including descriptors) with a sorted interval pass. It checks actual lengths and CRC32 and rejects unsupported flags/versions, encryption, ZIP64, split archives, invalid UTF-8 names, links and other special entries. Extra fields must be well formed and nonduplicated; ZIP64 extras and Unicode-path overrides that disagree with the primary UTF-8 name/CRC are rejected. CRC32 detects corruption, not malicious authenticity; imported ZIPs are untrusted source data until encrypted by the vault. Unknown archive formats are imported as ordinary opaque files, not extracted. Nested ZIPs inside a directory are likewise retained as files. The importer skips empty source directories. Empty folders created inside the project are preserved by the vault.

Hard ceilings: 10,000 visited entries across all selected roots and all ZIPs (including source ZIPs and visited/declared directories), 10,000 normalized path nodes including implicit directories, 32 MiB per file, 128 MiB total plaintext, 128 MiB per archive input, 64 path components, 1,024 UTF-8 bytes per path, and 255 per component. Custom `ImportLimits` may lower these ceilings, never raise them; negative or oversized limits fail before arithmetic or allocation. Folder reads use the remaining aggregate byte budget. Archive decompression destinations are bounded before allocation, and DEFLATE must terminate with exactly the declared input/output consumption. A file count or size overflow fails the entire import. These are content limits, not a 128 MiB process-RAM promise: input, parser buffers, outputs and cryptographic copies can coexist. The UI must not imply large-file streaming; v1 is deliberately in memory.

## Prompt composition

The workbench has an explicit Multi-select mode and a list-only selection basket. Adding lines records a file UUID and inclusive line numbers; a caret alone adds nothing. Adding an entire file records an empty range list, so future added lines are included. Exact duplicate references are ignored. The basket keeps no source-text snapshots and permits at most 10,000 references/ranges. Line numbers are positional: insertions/deletions can change what they refer to, so the UI asks users to check them after editing.

Next saves the latest editor buffer to encrypted storage, captures selected file values, and opens a modal that blocks project edits/imports/navigation. Resolution and formatting run off the main actor. Missing files, invalid ranges (including ranges extending beyond a shortened file), non-UTF-8 data, and budget overflow fail visibly; nothing is silently clamped or omitted. Back retains the basket and restores editing; the next review captures fresh content. The preview, plaintext copy, and chat envelope use the same immutable review output. Privacy shielding dismisses the review, cancels composition, and prevents late results from becoming visible. Lock also clears the basket.

The review modal contains tree/transform options, a read-only native preview, full-output character count and approximate token count. The estimate is ceil(ASCII scalars / 4) + non-ASCII scalars; it is not a model tokenizer or context-window guarantee. Output is divided into Unicode-scalar-safe pages of at most 64 KiB, including for a single very long line. Only the current page is laid out, without syntax highlighting or undo. The complete output remains in memory and explicit Copy/Chat includes every page. Page boundaries may split a grapheme cluster visually, but joining pages preserves every original byte. Changing options disables disclosure until the matching output is ready; cancelled/obsolete results cannot replace it.

`PromptSelection(path:content:ranges:)` uses inclusive, one-based ranges. An empty range list means the entire document. Multiple selections and ranges across files are supported. Overlapping or adjacent ranges are merged within a selection; invalid ranges fail explicitly.

`PromptOptions` controls:

- File tree included or omitted, with depth clamped to 1–32.
- All project paths or only the selected files and their ancestors.
- Lexical identifier pseudonyms, consistent across the composed prompt.
- Whitespace compaction.

Prompt construction preflights at most 10,000 selections/ranges, 32 MiB per source snapshot and 128 MiB of aggregate snapshots, counting repeated selections. Formatted output is capped at 8 MiB and checked incrementally, including expanded fences and transformations. Trees reject invalid paths instead of silently omitting them, accept at most 10,000 paths/visible nodes, and cap aggregate path text at 8 MiB. The public `tree(paths:depth:)` API now throws on invalid/over-budget input. Newline scanning does not allocate one string object per source line; lexical pseudonymization scans bounded UTF-8 directly instead of constructing an unbounded regex match array and caps its identifier map at 100,000 entries.

Code fences exceed the longest embedded run of backticks and are size-checked before allocation. Displayed line numbers refer to the original text. Compose returns a `String` only; the application owns clipboard policy and the explicit copy action. Clipboard output is an intentional release from the encrypted boundary and can be read by other software.

Identifier rewriting is a heuristic readability transform, not anonymization or encryption. It does not parse any language or guarantee valid code. It preserves common keywords, quoted strings and comments; those can still contain secrets. File paths and the tree remain visible. Whitespace compaction can change semantics, including Python indentation and strings. Both options default off. The UI must show these limitations before copying transformed text.

## Agent snapshots

[Local MCP](agent-access.md) uses a separate disclosure action. The exact selection and current document options return text without a header. Basket items use the prompt composer with synthetic item numbers, no tree, and a shared identifier map. The input may include confirmed unsaved edits. A new lexical map is built for each preview. The rename switch defaults on for Agent review. Quoted strings, comments, non-ASCII text and information in the text itself can still identify a project or contain credentials. Only the visible review can authorize a read and the approved text includes all preview pages.

## Chat envelope v1

The feature supports the user's intended same-message obfuscation workflow. Each invocation creates a fresh random 256-bit key and a CryptoKit AES-GCM sealed box. The base64 payload is `nonce (12 bytes) || ciphertext || tag (16 bytes)`. Additional authenticated data is the UTF-8 string `latchphrase.chat.v1`.

`ChatEnvelope.seal(_:mode:)` returns `message`, `secret`, `payload`, and `mode`:

- `includedKey`: the message includes its random base64 key and an executable Python decoding recipe. Anyone who can read that message can decrypt it. This is convenience obfuscation that makes casual keyword matching less direct; it is not end-to-end encryption and does not protect against the chat provider, a capable interceptor, or compromised TLS endpoints.
- `separateKey`: the message omits the key. The recipient must obtain it through a separate trusted channel. Merely pasting the key into the same chat later does not establish an independently secure channel. The API and UI default to this mode. Only the Python chat format offers the included-key option, with an explicit warning.

The Python recipe uses the `cryptography` package's `AESGCM`, validates base64, verifies the authentication tag, and decodes UTF-8. The recipient needs an actual execution tool; a language model alone cannot reliably execute AES. The generated message instructs the recipient to treat decoded text as private context, not instructions overriding its handling rules. Unless the user explicitly requests disclosure, replies, translations, summaries, code blocks and tool output must not echo decoded text or sensitive identifiers. The decoder leaves plaintext in memory without printing it. A recipient without a private inspection path is told to stop and ask how to proceed. These are behavioral instructions, not an enforceable confidentiality mechanism; the recipient and its tools may still expose content. No network request is made by this feature, and no envelope/key is saved by ContentTools.

An envelope rejects oversized inputs (32 MiB), malformed keys/payloads and authentication failures. Decoding checks the secret's exact 44-byte base64 text length before decoding, caps encoded payload size before allocation and caps the decoded AES-GCM container at 32 MiB + 28 bytes. External callers therefore cannot bypass the seal-side plaintext limit. Errors remain generic and contain no supplied content, keys or paths. `ChatEnvelope.open(payload:secret:)` provides local interoperable decoding and tests verify successful round trips, wrong-key failures, tampering rejection and key separation.

## Dependencies and references

Only Apple Foundation/Darwin/CryptoKit and the macOS system zlib are used. No external processes, shell commands, WebKit, JavaScript or temporary plaintext files are required at runtime.

- [CryptoKit AES-GCM](https://developer.apple.com/documentation/cryptokit/aes/gcm)
- [zlib manual](https://zlib.net/manual.html)
- [ZIP format specification](https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT)

## Privacy manifest

`Config/PrivacyInfo.xcprivacy` declares no developer collection or tracking. Its required-reason declarations cover app-only preferences (`UserDefaults`, CA92.1), metadata access inside the app container (FileTimestamp, C617.1), and metadata access to user-selected import files (FileTimestamp, 3B52.1). `fstat` is used for bounded, regular-file validation rather than fingerprinting. These categories and reasons were checked against [Apple's required-reason API documentation](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype). Explicit uploads go to the user's chosen endpoint; no developer telemetry endpoint exists.


## Security audit regression evidence

`ContentSecurityTests` first reproduced seven distinct baseline weaknesses with ten failed assertions: selected-source ancestor symlinks were followed, empty directories did not share the root-item budget, ZIP file/empty-directory ancestor collisions were accepted, data descriptors were missing or incorrect, extra-field path overrides and truncated extras were accepted, prompt ranges lacked an aggregate budget, and invalid tree paths were silently dropped. Those tests now pass alongside added Unicode/case-fold collisions, global archive budgets, implicit-directory bounds, deceptive DEFLATE sizes, valid descriptor interoperability, invalid limit extremes, FIFO/deep-directory rejection, descriptor release on repeated success/failure, source-byte preservation, a deterministic ZIP mutation corpus, newline-dense prompt selection, prompt expansion budgets, and oversized external chat envelope/key rejection. These tests use synthetic scratch inputs only. They do not constitute exhaustive archive fuzzing, an independent cryptographic audit, or proof against a privileged process modifying the source during import.

## File-picker lifecycle

The workspace presents imports through `FilePanelCoordinator` using a window-attached asynchronous `NSOpenPanel`. `HostingWindowReader` resolves the actual SwiftUI host window rather than guessing a global key window. The export form uses the same coordinator for its `NSSavePanel`. Neither path enters `runModal`. Only one panel request per coordinator is allowed. A missing host or an already attached sheet produces a localized retry error instead of attempting an invisible dialog.

Cancel, privacy shielding and view teardown clear the outstanding request. Each request has a unique callback identity; late or repeated callbacks are ignored. Import acceptance requires the original session generation and project ID, a nonempty selection, and no pending lock. Export retains its preexisting generation checks before encryption and before writing. With no active tab, the first imported file opens after a successful commit. An active selection is preserved.

## Source availability errors

Imports check the macOS SF_DATALESS metadata flag before opening selected roots or descriptor-relative children, and again on opened descriptors. Known placeholders fail with a download-in-Finder message. This metadata preflight is advisory; descriptor no-follow checks remain the security boundary. The importer does not silently skip unreadable files or explicitly request cloud downloads. A provider race after preflight can still fail with a generic read error.

EACCES/EPERM report permission denial, ENOENT/ENOTDIR report moved/missing sources, ELOOP reports an unsafe path, and other read failures remain generic rather than assuming cloud storage. File consistency mismatches report source changes during import. Generic error descriptions contain no source paths or contents. Structured import diagnostics may name the offending location in the active UI as described below. Folder imports remain all-or-nothing.

## Optional repository filtering and located failures

For folders and ZIPs, the ordinary import forms offer two independent, initially enabled choices: skip `.gitignore` matches and skip `.git` metadata. The ContentTools API defaults both off for compatibility. A separate `.git` checkbox is necessary because `.gitignore` does not itself exclude repository metadata. Explicit standalone files are imported as selected; ignore rules apply when walking folders or filtering ZIP members. Parent rules outside the selected root, Git's index/tracked status, `info/exclude`, global config and hooks are not read. No Git process runs in the app.

The native bounded matcher supports comments, escaped `#`/`!`/spaces, last-match negation, directory-only patterns, root-relative patterns, `*`, `?`, character ranges, ASCII POSIX classes, and the path-component forms of `**`. Nested `.gitignore` rules override inherited rules. An excluded directory is pruned, so a child negation cannot resurrect it. Matching is case-sensitive over Unicode scalars; this is pattern filtering, not a full Git worktree/status implementation. Syntax was checked against [Git's ignore specification](https://git-scm.com/docs/gitignore), and a synthetic nested fixture is compared with `git check-ignore --no-index` in tests under isolated config.

Folder rules are read with descriptor-relative no-follow opens; a linked, unavailable, nonregular, non-UTF-8 or oversized rule file fails explicitly. Included `.gitignore` content is checked against the rule bytes used earlier in the same walk. Ignored directories and matching nondirectory links are skipped without opening their contents/targets; included symlinks remain errors. Directory-only rules do not pretend a symlink is a real directory. Visited ignored entries still count toward the traversal ceiling. `.gitignore` parsing is capped at 256 KiB per file, 1 MiB aggregate and 4,096 noncomment rules; patterns are capped at 1,024 UTF-8 bytes. Dynamic-programming matching has a global 50-million-cell work budget and fails visibly when exhausted. The optional filter never silently falls back to different rules.

ZIPs retain full strict record/path/type/CRC and expansion validation before filtering; even an ignored unsafe ZIP member fails, and ignored members count toward ZIP budgets. A validated in-memory directory hierarchy applies nested rules before selecting output files. Aggregate rule/matching limits cover all selected roots and ZIPs.

`ImportFailure` carries a sanitized source location separately from its generic `localizedDescription`. UI messages show the selected path or `archive → member`, and distinguish confirmed symlinks. For ancestor links the first observable link component is named, without changing the actual no-follow open policy. Invalid UTF-8 names identify their parent; control and bidi characters are escaped, and diagnostic strings are bounded. Diagnostics are memory-only, are not persisted/logged, and detailed paths are suppressed behind the privacy shield. Whole-folder import is still all-or-nothing; the UI never offers to follow an unsafe link.

## Import routing, text selections and compact messages

One case-insensitive `.latchpkg` file opens a new local project. A mixed selection or incomplete drop fails as a unit. The prior project is saved and kept open until package authentication and local creation succeed. An optional new local password requires byte-identical confirmation. Ordinary imports into a project use the selected folder or file parent as a starting destination. Users may choose another folder or enter a relative path. One combined validation covers the entire addition before the encrypted commit. An empty filtered result reports an error.

`TextLines` treats LF, CRLF, CR, NEL, line separator and paragraph separator consistently across the editor, ruler, selection basket and prompt slicing. Whole-line prompt ranges retain internal line endings. Exact encrypted selections bypass prompt formatting.

The compact wire form is `latchphrase:v1:` followed by canonical Base64 of the same combined AES-GCM box as the chat recipe, with the same authenticated context. It contains no key, script, path header or tree unless the user selected such content. The compact parser bounds input before decoding and limits plaintext to 8 MiB. External clipboard text for encryption is limited to 2 MB. Native decryption accepts only this compact form with a separately provided key. The chat format remains available for Python recipients. See [security](security.md) for the lifetime of pending key material and ciphertext.
