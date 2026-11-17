# Encrypted project file management

Status: implemented by `ProjectFileOperation`, `FileActionSheet`, `FileTree`, `ProjectDrag`, and `VaultSession`.

## Interaction

The navigator's Add menu creates files or folders under the selected folder (or the selected file's parent). The Project root row selects the root and offers creation actions. File/folder context menus provide New file, New folder, Rename, and Move to. Creation accepts relative nested paths; Rename accepts one name only. Move to provides a searchable folder picker and a root destination. Empty folders remain visible and can contain newly created files.

Dragging a navigator file or folder onto another folder moves it. The Project root row is a root drop target. Valid targets highlight and use the move cursor. Moving into itself, into a descendant, or into the current parent is refused; a name collision never overwrites another item. Context-menu Move to offers the same operation without dragging. External Finder drops still use the bounded encrypted import flow.

Folder creation and relocation normalize names to NFC. Validation uses existing relative-path, depth, size and Unicode case-folded collision rules. Rename/move validation appears in the modal before submission. Storage failures report an error and retain the original in-memory tree and unsaved editor buffer for retry.

## Persistence and identity

Each action validates a candidate session, includes any dirty editor buffer, then saves one complete encrypted revision on a detached task. Busy state prevents concurrent edits; stage/count progress remains available. No plaintext filesystem move or temporary document is involved. Only successful encrypted persistence updates the UI tree. File UUIDs and bytes survive rename/move, so open tabs and prompt basket references keep their identity; basket path labels update. Changing a file extension refreshes syntax highlighting. Moving a last child out retains its empty source parent.

Empty directories are records inside the authenticated encrypted manifest, using format 2; see [storage](storage.md). Old format-1 projects still open. Directory-aware projects/packages require this build or a later format-2 reader; older builds reject them rather than silently discarding folders. Ordinary file/folder/ZIP import still collects regular files and derives their parents; empty source directories are not imported. Empty directories created inside Latchphrase survive lock/reopen and encrypted package export/import.

## Disclosure and lifecycle

The native AppKit drag source advertises a move operation only within the application. It writes just one custom pasteboard type containing a random, single-operation UUID, with no source path, URL, title or file bytes. The drag image is a generic file/folder symbol. A destination requires the actual `ProjectDragView` source object, the identical in-memory workspace model and its matching live token; a different process cannot supply that source object, even if it reads the opaque pasteboard token. Drops also recheck project ID, security generation, target and busy/review state. Successful use consumes the token, and drag end/cancellation, shielding, lock and session replacement revoke it. No plaintext drag-out operation is offered. Editor text dragging remains disabled.

Expanded directories and navigator selection stay in memory and clear on lock/session replacement. Clipboard, export and network boundaries are unchanged. There is no delete/trash, external file reveal, shell command or plaintext drag-out feature in this implementation.

## Regression coverage

`VaultDirectoryTests` covers legacy read/format upgrade, empty-directory round trips, independent package keys, version downgrade rejection, identity-preserving subtree moves, empty parent retention, collision/path failures and authenticated malformed manifests. `ProjectFileOperationTests` covers dirty-buffer commit, failed-save recovery, tab/basket identities, empty-tree navigation, opaque drag payloads and token revocation/replay. Network tests exercise real format-1 and format-2 exports and reject unknown versions. Packaged UI evidence is recorded in [verification](verification.md).
