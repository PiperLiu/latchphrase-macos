# Argon2 reference implementation

Upstream: https://github.com/P-H-C/phc-winner-argon2
Release: `20190702` (upstream commit `62358ba`).
Downloaded archive: https://github.com/P-H-C/phc-winner-argon2/archive/refs/tags/20190702.tar.gz
Archive SHA-256: `daf972a89577f8772602bf2eb38b6a3dd3d922bf5724d45e7f9589b5e830442c`.
Retrieved: 2026-11-15.

The upstream `include/`, `src/`, and `LICENSE` are copied unmodified. The build uses the portable reference implementation (`ref.c`), not the architecture-specific implementation or command line tools. Licensing: upstream dual Apache-2.0 / CC0; see LICENSE. No runtime download or dynamically resolved third-party library is used. Password hashing uses Argon2id version 19, 64 MiB, 3 iterations, 1 lane, and 32-byte output. Upstream clears internal working memory by default.
