# MIND — Media Index

Native macOS storage and media inventory, built for local libraries spread across external drives and NAS shares.

## v0.1.0 — Storage foundation (preview)

- Discover mounted external volumes and network shares and list otherwise unmapped external physical disks.
- Resolve APFS logical volumes to physical stores when macOS exposes the mapping.
- Read local hardware model, interface, capacity and SMART status when available.
- Match a small, sourced hardware catalog; distinguish manufacturer evidence, community reports and unknown results.
- Suggest storage roles and free-space reserves; save role overrides locally for UUID-backed volumes.
- No background file crawl, media modifications, format changes, move or delete commands. No telemetry or online lookup.
- An unmounted or unresolved disk may have no available-space reading. APFS volumes can share capacity; totals are deliberately not summed. Model names and SMART support depend on hardware bridges.

## Build and run

Requires macOS 13 or later and Xcode command line tools. On macOS:

```sh
swift test
bash scripts/build-macos.sh arm64
open dist/MIND.app
```

The packaged app is ad-hoc signed, not notarized. GitHub Actions compiles the Apple Silicon ZIP and publishes it as a workflow artifact. If Gatekeeper blocks it, review the source and build locally instead of disabling security features globally.

## Data policy

The seed catalog contains independently recorded model facts, source URLs and evidence levels, not a downloaded copy of third-party lists. Match physical model IDs, never marketing capacities or user volume labels. Community evidence is explicitly unconfirmed; unknown stays unknown. See [docs/hardware-sources.md](docs/hardware-sources.md).

## Roadmap

1. Confirm real macOS discovery on diverse local devices, expand catalog and add user-confirmed hardware overrides.
2. Persistent SQLite volume and file inventory; remember disconnected volumes; opt-in folder selection and safe scan resumption.
3. Integrate Video Duplicate Finder CLI as an optional external tool with JSON import; verify version compatibility. Do not copy its AGPL code into this app without a licensing decision.
4. FFprobe/stream comparison to distinguish equivalent remuxes, encodes, HDR/audio/subtitle/chapter differences and alternate cuts. A visual match alone is never deletion evidence.
5. Capacity-aware playback/archival recommendations and backup protection. No file removal without explicitly approved, separately verified operations.
6. Optional benchmarks (read-only by default; writing only to an approved temporary test file).

This milestone is intentionally limited to inventory and role recommendations. Duplicate analysis, benchmarks, offline catalog, transfers, and deletion review are planned, not implemented.
