#!/usr/bin/env python3
"""Bind the broker's accepted client to the distribution signing team when present."""
import plistlib
import re
import subprocess
import sys
from pathlib import Path

broker = Path(sys.argv[1])
details = subprocess.run(["codesign", "-dv", str(broker)], check=True, capture_output=True).stderr.decode()
match = re.search(r"^TeamIdentifier=([A-Z0-9]{10})$", details, re.MULTILINE)
requirement = 'identifier "dev.piperliu.latchphrase"'
if match:
    requirement += f' and anchor apple generic and certificate leaf[subject.OU] = "{match.group(1)}"'
info_path = broker / "Contents/Info.plist"
info = plistlib.loads(info_path.read_bytes())
info["LatchphraseClientRequirement"] = requirement
info_path.write_bytes(plistlib.dumps(info))
