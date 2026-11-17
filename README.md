# Latchphrase

A native macOS workspace for reading and editing encrypted projects. Built from small SwiftUI, AppKit, CryptoKit, and Security components, with a deliberately narrow attack surface.

**macOS 26+ · Swift 6 · English / Simplified Chinese · local-first**

## Run

```sh
make app
open dist/Latchphrase.app
```

Open `Package.swift` in Xcode for development, or use `make build`. The packaged app is required to exercise the sandbox and embedded XPC service. A direct `swift run` is not a security-equivalent application.

The default build is ad-hoc signed for this Mac and has network uploads disabled in both code and the helper’s OS entitlements. Set `SIGNING_IDENTITY` to a verified Developer ID Application identity to enable the separately authenticated upload capability for distribution. See [development](spec/development.md). App Store submission and notarization are not completed by a local build. Device-key enrollment may fail without a suitable signing identity; password unlock remains available and enrollment errors are surfaced.

## First project

1. Import a folder, file, or ZIP, or create an empty project. Choose a project name and a password of at least 12 characters.
2. Files are copied into an encrypted vault in the app's sandbox container. Original files remain unchanged. Locked cards show project names by default. Turn off **Show project name when locked** for an opaque identifier, and optionally add a password hint. These visible fields are stored unencrypted on this Mac; files and internal paths remain encrypted.
3. Select files in the navigator. Edit text, preview basic Markdown, zoom images, and play supported audio from memory. Changes are encrypted after a short debounce or with Command-S.
4. Export a `.latchpkg` with its own password. The export gets fresh keys. There is no password reset and the local device key cannot recover an export.
5. Lock with Shift-Command-L. The app also locks after five idle minutes, sleep, or session deactivation; switching apps immediately hides its work surface.

## Copy and chat

Select lines and use **Add selection** (Shift-Command-P), or add a whole file from the navigator context menu. Collect ranges from several files, choose a file tree and depth, preview the result, then copy. Optional identifier renaming and whitespace compaction are heuristic transformations and can alter semantics; they are not redaction.

**Chat obfuscation** presents an illustrated explanation every time. Its default output puts AES-GCM ciphertext, a fresh key, and Python decoding instructions in one message. This can make literal keyword matching less direct, but anyone with the entire message can decode it. It is not end-to-end secrecy from an interceptor or the chat provider. The chat tool must actually be able to run Python with `cryptography`. An advanced separate-key mode is also available. Latchphrase does not connect to a chat service.

Clipboard content is outside the vault. Latchphrase marks its copies transient/concealed and clears its own unchanged clipboard after 60 seconds or on lock. These markers are advisory; other apps may already have copied the content.

## Network

The main app has **no network entitlement**. The status button opens per-project exact-host upload rules and activity. Adding a hostname makes no connection. In a verified Developer ID build, an explicit action can send an independently password-encrypted snapshot to a presigned HTTPS PUT URL, including compatible S3 endpoints, through a separately sandboxed and authenticated XPC helper. Ad-hoc local builds keep that helper OS-blocked from networking and disable the upload action. No background sync, credentials manager, website browser, or telemetry is included.

## Validation and specifications

```sh
make format
make lint
make test
make validate
make hooks
```

Start with [spec index](spec/README.md), [feature matrix](spec/features.md), [security model](spec/security.md), and [verification evidence](spec/verification.md). Agents must keep these synchronized with code.

This first release is bounded to 32 MiB per file and 128 MiB of project plaintext; text editing is capped at 2 MB. It has not undergone an independent cryptographic audit. It does not defend a compromised OS, privileged memory access, screen capture, accessibility abuse, or copies already made outside the app. No decrypted volume is mounted.

## License

MIT. Vendored Argon2 retains its upstream CC0 / Apache-2.0 terms; see [third-party notices](THIRD_PARTY_NOTICES.md).

## Run from Xcode

Open `Latchphrase.xcodeproj`, select the shared **Latchphrase** scheme and **My Mac**, then press Command-R. This builds, packages, verifies and launches `dist/Latchphrase.app`. Open this project rather than `Package.swift` for the application run workflow. Debug builds run without an attached debugger to preserve the signed security boundary. Module tests remain available through `make test` or the Swift package.

The scheme uses macOS Launch Services. Xcode may show “Finished running open” while Latchphrase runs independently. Quit Latchphrase with Command-Q before rerunning to load a fresh build; Xcode Stop does not stop the app.

Project properties are editable after unlocking via the toolbar’s **Project settings** button: rename the project, show/hide its locked name, or change/clear its password hint. Export packages contain an encrypted name and no local hint. This unreleased build uses format 3 only; earlier development vaults/packages are unsupported. See [project properties](spec/project-properties.md).
