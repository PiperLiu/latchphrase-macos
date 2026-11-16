# Latchphrase icon masters

These three PNG masters were created with OpenAI image generation on 2026-11-16, editing the user-approved sage safe / satin-silver combination-dial reference. They are bundled source artwork, not remotely loaded assets. No external service or image generator is needed to build the app.

- `large.png`: full safe door, twelve marks, hinges, recessed handle and satin metal. Used at 128, 256 and 512 points, at both scales.
- `medium.png`: four bold marks and simplified hardware/material. Used at 32 points, at both scales.
- `small.png`: no marks, hardware or seam; enlarged light keyhole on charcoal cylinder. Used at 16 points, at both scales.

Generation constraints preserved the sage/silver/ivory palette, frontal closed safe and fixed top index. Large artwork preserved the approved composition, replacing the outside gray margin with continuous green for production masking. Medium and small variants progressively removed detail and enlarged the central lock. The small keyhole deliberately reverses contrast to remain visible.

Sources are full-bleed squares. `Scripts/build-icon.swift` applies the transparent exterior and consistent rounded tile footprint once. Large art is clipped in its original canvas coordinates; simplified art is fitted within the tile. No desktop background is baked into the final icon. Generated catalogs, ICNS and compiled asset storage live under ignored `build/icons/`.

See `spec/icon.md` for the build and verification contract.
