# Encrypted storage and portable format

Status: implemented in `Sources/VaultCore/VaultModels.swift`, `VaultCrypto.swift`, `VaultStore.swift`, and `VaultFileIO.swift`. Verified by the storage, filesystem, and credential tests in `Tests/VaultCoreTests`. Readable and writable format: **3 only**. Earlier development formats are deliberately unsupported; no migration or backward-compatibility path is provided for this unreleased product.

## Storage boundary

The signed sandboxed application supplies a `VaultStore` root inside its own Application Support container. The store opens/creates that directory component by component using descriptor-relative no-follow operations, sets its mode to 0700, and rejects symbolic links in every component. macOS system aliases `/tmp`, `/var`, and `/etc` are explicitly mapped to their `/private` equivalents; arbitrary symlink aliases are not accepted. Each project is a regular file named `<random UUID>.latchvault`, mode 0600. The locked project list reads opaque IDs, filesystem modification times and the bounded local catalog. Only opted-in names are public. The UI starts with visibility enabled for empty projects and disabled on import. An optional password hint is also public. Hidden project names, file contents, internal paths and allowlists are decrypted into memory only. No separate plaintext catalog/index file is created. There is no mounted plaintext volume, temporary extraction directory, or document autosave file.

A `VaultSession` owns the decrypted files and key in process memory. The editor receives byte buffers, not plaintext URLs. Saving validates the whole session, seals every file with a fresh random AES-GCM nonce and new revision ID, then writes an exclusive random temporary ciphertext file in the already-open destination directory and atomically renames it using that same directory descriptor. The temporary file is private (0600) from creation; permissions and `fsync` operate on its open descriptor before the rename. Reads and listings are also relative to the opened vault directory, so replacing an ancestor pathname does not redirect the operation. A failed encryption or validation leaves the old file intact. Atomic filesystem replacement protects against incomplete writes; the containing directory is not durably synced, so this is not a power-loss durability or external rollback guarantee. Failed writes clean only the operation's random temporary filename. Symlink and special-file destinations are rejected, including dangling links, and an existing hard link is replaced rather than modifying its other names. The export helper `VaultStore.writePackage(data:to:)` applies the same descriptor-anchored rename policy to a user-selected destination and validates the package wire shape before touching it. Because `NSSavePanel` grants the selected file rather than arbitrary siblings, exports stage ciphertext in Foundation's same-volume `itemReplacementDirectory` instead of creating a sibling temporary file. The commit uses `renameat` between the opened staging/destination descriptors; cross-volume failure never falls back to truncation or copying. Cleanup removes only the operation's random ciphertext file and, when still identical and empty, the system-created staging directory; it never recursively deletes unexpected contents. This helper has no decryption key and does not authenticate an arbitrary payload; application callers supply bytes produced by `exportPackage`. Locking releases buffers and calls best-effort clearing where possible; Swift copies and operating-system memory cannot be proven erased.

External source paths selected in a system file panel are a separate metadata surface from encrypted internal project paths. AppKit was observed retaining a last-directory bookmark in preferences; `PreferencePrivacy` now cleans the known application-domain navigation keys. This cannot promise that operating-system services or prior backups never recorded the external path. See [security limits](security.md) and the [persistence audit](security-audit-2026-11-17.md).

## Envelope schema

An envelope is UTF-8 JSON with sorted keys. Binary data use Foundation Codable base64. Unknown top-level, catalog and KDF fields are rejected, preventing silently accepted unencrypted sidecar fields. The field names and types below form the complete outer schema for format 3; cryptographic authentication applies to the decoded/bound values, not the formatting of the JSON. Only the following outer metadata are visible:

| Field | Value |
| --- | --- |
| `magic` | `LATCHPHRASE-VAULT` for local storage, `LATCHPHRASE-PACKAGE` for export |
| `version` | integer 3 |
| `catalog` | exact `{displayName: string or null, passwordHint: string or null}`; both null in packages |
| `projectID` | random UUID |
| `revision` | new UUID on every save |
| `kdf` | `{algorithm:"argon2id", version:19, memoryKiB:65536, iterations:3, parallelism:1}` |
| `salt` | random 16 bytes |
| `wrappedKey` | 12-byte nonce + 32 encrypted key bytes + 16-byte GCM tag |
| `manifest` | authenticated encrypted JSON manifest |
| `objects` | dictionary of opaque file UUIDs to authenticated encrypted bytes |

The password passes through the vendored Argon2id reference implementation, version 19, at exactly 64 MiB / 3 passes / 1 lane, producing a 32-byte wrapping key. The reader accepts only those exact parameters, preventing attacker-selected excessive resource consumption. A password is never stored; create/export require at least 12 characters and at most 4096 UTF-8 bytes. The format does not provide password recovery.

The wrapping-key AAD is the UTF-8 string `latchphrase/v1/key/<project UUID>/<base64 salt>`. A wrapped project key is 32 random bytes. The project key encrypts both the manifest and all file objects with CryptoKit AES-256-GCM. The combined format is nonce, ciphertext, and tag. The encrypted manifest contains `name`, `allowedHosts`, and a `files` array with file `id`, relative `path`, and byte `size`. A required `directories` array records relative directory paths, including empty folders. Directory records never appear in the outer envelope. The key-wrapping AAD and KDF remain unchanged.

Manifest/file AAD is `latchphrase/v<version>/<magic>/<project UUID>/<revision UUID>/<base64 salt>/<lowercase SHA256 hex of wrappedKey>/<lowercase SHA256 hex of catalog authentication bytes>/<role>`. Role is `manifest` or `file/<file UUID>`. This binds ciphertext to the project, format, password wrapper, catalog, revision, and file identity. Replacing a current object's ciphertext with an older revision fails authentication. Replacing the entire project with a valid older copy cannot be detected without an external trusted monotonic counter; this version does not implement one.

## Import and export

`.latchpkg` is a single portable JSON envelope, not a ZIP archive. Export creates a new project UUID, 256-bit project key, salt, password wrapper, revision, and freshly encrypted objects. A local device key cannot open it. Network permissions are omitted/reset. Public name visibility and the local password hint are stripped: both catalog fields are null and the hint is absent from the encrypted manifest too. The name remains encrypted in the manifest. Import authenticates and validates the complete package before creating a new local project; it rotates the project UUID and key again, and uses the chosen local password (or package password). An imported package never grants network permission. Import uses a fresh local visibility choice (hidden by default in both UI and storage API) and an optional new hint (default empty), not metadata inherited from the package. Both the storage reader and network validator reject non-null package catalog fields.

For package import and package-file writes, the v3 envelope must exactly match the bytes produced by the existing canonical encoder. This check is performed after bounded decoding and validation of the aggregate object length and canonical UUID keys. It rejects ambiguous duplicate keys and alternate formatting before any replacement. Local vault reads retain the prior authentication and decoding rules. Externally reformatted JSON packages may require the original export. The format and key derivation are unchanged.

The source of an ordinary file/folder/ZIP import remains unchanged. Encryption is a copy operation; it does not securely erase the original. No export password, keychain credential, recovery key, or device-bound key is included in plaintext. Losing the export password makes that package unusable.

## Format limits and validation

- File: at most 32 MiB; project plaintext: at most 128 MiB; at most 10,000 files and 10,000 directories (including implied ancestors).
- Encoded envelope: at most 192 MiB; encrypted manifest: at most 8 MiB.
- Paths: nonempty relative slash-separated paths, at most 64 components and 4096 UTF-8 bytes; each component max 255 bytes. Absolute paths, dot components, backslashes, control characters, empty components, duplicate Unicode case-folded/NFC paths, duplicate file UUIDs, and file/directory collisions are rejected.
- The store rejects symlink project files and verifies the internal project identity against its filename. Package readers open with whole-path no-follow/nonblocking flags, reject special files and ancestor symlinks, and bound every read even if the source grows. Readers validate the header before Argon2 allocation and authenticate every object before returning a usable session.
- This first version loads the whole project into memory and re-encrypts the full envelope per save. It is deliberately bounded; streaming large projects, incremental object stores, arbitrary password-parameter migration, and downgrade migrations are not implemented.

## Session invalidation and device credentials

`VaultSession.clear()` overwrites its owned key bytes best-effort and then removes the key buffer. A cleared session fails subsequent save/export validation, even if a caller later changes its public title; an all-zero key cannot accidentally become a usable replacement encryption key.

Optional device-key enrollment uses an add-then-update strategy. If the same project already has a Keychain item, `SecItemUpdate` replaces it in place with the same user-presence and device-only access-control requirements. Cancellation or failure preserves the old credential; enrollment never deletes first and never falls back to a file or preferences. Retrieval rejects a successful-but-missing or non-32-byte value with a decoding error, and each lookup has a fresh authentication context. Failure/cancellation/attribute-flow tests use a local per-call Security.framework test double. They do not certify real biometric prompts or entitlement support; those still require a suitable signed runtime and human authentication.

## Audit regression coverage

The new filesystem tests replace a destination parent with a symlink after its descriptor is opened and verify the write remains in the original directory. They also verify ancestor-symlink rejection without creating directories through the link, hard-link preservation, restrictive final permissions, safe export read-back, preservation of existing output after an invalid payload, and macOS temporary-path compatibility. Hostile authenticated-package tests cover excessive path depth and strict outer/KDF fields. Credential tests exercise cancelled replacement and malformed successful retrieval without touching the user's real Keychain.

The packaged storage probe explicitly disables name visibility for creation and re-import, and uses unique synthetic content, title, filename, host and three separate passwords. It scans every resulting vault/package for those values in UTF-8, UTF-16 LE/BE, Base64 and hex, and for local/imported raw project keys and their Base64/hex forms. It also verifies 0600 permissions and the expected file count (no extra sidecar/temp output) before cleaning its synthetic directory. It does not print secrets or scan a user's live project memory. Unit tests verify the detector against deliberately exposed representations as well as the complete save/export/import probe.

## Dependencies

CryptoKit, Foundation, Security, and LocalAuthentication come from macOS. Argon2 is statically built from the pinned upstream reference release documented in `Vendor/Argon2/PROVENANCE.md`, with upstream source/license retained. There is no runtime cryptographic download.

## Operation progress

Optional `ProgressHandler` callbacks report encrypted reads, password derivation, file encryption/decryption, validation and encrypted serialization/persistence. File counts are emitted only after each successful authenticated operation; failed authentication cannot report successful decryption. Password derivation stays at the existing Argon2id parameters and exposes no artificial fraction. Progress contains counts/stages, never plaintext filenames, passwords or keys. Callbacks do not alter the wire format or authentication order. Import persistence joins the existing detached create/unlock/package work so those encryption loops do not block the UI; autosave and manual editor saves use a serialized background writer. Navigation and lock wait for older writes and commit synchronously when dirty. The final atomic export write still runs after the last authorization check.

## Locked catalog and project properties

See [project properties](project-properties.md) for the interface and transaction contract. `catalog` is the first sorted envelope key. Library enumeration opens each candidate relative to the vault-directory descriptor with no-follow/nonblocking flags, verifies a regular bounded file, and reads at most 4096 bytes. An escape-aware scanner extracts only the initial catalog object; exact keys, limits and canonical sorted encoding are required. Missing/malformed catalogs fall back to opaque identifiers, so a damaged display header does not hide a project. Listing does not derive a key or authenticate a vault.

Catalog values are **untrusted display information until successful unlock**; they never authorize paths, network requests or credential actions. Authentication bytes concatenate displayName then passwordHint, each as a one-byte presence flag (0/1), four-byte big-endian UTF-8 byte length and the UTF-8 bytes (absent values have length zero). Their SHA256 hash is included in every manifest/file AAD. Changing either field without resealing causes password and device-key unlock to fail. The decrypted name must equal a present catalog name.

Names must be nonblank, single-line and at most 512 UTF-8 bytes. Hints may be empty; otherwise they are single-line, at most 128 Swift characters and 512 UTF-8 bytes. Control characters and explicit Unicode bidirectional embedding/override/isolate controls are rejected. Empty hints encode as null; a non-null empty hint is invalid. Creation and UI updates trim surrounding hint whitespace. Hints are user-provided public text, not a password verifier or recovery mechanism.

Hiding a name or clearing a hint rewrites the current vault atomically and refreshes the library. It cannot retract earlier copies, backups, APFS snapshots or metadata already observed by another process. Creation and package import reject public fields containing a full supplied password, including a separate local password. No secret-derived hint is generated. No password or extra verifier is retained for comparing later edits in Settings.

## Snapshot ordering and export scope

A new edit cancels the previous debounce and invalidates its completion. An already running encrypted write can finish. A serial queue orders its commit before subsequent editor saves and tree mutations. A cancelled completion cannot clear a later dirty buffer or install an older session. A failed editor commit leaves the original encrypted file and the editable draft intact.

Single-file export selects the captured UUID after flushing dirty text and before calling the ordinary package writer. The file menu captures the clicked file independently of the active editor. The toolbar scope picker offers the current file. It keeps only that file, its basename and bytes, clears folders, hint and hosts, and uses the neutral title Latchphrase. A missing UUID fails the export. Whole-project export is the toolbar default. Both retain format 3 and fresh independent keys.
