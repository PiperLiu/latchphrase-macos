#!/usr/bin/env python3
"""Check compiled icon completeness and prevent optical-size aliases."""
import json
import plistlib
import struct
import sys
import subprocess
from pathlib import Path

root = Path(sys.argv[1])
assets = root / "Assets.xcassets/AppIcon.appiconset"
entries = json.loads((assets / "Contents.json").read_text())["images"]
expected = {(p, s) for p in (16, 32, 128, 256, 512) for s in (1, 2)}
actual = set()
for item in entries:
    points = int(item["size"].split("x")[0])
    scale = int(item["scale"][0])
    data = (assets / item["filename"]).read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    assert struct.unpack(">II", data[16:24]) == (points * scale,) * 2
    assert data[25] == 6, "Icon must retain RGBA transparency"
    actual.add((points, scale))
assert actual == expected and len(entries) == len(expected)
assert (assets / "icon_16x16@2x.png").read_bytes() != (assets / "icon_32x32@1x.png").read_bytes(), "Retina small icon must not alias medium artwork"
compiled = root / "compiled"
data = (compiled / "AppIcon.icns").read_bytes()
assert data[:4] == b"icns" and struct.unpack(">I", data[4:8])[0] == len(data)
offset = 8
chunks = {}
while offset < len(data):
    tag, length = struct.unpack(">4sI", data[offset:offset + 8])
    assert length >= 8 and offset + length <= len(data)
    chunks[tag] = data[offset + 8:offset + length]
    offset += length
assert offset == len(data)
# Retina 16pt and ordinary 32pt must remain separate in the compiled ICNS.
assert b"ic11" in chunks and (b"icp5" in chunks or b"il32" in chunks or b"ic05" in chunks)
for alternatives in [
    {b"ic04", b"icp4", b"is32"}, {b"ic05", b"icp5", b"il32"},
    {b"ic07", b"it32"}, {b"ic08"}, {b"ic09"}, {b"ic10"},
    {b"ic11"}, {b"ic12"}, {b"ic13"}, {b"ic14"},
]:
    assert alternatives.intersection(chunks), f"Missing ICNS representation: {alternatives}"
renditions = json.loads(subprocess.check_output(["xcrun", "assetutil", "--info", str(compiled / "Assets.car")]))
icons = {item["RenditionName"]: item for item in renditions if item.get("AssetType") == "Icon Image"}
assert set(icons) == {item["filename"] for item in entries}
for item in entries:
    rendition = icons[item["filename"]]
    points = int(item["size"].split("x")[0])
    scale = int(item["scale"][0])
    assert rendition["Scale"] == scale
    assert rendition["PixelWidth"] == rendition["PixelHeight"] == points * scale
    assert rendition["Opaque"] is False
assert icons["icon_16x16@2x.png"]["SHA1Digest"] != icons["icon_32x32@1x.png"]["SHA1Digest"]
info = plistlib.loads((root / "partial-info.plist").read_bytes())
assert info["CFBundleIconName"] == "AppIcon"
print("Icon verified: ten RGBA sizes, distinct optical masters, compiled Retina and 1024px representations.")
