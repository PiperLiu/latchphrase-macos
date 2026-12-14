# Latchphrase

A native macOS workspace for reading and editing encrypted projects. Built from small SwiftUI, AppKit, CryptoKit, and Security components, with a deliberately narrow attack surface.

**macOS 26+ · Swift 6 · English / Simplified Chinese · local-first**

## Get Latchphrase

For everyday use, get Latchphrase from the [Mac App Store](https://apps.apple.com/app/id6847141948) when available in your region. Version 1.0.0 was submitted for review on December 14, 2026. The listing may be unavailable until Apple approves and releases it. The submitted app requires Apple silicon and macOS 26 or later.

GitHub releases provide source code only. We do not distribute unsigned or ad-hoc builds, installers or disk images here. You should never need to bypass Gatekeeper to install an official copy.

## Guides and support

| English | 简体中文 |
| --- | --- |
| [English tutorial](https://latchphrase.birdybank.top/en/guide/) | [中文教程](https://latchphrase.birdybank.top/zh/guide/) |
| [Keyboard shortcuts](https://latchphrase.birdybank.top/en/guide/#keys) | [键盘快捷键](https://latchphrase.birdybank.top/zh/guide/#keys) |
| [Encrypted backups](https://latchphrase.birdybank.top/en/guide/#backup) | [加密备份与恢复](https://latchphrase.birdybank.top/zh/guide/#backup) |
| [Encrypted clipboard](https://latchphrase.birdybank.top/en/guide/#copy) | [剪贴板加密](https://latchphrase.birdybank.top/zh/guide/#copy) |
| [Agent access with MCP](https://latchphrase.birdybank.top/en/guide/#agent) | [Agent 访问与 MCP 配对](https://latchphrase.birdybank.top/zh/guide/#agent) |
| [Security FAQ](https://latchphrase.birdybank.top/en/security/) | [安全问答](https://latchphrase.birdybank.top/zh/security/) |
| [Privacy policy](https://latchphrase.birdybank.top/en/privacy/) | [隐私政策](https://latchphrase.birdybank.top/zh/privacy/) |
| [Support](https://latchphrase.birdybank.top/en/support/) | [技术支持](https://latchphrase.birdybank.top/zh/support/) |
| [Website and demos](https://latchphrase.birdybank.top/en/) | [官网与交互演示](https://latchphrase.birdybank.top/zh/) |

## Build from source for development

If you have Xcode 26 or later and want to inspect or modify the app, build your own local copy.

```sh
make app
open dist/Latchphrase.app
```

Open `Package.swift` in Xcode for development, or use `make build`. The packaged app is required to exercise the sandbox and embedded XPC service. A direct `swift run` is not a security-equivalent application.

The default build is ad-hoc signed for this Mac and has network uploads disabled in both code and the helper’s OS entitlements. Set `SIGNING_IDENTITY` to a verified Developer ID Application identity to enable the separately authenticated upload capability for distribution. See [development](spec/development.md). App Store submission and notarization are not completed by a local build. Device-key enrollment may fail without a suitable signing identity; password unlock remains available and enrollment errors are surfaced.

## First project

1. Import a folder, file, or ZIP, or create an empty project. Choose a project name and a password of at least 12 characters.
2. Files are copied into an encrypted vault in the app's sandbox container. Original files remain unchanged. New empty projects show their name by default. Import forms hide the name by default. Choose **Show project name when locked** to change this, and optionally add a password hint. Keep secrets out of both fields. Creation and package import check for a complete password in them. Later edits have no password to compare against. These visible fields are stored unencrypted on this Mac; files and internal paths remain encrypted.
3. Select files in the navigator. Edit text, preview basic Markdown, zoom images, and play supported audio from memory. Changes are encrypted in the background after a short pause or with Command-S. Wait for **Saved & encrypted** before relying on the new version. A failed write keeps your draft in memory for retry.
4. Export the whole project or just the current file as a `.latchpkg` with its own password. The export gets fresh keys. Keep the workspace active until the export finishes. Hiding it cancels an outstanding save authorization. Preserve the original package bytes when transferring it. There is no password reset and the local device key cannot recover an export.
5. Lock with Shift-Command-L. The app also locks after five idle minutes, sleep, or session deactivation; switching apps immediately hides its work surface.

Project properties are editable after unlocking via the toolbar’s **Project settings** button: rename the project, show/hide its locked name, or change/clear its password hint. Export packages contain an encrypted name and no local hint. Version 1.0.0 supports format 3 only. Earlier development vaults and packages are unsupported. See [project properties](spec/project-properties.md).

## Reading and editing

The Files sidebar follows the current document. Click a folder or the project name to fold it. Option-click a folder to include descendants. Right-click the project name or blank tree area to create or import at the root, expand all or collapse all. Right-click a folder to import there or limit a search to that subtree. Right-click a file to duplicate it or export just that file in an encrypted package. The scope button reveals the active file. The filename filter temporarily opens matching branches. Arrow keys browse the focused tree. Return opens a file or toggles a folder.

Click a folder above the editor to browse its children. Click the filename or press Shift-Command-Period to browse siblings. Filter by typing, use Up or Down to move and press Return to open. The up-arrow button goes to the parent. Right-click a path component to reveal it in Files. Copy name and Copy relative path send plaintext to the local clipboard only on request.

Quick Open accepts a name, path or abbreviation. With no query it prioritizes open tabs. Use Up and Down, Return and Escape. Type `:24` to jump within the active file, `notes.md:24` to open a file at a line or `notes.md:24:5` for a column. Lines and columns start at 1. Full-width input such as `：２４：５` also works. An exact relative path takes precedence over a numeric suffix.

Right-click selected text to encrypt the exact selection, collect its lines for a prompt or search the project for a short single-line selection. A secondary click elsewhere moves the caret there. The editor menu includes private find, Go to Line and, for editable documents, replacement, line actions and save.

Project search covers all UTF-8 documents including committed editor input before autosave. Results are literal, optionally case-sensitive, grouped by path and limited to 500 matches. Select a result to jump to it. Queries and snippets stay in memory and clear when the workspace is hidden.

Use the text-size menu for read-only mode, font size, line numbers and wrapping. UTF-8 files over 2 MB open in read-only pages. Command-F searches the visible page, while project search and Go to Line span pages. A match crossing a page boundary selects its first part. A tab remembers its position during the unlocked session.

| Action | Shortcut |
| --- | --- |
| Import files or open one encrypted package | Command-O in the library, Shift-Command-I in a project |
| Create a project or file | Command-N |
| Quick Open inside the project | Command-P or Command-O |
| Go to line or line and column | Control-G |
| Browse containing folder | Shift-Command-Period |
| Rename the focused tree item | F2 |
| Focus Files / Search in files | Shift-Command-E / Shift-Command-F |
| Toggle sidebar | Command-B |
| Previous / next tab | Shift-Command-[ / Shift-Command-] or Shift-Control-Tab / Control-Tab |
| Close active tab | Command-W in the workbench or Option-Command-W |
| Select line | Command-L |
| Move lines up / down | Option-Up / Option-Down |
| Duplicate lines up / down | Shift-Option-Up / Shift-Option-Down |
| Indent / outdent | Command-] / Command-[ or Tab / Shift-Tab with a selection |
| Toggle wrapping | Option-Z |
| Find in text / Find and replace | Command-F / Option-Command-F |
| Next / previous match | Command-G / Shift-Command-G |
| Larger / smaller / default text | Command-Plus / Command-Minus / Command-0 |
| Save now | Command-S |
| Encrypt exact selection | Shift-Command-C |
| Add whole lines to the selection list | Shift-Command-P |
| Review a one-read Agent request | Control-Option-Command-A |
| Export an encrypted package | Option-Command-E |
| Lock | Shift-Command-L |

An ordinary import can add files to an existing or new folder inside the open project. Choose a different destination on a name conflict. Open a single encrypted package separately to create a new project. Cancelling or entering the wrong package password keeps the current project open.

## Copy and chat

For a formatted prompt that includes file paths, select lines and use **Add lines** (Shift-Command-P), or add a whole file from the navigator context menu. Collect ranges from several files, then choose **Next** to read the latest content at those line numbers. Review file paths, the optional tree and every selected line before copying. Optional identifier renaming and whitespace compaction are heuristic transformations and can alter semantics; they are not redaction.

For just the highlighted text, use **Encrypt selection** (Shift-Command-C). To encrypt text already on the clipboard, explicitly choose **Clipboard → Encrypt clipboard text** and check the preview. This cannot recall earlier plaintext copies.

1. Choose **Latchphrase** and copy the encrypted message. Paste it into the intended destination.
2. Return to **Message & key** in the status bar. Copy the key and deliver it over a different trusted channel. Locking discards the pair. Copying another separate-key message replaces it.
3. The recipient opens an unlocked Latchphrase workspace, chooses **Clipboard → Decrypt message**, pastes the encrypted message and enters the key. The read-only preview stays in memory.

**Chat with Python** is an alternate format for recipients with a Python execution tool and `cryptography`. It includes a decoding recipe. Both formats default to a separate key. Including the key in a chat message only disguises the text. Anyone who captures both parts can read the original, including a chat provider given both. Latchphrase makes no connection to a chat service.

Clipboard content is outside the vault. Latchphrase marks its copies transient/concealed and clears its own unchanged clipboard after 60 seconds or on lock. These markers are advisory; other apps may already have copied the content.

## Read once from a local Agent

1. **Set up.** Unlock a project and open **Agent** in the status bar. Merge the JSON into your MCP client settings or use **Copy TOML** for Codex. Already configured? Check the channel and select **Ready to pair**.
2. **Pair.** Click **Copy pairing prompt** and send it in the intended Agent chat. Keep the sheet open while you switch apps. Return with the eight-digit code. The app resumes the current step. Never send a project password to an Agent.
3. **Share.** Enter the code, choose the scope and check every page. For a specific passage, right-click selected text. For multiple items, open Agent from the selection list. Click **Allow one read**, then **Copy reading prompt** and send it in the same chat. Keep the same MCP process running.

A link badge in Files shows whether a file or excerpt is included in an unused snapshot. Select a badge to view or revoke the grant. Later edits stay private. Each new read requires fresh approval.

The default is off. A channel number selects a local Unix socket. There is no HTTP listener, stored access token or unattended project access. Only the reviewed snapshot crosses the boundary. **The MCP client gets plaintext and can retain it or send it online.** The app's upload allowlist cannot constrain that client. Names in comments, strings and prose may survive identifier rewriting. Read the [Agent access guide](spec/agent-access.md) before sharing.

## Network

The main app has **no network entitlement**. The status button opens per-project exact-host upload rules and activity. Adding a hostname makes no connection. In a verified Developer ID build, an explicit action can send an independently password-encrypted snapshot to a presigned HTTPS PUT URL, including compatible S3 endpoints, through a separately sandboxed and authenticated XPC helper. The Mac App Store edition and ad-hoc local builds keep that helper OS-blocked from networking and disable the upload action. No background sync, credentials manager, website browser, or telemetry is included.

## Validation and specifications

```sh
make format
make lint
make test
make validate
make hooks
```

The packaged offline checks run with `make probe`. See the [privacy review](spec/security-audit-2026-12-14.md) and [device verification](spec/device-unlock.md#signed-diagnostic-commands) for the optional read-only Keychain preflight and attended user-presence check.

Start with [spec index](spec/README.md), [feature matrix](spec/features.md), [security model](spec/security.md), and [verification evidence](spec/verification.md). Agents must keep these synchronized with code.

Version 1.0.0 is bounded to 32 MiB per file and 128 MiB of project plaintext; text editing is capped at 2 MB. It has not undergone an independent cryptographic audit. It does not defend a compromised OS, privileged memory access, screen capture, accessibility abuse, or copies already made outside the app. No decrypted volume is mounted.

## License

The source is available under the [MIT License](LICENSE). You can build it for free. The official Mac App Store edition starts free and may become a paid download. The maintainer intends to keep the source open and retain store proceeds as personal income. Contributing does not create a right to compensation or a share of sales. Read [Contributing](CONTRIBUTING.md) before submitting a change.

Vendored Argon2 retains its upstream CC0 / Apache-2.0 terms. See [third-party notices](THIRD_PARTY_NOTICES.md).

## Run from Xcode

Open `Latchphrase.xcodeproj`, select the shared **Latchphrase** scheme and **My Mac**, then press Command-R. This builds, packages, verifies and launches `dist/Latchphrase.app`. Open this project rather than `Package.swift` for the application run workflow. Debug builds run without an attached debugger to preserve the signed security boundary. Module tests remain available through `make test` or the Swift package.

The scheme uses macOS Launch Services. Xcode may show “Finished running open” while Latchphrase runs independently. Quit Latchphrase with Command-Q before rerunning to load a fresh build; Xcode Stop does not stop the app.
