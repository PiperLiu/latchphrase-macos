#!/usr/bin/env python3
"""Verify the deliverable's signed security boundary, not just source plist files."""
import plistlib
import subprocess
import sys
from pathlib import Path

app = Path(sys.argv[1]).resolve()
broker = app / "Contents/XPCServices/NetworkBroker.xpc"


def entitlements(bundle):
    result = subprocess.run(["codesign", "-d", "--entitlements", ":-", str(bundle)], capture_output=True, check=True)
    return plistlib.loads(result.stdout)


for bundle in [app, broker]:
    subprocess.run(["codesign", "--verify", "--strict", str(bundle)], check=True)
    details = subprocess.run(["codesign", "-dv", str(bundle)], capture_output=True, check=True).stderr.decode()
    assert "runtime" in details, f"Hardened Runtime missing: {bundle}"

main = entitlements(app)
network = entitlements(broker)
assert main == {"com.apple.security.app-sandbox": True, "com.apple.security.files.user-selected.read-write": True}, main
assert network == {"com.apple.security.app-sandbox": True, "com.apple.security.network.client": True}, network
assert plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"] == "dev.piperliu.latchphrase"
assert plistlib.loads((broker / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"] == "dev.piperliu.latchphrase.NetworkBroker"
assert (app / "Contents/MacOS/Latchphrase").is_file()
assert (broker / "Contents/MacOS/NetworkBroker").is_file()
broker_info = plistlib.loads((broker / "Contents/Info.plist").read_bytes())
requirement = broker_info["LatchphraseClientRequirement"]
assert 'identifier "dev.piperliu.latchphrase"' in requirement
assert (app / "Contents/Resources/AppIcon.icns").is_file()
assert (app / "Contents/Resources/PrivacyInfo.xcprivacy").is_file()
print("Bundle verified: UI has no network entitlement; XPC broker has no user-file entitlement; both use Hardened Runtime.")
