# Device unlock

Status: implemented with explicit signing prerequisites. Password unlock works in local ad-hoc builds; protected device-key enrollment does not.

## State and lifecycle

`VaultKeychain.availability` first checks the running app's signed Keychain identity, then queries only attributes for the requested project with a noninteractive `LAContext`. It never retrieves key data or opens an authentication prompt during view rendering. The UI runs this work off the main actor and discards cancelled results. States distinguish a build without an identity, an unenrolled project, an enrolled project, and other Keychain errors. A protected item's `errSecInteractionNotAllowed` means authentication is needed, not that the item is absent. `errSecItemNotFound` alone cannot prove a build supports enrollment: the local sandbox returned that status for a query but `errSecMissingEntitlement` when adding a synthetic item.

Creation disables the device-unlock checkbox until preflight succeeds and explains unsupported builds. Unlock shows why the action is disabled and directs an unenrolled user to password unlock followed by Settings. Settings shows current state, enable/remove controls and Check again. Failed authentication stays recoverable through the project password.

Creating a project with enrollment selected waits for enrollment to finish before installing the session and dismissing the form. A failure preserves the encrypted project and publishes a separate workspace warning that cannot be consumed by the departing sheet's general error handler. It survives background shielding until dismissed or the project is locked. A security lock during enrollment prevents late session installation and success notices. Enrollment, retrieval and removal remain off the UI actor; no immutable guarantee about erasing in-flight memory is implied.

## Protected credential

The credential is the random 32-byte project key, never the password. The Data Protection Keychain item requires user presence, is accessible only while the device is unlocked, and never synchronizes. Retrieval uses a fresh authentication context with zero reuse duration. Failed duplicate-item replacement preserves the earlier item. There is no preference/file fallback, legacy Keychain downgrade, or application-only biometric gate around an unprotected key.

## Build setup

`Scripts/configure-keychain.py` accepts optional `PROVISIONING_PROFILE_PATH` alongside `SIGNING_IDENTITY`. A profile requires an Apple-anchored signer, a matching team and included leaf certificate, a nonexpired macOS profile, and authorization for this app ID and its private Keychain group. The helper's preliminary signature supplies the selected certificate. The script derives exactly the app identifier, team identifier and one app-scoped Keychain group; it never copies network, debugging or shared-group permissions from the profile. It embeds the profile in the staged app before final signing. `check-bundle.py` independently checks the finished app's profile/signature correspondence and exact entitlement set. macOS remains the authority for the profile signature and this device's eligibility at launch; successful packaging is not proof of a successful authentication round trip.

Without a profile the original two main-app sandbox entitlements remain unchanged and the UI reports device unlock as unavailable. Providing an invalid or mismatched profile fails the build rather than silently producing a password-only app. Apple Development signing does not enable the network broker; only the existing verified Developer ID policy does that. The main app never has network permission.

Prepare an Apple Development identity with a macOS development profile for local tests, or the corresponding distribution identity/profile for distribution. The profile must authorize `dev.piperliu.latchphrase` and the private Keychain group, and a development profile must include the test Mac. Keep profiles and signing material outside Git. Example (replace placeholders with existing local values):

```sh
SIGNING_IDENTITY='Apple Development: …' \
PROVISIONING_PROFILE_PATH='/path/to/Latchphrase.provisionprofile' make app
```

For subsequent Xcode Command-R and Make builds, store the two choices in checkout-local Git configuration instead of editing the shared project:

```sh
git config --local latchphrase.signingIdentity 'Apple Development: …'
git config --local latchphrase.provisioningProfile '/path/to/Latchphrase.provisionprofile'
```

Explicit environment/build-setting values take precedence. These local values are not tracked or pushed; no certificate or private-key data is stored there. The shared Xcode scheme uses the same script. Signing in to Xcode alone does not configure this script-built app.

After installing a correctly provisioned build, open an existing project with its password and enable device unlock in Settings. Previous failed enrollment cannot be recovered because no device key was stored. Keep the same team/app prefix/group for later builds; a changed signing identity/group can require reenrollment. Lock and test both system authentication and password recovery before relying on it.

## Signed diagnostic commands

After `make app`, run `make probe-device-preflight` to perform a read-only, noninteractive attributes query for a fresh random account. It checks the signed identity first. The expected missing-item response confirms only this limited query.

Run `make probe-device` separately with an operator at the Mac. The signed diagnostic creates one random temporary key in a separate diagnostic service using the production access-control settings. It refuses to replace any existing item, requires a noninteractive key read to be denied and then requests user presence through a new authentication context. It checks the retrieved value, attempts deletion on success or cancellation, and checks for absence before reporting success. Cleanup failure has a distinct status. An abrupt process termination can leave the synthetic test item behind. Neither command opens the project library or takes a project ID, password or key as input.

The system can satisfy user presence with the Mac login password. Only an operator can confirm that the actual interaction used Touch ID. These commands are opt-in and separate from the automated suite.

## Evidence and limits

Unit tests cover noninteractive status classification, missing signing identity, protected ACLs, replacement cancellation, malformed credentials, creation failure/password recovery, delayed enrollment/security locking, and successful injected enrollment with encrypted key/password read-back. Python tests cover profile scoping, signing mismatch, expiry and group/prefix isolation. They do not perform real Touch ID authentication.

See [verification](verification.md) for actual runtime observations. Apple documents the profile requirement in [TN3137](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains) and access-group failures in [errSecMissingEntitlement](https://developer.apple.com/documentation/security/errsecmissingentitlement).
