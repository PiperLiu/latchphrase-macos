#!/usr/bin/env python3
"""Fast architecture and spec drift checks. Tests still verify runtime behavior."""
import json
import plistlib
import re
from pathlib import Path

root = Path(__file__).resolve().parent.parent
required = ["AGENTS.md", "README.md", "spec/README.md", "spec/security.md", "spec/storage.md", "spec/features.md", "spec/network.md", "spec/development.md", "spec/icon.md"]
for name in required:
    assert (root / name).is_file(), f"Missing project contract: {name}"
main = plistlib.loads((root / "Config/Sandbox.entitlements").read_bytes())
broker = plistlib.loads((root / "Config/NetworkBroker.entitlements").read_bytes())
assert main == {"com.apple.security.app-sandbox": True, "com.apple.security.files.user-selected.read-write": True}
assert broker == {"com.apple.security.app-sandbox": True}
broker_info = plistlib.loads((root / "Config/NetworkBroker-Info.plist").read_bytes())
assert broker_info["LatchphraseClientRequirement"] == "never"
assert broker_info["LatchphraseNetworkUploadsEnabled"] is False
for source in (root / "Sources").rglob("*.swift"):
    text = source.read_text()
    # The broker owns network transport. The app owns no browsing or shell surface.
    if source.parent.name != "NetworkBroker":
        assert not re.search(r"\bURLSession(?:\s*\(|\.)", text), f"Network transport outside broker: {source}"
    assert not re.search(r"\b(?:Process\s*\(|WKWebView\s*\(|NSDocument\s*\()", text), f"Unexpected plaintext/process surface: {source}"
for resource in (root / "Sources/Sandbox/Resources").glob("*.lproj/*.strings"):
    subprocess = __import__("subprocess")
    subprocess.run(["plutil", "-lint", str(resource)], check=True, stdout=subprocess.DEVNULL)
print("Project contracts and security surface verified.")
