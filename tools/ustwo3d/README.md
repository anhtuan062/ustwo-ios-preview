# UsTwo miniature 3D assets

This directory contains the reproducible Blender Python authoring pipeline for the Love Tree, pets, room shell, furniture, and pet outfits. Runtime geometry is exported as USDZ into `ios/UsTwo/Resources/RealityKit`; SwiftUI keeps the existing business state and RealityKit only renders its current values.

## Rebuild and inspect

On Windows, install Blender 5.2.x or set `USTWO_BLENDER_PATH`, then run from PowerShell:

```powershell
.\tools\ustwo3d\build.ps1 -Target sample
.\tools\ustwo3d\build.ps1 -Target all
```

`sample` renders the room from three angles, a 375 × 812 point composition, all five tree stages, and cat/dog/rabbit front, three-quarter, and rear views. It saves a review scene to `source/UstwoMiniatureReview.blend` and PNG evidence to `review/`. `all` repeats the review render, exports every runtime model, and writes `Ustwo3DManifest.json`. Partial targets (`tree`, `pet`, `room`) are for iteration; run `all` before packaging because each run writes the manifest for its selected target.

## Runtime inventory

- Love Tree: `UstwoLoveTreeStage1` through `UstwoLoveTreeStage4`, and `UstwoLoveTree` for stage 5.
- Pet: awake and sleep models for cat, dog, and rabbit; all have a weighted armature, named accessory sockets, and an authored looping animation.
- Pet outfits: `UstwoPetOutfitHat` and `UstwoPetOutfitScarf`.
- Shared room: day/evening shells, seven furniture assets, and the shared Love Tree as `plant_monstera`.

The tree sway runs as a looping RealityKit transform animation on the named crown entity; pet breath/tail clips are imported from USDZ. The room keeps placement IDs and normalized coordinates from the existing state model. A small local clearance pass chooses a free floor spot for the companion without changing persisted placement data. A framed image is applied to the `ImageOpening` node at runtime. The placed lamp toggles its emissive bulb and one short-range warm RealityKit point light.

All assets are authored in meters in Blender Z-up and exported once to USD Y-up. The exporter audit rejects zero-area faces and missing UV maps, checks mesh bounds and skin weights, verifies the USDZ archive, and records triangle counts, embedded images, hashes, rig nodes, sockets, and clips in the manifest. The scripts use no network service or model download.

## Device limits

The assets and renderer are sized for the iPhone XS design target, but frame rate, memory, temperature, and IPA growth have not been measured on device. Simulator and iPhone validation require the macOS/Xcode workflow; this Windows pipeline does not perform an iOS build.
