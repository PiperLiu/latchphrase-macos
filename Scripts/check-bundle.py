#!/usr/bin/env python3
"""Verify the deliverable's signed security boundary, not just source plist files."""
import importlib.util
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
keychain_spec = importlib.util.spec_from_file_location("configure_keychain", Path(__file__).with_name("configure-keychain.py"))
keychain = importlib.util.module_from_spec(keychain_spec)
keychain_spec.loader.exec_module(keychain)
profile = app / "Contents/embedded.provisionprofile"
expected_main = keychain.signed_profile_entitlements(app, app, profile) if profile.is_file() else keychain.BASE
assert main == expected_main, "Unexpected main-app entitlements."
module_spec = importlib.util.spec_from_file_location("configure_peer", Path(__file__).with_name("configure-peer.py"))
peer = importlib.util.module_from_spec(module_spec)
module_spec.loader.exec_module(peer)
main_team = peer.trusted_team(app)
broker_team = peer.trusted_team(broker)
assert main_team == broker_team, "The app and broker must have matching trusted signing identities."
enabled = main_team is not None
expected_network = {"com.apple.security.app-sandbox": True}
if enabled:
    expected_network["com.apple.security.network.client"] = True
assert network == expected_network, network
app_info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
assert app_info["LatchphraseNetworkUploadsEnabled"] is enabled
assert plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"] == "dev.piperliu.latchphrase"
assert plistlib.loads((broker / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"] == "dev.piperliu.latchphrase.NetworkBroker"
assert (app / "Contents/MacOS/Latchphrase").is_file()
assert (broker / "Contents/MacOS/NetworkBroker").is_file()
broker_info = plistlib.loads((broker / "Contents/Info.plist").read_bytes())
requirement = broker_info["LatchphraseClientRequirement"]
assert requirement == peer.client_requirement(main_team)
assert broker_info["LatchphraseNetworkUploadsEnabled"] is enabled
assert (app / "Contents/Resources/AppIcon.icns").is_file()
assert (app / "Contents/Resources/Assets.car").is_file()
assert app_info["CFBundleIconName"] == "AppIcon"
assert app_info["LSApplicationCategoryType"] == "public.app-category.productivity"
for key in ("CFBundleShortVersionString", "CFBundleVersion"):
    assert app_info[key] and app_info[key] == broker_info[key], "Mismatched bundle versions."
for name in ("LICENSE", "THIRD_PARTY_NOTICES.md", "Argon2-LICENSE"):
    assert (app / "Contents/Resources/Notices" / name).stat().st_size > 0
assert (app / "Contents/Resources/PrivacyInfo.xcprivacy").is_file()
print("Bundle verified: UI offline; helper upload " + ("enabled for trusted Developer ID" if enabled else "disabled and OS-blocked") + "; Hardened Runtime enabled.")
