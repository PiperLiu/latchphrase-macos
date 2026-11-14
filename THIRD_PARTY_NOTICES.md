# Third-party notices

## Argon2 reference implementation

Pinned upstream release 20190702 from P-H-C/phc-winner-argon2. See `Vendor/Argon2/PROVENANCE.md` for source and digest and `Vendor/Argon2/LICENSE` for the upstream CC0 / Apache-2.0 dual license. The code is bundled and built locally; no runtime download occurs.

## Apple frameworks and zlib

AppKit, SwiftUI, CryptoKit, Security, LocalAuthentication, AVFAudio, Foundation, and system zlib are used from the macOS SDK. The system zlib library is dynamically linked through a small module map; no zlib implementation is vendored.

No CodeEdit or QuickEdit code is bundled. The editor is a small independent AppKit component using TextKit.
