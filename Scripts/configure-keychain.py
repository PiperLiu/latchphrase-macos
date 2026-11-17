#!/usr/bin/env python3
"""Derive only app-scoped Keychain entitlements from a matching Apple profile.

The OS remains the authority for provisioning/device eligibility at launch. No
profile, certificate, team identifier, or private key is stored in the repository.
"""
import datetime
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

BASE = {"com.apple.security.app-sandbox": True,
        "com.apple.security.files.user-selected.read-write": True}


def allows(pattern, value):
    return isinstance(pattern, str) and (pattern == value or
        (pattern.endswith(".*") and value.startswith(pattern[:-1]) and "*" not in pattern[:-1]))


def profile_entitlements(profile, bundle_id, team, certificate, now=None):
    now = now or datetime.datetime.now(datetime.timezone.utc)
    expiry = profile.get("ExpirationDate")
    if not isinstance(expiry, datetime.datetime):
        raise ValueError("The provisioning profile has no expiration date.")
    if expiry.replace(tzinfo=datetime.timezone.utc) <= now:
        raise ValueError("The provisioning profile has expired.")
    if "OSX" not in profile.get("Platform", []):
        raise ValueError("A macOS provisioning profile is required.")
    if team not in profile.get("TeamIdentifier", []):
        raise ValueError("The signing team does not match the provisioning profile.")
    if certificate not in profile.get("DeveloperCertificates", []):
        raise ValueError("The signing certificate is not authorized by this profile.")
    approved = profile.get("Entitlements", {})
    if approved.get("com.apple.developer.team-identifier") != team:
        raise ValueError("The profile's entitlement team does not match the signer.")
    prefixes = profile.get("ApplicationIdentifierPrefix", [])
    identifiers = [prefix + "." + bundle_id for prefix in prefixes
                   if isinstance(prefix, str) and re.fullmatch(r"[A-Z0-9]{10}", prefix)]
    identifiers = [value for value in identifiers
                   if allows(approved.get("com.apple.application-identifier"), value)]
    if len(identifiers) != 1:
        raise ValueError("The profile must authorize this app's bundle identifier unambiguously.")
    app_id = identifiers[0]
    if not any(allows(group, app_id) for group in approved.get("keychain-access-groups", [])):
        raise ValueError("The profile does not authorize the app's private Keychain group.")
    # Never copy broad profile permissions (network, debugging, shared groups, etc.).
    return {**BASE, "com.apple.application-identifier": app_id,
            "com.apple.developer.team-identifier": team, "keychain-access-groups": [app_id]}


def signed_profile_entitlements(signer, app, profile_path):
    subprocess.run(["codesign", "--verify", "--strict", "-R", "=anchor apple generic", str(signer)],
                   capture_output=True, check=True)
    details = subprocess.run(["codesign", "-dv", str(signer)], capture_output=True, check=True).stderr.decode()
    team = re.search(r"^TeamIdentifier=([A-Z0-9]{10})$", details, re.MULTILINE)
    if not team:
        raise ValueError("Device unlock requires an Apple signing identity with a team.")
    with tempfile.TemporaryDirectory(prefix="latchphrase-signing-") as directory:
        prefix = str(Path(directory) / "certificate")
        subprocess.run(["codesign", "-d", "--extract-certificates=" + prefix, str(signer)],
                       capture_output=True, check=True)
        certificate = Path(prefix + "0").read_bytes()
    decoded = subprocess.run(["security", "cms", "-D", "-i", str(profile_path)], capture_output=True, check=True)
    profile = plistlib.loads(decoded.stdout)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    return profile_entitlements(profile, info["CFBundleIdentifier"], team.group(1), certificate)


def configure(signer, app, output, profile_path):
    if profile_path:
        profile_path = Path(profile_path).expanduser().resolve(strict=True)
        entitlements = signed_profile_entitlements(signer, app, profile_path)
        shutil.copyfile(profile_path, app / "Contents/embedded.provisionprofile")
        print("Device unlock configured with a matching Apple signing profile; runtime authentication still requires verification.")
    else:
        entitlements = BASE
        print("Device unlock unavailable: no provisioning profile. Project password unlock remains available.")
    output.write_bytes(plistlib.dumps(entitlements))


if __name__ == "__main__":
    try:
        configure(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), os.environ.get("PROVISIONING_PROFILE_PATH"))
    except (ValueError, OSError, subprocess.CalledProcessError, plistlib.InvalidFileException) as error:
        # Avoid printing decoded profiles, certificates, or local file paths.
        print("Keychain signing configuration failed: " +
              (str(error) if isinstance(error, ValueError) else "Check the Apple identity and provisioning profile."), file=sys.stderr)
        sys.exit(1)
