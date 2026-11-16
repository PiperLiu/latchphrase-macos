# Application icon

Status: implemented. The app identity is a sage green closed safe with a satin silver combination dial, dark lock center and ivory top index. Large representations preserve the approved dimensional material; small representations prioritize recognition.

## Optical sizes

| Logical size | Scale / pixels | Master | Detail |
| --- | --- | --- | --- |
| 16 pt | 1x / 16, 2x / 32 | small | Enlarged light keyhole, no marks or hardware |
| 32 pt | 1x / 32, 2x / 64 | medium | Four marks, simplified hinges/handle |
| 128 pt | 1x / 128, 2x / 256 | large | Complete safe and twelve marks |
| 256 pt | 1x / 256, 2x / 512 | large | Complete safe and twelve marks |
| 512 pt | 1x / 512, 2x / 1024 | large | Complete safe and twelve marks |

Selection is by logical size, not pixel count: 16 pt at 2x and 32 pt at 1x intentionally use different 32-pixel images. Other requested sizes are interpolated by macOS. Artwork uses the same palette in light/dark appearances, with alpha outside its rounded tile; no alternate tinted/dark artwork is supplied.

## Native build

`make icons` uses AppKit to package the three tracked masters into all ten RGBA representations in a generated `Assets.xcassets/AppIcon.appiconset`. The catalog allows explicit optical-size artwork. Apple's `actool` compiles `Assets.car` and icon metadata for macOS 26+. This shares the native compiler approach of the reference application, but deliberately uses a multi-size asset catalog instead of a single-layer Icon Composer `.icon` source. There is no claim of layered Liquid Glass behavior.

Current Xcode emits a reduced compatibility ICNS alongside the complete asset catalog. `iconutil` therefore builds a complete fallback ICNS from exactly the same ten PNGs. The package receives both `Assets.car` and `AppIcon.icns`; the compiler's partial Info.plist is merged before signing. The obsolete checked-in ICNS is removed. Artwork and compilation never change sandbox entitlements or process capabilities.

`Scripts/check-icons.py` checks dimensions, alpha encoding, logical-size coverage, distinct small/medium imagery at identical pixel sizes, compiled ICNS structure and high-resolution presence. It inspects compiled `Assets.car` using `assetutil` to verify all ten renditions, scale/dimensions, transparency and distinct small/medium digests. `make app` always runs this gate. Bundle validation requires both artifacts and `CFBundleIconName`.

`make icon-preview` renders the actual fallback ICNS with AppKit on light/dark backgrounds at 1x/2x. Its labeled 16/32/64/128-point samples include a capped 144-pixel preview for the largest sample. Inspect this sheet after artwork changes; numeric checks cannot establish small-size readability. Generated output is ignored by Git; source artwork provenance lives in `Config/IconSources/README.md`.
