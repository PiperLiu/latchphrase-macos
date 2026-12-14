#!/usr/bin/env python3
"""Stage the verified offline development build and its dSYMs for Xcode distribution."""
import datetime
import plistlib
import re
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
app = root / "dist/Latchphrase.app"


def read(*cmd):
    return subprocess.check_output(cmd, text=True, cwd=root, stderr=subprocess.STDOUT).strip()


def archive(dest):
    if dest.suffix != ".xcarchive" or dest.exists():
        raise SystemExit("Supply a new .xcarchive path.")
    subprocess.run([sys.executable, root / "Scripts/check-bundle.py", app], check=True, cwd=root)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    signature = read("codesign", "-dv", "--verbose=2", app)
    team = re.search(r"^TeamIdentifier=([A-Z0-9]{10})$", signature, re.M)
    identity = re.search(r"^Authority=(Apple Development:.+)$", signature, re.M)
    if not team or not identity or info["LatchphraseNetworkUploadsEnabled"] or not (
        app / "Contents/embedded.provisionprofile"
    ).is_file():
        raise SystemExit("Use a provisioned offline Apple Development build.")
    binaries = Path(read("Scripts/swift.sh", "build", "-c", "release", "--show-bin-path"))
    dest.mkdir(parents=True)
    product = dest / "Products/Applications" / app.name
    subprocess.run(["ditto", "--norsrc", app, product], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", product], check=True)
    for name, bundle in [("Latchphrase", product), ("NetworkBroker", product / "Contents/XPCServices/NetworkBroker.xpc")]:
        symbols = binaries / (name + ".dSYM")
        binary = bundle / "Contents/MacOS" / name
        ids = lambda p: set(re.findall(r"UUID: ([A-Fa-f0-9-]+)", read("dwarfdump", "--uuid", p)))
        binary_ids = ids(binary)
        if not binary_ids or binary_ids != ids(symbols):
            raise SystemExit(f"Missing or stale debug symbols for {name}.")
        subprocess.run(["ditto", "--norsrc", symbols, dest / "dSYMs" / (bundle.name + ".dSYM")], check=True)

    props = {key: info[key] for key in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion")}
    props.update(ApplicationPath="Applications/Latchphrase.app", Team=team.group(1),
                 Architectures=read("lipo", "-archs", product / "Contents/MacOS/Latchphrase").split(),
                 SigningIdentity=identity.group(1),
                 IconPaths=["Applications/Latchphrase.app/Contents/Resources/AppIcon.icns"])
    metadata = dict(ArchiveVersion=2, CreationDate=datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None),
                    Name="Latchphrase", SchemeName="Latchphrase", ApplicationProperties=props)
    (dest / "Info.plist").write_bytes(plistlib.dumps(metadata))
    print("Offline app, nested broker and matching dSYMs archived.")


if __name__ == "__main__":
    archive(Path(sys.argv[1]).resolve())
