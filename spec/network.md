# Network boundary

Status: implemented with security-audit hardening. Sources: `Sources/NetworkPolicy`, `Sources/NetworkBridge`, `Sources/NetworkBroker`; packaging: `Config/NetworkBroker*.plist`, `Config/*.entitlements`, and `Scripts/{configure-peer,check-bundle,build-app}`.

## Local MCP

[Agent access](agent-access.md) uses stdio and a short-lived `AF_UNIX` socket in the sandbox temporary directory. No IP socket, DNS lookup, network entitlement, allowlist change or broker method is part of this route. The network indicator describes Latchphrase itself. The paired MCP host operates under its own permissions and can forward the approved plaintext.

## Default and development builds

The signed UI process has App Sandbox and user-selected read/write file access, with **no network client or server entitlement**. There is no telemetry, updater, remote Markdown resource renderer, web view, external language server, or background synchronization. New projects have empty allowlists. The network panel describes project permissions and requested uploads, not system-wide traffic.

Ad-hoc/local builds fail closed: the helper has **only** App Sandbox, no network entitlement; its caller requirement is `never`; its signed Info.plist and the app's Info.plist both set `LatchphraseNetworkUploadsEnabled` to false. The helper refuses connections and `BrokerClient.upload` rejects requests before IPC with `uploadUnavailable`. The UI disables upload and explains the signing requirement. Creating an allowlist remains possible but cannot enable the local build's networking. An identifier-only ad-hoc signature is not used as an authentication boundary.

Only a verified **Developer ID Application** signature can enable uploads. `configure-peer.py` requires the Apple signing anchor and Developer ID certificate extension, obtains the signing team, and enables the network entitlement only for that build. The final verifier checks actual app/helper signatures, equal trusted teams, the exact caller requirement, signed capability flags, and exact entitlements. The UI remains offline in every build.

## Authenticated upload capability

In a trusted signed distribution, the user adds exact hostnames, enters an HTTPS PUT URL (including an S3 presigned URL), supplies an export password, and explicitly uploads an independently encrypted project snapshot. This is one upload, not continuous synchronization. The password is never handed to the broker or sent to the destination. An allowlist entry alone causes no traffic.

The embedded `dev.piperliu.latchphrase.NetworkBroker` has its own sandbox, no user-selected file entitlement, no App Group, and no vault key. The service accepts only the product's app identifier signed by the matching Developer ID team and Apple anchor. Before IPC, the UI independently validates its own Developer ID and the helper's matching team and service identifier. It does not merely accept whatever cdhash an on-disk replacement helper supplies. Trust in the publisher's signing key remains part of this boundary.

The helper receives the encrypted snapshot, destination URL, and the operation's allowlist. Its bounded wire-format check is intentionally **not cryptographic authentication**: without a vault key it cannot prove that arbitrary base64 bytes contain authenticated ciphertext. A forged conforming blob can carry information in a ciphertext field. Thus package shape never substitutes for authenticated peer identity, and only the trusted UI may construct upload snapshots. Local builds do not open this capability.

## Exact wire and URL policy

- Only canonical `LATCHPHRASE-PACKAGE` v3 JSON is accepted: sorted keys, no slash escaping, exact top-level/catalog/KDF key sets, strict integer fields, uppercase canonical UUIDs, canonical base64, fixed KDF parameters, and valid encrypted-field lengths.
- Catalog requires exactly `displayName: null` and `passwordHint: null`; local visible names/hints cannot cross this boundary.
- Unknown plaintext fields, duplicate JSON keys, noncanonical raw encodings, boolean-as-integer values, and trailing bytes are rejected. The transport receives the validator's canonical result, never an unchecked original body.
- Envelope limit: 192 MiB; encrypted manifest at most 8 MiB; at most 10,000 objects, each at most 32 MiB plus its AES-GCM overhead; aggregate object plaintext-equivalent length at most 128 MiB. A shape check still cannot verify decryption or content meaning.
- HTTPS only, implicit port 443 or explicit 443. Exact lowercase hostname membership; no wildcard, suffix, or implicit subdomain matching. At most 64 input entries, including duplicates. The storage format can still read up to 128 historical entries for compatibility; that does not grant permission to upload with more than 64.
- ASCII DNS hostnames only. Userinfo, fragments, IP literals, trailing dots, local-only suffixes, and `home.arpa` destinations are refused. URLs are bounded to 16 KiB.
- All redirects are refused, including a redirect to the same permitted host.
- Ephemeral URLSession; no cache, cookie store, credential store, or background session. Platform TLS validation is retained, and HTTP authentication challenges are cancelled. Application code does not log the presigned URL or payload.
- Response bodies are discarded and capped at 64 KiB. Only status, byte count, and hostname return to the UI. Timeouts: 30 seconds per request, 60 seconds per resource.

The OS enforces the UI's lack of networking, and also blocks the local build's helper. For enabled signed builds, hostname rules are application checks, not an OS per-domain firewall. DNS resolution and the system trust store remain dependencies; rejecting private IP literals and reserved local names does not promise protection against all DNS rebinding or a compromised certificate authority.

## Operation lifetime

`BrokerClient.cancelAll()` synchronously invalidates active connections. Swift Task cancellation and the client timeout share a one-shot completion state with late XPC replies and interruption errors; cancellation before continuation or connection registration is preserved. Workspace security locks cancel the owned upload Task and client. The app rechecks cancellation, visibility and generation after export encryption and before handing bytes to IPC. Ordinary deactivation revokes a pending handoff. A transfer already handed to the broker can continue until cancelled or locked.

Each accepted broker connection owns at most one active transfer. XPC interruption/invalidation closes the capability, cancels its URLSession, and rejects later work. The transport handles cancellation before start and late delegate callbacks exactly once. Cancellation does not retract bytes a server already received, and shutdown cannot guarantee instantaneous erasure of framework-managed memory. There is no background session intended to survive the app.

## Audit evidence and limits

The baseline accepted both an unknown top-level plaintext field and a plaintext field nested in `kdf`; the regression test failed with two expected-throw failures before the fix. A synthetic ad-hoc app using the product identifier and an extracted baseline helper also received a normal method reply, demonstrating the weakness of identifier-only caller authentication. The same harness with the hardened sandbox-only helper was refused before method dispatch. This test used a cloned embedded service, not access to another running app’s private XPC namespace. Tests now exercise the exact schema, real VaultCore export compatibility, duplicate/raw-key smuggling, numeric type confusion, allowlist overflow, local aliases, callback races, broker connection cancellation, and redirect refusal. A synthetic `URLProtocol` intercepts test transfers before DNS/socket use to verify real URLSession cancellation; these are not remote upload tests. All 16 focused network/payload/lifetime tests passed in the audit checkout, including the 8 MiB manifest rejection. The synthetic hardened bundle also passed final signature/entitlement verification.

`check-project.py` checks source entitlements and rejects network transport outside the helper. `check-bundle.py` checks the final signed artifacts and signing-dependent capability policy. `make probe` expects `SANDBOX_NETWORK_DENIED` and, for local builds, `BROKER_DISABLED_WITHOUT_TRUSTED_SIGNING`. A trusted signed build may exercise malformed-package rejection instead. These local probes must run outside an enclosing tool sandbox so macOS can initialize the app sandbox.

No live S3 upload or production Developer ID peer-authentication handshake has been verified in this environment; it has no Developer ID signing identity. Synthetic tests and ad-hoc denial probes do not establish those results. Privileged system compromise, stolen publisher signing credentials, intentional clipboard export, and a user selecting an untrusted permitted destination remain outside this boundary.

References: [Apple XPC services](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingXPCServices.html), [App Sandbox entitlements](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/EnablingAppSandbox.html), [Code-signing requirement language](https://developer.apple.com/library/archive/documentation/Security/Conceptual/CodeSigningGuide/RequirementLang/RequirementLang.html), [URLSession task delegates](https://developer.apple.com/documentation/foundation/urlsessiontaskdelegate).

The current validator accepts only canonical format 3. Older audit evidence describes the formats supported at the time of the original tests.
