# Agent instructions

## Product and security boundary

Latchphrase is a native macOS 26+ encrypted project reader and lightweight editor. Read `spec/README.md`, `spec/security.md`, and the relevant feature specification before changing code. Keep the source, tests, specifications, and user-facing claims synchronized in the same commit. Specifications describe implemented facts; planned work must be explicitly labeled.

The app process MUST NOT receive network client/server entitlements. Plaintext project contents, internal filenames, directory trees, prompt snapshots, and decrypted media MUST stay in app memory. The only intentional local metadata exception is the user-configured visible project name (enabled by default) and optional password hint in the authenticated vault catalog. Explain this disclosure in the UI; never add passwords, keys, paths, or contents to the catalog. Export packages must have a null catalog and carry no local hint. Never create a plaintext working directory, temporary preview file, autosave document, log, search index, crash attachment, or restored window state containing project data. Use VaultCore for every project write. Apart from that explicit local catalog, the only intentional plaintext outputs are user-authorized clipboard copies and a single reviewed text snapshot to the paired MCP client. Keep Agent access off by default and local to this Mac. Never let a client discover project metadata, specify a path, approve a request, read subsequent edits, or extend an unlock. See `spec/agent-access.md`. Imported originals remain untouched.

Network access belongs exclusively to the embedded sandboxed XPC broker in verified Developer ID builds. Local/ad-hoc builds MUST leave both processes without networking and reject all broker callers; never restore identifier-only peer authentication. The enabled broker accepts explicit canonical encrypted-package uploads, validates exact hostnames, and never obtains a decryption key. Locking must revoke pending exports and cancel broker connections/transport. Do not add WebKit, analytics, update checks, remote previews, plugins, shell execution, terminal, LSP, or new dependencies without assessing their security boundary and updating the threat model.

## Repository map

- `Sources/Sandbox`: SwiftUI workbench and memory-only AppKit editor; executable target is Latchphrase.
- `Sources/OperationSupport`: transient stage/count progress shared by import and storage; never persist progress metadata.
- `Sources/VaultCore`: authenticated storage, Argon2id, password wrappers, Keychain ACL.
- `Sources/ContentTools`: bounded imports, prompt construction, chat envelopes.
- `Sources/NetworkPolicy`, `NetworkBridge`, `NetworkBroker`: independently tested upload policy, XPC protocol, restricted helper.
- `Vendor/Argon2`: pinned reference code; preserve provenance and license. Do not casually reformat vendor code.
- `Config`: bundle metadata and entitlements. `Scripts`: repeatable validation and packaging.
- `spec`: contract, implementation map, security limits, and acceptance evidence.

## Development loop

Use Xcode 26+ with Swift 6.2+ on macOS 26+. Prefer a focused test while iterating, then run `make format`, `make check`, and `make app` before delivery. `make validate` combines the full path. Use `make hooks` to install the repository pre-commit check. No network dependency resolution is needed. Do not change entitlements to bypass an environment problem. Never claim a test or manual scenario passed unless actually observed.

Keep changes focused. Preserve user edits. Add tests for altered cryptography, import limits, path handling, persistence, XPC capabilities, or disclosure behavior; avoid tests that merely mirror visual implementation. Test save/read-back and failure recovery for stateful changes. Check English and Simplified Chinese key parity, keyboard focus, appearance, and readable native layouts. Run the packaged app when testing security: `swift run` is an unsandboxed developer executable and does not establish a sandbox guarantee.

Keep GitHub Actions manual. Do not dispatch workflows or add automatic triggers without an explicit maintainer request. Use local checks. Public releases contain source only. Direct users to the Mac App Store for the official binary and keep signing artifacts private.

## Source and commits

All identifiers, comments, specifications, commit messages, and repository prose are English. UI strings go through `L` and both localization catalogs. Format with Apple's `swift-format`; use Swift 6 concurrency checking. Never ignore a compiler, formatter, or security-contract failure just to commit.

Use concise conventional commit subjects, e.g. `feat: add encrypted project import` or `fix: preserve edits after save failure`. Before committing, inspect the staged diff and ensure no private imported files, passwords, clipboard samples, app data, binary builds, machine-specific paths, or caches are tracked. Update `spec/features.md` and the affected detailed spec whenever behavior changes. Record material validation and remaining limits in `spec/verification.md`.
