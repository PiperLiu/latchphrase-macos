# v0.1 feature contract

| # | Requirement | Implemented behavior | Boundary / follow-up |
| --- | --- | --- | --- |
| 1 | Managed project and efficient checks | English AGENTS, SwiftPM modules, Make format/lint/test/check/app/validate, CI, opt-in hooks, ignore rules | Local build is ad-hoc; App Store release requires signing and review |
| 2 | Specs synchronized with facts | Spec index, module contracts, traceability here and agent requirement to update docs with code | Security review remains separate from passing tests |
| 3 | Encrypted projects, open/drop, password/device unlock | Files/folders/ZIP imported into encrypted container vaults; random opaque project IDs; password every unlock or optional Keychain user-presence key | 32 MiB/file, 128 MiB/project; source originals remain; signed identity needed for reliable device enrollment |
| 4 | Password-protected portable export | Single `.latchpkg`; independent password and fresh project/file keys; import to new local project | No recovery without export password; file count/size metadata leaks remain |
| 5 | Read/edit/new documents and previews | Memory-only TextKit editor, native basic Markdown, image zoom, memory audio, folder paths when creating files, encrypted autosave | UTF-8 text <=2 MB; no external editor or Quick Look; no rich Markdown HTML, external images, scripts, or links |
| 6 | Network status, deny by default, allowlist/S3 | Right status popover; main executable OS-blocked from networking; exact encrypted per-project hosts; separate XPC service explicit presigned HTTPS PUT snapshot upload | No background sync or arbitrary website access; upload activity is app-local, not packet capture |
| 7 | Simple syntax highlighting | Lightweight native keyword/string/number/comment highlighting for common code and Markdown | Not a compiler/parser, no semantic guarantees; coloring capped at 500k UTF-16 units |
| 8 | Repo-style prompt copying | Add selected line ranges, multiple files/snapshots, whole-file context action, tree depth and related/all tree modes, review and copy | Selection snapshots are frozen; no automatic refresh of previously captured content |
| 9 | Optional obfuscation | Identifier pseudonyms and whitespace compaction, explicit preview | Heuristics may change code semantics; secrets are not reliably removed |
| 10 | Chat-channel cost increase | Every invocation opens illustrated explanation; AES-GCM ciphertext + included key + runnable decoder; separate-key advanced option | Included-key mode is obfuscation, not E2EE; Python execution and cryptography dependency required on receiving side |
| 11 | English project, bilingual UI | English code/docs, en/zh-Hans catalogs, in-app language setting | Dynamic filenames and external OS error strings retain their native language |

## Interaction and persistence

The library intentionally lists locked project identifiers instead of revealing encrypted names. Unlock opens one project at a time. The navigator filters relative paths; open files appear as tabs. File content never becomes a filesystem URL inside the editor. Text saves after 700 ms and on navigation, lock, and termination. A save error retains content and prevents intentional lock/termination. The background privacy shield is independent of successful save. Idle timeout is five minutes.

The text component is an isolated AppKit NSTextView wrapper, chosen over a whole editor fork or transitive Tree-sitter dependency graph for this first boundary-focused release. It receives strings and line selections only. It does not use NSDocument autosave/versioning, language services, plugins, text predictions, remote resources, or ordinary plaintext file saves.

Markdown is a native block/inline subset. Hyperlinks are rendered without opening a URL; no WebKit or remote resource fetch occurs. Image and audio viewers use decrypted Data directly. Unsupported binary files remain in the encrypted project and are preserved on export.
