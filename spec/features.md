# v0.1 feature contract

| # | Requirement | Implemented behavior | Boundary / follow-up |
| --- | --- | --- | --- |
| 1 | Managed project and efficient checks | English AGENTS, SwiftPM modules, Make format/lint/test/check/app/validate, CI, opt-in hooks, ignore rules | Local build is ad-hoc; App Store release requires signing and review |
| 2 | Specs synchronized with facts | Spec index, module contracts, traceability here and agent requirement to update docs with code | Security review remains separate from passing tests |
| 3 | Encrypted projects, open/drop, password/device unlock | Files/folders/ZIP imported into encrypted container vaults; default visible locked names with opt-out, optional hints and editable project properties; password every unlock or optional Keychain user-presence key | Visible names/hints are intentionally unencrypted locally; 32 MiB/file, 128 MiB/project; source originals remain; matching Apple signing identity/profile needed for device enrollment; unsupported builds explain and disable it |
| 4 | Password-protected portable export | Single `.latchpkg`; independent password and fresh keys; import to new local project; lock revokes pending export, descriptor-anchored output | No recovery without export password; file count/size metadata leaks remain |
| 5 | Read/edit/new documents and previews | Memory-only TextKit editor with native IME composition preservation, native basic Markdown, image zoom, memory audio, new files/empty folders, rename, internal drag/move, encrypted autosave | UTF-8 text <=2 MB; no external editor or Quick Look; no rich Markdown HTML, external images, scripts, or links |
| 6 | Network status, deny by default, allowlist/S3 | Right status popover; main executable OS-blocked from networking; up to 64 exact encrypted per-project hosts; verified Developer ID builds enable an authenticated XPC helper for explicit presigned HTTPS PUT snapshots | Local/ad-hoc app and helper are fully offline; no background sync or arbitrary browsing; activity is app-local, not packet capture |
| 7 | Simple syntax highlighting | Lightweight native keyword/string/number/comment highlighting for common code and Markdown | Not a compiler/parser, no semantic guarantees; coloring capped at 500k UTF-16 units |
| 8 | Repo-style prompt copying | Explicit multi-select mode, reference basket, Next captures latest content in a modal; paged read-only preview with character/token estimates, tree and transform options; host-only clipboard with conditional 60-second cleanup | Line ranges follow positional line numbers; review is frozen until Back; 8 MiB output ceiling; token counts are heuristic; clipboard is deliberate disclosure |
| 9 | Optional obfuscation | Identifier pseudonyms and whitespace compaction, explicit preview | Heuristics may change code semantics; secrets are not reliably removed |
| 10 | Chat-channel cost increase | Every invocation opens illustrated explanation; AES-GCM ciphertext + included key + runnable decoder; separate-key advanced option; no-echo instructions and decoder without plaintext printing | Recipient instructions are not enforceable; included-key mode is obfuscation, not E2EE; Python execution and cryptography dependency required on receiving side |
| 11 | English project, bilingual UI | English code/docs, en/zh-Hans catalogs, in-app language setting | Dynamic filenames and external OS error strings retain their native language |

## Interaction and persistence

The navigator supports context-menu creation, rename and Move to, plus internal drag onto folders or Project root. Changes commit pending editor text and the tree together; failed saves preserve both for retry. Empty folders remain encrypted. All projects use format 3; earlier development formats are unsupported. See [file management](file-management.md).

Known application-domain file-panel navigation history is cleaned on startup, lifecycle boundaries and preference changes. Project/search/network fields disable automatic correction and Writing Tools. These controls reduce metadata residue; they do not promise deletion of OS-managed histories or backups. See [plaintext persistence audit](security-audit-2026-11-17.md).

The library shows project names by default; a per-project checkbox opts out to an opaque identifier. Optional password hints appear in the unlock dialog. Name, visibility and hint can be edited after unlock in Project settings. These two public fields are stored unencrypted locally and stripped from exported packages; see [project properties](project-properties.md). Unlock opens one project at a time. The navigator filters relative paths; open files appear as tabs. File content never becomes a filesystem URL inside the editor. Text saves after 700 ms and on navigation, lock, and termination. A save error retains content behind the privacy shield and prevents destructive termination. Busy lock requests queue immediately, revoke pending exports/uploads, and keep the shield active until work finishes. Inactive workbenches are removed from the view hierarchy. Idle timeout is five minutes.

The text component is an isolated AppKit NSTextView wrapper, chosen over a whole editor fork or transitive Tree-sitter dependency graph for this first boundary-focused release. It receives strings and line selections only. It does not use NSDocument autosave/versioning, language services, plugins, text predictions, remote resources, or ordinary plaintext file saves.

Markdown is a native block/inline subset. Hyperlinks are rendered without opening a URL; no WebKit or remote resource fetch occurs. Image previews use a bounded, static first frame (4096-pixel decoded maximum dimension); animation and extra image representations are not rendered. Audio uses decrypted Data and stops on view teardown. Unsupported binary files remain in the encrypted project and are preserved on export.

The refined workbench has a plain compact project title, grouped toolbar actions, bounded navigator/inspector widths, direct empty-project actions and persistent sheet labels. Preferences provide an app-only System/Light/Dark appearance override; English/Simplified Chinese remain supported. These presentation choices preserve the encrypted storage, disclosure and session-lifecycle contracts. See `design.md`.

The app icon uses three optical artwork tiers with ten native macOS representations, including simplified 16-point and 32-point variants. Native asset compilation and bundle checks run during packaging; see `icon.md`.

A shared Xcode project supports Command-R for the complete signed app via the existing packaging pipeline; see `development.md`.

Import and export use asynchronous window-attached system panels with cancellation and stale-callback protection. Importing into an empty project opens the first imported file after persistence succeeds. See `content.md`.

Project forms provide field-level red text/borders, error icons and accessible corrective messages after editing or blur; password requirements are unchanged. See `design.md`.

Import failures distinguish confirmed cloud placeholders, permission denial, moved/missing sources and changes during reading. A folder containing any unavailable file is rejected as a whole, with originals untouched.

Import forms offer independent `.gitignore` and `.git` metadata filters for folders and ZIPs. Failures identify the offending source/member. Import, password derivation, encryption, decryption and export show stage-aware progress with elapsed time; measurable stages use real byte/file counts, and unknown-duration stages stay indeterminate. See `content.md`, `storage.md`, and `design.md`.
