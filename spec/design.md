# Interface intent

Latchphrase is a native private project reader and light editor for people who want to work without exposing ordinary plaintext project files to background disk scanners. The first impression is a restrained macOS workbench: a source navigator, file tabs, a real text canvas and a thin status bar, using system typography, SF Symbols and semantic system colors. The reference is Xcode's relationship between navigation, editor and inspectors, not a reproduction of its branding.

The leading object is an unlocked encrypted project. Opening an import creates a new project; selecting a file reveals an in-memory editor or native viewer. Saving visibly moves from Unsaved to Encrypted. Locking removes the workspace and returns to opaque project cards. Names are only visible after unlock. A display alias is intentionally not persisted outside encryption.

Three directions were considered: Finder-style vault cards throughout, an editor with a permanent security dashboard, and a compact source workbench with contextual inspectors. The third keeps the reading surface central and puts network permission and prompt composition beside the affected content, on demand.

Typography uses SF UI at native control sizes and SF Mono for code. Selection blue is the action color; green appears with a text label for encrypted/offline state; orange marks explicit disclosure. No custom web renderer, remote assets, decorative dashboard metrics, terminal, plugin host or language server is included.

The memorable interaction is the source selection becoming a reviewable prompt in the inspector. Multiple line ranges carry file attribution and can be reviewed before the explicit copy action. Copying is an intentional boundary crossing. Encryption, network and clipboard wording must always describe what the implementation actually guarantees.

English source and documentation; English and Simplified Chinese interface. System appearance, keyboard shortcuts, resizable panes and accessibility labels follow native conventions. Error states retain unsaved content. A save failure prevents manual lock and quit; privacy shielding still hides the workspace on loss of focus.
