# Project properties

Status: implemented in `VaultCatalog.swift`, `VaultStore.swift`, `ProjectSettingsSheet.swift`, `ProjectSheet.swift`, `WorkspaceView.swift` and `ProjectFileOperation.swift`.

- Creating an empty project starts with the name visible while locked. Creating from files or importing a package starts with the name hidden, since the suggested or embedded name could itself be sensitive. Existing project choices are unchanged. A hint is optional and independent of name visibility.
- The unlock dialog displays the optional hint; it does not validate or reset the password. Never place the password or sensitive information in this field. Public names and hints are intentionally unencrypted in the local vault catalog.
- Creation checks a visible name and hint for the complete supplied password. Package import checks both supplied passwords before creating the local vault. The check is case-sensitive. Partial secrets and other sensitive text still require care. Later edits cannot be compared with the original password because it is not retained.
- After unlocking, use Project settings in the toolbar to edit the name, name visibility and hint. Clearing a hint removes it from the current vault. Cancel discards draft settings.
- Settings use a candidate session that includes any unsaved editor buffer. Validation and encrypted persistence complete before installing changes. Failed writes preserve the prior session, on-disk vault and dirty text, leaving settings available for retry. File IDs, tabs, navigator selection and prompt basket references are retained.
- Busy/review/shield/lock states block changes. The settings modal checks captured project identity and security generation; shielding/session changes dismiss it and clear input state. Pending security locks complete after the encrypted save.
- No plaintext sidecar, preferences index or plaintext document is created. Library listing reads a bounded 4096-byte prefix per vault; catalog information is untrusted until unlock authenticates it. See [storage](storage.md) for exact schema, limits and authentication.
- Export packages keep the name encrypted and omit the local hint. Import asks for fresh local disclosure choices. Only format 3 is supported; pre-release older formats intentionally have no migration path.

Regression coverage: VaultCatalogTests checks disclosure/withdrawal, restart read-back, independent hidden names/public hints, tamper rejection, export/import isolation, bounded canonical prefix parsing, limits and symlink handling. ProjectFileOperationTests checks settings persistence with dirty text, navigation preservation, failed-write retry and lock/review guards. NetworkPolicyTests rejects non-null or extra package catalog fields.
