# Development and validation

Status: implemented in 1.0.0. Build entry points are `Package.swift`, `Makefile`, `Scripts/`, and `Config/`. Production code, documentation, and identifiers are English; user-facing UI supports English and Simplified Chinese.

## Toolchain

Use macOS 26 or later with Xcode's Swift 6.2 or later toolchain. The initial build is verified with Swift 6.4 / Xcode 27.1 on Apple Silicon. `Package.swift` is the project definition; open it in Xcode to navigate code and run unit tests. The signed app is assembled by the repository script because `swift run` does not produce an App Sandbox application bundle.

The package has small, explicit modules: `VaultCore` owns encryption and storage; `ContentTools` owns bounded import and prompt transforms; `NetworkPolicy` owns destination validation; `NetworkBridge` owns typed XPC calls; `NetworkBroker` owns outbound HTTPS; `Latchphrase` owns the native UI. The app executable's sources remain under `Sources/Sandbox` for the initial repository layout. Argon2's source and license are vendored, while zlib is supplied by macOS. Builds do not download Swift package dependencies.

## Commands

| Command | Purpose |
| --- | --- |
| `make format` | Apply the checked-in swift-format rules to first-party Swift files. |
| `make lint` | Strict format validation, required specs, security surface, entitlements, localization syntax. |
| `make test` | Run Swift module tests and Python signing-profile validation tests. |
| `make check` | Fast required pre-submit gate: lint and tests. |
| `make app` | Build release executables, embed XPC service/resources, sign, and verify `dist/Latchphrase.app`. |
| `make validate` | Run the required gate and build the verified signed application. |
| `make probe` | Exercise UI socket denial, unavailable/rejected broker calls and a self-cleaning encrypted storage/export/import round trip in the signed sandbox, without remote traffic. |
| `make icons` | Generate and compile all icon sizes; validate compiled catalog and ICNS. |
| `make icon-preview` | Render the compiled ICNS in light/dark at 1x/2x for visual review. |
| `make run` | Build then open the signed application. |
| `make hooks` | Install the repository's local fast pre-commit lint hook. |

A stable per-checkout build cache lives under `/private/tmp/latchphrase-build-<uid>-<path-hash>`. `Scripts/swift.sh` selects it to avoid file-provider FinderInfo metadata invalidating XCTest signatures in managed Documents folders. Override it with `LATCHPHRASE_BUILD_DIR` if needed; `make clean` uses the same path. Signing stages in `/private/tmp` as well. The final destination is verified again after moving. If a cloud file provider injects FinderInfo into app bundles, use `APP_DESTINATION=/private/tmp/Latchphrase.app make app`, then `make probe APP_PATH=/private/tmp/Latchphrase.app`. The final repository under a normal local GitHub directory uses the default `dist/Latchphrase.app`. `--disable-sandbox` in SwiftPM commands disables SwiftPM's build-plugin sandbox only; it does not remove the produced application's signed App Sandbox entitlements. The application is sandboxed when launched from its assembled `.app`.

The pre-commit hook intentionally runs only the fast lint/contract gate. Some native editor tests use isolated named pasteboards and require a macOS login session with pasteboard/XPC services available. An enclosing agent/tool sandbox may require an approved test invocation outside it; tests must not silently skip these assertions. Run `make check` before a commit, and `make validate` before a release. CI uses a macOS 26 runner and runs `make validate` followed by `make probe`. Runtime probes must run outside an enclosing tool sandbox so macOS can initialize the application sandbox. All three automatic probes and the two opt-in device checks run before library window creation. See [signed diagnostic commands](device-unlock.md#signed-diagnostic-commands). The broker diagnostic uses a synthetic invalid request and exits without displaying the library. Tests use synthetic files and temporary directories; never add real private documents, credentials, export passwords, vault packages, or user-container data to fixtures.

GitHub Actions validation is manual only. Pushes, tags and pull requests do not start the macOS runner. Use local validation by default and request a manual run only when the maintainer chooses to spend CI minutes.

## Specification discipline

A behavior change includes its affected specification and tests in the same commit. Read `spec/README.md` to find the owner document before editing. Record actual limits and failures; never describe a control as enforced solely because a UI label says so. The format and architecture contracts are checked mechanically; semantic spec/code agreement still requires review. Use conventional, descriptive commit subjects (for example, `fix(vault): reject duplicate import paths`). Keep commits narrowly reviewable and never hide failed checks.

## Signing and release

`SIGNING_IDENTITY` defaults to `-` for an ad-hoc local build. Local builds fail closed: the helper has no network entitlement, its caller requirement is `never`, upload capability flags are false, and the UI disables uploads. An identifier-only signature is not treated as authenticated access. Set `SIGNING_IDENTITY` to an available **Developer ID Application** identity to enable explicit encrypted uploads. Packaging verifies the Apple signing anchor and Developer ID certificate extension, requires the same signing team on app and helper, and checks their final signed flags, caller requirement, entitlements, and Hardened Runtime. The main app never receives network permission. The runtime UI also independently validates matching Developer ID identities before contacting the helper.

For protected device unlock, also pass `PROVISIONING_PROFILE_PATH` with the matching macOS profile. The build derives only the app-scoped Keychain entitlements and embeds the profile; missing profiles leave device unlock unavailable, while mismatched profiles fail packaging. See [device unlock](device-unlock.md) for setup, recovery and validation. Developer ID alone does not configure Keychain access.

Developer ID, notarization, stable Keychain identity, and hardware authentication are separate distribution requirements. A local ad-hoc build is not notarized or equivalent to a security-audited release. Production peer authentication and a live remote upload cannot be claimed tested without a suitable identity and actual execution. Do not claim a successful Touch ID test without exercising the system prompt on the target machine.

Do not loosen App Sandbox, enable debugging entitlements, disable library validation, or add general network permission to the UI to work around a build problem. Update architecture/spec/tests before adding any capability. There is no updater or analytics endpoint.

## Manual acceptance

Open the signed app and exercise creation, drag/drop import, text edit and encrypted read-back after lock, password failure recovery, export/import with a distinct password, image/audio viewing, multi-range context copy, chat packet preparation, language switch, background privacy cover, and explicit locking. Inspect the container using synthetic secret markers to confirm application-owned persistent files contain no marker or original filename. A successful screenshot does not verify persistence or network restrictions. A successful unit suite does not constitute an independent cryptographic audit.

## Repository privacy hygiene

Git ignore rules exclude `.env` and its dot-suffixed variants, private-key files, certificate/signing exports, provisioning profiles, Keychain databases, and common SSH private-key filenames at any directory depth. Environment examples are also ignored by default; document non-secret configuration in tracked documentation instead. These rules complement the existing exclusions for vault packages, build outputs, logs and local work directories. They prevent ordinary accidental additions, but do not remove tracked files or historical metadata, inspect file contents, or prevent `git add --force`. Review the staged diff before every commit.

## Shared Xcode run entry

`Latchphrase.xcodeproj` contains a shared Latchphrase scheme and an external-build target. Command-R calls `Scripts/xcode-build.sh`, maps Debug/Release to SwiftPM configuration names, and reuses the complete signed packaging pipeline. Its runnable is the system `/usr/bin/open`, with the app path resolved through PROJECT_DIR in scheme arguments and an explicit build-target MacroExpansion. Launch Services opens `dist/Latchphrase.app`. The launcher exits after opening; Xcode Stop does not terminate the app. Quit the app before rerunning to load a newly built executable. No user-specific absolute paths are stored. Run does not attach LLDB or add get-task-allow; breakpoints are therefore unavailable in this scheme. Use the Swift package for module tests and the Make validation pipeline for release gates. This wrapper does not implement Xcode Archive or Test actions.

## Mac App Store archive

Use a matching Apple Development identity and a macOS development provisioning profile for the main app. Run `make validate`, `make probe` and `make probe-device-preflight` with the identity and profile configured. The Mac App Store build intentionally keeps both processes offline. The Developer ID upload configuration is a different product path.

After validation, run `python3 Scripts/store-archive.py /path/to/new/Latchphrase.xcarchive`. The tool checks the app signature and profile, rejects an enabled upload broker, verifies the UUIDs of both executables against their release dSYMs, and stages a new archive. The architecture follows the actual build host. Check it before distribution.

Export with Xcode Organizer or `xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUTPUT" -exportOptionsPlist "$OPTIONS" -allowProvisioningUpdates` using an authenticated developer team. Use a private options plist with `method=app-store-connect`, `destination=export`, `signingStyle=automatic`, `manageAppVersionAndBuildNumber=false` and `uploadSymbols=true`. Check the resulting package with `pkgutil --check-signature`. Expand it privately with `pkgutil --expand-full` and re-run `codesign --verify --deep --strict` and `Scripts/check-bundle.py` on the expanded app. Inspect the final entitlements on both processes. Never put the package, profile, signing logs or team credentials in version control.

To send that archive to Apple, use `destination=upload` and a fresh output location. Verify processing and select the matching build in App Store Connect. Each later upload needs a fresh build number on both bundles. Review export compliance for the actual cryptographic implementations and territories before submission. Archive upload, review submission and storefront availability are distinct steps. See [marketing](../marketing/README.md) for localized assets and the static site.
