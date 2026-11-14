# Encrypted storage and portable format

Status: implemented in `Sources/VaultCore/VaultModels.swift`, `VaultCrypto.swift`, and `VaultStore.swift`. Verified by `Tests/VaultCoreTests/VaultTests.swift`. Format version: 1. These details are compatibility requirements; update the implementation, tests, and this document together.

## Storage boundary

The signed sandboxed application supplies a `VaultStore` root inside its own Application Support container. The store creates that directory with mode 0700 and rejects a symlink root. Each project is a regular file named `<random UUID>.latchvault`, mode 0600. The locked project list contains opaque IDs and filesystem modification times, never a persisted plaintext title. Files, paths, project names, and allowlists are decrypted into memory only. There is no mounted plaintext volume, temporary extraction directory, or document autosave file.

A `VaultSession` owns the decrypted files and key in process memory. The editor receives byte buffers, not plaintext URLs. Saving validates the whole session, seals every file with a fresh random AES-GCM nonce and new revision ID, then atomically replaces the ciphertext envelope. A failed encryption or validation leaves the old file intact. Atomic filesystem replacement protects against incomplete writes; it is not a power-loss durability or external rollback guarantee. Locking releases buffers and calls best-effort clearing where possible; Swift copies and operating-system memory cannot be proven erased.

## Envelope schema

An envelope is UTF-8 JSON with sorted keys. Binary data use Foundation Codable base64. Only the following outer metadata are visible:

| Field | Version 1 value |
| --- | --- |
| `magic` | `LATCHPHRASE-VAULT` for local storage, `LATCHPHRASE-PACKAGE` for export |
| `version` | integer 1 |
| `projectID` | random UUID |
| `revision` | new UUID on every save |
| `kdf` | `{algorithm:"argon2id", version:19, memoryKiB:65536, iterations:3, parallelism:1}` |
| `salt` | random 16 bytes |
| `wrappedKey` | 12-byte nonce + 32 encrypted key bytes + 16-byte GCM tag |
| `manifest` | authenticated encrypted JSON manifest |
| `objects` | dictionary of opaque file UUIDs to authenticated encrypted bytes |

The password passes through the vendored Argon2id reference implementation, version 19, at exactly 64 MiB / 3 passes / 1 lane, producing a 32-byte wrapping key. Version 1 accepts only those exact parameters, preventing attacker-selected excessive resource consumption. A password is never stored; create/export require at least 12 characters and at most 4096 UTF-8 bytes. The format does not provide password recovery.

The wrapping-key AAD is the UTF-8 string `latchphrase/v1/key/<project UUID>/<base64 salt>`. A wrapped project key is 32 random bytes. The project key encrypts both the manifest and all file objects with CryptoKit AES-256-GCM. The combined format is nonce, ciphertext, and tag. The encrypted manifest contains `name`, `allowedHosts`, and a `files` array with file `id`, relative `path`, and byte `size`.

Manifest/file AAD is `latchphrase/v1/<magic>/<project UUID>/<revision UUID>/<base64 salt>/<lowercase SHA256 hex of wrappedKey>/<role>`. Role is `manifest` or `file/<file UUID>`. This binds ciphertext to the project, format, password wrapper, revision, and file identity. Replacing a current object's ciphertext with an older revision fails authentication. Replacing the entire project with a valid older copy cannot be detected without an external trusted monotonic counter; this version does not implement one.

## Import and export

`.latchpkg` is a single portable JSON envelope, not a ZIP archive. Export creates a new project UUID, 256-bit project key, salt, password wrapper, revision, and freshly encrypted objects. A local device key cannot open it. Network permissions are omitted/reset. Import authenticates and validates the complete package before creating a new local project; it rotates the project UUID and key again, and uses the chosen local password (or package password). An imported package never grants network permission.

The source of an ordinary file/folder/ZIP import remains unchanged. Encryption is a copy operation; it does not securely erase the original. No export password, keychain credential, recovery key, or device-bound key is included in plaintext. Losing the export password makes that package unusable.

## Version 1 limits and validation

- File: at most 32 MiB; project plaintext: at most 128 MiB; at most 10,000 files.
- Encoded envelope: at most 192 MiB; encrypted manifest: at most 8 MiB.
- Paths: nonempty relative slash-separated paths, max 4096 UTF-8 bytes; each component max 255 bytes. Absolute paths, dot components, backslashes, control characters, empty components, duplicate case-insensitive/NFC paths, duplicate file UUIDs, and file/directory collisions are rejected.
- The store rejects symlink project files and verifies the internal project identity against its filename. Package readers open with no-follow/nonblocking flags, reject special files, and bound every read even if the source grows. Readers validate the header before Argon2 allocation and authenticate every object before returning a usable session.
- This first version loads the whole project into memory and re-encrypts the full envelope per save. It is deliberately bounded; streaming large projects, incremental object stores, arbitrary password-parameter migration, and backward-version migrations are not implemented.

## Dependencies

CryptoKit, Foundation, Security, and LocalAuthentication come from macOS. Argon2 is statically built from the pinned upstream reference release documented in `Vendor/Argon2/PROVENANCE.md`, with upstream source/license retained. There is no runtime cryptographic download.
