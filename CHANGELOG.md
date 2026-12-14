# Changelog

## 1.0.0 — 2026-12-14

- First Mac App Store release candidate with encrypted editing and search, independent password-protected exports, optional device unlock and explicit clipboard controls.
- Blue document and orange clasp icon with dedicated 16- and 32-point artwork. Added a localized privacy link to Settings and bundled license notices.
- Published bilingual product documentation, a privacy policy and local browser demos. Clarified MIT licensing and possible future paid distribution for contributors.
- Guided Agent setup, pairing and sharing with copyable prompts, automatic return to review and per-file snapshot indicators.
- Extended Git ignore rules for local Codex sessions, credential exports and cookie stores.
- Added read-once [local MCP sharing](spec/agent-access.md) with pairing, optional symbol renaming, plaintext preview and revocation. Both modes retain the existing sandbox entitlements.

## 0.1.0 — 2026-11-15

First native Latchphrase release: authenticated encrypted projects, password and optional device unlock, independent portable exports, memory-only source/Markdown/image/audio viewing, bounded file/folder/ZIP imports, prompt range composition, illustrated chat obfuscation, and an offline editor with an isolated encrypted-upload broker. Includes English and Simplified Chinese UI, versioned specifications, security regression tests, formatting, CI, and signed app packaging.

This is a local development release, not a notarized or App Store distribution. It has not undergone an independent cryptographic audit. See `spec/verification.md` for executed validation and remaining manual release checks.
