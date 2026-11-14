# Network boundary

Status: implemented in 0.1.0. Sources: `Sources/NetworkPolicy`, `Sources/NetworkBridge`, `Sources/NetworkBroker`; packaging: `Config/*.entitlements` and `Scripts/build-app.sh`.

## Default state

The signed Latchphrase UI process has App Sandbox and user-selected read/write file access. It has **no network client or server entitlement**. There is no telemetry, updater, remote Markdown resource renderer, web view, external language server, or background synchronization. A newly created project's allowlist is empty. The bottom-right network panel describes the current project's configured permissions and the last explicit operation; it is not a system-wide traffic monitor.

## Explicit encrypted upload

The user adds exact destination hostnames, enters an HTTPS upload URL (including an S3 presigned PUT URL), supplies an export password, and explicitly uploads a separately encrypted project snapshot. This is an upload operation, not a continuous cloud synchronization feature. The export password is never given to the broker or included in the request. An allowlist entry alone initiates no traffic.

`BrokerClient` calls the embedded `dev.piperliu.latchphrase.NetworkBroker` XPC service. That service has its own sandbox and network client entitlement, no user-selected file entitlement, no App Group, and no vault decryption key. It receives encrypted bytes, the destination URL, and the allowlist for that operation. The UI checks the installed helper's designated code-signing requirement. The helper accepts the application's bundle identifier; `configure-peer.py` additionally requires the Apple signing anchor and matching TeamIdentifier in Developer ID builds. Ad-hoc development builds have no signing certificate and enforce only the client identifier: that is weaker authentication and must not be described as production peer authentication. The helper cannot read the UI container or decrypt project data regardless. Distribution must preserve stable identity and notarization.

The broker checks URL policy and bounded `LATCHPHRASE-PACKAGE` v1 envelope structure before starting a PUT. Structure validation cannot prove that ciphertext is authentic: only the vault with its key can authenticate AES-GCM. Only the trusted UI constructs these snapshots.

## Policy

- HTTPS only; port 443 or the implicit HTTPS port.
- Exact lowercase hostname membership. No wildcard, suffix, or implicit subdomain match.
- Hostnames must be ASCII DNS names, without userinfo, path, trailing dot, IP literal, or local-only suffix such as `.local` or `.internal`.
- URL credentials and fragments are rejected. A URL is bounded to 16 KiB; an allowlist to 64 hosts; a payload to 192 MiB.
- Redirects are refused, including redirects to another allowed host.
- Ephemeral URLSession; no cache, cookie store, credential store, background transfer, or explicit system proxy configuration. Server trust uses the platform TLS validation. HTTP authentication challenges are cancelled.
- Response bodies are discarded. Only status, byte count, and destination hostname return to the UI; the presigned URL is not logged.
- 30-second request / 60-second resource timeout. Only one in-flight upload per broker connection.

The OS enforces the UI's absence of network permission. The OS does **not** enforce hostname rules on the helper: those rules are application code covered by tests. Domain DNS resolution still depends on the network and platform trust store; rejecting private IP literals does not promise protection against all DNS rebinding or a compromised trusted certificate authority. The broker is narrowly scoped to encrypted uploads, not a general privacy firewall.

## Validation and limits

`NetworkPolicyTests` cover empty allowlists, exact host matching, suffix/subdomain confusion, forbidden URL forms, strict hostname handling, and package wire shape. `Scripts/check-project.py` rejects URLSession transport outside the broker and checks source entitlements. `Scripts/check-bundle.py` checks the **signed** bundle's entitlements and Hardened Runtime. `make validate` runs these with the rest of the project tests. A signed local XPC harness successfully delivered synthetic invalid bytes to the helper and received its policy rejection without networking. The assembled signed application's `--sandbox-probe` and `--broker-probe` both passed: `SANDBOX_NETWORK_DENIED` and `BROKER_REJECTED_INVALID_PACKAGE`. They verify the UI's denied socket operation and helper rejection without uploading data. Run them again with `make probe` after packaging.

A live S3 transfer requires a user-provided valid presigned URL and is not part of automated tests. No remote upload is performed during development validation. System or privileged process compromise, clipboard export, and a user choosing an untrusted permitted destination are outside this boundary.

References: [Apple XPC services](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingXPCServices.html), [App Sandbox entitlements](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/EnablingAppSandbox.html), [URLSession redirect delegate](https://developer.apple.com/documentation/foundation/urlsessiontaskdelegate).
