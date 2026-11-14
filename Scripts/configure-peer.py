#!/usr/bin/env python3
"""Enable uploads only for a Developer ID service; local builds fail closed."""
import plistlib
import re
import subprocess
import sys
from pathlib import Path

DEVELOPER_ID = 'anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'


def trusted_team(bundle):
    details = subprocess.run(["codesign", "-dv", str(bundle)], check=True, capture_output=True).stderr.decode()
    match = re.search(r"^TeamIdentifier=([A-Z0-9]{10})$", details, re.MULTILINE)
    if not match:
        return None
    verified = subprocess.run(
        ["codesign", "--verify", "--strict", "-R", DEVELOPER_ID, str(bundle)], capture_output=True)
    return match.group(1) if verified.returncode == 0 else None


def client_requirement(team):
    if team is None:
        return "never"
    return ('identifier "dev.piperliu.latchphrase" and ' + DEVELOPER_ID
            + f' and certificate leaf[subject.OU] = "{team}"')


def configure(broker, app, entitlement_path):
    team = trusted_team(broker)
    enabled = team is not None
    info_path = broker / "Contents/Info.plist"
    info = plistlib.loads(info_path.read_bytes())
    info["LatchphraseClientRequirement"] = client_requirement(team)
    info["LatchphraseNetworkUploadsEnabled"] = enabled
    info_path.write_bytes(plistlib.dumps(info))
    app_info_path = app / "Contents/Info.plist"
    app_info = plistlib.loads(app_info_path.read_bytes())
    app_info["LatchphraseNetworkUploadsEnabled"] = enabled
    app_info_path.write_bytes(plistlib.dumps(app_info))
    entitlements = {"com.apple.security.app-sandbox": True}
    if enabled:
        entitlements["com.apple.security.network.client"] = True
    entitlement_path.write_bytes(plistlib.dumps(entitlements))
    print("Network uploads enabled for trusted Developer ID." if enabled
          else "Network uploads disabled: local build has no trusted Developer ID.")


if __name__ == "__main__":
    configure(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]))
