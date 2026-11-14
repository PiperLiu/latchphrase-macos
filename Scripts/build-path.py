#!/usr/bin/env python3
"""Stable per-checkout build cache outside file-provider managed Documents folders."""
import hashlib
import os
from pathlib import Path

root = Path(__file__).resolve().parent.parent
key = hashlib.sha256(str(root).encode()).hexdigest()[:12]
print(os.environ.get("LATCHPHRASE_BUILD_DIR", f"/private/tmp/latchphrase-build-{os.getuid()}-{key}"))
