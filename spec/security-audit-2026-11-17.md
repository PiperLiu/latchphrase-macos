# Plaintext persistence audit — 2026-11-17

Subsequent product change: format 3 intentionally stores user-enabled locked project names (default enabled) and optional password hints in a local public catalog. The historical audit below predates that exception. Passwords, keys, file paths and contents remain protected; export packages strip the catalog. See [project properties](project-properties.md) and the latest [verification](verification.md).

Scope: application-controlled disk writes, credentials, preferences, file-panel metadata, editing/previews, logs, clipboard and network caches. This is an internal source/runtime audit, not an independent certification or a forensic scan of privileged OS storage.

## Finding and remediation

**P2: native file-panel navigation bookmark persisted in plaintext-equivalent form.** The normal app's preference keys included `NSOSPLastRootDirectory`. An isolated review container held the same key as binary bookmark data containing the recognizable synthetic import-folder name. Binary plist/bookmark encoding is not encryption. The app never explicitly wrote this key; native AppKit panel behavior introduced it.

`PreferencePrivacy` now clears the observed key and two navigation-history variants within the app's own persistent domain, on launch, defaults notifications, panel completion/cancellation, deactivation, lock and normal termination. Existing language/appearance/geometry settings and other applications' preferences are retained. Regression tests exercise cleanup of binary data, preservation of unrelated domains and actual defaults change notifications. Forms also disable Writing Tools and autocorrection as defense in depth; no claim is made that their earlier default behavior was observed writing secrets.

This is **best-effort removal of retained metadata**, not proof of zero transient writes. Framework keys may change; OS-wide recent-item services, forced termination, storage snapshots and historical backups remain outside app-controlled cleanup. No external paths or user data are recorded in this audit.

## Inspected data flows

| Data | Observed implementation | Persistence boundary |
| --- | --- | --- |
| Project/export/upload passwords | SecureField and task-local strings; Argon2id input; no password preferences, log or file write | Memory; copied Swift strings cannot be guaranteed zeroized |
| Password-derived key | Argon2id result becomes a CryptoKit key; temporary Data buffers get best-effort clearing | Memory; never serialized as an unwrapped key |
| Random project key | AES-GCM password wrapper; optional device unlock stores only the random key with a user-presence, device-only, nonsynchronizing Keychain ACL | Wrapped ciphertext or OS-protected Keychain; no file fallback |
| Project title, paths, allowlist and files | Manifest and objects sealed before VaultFileIO writes | Authenticated ciphertext; opaque IDs, sizes and timestamps remain visible |
| Temporary save/export files | Exclusive 0600 atomic-write staging receives encrypted envelope bytes | Ciphertext only; old originals remain outside the app |
| Editor/Markdown/image/audio/prompt review | Data/String buffers; no NSDocument, external preview URL or plaintext extraction | Memory; system memory/capture limitations remain |
| Error/progress metadata | Sanitized paths held in active UI; generic error descriptions omit paths | Memory; cleared or hidden at lifecycle boundaries |
| App settings | Language, appearance, window geometry, framework navigation history | Nonsensitive settings retained; known navigation history cleaned |
| Explicit copy/chat copy | Controlled host-only pasteboard with privacy markers and conditional timeout/lock cleanup | Intentional plaintext or included-key disclosure; clipboard managers may retain it |
| Upload URL and transport | Transient UI fields; ephemeral URLSession with cache, cookies and credential storage disabled; generic transport errors | No app-managed URL log/cache; actual uploads disabled in local builds |

Normal production code has no project-data logging call. Command-line probes print fixed result/status messages; the broker probe's existing error output concerns a fixed synthetic request. No user credential or file-content output was added. Window state restoration/snapshots are disabled. The native editor disables Writing Tools, text analysis, Services/Find-pasteboard export, print, speech and drag export, and clears undo/text on teardown.

## Runtime inspection and verification

Before remediation, a non-following inventory of the normal app's accessible Data subtree found one encrypted vault and two preference files, all mode 0600. Its preference keys were inspected without printing values. The isolated import-review container held one encrypted vault and one preference file; its known synthetic source directory was detected in the navigation bookmark. No user password or project was decrypted for this audit.

The strengthened packaged storage probe checks unique content/title/path/host/password sentinels and raw local/imported keys across every generated file, including common accidental encodings. It verifies restrictive permissions and rejects unexpected output files. Scope and final executed results are recorded in [verification](verification.md).

The final signed review build was launched against the same isolated container. Disk inspection confirmed the old navigation key and recognizable source-folder bytes were removed after startup. Selecting the synthetic folder again through the real NSOpenPanel still opened the expected project form, and a second disk inspection found no navigation key or source-folder bytes in that app's preference file. The form was cancelled and the review app quit normally; the final two-file container scan again found no known synthetic password, content or source-folder sentinel in raw UTF-8/UTF-16 bytes.

**Observed remaining OS state:** the system Go to Folder field still offered the previous synthetic path even after application-domain cleanup and an app relaunch. This proves retained system navigation state, not where or whether the separate service wrote it to disk. The app-domain cleanup is effective for the reproduced preference residue but does not eliminate that OS-controlled history. No attempt was made to erase global Finder/panel history belonging to the user or other apps.

Limits: these checks do not inspect root-only swap, memory dumps, every framework/OS cache, old APFS snapshots, system-wide input-method histories or clipboard-manager databases. Real biometric Keychain enrollment remains unverified on this host. Imported originals and user-authorized clipboard disclosures are intentional plaintext exposures, not encrypted-container storage.

API reference: preference removal uses Apple's public [removeObject(forKey:)](https://developer.apple.com/documentation/foundation/userdefaults/removeobject(forkey:)); this API does not establish that a prior write never happened.
