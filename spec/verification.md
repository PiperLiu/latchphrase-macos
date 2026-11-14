# Initial release verification

Date: 2026-11-15. Platform: Apple Silicon macOS, Xcode 27.1, Swift 6.4. Version: 0.1.0. These are executed results, not planned tests. The final delivery checkout passed `make validate` and `make probe`.

## Automated results

**34 tests passed; zero failures.**

| Suite | Count | Covered behavior |
| --- | ---: | --- |
| VaultCore | 11 | Argon2 known-answer vector, authenticated round trips, ciphertext/plaintext scanning, wrong passwords, tampering and stale object substitution, export key independence, invalid metadata/paths, symlink/special-file rejection |
| ContentTools | 11 | Folder/file bounds, stored/deflate ZIP and CRC, traversal/links/malformed archives, selection ranges/fences, transforms, authenticated chat envelopes |
| Workspace lifecycle | 4 | Dirty save before lock, pending lock during work, rejection of a late unlock result, failed-save retention and recovery |
| Native source editor | 3 | Unicode/multiline paste replacing a selection, binary paste rejection, removal of text/undo/delegate on teardown |
| Network policy | 5 | Exact allowlists, rejected URL/hostname forms, package shape, real exported-package interoperability |

`make lint` passed strict swift-format, spec/security-surface checks, plist validation, and complete English/Simplified Chinese coverage (168 keys). The release app built with warnings treated as errors. Both the final main app and embedded service passed strict code-signature and Hardened Runtime verification. Signed entitlements match the intended boundary: no main-app networking; only the helper has network client access.

Native pasteboard tests require the macOS pasteboard service. The enclosing development tool sandbox denied that service, so full native validation was repeated with normal host permissions. No test was skipped or converted into a fake pass. Build scratch and signing stage use `/private/tmp` to avoid cloud-file-provider metadata interfering with signatures.

## Actual packaged-app probes

`make probe` on the final delivery bundle returned:

```text
SANDBOX_NETWORK_DENIED
BROKER_REJECTED_INVALID_PACKAGE
```

The first checks an outbound socket operation is denied with EPERM. The second exercises the actual embedded XPC service with synthetic invalid bytes and confirms rejection before any upload. Neither probe transmits project data or contacts a remote upload endpoint.

## Operated UI scenarios

The packaged app was opened and operated through native macOS UI automation. Screenshots of the project library, workbench, Markdown preview, prompt inspector, network popover, illustrated chat explanation, and language preferences were actually inspected at their native window sizes.

- Created a synthetic password-protected project and new Markdown file.
- Detected and fixed a real Command-V problem; retested multiline paste and encrypted save successfully, then added regression tests.
- Quit/reopened and recovered saved text after password unlock.
- Entered a wrong password, observed the error, then retried successfully without abandoning the flow.
- Rendered Markdown headings, paragraphs and a code block natively.
- Added a file selection to the prompt inspector; inspected its attributed file/range and generated tree.
- Opened the chat-obfuscation explanation, inspected its three-step diagram and limitations, and generated/copied a message.
- Inspected the offline network panel and disabled upload with no allowed destinations.
- Exported a `.latchpkg` with a different password through NSSavePanel, then imported it and observed identical decrypted content.
- Switched the UI from Simplified Chinese to English and restored system language.
- Returned to the locked project library. Synthetic test vaults were moved out of the user-facing library afterward.

A scan of the newly created application container's three persistent files found none of the synthetic plaintext markers, project title, or original filename. The two ciphertext envelopes also independently contained no such markers. This limited check is evidence about this implementation path; it is not proof against swap, privileged memory access, filesystem snapshots, or every macOS cache.

## Remaining release checks and limits

- Touch ID / protected Keychain enrollment is implemented but not hardware-verified. This host has no Developer ID signing identity. The delivered app uses ad-hoc signing; the app reports enrollment failures and always retains password unlock.
- No live S3 upload was attempted: a valid user-owned presigned destination was not provided. Policy tests, real-package validation, XPC rejection and main-process network denial were verified.
- File/folder/ZIP imports have automated coverage. OS drag-and-drop gestures, image zoom, and audible audio playback were not exhaustively operated across all formats.
- Notarization, App Store submission, signed distribution peer authentication, accessibility audit, load/performance testing at maximum size, and an independent cryptographic/security audit remain future release work.
- This first release intentionally excludes remote Markdown resources, arbitrary network browsing, background sync, terminals, plugins, LSP, decrypted-volume mounting and plaintext file export. Chat included-key mode is obfuscation, never end-to-end secrecy.
