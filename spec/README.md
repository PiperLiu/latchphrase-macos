# Specifications

These documents describe the current implementation. Changes to behavior, formats, security boundaries, or validation must update the relevant specification in the same commit as code.

| Read | Purpose | Implementation |
| --- | --- | --- |
| [features](features.md) | Twelve requested outcomes and their delivery status | All targets |
| [security](security.md) | Assets, adversaries, guarantees and limitations | VaultCore, entitlements, UI lifecycle |
| [device unlock](device-unlock.md) | Keychain state, enrollment lifecycle and provisioning | VaultCore, native UI, packaging |
| [storage](storage.md) | Versioned encrypted format and passwords | VaultCore |
| [project properties](project-properties.md) | Locked names, password hints and atomic settings | VaultCore, Sources/Sandbox |
| [file management](file-management.md) | Encrypted folders, duplicate, rename/move, tree menus, breadcrumbs, file navigation and search | VaultCore, Sources/Sandbox |
| [content](content.md) | Located import errors, optional repository filters, prompts, chat envelope | ContentTools, OperationSupport |
| [Agent access](agent-access.md) | One-shot local MCP pairing, review, encryption and revocation | Sources/Sandbox, ContentTools |
| [network](network.md) | Offline main app and explicit upload broker | NetworkPolicy, NetworkBridge, NetworkBroker |
| [icon](icon.md) | Size-aware artwork and native asset compilation | Config/IconSources, Scripts |
| [design](design.md) | Native workbench intent and interaction rules | Sources/Sandbox |
| [development](development.md) | Build, signing, checks and CI | Makefile, Scripts, Config |
| [verification](verification.md) | Executed evidence and unverified scenarios | Tests and packaged application |
| [Workspace privacy review](security-audit-2026-12-14.md) | Idle deadline, native buffers, transfer authorization, device checks, import defaults and package validation | AppKit, session, VaultCore, signed probes |
| [security audit](security-audit-2026-11-15.md) | Findings, fixes and regression evidence from the first internal audit | All security-sensitive modules |
| [plaintext persistence audit](security-audit-2026-11-17.md) | Password/key/content write paths, observed file-panel history, cleanup and limits | VaultCore, native UI, preferences, storage probe |

Version: **1.0.0**. Application: **Latchphrase**. Repository: **latchphrase-macos**. Platform: **macOS 26 and later**. Source and technical specifications are in English. The app and its public documentation support English and Simplified Chinese.

[English tutorial](https://latchphrase.birdybank.top/en/guide/) · [中文教程](https://latchphrase.birdybank.top/zh/guide/) · [English security FAQ](https://latchphrase.birdybank.top/en/security/) · [中文安全问答](https://latchphrase.birdybank.top/zh/security/)
