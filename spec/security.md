# Security model

Status: first-version engineering boundary, not an independent security certification. Read alongside `storage.md`, the networking specification, and the shipped app entitlements.

## Intended protection

Latchphrase reduces exposure to ordinary background file scanners and accidental plaintext indexing. Project content and filenames persist as authenticated ciphertext, including while the project is open. Viewing/editing operates on in-memory buffers. There is no public plaintext mount, terminal, external language server, extension host, remote Markdown resource loading, or telemetry requirement.

App Sandbox limits what the app can access; it is not a universal rule preventing every process from reading its container. Encryption remains necessary even when container access is granted to another process. The app does not request Full Disk Access. The main application has no network client or server entitlement. Explicit encrypted-package transfers use a separate network broker with a smaller capability surface; its policy and limitations are documented separately.

## Password and device unlock

Every local project has its own random 256-bit key. Password unlock uses Argon2id and AES-GCM wrapping. No unsalted hash or password-as-key shortcut exists. Each portable export has an independent random key and password wrapper. A password manager and a long unique passphrase are appropriate; there is no recovery backdoor.

The optional local convenience key uses Security.framework's Data Protection Keychain with a `SecAccessControl` object requiring `.userPresence`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, and `kSecAttrSynchronizable = false`. On supported hardware macOS can satisfy user presence with Touch ID; system password fallback is allowed. Each load creates a fresh `LAContext`, requests zero Touch ID reuse duration, and invalidates the context after the lookup. The UI should call this “device unlock” or “Touch ID or Mac password,” not promise biometrics on unsupported hardware. The protected value is the random project key, never the password.

A valid signing identity and appropriate provisioning/access-group support may be required for Data Protection Keychain operations on a particular development machine. An ad-hoc build can fail enrollment or retrieval. Those errors are visible and password unlock remains available. No fallback stores a plaintext key in preferences or ordinary files. Keychain integration is implemented, but successful biometric enrollment/verification requires a supported signed runtime and a human presence test; unit tests do not certify that interaction.

## Session lifecycle

The workspace hides its content when the app becomes inactive; sensitive toolbar titles are redacted and secondary sheets/popovers are dismissed. Five minutes of inactivity, system sleep, and user-session deactivation request a security lock. Locking first saves dirty text to encrypted storage. If a bounded import/export/upload operation is in flight, the request becomes pending and the privacy shield remains active until that operation finishes. Late unlock/create results are not installed after such a request. This is a delayed lock with immediate visual shielding, not a promise to erase an in-flight task's memory instantly. If saving fails, unsaved edits remain in memory behind the shield so the user can repair storage and retry without losing work.

Editor teardown clears its native text storage and undo registrations. System Writing Tools and automatic text analysis/replacement features are disabled for the source editor. These are best-effort controls inside native UI; they do not block privileged screen or accessibility capture.

## Known limits

- An attacker controlling macOS, administrator/root access, malicious code injection, accessibility access, or screen recording may obtain open content. This is not a virtual machine or defense against a compromised operating system.
- Decrypted data occupy app memory, text layout objects, image/audio buffers, and possibly system-managed swap or crash-related facilities. Swift copy-on-write values and native frameworks do not provide guaranteed zeroization.
- File counts, opaque IDs, ciphertext sizes, edit times, and project existence remain visible. Whole-envelope rollback remains possible if an attacker replaces current ciphertext with a previously valid copy.
- Import does not remove originals. Backups can contain prior encrypted envelopes and previously existing source plaintext. Secure deletion on APFS/SSD is not promised.
- Clipboard copy is deliberate disclosure to the system pasteboard and other apps with access. Obfuscation is a convenience transform, not cryptographic anonymization; names and semantics may remain inferable.
- A chat payload sent with its decryption secret is not end-to-end encryption against someone who obtains the full message. HTTPS already provides transport encryption when correctly validated. A separate recipient key exchanged out of band is necessary for stronger payload confidentiality. The UI must distinguish these modes and never claim a pasted key defeats an interceptor who can read it.
- Network allowlists are not permission for arbitrary plaintext uploads. The main process remains OS-blocked from network connections. The broker accepts only deliberate bounded encrypted-package upload requests and does not receive vault keys. Structural package checks cannot prove ciphertext to a broker without a decryption key.
- No first-version external cryptographic audit, hostile-process penetration test, formal proof, or notarized release certification is implied by passing the automated suite.

## Verification and maintenance rules

Security changes require corresponding spec and negative-test changes. `Tests/LatchphraseTests/WorkspaceLifecycleTests.swift` exercises dirty-save-and-lock, pending lock with a late unlock result, and retained edits/recovery when a save fails. Core tests cover wrong passwords, device-key failure, tampering, stale-object substitution, project substitution, KDF resource abuse, randomized exports, independent portable passwords/keys, network-policy reset on import, path collisions/traversal, symlink storage, save/read-back, and absence of known plaintext sentinels from stored ciphertext. Entitlement checks must inspect the built app and helper, not just source plists. Human release verification must exercise password reopening, lock/quit, import/export, device unlock where signing allows, offline behavior, and intentional clipboard disclosure.

Official reference points: [Apple App Sandbox](https://developer.apple.com/documentation/security/app-sandbox), [CryptoKit AES.GCM](https://developer.apple.com/documentation/cryptokit/aes/gcm), [SecAccessControl](https://developer.apple.com/documentation/security/secaccesscontrolcreatewithflags(_:_:_:_:)), and the [upstream Argon2 implementation](https://github.com/P-H-C/phc-winner-argon2).
