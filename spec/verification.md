# Verification history

## Bilingual publication links — 2026-12-14

- `node marketing/check-links.mjs` checked nine English and Simplified Chinese destination pairs in the README and 1.0.0 release notes, relative documentation links, language-specific store URLs and matching page fragments.
- The offline `marketing/check-site.mjs` browser test checked ten localized pages at five viewport widths, the same 28 keyboard entries in both languages and cross-language navigation to the shortcuts and Agent sections. It also exercised the three sample demos.
- The published release body was read back from GitHub. All 18 localized links resolved to the intended language and section. These are documentation checks. No app code, version tag or App Store submission changed.

## Mac App Store 1.0.0 (1) — 2026-12-14

- On Apple Silicon with macOS 27.2.1 and Xcode 27.1, formatting, lint, both language catalogs, all 213 tests (190 XCTest, 17 Swift Testing, 6 Python) and packaging passed. The provisioned Apple Development app passed network denial, disabled broker, encrypted storage round trip and noninteractive Keychain preflight.
- The release archive included matching UUIDs for both dSYMs. Xcode produced a Mac App Store installer. Its distribution signature, the expanded app's strict signature and bundle contract passed. Both processes remained sandboxed without network entitlements. Xcode completed upload, and App Store Connect processed build 1 and allowed selection for 1.0.0.
- The storefront uses five 2880 × 1800 screenshots per language. Native views rendered synthetic text for the English and Simplified Chinese assets. Offline browser checks covered eight localized pages at four viewport widths, navigation, encryption and decryption of sample data, simulated one-read grants and revocation.
- This evidence does not establish hardware Touch ID success, Intel support for this arm64 package, third-party client behavior, independent cryptographic review, Apple approval or store availability. No personal vault was opened for release verification.

## Swift 6.3 build compatibility — 2026-12-14

The first GitHub Actions build with Swift 6.3.3 failed to infer the return type of `NSLock.withLock` in the upload completion delegate. Qualifying `self.status` distinguishes the locked property read from the new local constant. The local Swift 6.4 debug build and strict lint passed with the change. The lock, status checks, upload policy and entitlements are unchanged.

## Guided Agent access — 2026-12-14

On macOS 27.2.1 with Apple Swift 6.4, `make format`, `make validate`, `make probe` and `make probe-device-preflight` passed. All 213 tests passed, including 190 XCTest cases (49 storage, 98 workspace and 43 content), 17 Swift Testing cases and six Python tests. The English and Simplified Chinese catalogs have 524 keys each and cover all 470 literal source keys.

- Ten Agent access tests include three new cases covering the round trip to a client, instructions copied to an isolated pasteboard, selection revalidation, explicit sheet dismissal, lock cleanup and mixed file and range badges that disappear on consumption.
- An off-screen AppKit harness rendered configuration, pairing, scope selection, review, the active grant and mixed coverage badges with synthetic data. Checks included Chinese and English review states and both appearances. No private projects, real client sessions or human biometric prompts were used.
- The signed package denied network access, rejected broker use without trusted signing, passed an encrypted storage round trip and passed a noninteractive Keychain preflight.
- `git check-ignore --no-index` matched all eleven sample credential, session and cookie paths added to the ignore rules. A sample `.codex/config.toml` remained eligible for tracking. Ignore rules do not remove previously tracked data.

## One-read local Agent access — 2026-12-14

On macOS 27.2.1 with Apple Swift 6.4, the checkout passed formatting, strict lint and all 210 tests. The suite includes 187 XCTest cases (49 storage, 95 workspace and 43 content), 17 Swift Testing cases and six Python tests. Both catalogs contain 495 keys and cover all 448 literal source keys.

- Seven `AgentAccessTests` cover both authenticated ciphers, tampering, channel binding, input bounds, client configuration, MCP lifecycle and unsupported tools, wrong-code and stale-review refusal, anonymous basket items with current drafts, a second client, duplicate pairing, revoked and repeated reads, idle expiry, project reinstall and pending locks. The context-menu test also checks the exact selected substring and refusal after shielding.
- An off-screen AppKit harness rendered the setup, unselected state, reviewed output and active grant using invented content. It checked Chinese and English, light and dark previews, and the status control at 900 × 580. A 30-second grant was allowed to expire without a read. A subsequent authenticated request failed.
- `make validate`, `make probe` and `make probe-device-preflight` passed. Bundle checks reported an offline UI, disabled local broker and hardened runtime. The signed executable passed the network denial, broker denial, encrypted storage round trip and noninteractive device preflight. Its stdio mode negotiated all four declared revisions and a fallback, listed only the two tools, answered ping, rejected an unpaired read and path argument, and exited on invalid channel or oversized input.
- An isolated sandbox harness used separate ad-hoc test bundles under a disposable identifier. The stdio client was a re-signed copy of the app executable. A synthetic responder used the production local channel and key agreement code. Both ciphers carried 255,000 bytes exactly, with matching pairing digits, denial before release and no second read. This test exercises process isolation and the data path. The workspace tests separately exercise the real approval logic.

These tests use synthetic data. No personal project, general clipboard contents, third-party model session or human biometric verification was used. The tests do not constitute an independent audit or establish what a particular Agent host records. See [Agent access](agent-access.md) for the disclosure boundary.

## Workspace privacy review — 2026-12-14

On macOS 27.2.1 with Apple Swift 6.4, the requested checkout passed `make format`, `make validate`, `make probe` and `make probe-device-preflight`. The 203 tests comprise 180 XCTest cases (49 storage/Keychain, 88 native/workspace, 43 content), 17 Swift Testing cases and six Python tests. Both localization catalogs contain 450 keys and cover all 403 literal keys. The [review](security-audit-2026-12-14.md) records the changes and limits.

- The signed build had a matching device profile and passed both bundle checks. The packaged diagnostics reported `SANDBOX_NETWORK_DENIED`, `BROKER_DISABLED_WITHOUT_TRUSTED_SIGNING`, `SANDBOX_ENCRYPTED_STORAGE_ROUNDTRIP_PASSED` and `DEVICE_PREFLIGHT_QUERY_PASSED`.
- Six new native cases cover the continuous idle deadline, delayed busy lock, inactive authorization, immediate native teardown and late callbacks, discarded copy origins, and controlled text deletion and pasteboard output. Three new storage cases cover public-field checks and package validation before writing. Two new Keychain cases use an injected client to exercise the attended diagnostic protocol, including cancellation, cleanup failure and refusal to replace an existing entry.
- A separate off-screen AppKit test held references to the real SwiftUI workbench's filter and source views. Both were revoked and empty immediately after shielding. Reactivating the same synthetic project created a new editor with its original text and an empty filter. The same run checked file and search navigation, sibling selection, line and column targeting, and the narrow layout.
- The random-account preflight requested attributes without interaction. No human Touch ID or login password was used. The interactive diagnostic was not run. No personal vault, general clipboard text or live network destination was used. The review did not independently verify cryptographic primitives or production upload infrastructure.

## Context menus, breadcrumbs and file navigation — 2026-12-14

The target checkout passed `make format`, `make validate` and `make probe`. All 169 XCTest cases passed (44 storage, 82 native/workspace, 43 content), along with 17 Swift Testing cases and six Python tests. Both localization catalogs have 446 keys. The signed build passed bundle verification. The packaged probes reported network denial, disabled uploads and a successful encrypted storage round trip.

- Nine `ContextNavigationTests` cover ASCII and full-width jumps, exact paths with numeric suffixes, composed-character columns, page-spanning lines, folder lookup, scope boundaries, rename and shielding. They exercise duplication and collision recovery with encrypted read-back, single-file export from a different tab, path copying to a named pasteboard, restricted menus, selection actions and native secondary clicks on the last glyph and blank space. A separate editor test rejects a pending jump in the wrong view.
- Off-screen AppKit views with synthetic data exercised filtering and opening a sibling, submitting a file with a full-width line and column suffix and verifying the resulting pending caret offset. The focused tree received arrow events and an F2 event dispatched through its window. The rename handler received the highlighted file. Inspected folder-scoped search, a narrow 900 × 580 workbench, a dark tree and the Quick Open and breadcrumb surfaces.
- These checks did not operate a personal vault, read general clipboard text, exercise hardware authentication or walk every context menu on a physical Mac. Long text is split on scalar and CRLF boundaries. A multi-scalar grapheme straddling two pages can count as separate characters when navigating by column.

## Workspace navigation and unlock — 2026-12-14

The target checkout passed `make format`, `make validate` and `make probe`. The run covered 160 XCTest cases (44 storage, 73 native/workspace, 43 content), 17 Swift Testing cases and six Python tests. Both catalogs have 408 keys. Packaged probes confirmed sandbox network denial, disabled local uploads and the encrypted storage round trip. The signed build had a matching device-unlock profile.

- `NavigationTests` covers a 10,000-file tree, path filtering, independent disclosure sets, fuzzy ranking, deterministic merging across batches, exact overflow, cancellation, changed drafts and shielding. It verifies UTF-16 selection with emoji, CRLF and mixed line breaks, page-spanning search, line jumps and invalid line numbers. Single-edit line updates were compared with a full scan across every scalar-aligned replacement range in a mixed-ending sample.
- Native editor checks exercise whole-line movement, duplication, indentation, undo, read-only state, over-budget refusal, delayed private find and selection targeting. The existing input method, autosave, storage, drag and clipboard regression suites remain in place.
- Synthetic off-screen AppKit windows hosted the SwiftUI views in Simplified Chinese and English. Inspected the dark unlock layout with simulated enrollment, the unavailable-device explanation, nested files, a light search pane with a cross-file selection, Quick Open and the 900 × 580 three-pane layout. Exercised arrow navigation and folding in the tree, filtering a collapsed root and clearing it, opening a filtered result, sidebar visibility, Quick Open candidate selection, Go to Line and selection/focus after Return from search. A stale row after Quick Open reordering was corrected before the final review.
- An additional local timing check used a warmed in-memory project index and 10,000 synthetic paths sharing a repeated 1,650-byte bilingual UTF-8 sample (16.5 MB of logical data). Three isolated debug runs of the final implementation took about 23–24 ms for a filename filter, 31–32 ms for fuzzy ranking and 61–64 ms for a case-insensitive project query with no matches. An earlier sequential scan on the same fixture measured 245–282 ms without a competing release build. These figures exclude unlock, index construction, debounce, UI layout and drawing. Concurrent builds produced wider variations. This is a smoke check, with no guaranteed latency for arbitrary projects.
- The visual tests used synthetic credentials and project data. No personal vault, device authentication, general clipboard contents or live upload were needed. The checks did not cover every menu shortcut on a physical keyboard, VoiceOver or a 10,000-row interactive scroll test.

## Reading, editing, transfer and import — 2026-12-14

On macOS 27.2.1 with Swift 6.4, the target checkout passed `make format` and `make validate`. The run included 152 XCTest cases (44 storage, 65 native/workspace, 43 content), 17 Swift Testing network cases and six Python signing-profile tests. Strict formatting, project contracts and 386 paired English and Simplified Chinese keys passed. The release build used the checkout's configured Apple identity and matching profile. The bundle verifier confirmed Hardened Runtime, offline app and helper, and disabled uploads. After moving the broker diagnostic ahead of library activation, `make app` and all three `make probe` checks passed again on the signed application.

- `WorkbenchTests` covers background save and reopen, rapid edits followed by a tab close, failed autosave and retry, Unicode byte identity, large paged text, atomic duplicate rejection and folder retry, mixed package routing, wrong package password, single-file export and idle return.
- `PrivateEditingTests` exercises private Find without changing the shared Find revision, wrapping matches, undo grouping for bulk replacement, size refusal before mutating the editor, exact selection versus whole-line prompts, display changes, privacy hiding and separate-key transfer across activation and lock. Clipboard contents in the tests use unique named pasteboards.
- `CompactMessageTests` covers local round-trip, wrong key, unsupported version, invalid payloads, rejection of a Python message by the native parser, and refusal to include keys in the compact format. Before fixing the replacement grouping, one undo incorrectly rolled back two consecutive replacement actions in the same event.
- Synthetic off-screen AppKit windows hosted the SwiftUI views for visual inspection in English and Simplified Chinese. Checked the library, light workbench, dark 900 × 580 workbench, find/replace, selection list, failed-save banner, unlock, creation, import, export and both clipboard sheets. A disposable rendering harness was kept outside the production tree. The shipped probe used synthetic storage in its own temporary directory and reported `SANDBOX_NETWORK_DENIED`, `BROKER_DISABLED_WITHOUT_TRUSTED_SIGNING` and `SANDBOX_ENCRYPTED_STORAGE_ROUNDTRIP_PASSED`.

These checks did not exercise a person's device-unlock prompt, the live general clipboard, a live remote upload, every Finder gesture, or a full interactive run through the packaged menus and panels. The observations below record earlier versions and may describe defaults that have since changed.

## Encrypted file management — 2026-11-17

## Device unlock signing and enrollment — 2026-11-17

A separate sandboxed diagnostic using the original local entitlements reproduced `SecItemAdd = -34018` (`errSecMissingEntitlement`). A read-only query on the same unsupported build returned `-25300` (item not found), demonstrating that the old boolean availability check hid the signing failure. The original create flow also installed the session/dismissed the sheet before enrollment completed.

The full validation passed 156 Swift tests (139 XCTest and 17 Swift Testing) plus six Python signing-profile tests, strict formatting/localization/security checks and release compilation. Five added Swift regressions cover status classification, missing identity, failed enrollment/password recovery, pending locks during enrollment, and successful injected key/password read-back. Profile tests cover scope, team/certificate/platform/expiry mismatches and prefix/group isolation. The final Apple Development build passed bundle/profile checks and all three packaged probes: network denied, broker disabled, encrypted storage round trip passed.

With the user's explicit approval, the app ID and a macOS development profile were registered in their existing paid Apple developer team, using an existing development certificate and this Mac's existing device record. The profile was downloaded and installed outside the repository. Signing choices are in checkout-local Git configuration, not tracked sources. No certificate was created, no private key exported, and no App Store submission performed.

Native checks first exercised an isolated ad-hoc app: unsupported enrollment was disabled with an explanation in creation, unlock and Settings; password creation and lock/reopen succeeded. In the properly provisioned app, a new synthetic project enrolled its device key successfully. A synthetic document was saved and the app was locked, quit (exit confirmed) and relaunched. The device-unlock action remained enabled with an empty project-password field. After clicking it, the user confirmed that the real macOS authentication prompt appeared and they completed verification; the app installed the decrypted session, then displayed its normal inactive privacy shield while focus was elsewhere. Settings independently showed the enrolled state. Removing and reenabling the synthetic project's device key both updated the state correctly; the test key was removed afterward. The synthetic encrypted project remains in the app library for repeat verification; cleanup from the external test process was denied by macOS container privacy, and no container permission was weakened. This is a user-assisted system-authentication check, not an assertion that automation can operate Touch ID or an exhaustive biometric test.

## Input composition and form alignment — 2026-11-17

A native regression reproduced the reported defect before the fix: refreshing the SwiftUI bridge while `nihao` was marked replaced it with the older committed model text, clearing the native buffer and marked range (three failed assertions). The fix protects marked text and nested AppKit input transactions from model replacement; syntax colors now use temporary layout attributes instead of replacing text-storage attributes.

`make format` and `make validate` passed all 151 tests (134 XCTest plus 17 Swift Testing), strict formatting/localization/security checks, release compilation with warnings as errors, and final bundle verification. Seven new native tests cover marked text/styles/candidate geometry across refresh, candidate confirmation, accepting/canceling phonetics, Unicode replacement and undo, composition teardown, temporary highlighting and encrypted save/lock/read-back of confirmed Chinese text. Existing clipboard, lifecycle and storage tests remain passing. All three packaged probes passed: network denied, local broker disabled, encrypted storage round trip passed.

In an isolated signed app, the revised Simplified Chinese creation form was operated and its screenshot inspected: device unlock and locked-name checkboxes share the same leading edge; device help aligns with its label; unlocking and public metadata have separate groups. Project/file creation, ordinary keyboard entry and lock/reopen were exercised. Automated AppKit composition coverage is distinct from a live system-input-method check; the input-source switch shortcut was not activated by this automation session, the user subsequently completed the handoff and reported that Simplified Chinese input worked normally. That is human-confirmed input behavior, not an automated candidate-window observation. System keyboard settings were inspected without changing them.

## Project properties and format 3 — 2026-11-17

`make format` and `make validate` passed: 144 tests (42 VaultCore XCTest, 43 native/workspace XCTest, 42 content XCTest and 17 Swift Testing network tests), strict formatting, project/security checks, 281 bilingual localization keys, release compilation with warnings as errors and final bundle/signature verification. All three packaged probes passed: `SANDBOX_NETWORK_DENIED`, `BROKER_DISABLED_WITHOUT_TRUSTED_SIGNING`, and `SANDBOX_ENCRYPTED_STORAGE_ROUNDTRIP_PASSED`.

Eleven new regression tests cover public metadata persistence/withdrawal, catalog tampering, hidden names with public hints, export/import isolation, bounded/escaped/malformed header parsing, validation limits, symlink exclusion, settings with a dirty editor buffer, failed-save recovery, lock/review guards and broker rejection of readable catalog values. The storage probe now opts out of visible names explicitly; its secret/key/content absence checks remain intact. Format 3 intentionally replaces both prior development formats without migration.

Native UI was operated in an isolated signed app/container with synthetic data: created a default-visible name and hint; locked and saw the named card; opened the unlock dialog and saw the hint; unlocked; changed name, hid it and updated the hint; locked and saw an opaque title with the updated unlock hint. Blank names and overlong hints showed red explanatory errors and disabled Save; corrected values saved. Cancel discarded a draft rename. Restoring name visibility and clearing the hint persisted through quit/reopen, with the renamed card visible and no hint in the unlock dialog. Screenshots of creation, library, unlock and invalid settings states were inspected. Existing user projects and real Keychain credentials were not used.

These observations supersede older blanket claims that locked project names are always encrypted: user-enabled names and optional hints are now intentional plaintext metadata, while package catalogs remain null. Hardware device unlock and live remote uploads were not newly exercised.

Implemented encrypted empty folders, creation under the selected parent, file/folder rename, native in-app drag/move, a searchable Move to sheet, and identity-preserving tab/prompt updates. Format 1 remains readable; explicit directory records use authenticated format 2. See [file management](file-management.md) and [storage](storage.md).

`make format validate` passed **132 tests, zero failures**: 35 VaultCore, 39 native/workspace XCTest, 42 ContentTools and 16 network Swift Testing cases. Coverage includes legacy read/upgrade, encrypted directory export/import, version downgrade rejection, malformed authenticated directory manifests, subtree moves, collisions, dirty-buffer persistence, save failure/retry, and native drag source/token validation. A subsequent directory grouping optimization added a 10,000-file tree case; all **7 focused ProjectFileOperationTests** passed afterward (133 unique tests in the repository). Final formatting, strict lint, localization parity (270 keys), release packaging, icon checks, signatures and entitlements passed. The final signed `make probe` reported network denial, a disabled local broker and a successful encrypted storage round trip.

An isolated sandboxed native app with synthetic data was used to create an empty folder and a document inside it, edit content, rename the document from text to Markdown, drag it into another folder, move the entire folder through the native folder picker, and drag that folder back to Project root. The editor path changed while content stayed intact. Duplicate folder creation showed a red name border/error and disabled submission. Lock/unlock restored the final path, file contents and remaining empty folder. Native menu, creation/error and Move to layouts were inspected visually in Simplified Chinese. The automation drag required an explicit destination mouse release; success was checked against the resulting UI and subsequent unlock, not inferred from a gesture call. The final cleanup removed event-only diagnostics and corrected the collision wording to include folders. Large-tree construction is unit-tested; a 10,000-item manual UI benchmark and exhaustive drag/accessibility penetration test were not performed. No real user project or credential was accessed.

---

# Plaintext persistence audit — 2026-11-17

Source review and a non-following inventory found no application-managed plaintext password/key/content file, but reproduced a sensitive source-directory bookmark in AppKit's `NSOSPLastRootDirectory` preference. Added scoped navigation-history cleanup and disabled form/search/network autocorrection and Writing Tools. See the [audit report](security-audit-2026-11-17.md) for exact findings and remaining OS state.

`make format validate` passed **122 tests, zero failures**: 31 VaultCore, 33 native/workspace XCTest, 42 ContentTools and 16 network Swift Testing. Four new tests exercise preference-domain isolation, real notification-driven cleanup, detection of raw/encoded password/key leaks, and the expanded save/export/import persistence probe. Release compilation, localization parity (259 keys), strict signatures and icon checks passed. The final packaged `make probe` reported network denial, disabled local broker and a successful encrypted-storage round trip. The storage probe now checks three distinct synthetic passwords, sensitive metadata, contents and raw local/imported keys in common accidental encodings, every output file's 0600 permissions, and absence of extra sidecar/temp files.

The isolated native review app removed its old source-directory preference on launch. Accepting the real file chooser populated the expected project form without retaining the navigation key or source-folder bytes in its preference file; cancelling and quitting worked. A final scan of its accessible, non-symlinked Data subtree found two regular files and no known synthetic password/content/source-folder sentinel in UTF-8 or UTF-16. The system Go to Folder field nevertheless retained the earlier path, demonstrating the separate OS-history limitation. No real user project was decrypted and no real password or Keychain item was read or changed. UI input-assistance changes are source/compilation verified; no claim of exhaustive input-method or Writing Tools penetration testing is made.

---

# Repository imports and operation progress — 2026-11-17

Added memory-only source/member diagnostics, optional local `.gitignore` filtering and separate `.git` exclusion, and stage-based progress for import, encryption, password/device unlock and package operations. The storage format, no-follow checks, resource ceilings and network entitlements are unchanged.

`make format validate` passed **118 tests, zero failures**: 31 VaultCore, 29 native/workspace XCTest, 42 ContentTools, and 16 network Swift Testing cases. New coverage compares nested ignore patterns with Git under isolated configuration, checks exclusions and traversal/rule/work budgets, rejects linked rule files and unsafe ZIP members even when ignored, identifies exact symlink ancestors and escaped source names, verifies actual byte/authenticated-file progress, rejects stale progress after completion/replacement, and blocks editing during background persistence. An initial diagnostic test exposed macOS system-alias spelling differences; the fix preserves the user's selected spelling without weakening descriptor no-follow opens. The final device-authentication elapsed-timer adjustment was followed by all 14 lifecycle/progress tests, formatting, lint and a fresh release build.

Localization parity passed with 259 English/Chinese keys. Release compilation, icon validation and signed-bundle checks passed. The final packaged probes reported `SANDBOX_NETWORK_DENIED`, `BROKER_DISABLED_WITHOUT_TRUSTED_SIGNING`, and `SANDBOX_ENCRYPTED_STORAGE_ROUNDTRIP_PASSED`.

A separate signed review copy used the release executable and unchanged entitlements with an isolated bundle identifier/container. Actual native Chinese UI operations confirmed:

- Both repository-filter checkboxes appear enabled in the create-project form and can be changed before submission.
- Turning off ignore filtering reports the exact synthetic `.venv/python` symlink in a readable red message; the form remains usable for retry.
- Turning filtering back on imports 515 expected files successfully, pruning the ignored directory and excluding `.git` metadata.
- Importing into that open project shows the dedicated options sheet. A second fixture with three large files imports five expected files, excludes its ignored log, dismisses the sheet and reports 520 total files.
- Locking and password-unlocking the enlarged project recovers all 520 files. The isolated app was then locked and quit; no synthetic project was added to the user's application container.

Screenshots were inspected for the options sheets, detailed error and resulting workbench. These operations completed before the automation's next snapshot, so no intermediate progress animation was visually captured. Automated tests verify progress values and cleanup; this is not a frame-rate or ETA accuracy claim. The UI intentionally shows phase-specific counts and elapsed time, with indeterminate bars for work that has no reliable total. It introduces no artificial delay. Real device authentication remains unverified on this host.

---

# Source availability diagnosis verification

## Selection basket and modal review — 2026-11-17

Replaced add-time source snapshots with file/range references. Next captures the latest saved editor buffer; the modal blocks editing and shares one composed result across preview, plaintext copy and chat obfuscation. Added bounded preview pages, whole-output character/token estimates, explicit invalid-range failures, and recipient no-echo instructions without decoder printing.

The full suite passed 109 tests: 30 VaultCore, 27 native/workspace XCTest, 36 ContentTools, and 16 network Swift Testing cases. New regressions cover latest unsaved edits, review immutability and mutation rejection, Back/refresh, shield/lock cleanup, missing/shortened ranges, explicit whole-file selection, duplicate/reference/aggregate limits, read-only cut/paste rejection, 100,000 mixed-Unicode lines reassembled from bounded pages without loss, output limits, and decoder no-output/handling rules. The initial sandboxed test invocation could not access native pasteboards; the host-enabled run passed. Formatting, localization parity, release build and signed-bundle checks passed. The final packaged probes reported `SANDBOX_NETWORK_DENIED`, `BROKER_DISABLED_WITHOUT_TRUSTED_SIGNING`, and `SANDBOX_ENCRYPTED_STORAGE_ROUNDTRIP_PASSED`.

A separate ad-hoc review app used the same executable and entitlements with an isolated bundle identifier/container and synthetic files. Native Chinese UI operations confirmed:

- Multi-select reveals a list-only sidebar and explicit whole-file + controls; an empty list disables Next.
- A file added before an edit shows the latest edited content after Next, with full-output metrics and read-only native text.
- Copy and chat Generate & copy report success; the illustrated explanation includes the recipient-instruction limitation.
- Back preserves the basket and editing works again; selecting a line adds an attributed range.
- Shortening the file past that range produces a visible red corrective error and disables both disclosure actions.
- A 30,000-line file produced a 25-page preview (1,290,133 characters); page navigation worked, changing whitespace options refreshed the output and reset pagination, and full-output Copy reported success.
- Clear removed the basket and disabled Next. Manual lock cleared the workspace; the review app was then quit. Privacy shielding hid the workbench when the app lost focus; model tests separately verify revocation of an open review on shielding.

Visual self-review inspected the list, normal modal, invalid-range modal, large-output modal and chat explanation in the running packaged app. This is not an independent UX audit or a model-tokenizer accuracy claim. The automatic 100,000-line test verifies byte-preserving pagination; it does not certify a particular UI frame rate or receiver compliance with chat instructions.

Date: 2026-11-16. A user-selected test directory contained three macOS SF_DATALESS files. The old generic read error happened to suggest the right remedy, but incorrectly attributed every unreadable source to cloud storage. The updated importer was run against that actual directory and returned the explicit cloud-placeholder error; metadata afterward confirmed the files remained dataless. No cloud download or source modification was requested. This direct importer check was outside the app sandbox and does not certify provider behavior in every sandbox context.

`make format validate` passed 101 tests with zero failures, including four new tests for dataless metadata and symlink precedence, errno classification, a missing selected file, and real permission-denied failures for both direct and nested selection. Existing path/archive security regressions passed. Release compilation, localization parity and signed bundle checks passed. Source-change failures are categorized explicitly; a new concurrent-modification stress test was not added. No personal source paths or contents were added to repository fixtures or documentation.

---

# Inline validation feedback verification

Date: 2026-11-16. Project forms now show field-level red labels/borders, error icons and accessible corrective messages after editing or blur. Password length, confirmation, required names and optional-local-password rules are unchanged. Submit also checks validity/busy state. `make format validate` passed all 97 tests, localization checks, release compilation and signed bundle verification. No new tests mirror cosmetic layout.

The signed review build used an isolated application identity and the same form code. Actual native UI and screenshots confirmed an untouched form remains neutral; leaving the name blank shows its required-field error; a five-character password reports seven more characters needed; differing confirmation shows a mismatch; filling a name and matching twelve-character passwords removes all red feedback and enables Create project. Labels, error messages, red borders and keyboard focus remained readable in the Chinese dark appearance. Accessibility state exposed the corresponding field hints. The review was cancelled and quit without creating a project. English localization parity was checked automatically; VoiceOver speech and every appearance were not manually audited.

---

# Import-panel responsiveness verification

Date: 2026-11-16. Baseline: `215afbd`. Replaced synchronous application-modal import/save dialogs with window-attached asynchronous panels. Added callback identity/cancellation control, a localized presentation-failure path, and automatic first-file selection after importing into an empty project. Specs and implementation were updated together.

`make format validate` passed **97 tests, zero failures** (81 XCTest and 16 Swift Testing). Five new cases cover nonblocking completion, repeated/late callbacks, reentrant cancellation, missing host windows, next-request lifetime, and empty-project import with encrypted persistence/read-back. Release warnings-as-errors, 200 matching localization keys, icon compilation, strict code signatures and Hardened Runtime passed. All three packaged probes passed: network denied, local broker disabled, encrypted storage round trip.

An isolated review application with the same panel implementation and unchanged sandbox entitlements was actually operated through the native UI. Observed: the library import button displayed the system picker; selecting synthetic Markdown populated the create-project form; password creation opened the expected text; cancelling and reopening import remained responsive; importing a nested folder added its file; the export form displayed a nested system save sheet; an encrypted package was written; lock/password unlock recovered the imported folder content; importing the exported package with its independent password recovered the original Markdown. The exported bytes did not contain the synthetic plaintext marker. The review app was locked and quit. Test project data remained in the separate review container, not the user's application container.

After the user quit the old app, the final normal application from the delivery checkout was launched fresh. Its library window, import picker and cancellation back to the library were observed directly. It was left open at the library without adding synthetic projects to that container.

The original reported stuck interaction was not conclusively attributed to a single OS failure: initial AX inspection of the old process timed out, and a main-thread sample was idle rather than demonstrably deadlocked inside the picker. A leftover bare Swift-package debug process was stopped. This evidence supports the repaired and exercised workflow, not a claim that all possible OS panel/service failures or all unrelated application bugs have been eliminated.

---

# Xcode run-entry verification

Date: 2026-11-16. Added a shared external-build project reusing the signed packaging pipeline. `xcodebuild -project Latchphrase.xcodeproj -scheme Latchphrase -configuration Debug build` passed. Actual Command-R exposed an unresolved PathRunnable build-variable path; the final scheme uses the system open executable and expanded command arguments. Repeating Command-R built successfully and the launcher exited zero. The packaged app was confirmed running. Automated AX inspection of its window timed out, so visible-window presentation was not verified in this pass; an already-running packaged app was reused by Launch Services. Quit the app before rerunning for a fresh process.

`make format check` passed all 92 tests. The Xcode-built bundle passed strict signatures, icon checks and all three packaged sandbox/storage probes. No entitlements were widened. Xcode per-user workspace state and observed versioned plugin caches are ignored; shared configuration contains no user home paths. This project provides Build/Run, not debugger attachment, Archive or Test actions.

---

# Size-aware icon verification

Date: 2026-11-16. The approved sage/silver safe replaces the previous generated vector icon. Three tracked artwork masters produce ten macOS icon renditions. `make format`, `make validate` and packaged `make probe` passed: **92 tests, zero failures** (76 XCTest and 16 Swift Testing). Both signed processes retain their previous offline local-build boundary. Release warnings-as-errors, localization parity, strict signatures and Hardened Runtime checks passed.

The icon gate verified all ten compiled asset-catalog renditions, scale/dimensions, RGBA alpha, distinct 16pt@2x and 32pt@1x artwork, and a complete compatibility ICNS including 1024px. The packaged ICNS was rendered with AppKit and visually inspected on light/dark backgrounds at 1x/2x, including 16/32/64/128-point requests. The tiny image omits marks and hardware; the 32-point image retains four marks. This is an asset rendering review, not a claim of exhaustive Finder/Dock cache or appearance testing across OS versions.

The initial enclosing tool sandbox prevented Xcode service access; native compilation was rerun with host access. Current Xcode's reduced compatibility ICNS was detected by the completeness gate and replaced by an `iconutil` fallback built from the same catalog sources. Both modern asset storage and complete fallback are included. PNG source metadata was checked for local-path and identity sentinels; no private project data or machine paths were added to source documentation.

---

# Repository privacy hygiene verification

Date: 2026-11-16. Added ignore coverage for local environment files, private keys, certificates/signing exports, provisioning profiles and Keychain databases. `git check-ignore --no-index` confirmed 26 sensitive path examples (including nested paths) are excluded and four ordinary source/document paths remain eligible. `git ls-files -ci --exclude-standard` returned no tracked files; `make lint` and `git diff --check` passed. This configuration/documentation-only change does not alter the app or rewrite commit identities/history; runtime tests and packaging were not repeated.

---

# Interface refinement verification

Date: 2026-11-15. Baseline: `57d729b`. This presentation pass retains the audited storage, key-management and network boundary.

## Native interface review

A release-built preview with the same executable code and sandbox entitlements, but a separate review bundle identifier, was operated with synthetic project data. The separate identity kept the existing application's projects and preferences untouched.

Actually inspected: dark Simplified Chinese library and empty workbench; project creation and password-unlock forms; a three-file imported folder, source editor and populated prompt inspector; the offline network popover; light English preferences, library, source and empty inspector; and the new-file sheet with its filename focused and selected. Restart/password unlock recovered the synthetic project. The Markdown source/preview switch was exercised. The final preview was locked after review.

The standard 1180-point window and a system-tiled approximately 900-point window were inspected. At the narrow size the editor reached its 340-point minimum while all three panes, the source/preview controls and inspector footer remained readable. This exposed and fixed a truncated redundant View label. Static project identity no longer has a glass capsule; disabled copy/upload actions use a neutral tint. A separate read-only source review found no further required fixes.

## Final delivery checks

No new tests mirror cosmetic layout code. The delivery checkout passed `make format`, `make validate` and `make probe`: **92 tests passed with zero failures** (76 XCTest cases and 16 Swift Testing cases). Strict formatting, security/specification contracts, all 199 matching English/Chinese catalog entries and all 189 literal source keys passed. The release build passed warnings-as-errors, strict signatures and Hardened Runtime verification. Native tests ran with host pasteboard access.

The actual `dist/Latchphrase.app` returned `SANDBOX_NETWORK_DENIED`, `BROKER_DISABLED_WITHOUT_TRUSTED_SIGNING`, and `SANDBOX_ENCRYPTED_STORAGE_ROUNDTRIP_PASSED`. Both main app and helper remain without networking in this local build. Production signing and hardware-dependent checks remain subject to the security review's existing limits.

---

# Security follow-up verification

Date: 2026-11-15. Baseline: `eb59757`. The requested delivery checkout passed `make validate` and `make probe` after the internal security audit. The initial-release results below remain historical evidence; the following results supersede their networking/signing claims for the updated build.

## Final automated results

**92 tests passed; zero failures (58 added since the 34-test initial release).**

| Suite | Count | Added security coverage |
| --- | ---: | --- |
| VaultCore | 30 | Keychain replacement/cancellation, cleared-session invalidation, authenticated path depth, strict schema, ancestor substitution, no-follow reads, hard-link preservation, permissions and external export staging |
| ContentTools | 29 | Whole-path links, ZIP descriptors/extras/collisions, aggregate entry/path budgets, resource limits, mutation corpus, prompt/tree expansion and chat decode limits |
| Workspace/native UI | 17 | Busy/manual locks, save failure shielding, stale export authorization, snapshot admission, empty-project reset, native teardown, local-only clipboard ownership/expiry, bounded first-frame decoding |
| Network policy/lifetime | 16 | Exact canonical schema, covert/duplicate fields, integer confusion, manifest cap, real export interoperability, callback races, connection cancellation and actual ephemeral URLSession cancellation via synthetic URLProtocol |

Strict formatting, specification/security-surface checks, all 174 English/Simplified Chinese source keys, release warnings-as-errors, code signatures and Hardened Runtime checks passed. Both final executables have App Sandbox enabled and **neither has a network entitlement** in this local ad-hoc build. Native tests ran with host pasteboard access; no failure was skipped. The final app is built at `dist/Latchphrase.app`.

The agent recorded failing-before regression assertions for coordinator retention/busy locks, selected-root and ZIP/parser/prompt weaknesses, excessive authenticated paths, covert broker fields and extra image representations. A synthetic same-identifier ad-hoc caller reached the old extracted helper, then was rejected by the hardened helper; this was a cloned-service test, not a claim of access to another application's private XPC namespace.

## Final packaged probes

Executed on the application built in the delivery checkout:

```text
SANDBOX_NETWORK_DENIED
BROKER_DISABLED_WITHOUT_TRUSTED_SIGNING
SANDBOX_ENCRYPTED_STORAGE_ROUNDTRIP_PASSED
```

The storage probe creates only synthetic encrypted files in a unique container scratch subtree, edits/saves/reopens a project, exports with an independent password, writes/reads/imports that package, checks plaintext/name/password sentinels, and cleans its own subtree. It verifies actual App Sandbox filesystem compatibility. Probes send no remote traffic.

## Native UI and residue checks

The updated packaged app was actually operated through its native UI:

- Observed the local-build explanation that Developer ID is required for uploads.
- Selected a synthetic file through NSOpenPanel. Found and fixed a first-sheet stale-parameter bug; repeated import showed the selected filename and the expected 53-byte text.
- Locked, quit/reopened and password-unlocked the imported project successfully.
- Found a real NSSavePanel sandbox denial for a sibling temporary file, then changed export staging to the system-provided replacement directory. The sandbox entitlement was not widened.
- Exported a new package through NSSavePanel, edited the project, replaced that same output through NSSavePanel, and imported it with its separate export password. Observed the latest 82-byte content after import.
- Locked all projects after testing. Moved only the three identified synthetic vaults out of the user-facing library.

A byte scan of those three synthetic vaults and the exported package found none of the known plaintext, original filename, project title or password markers; all four files were mode 0600. The imported original remained byte-for-byte unchanged. After fixture removal, the app's Data subtree contained one regular file (1,363 bytes), also without those markers. Container symlinks were not followed. macOS-protected container-manager metadata was inaccessible and excluded; the check does not claim to inspect OS-managed swap, snapshots or privileged caches.

## Remaining checks

Real Touch ID/Mac-password Keychain enrollment, production Developer ID peer authentication, live S3 acceptance, notarization and App Store packaging remain unverified here. Ad-hoc builds deliberately disable uploads. Keychain failure tests use a per-call test double, and network tests use synthetic local transport interception. This audit is an internal engineering review, not independent security certification. See [audit findings](security-audit-2026-11-15.md) and [security limits](security.md).

---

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

## Remaining checks for the original local build (historical)

- Touch ID / protected Keychain enrollment is implemented but not hardware-verified. This host has no Developer ID signing identity. The delivered app uses ad-hoc signing; the app reports enrollment failures and always retains password unlock.
- No live S3 upload was attempted: a valid user-owned presigned destination was not provided. Policy tests, real-package validation, XPC rejection and main-process network denial were verified.
- File/folder/ZIP imports have automated coverage. OS drag-and-drop gestures, image zoom, and audible audio playback were not exhaustively operated across all formats.
- Notarization, App Store submission, signed distribution peer authentication, accessibility audit, load/performance testing at maximum size, and an independent cryptographic/security audit remain future release work.
- This first release intentionally excludes remote Markdown resources, arbitrary network browsing, background sync, terminals, plugins, LSP, decrypted-volume mounting and plaintext file export. Chat included-key mode is obfuscation, never end-to-end secrecy.
