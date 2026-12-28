# MIND — Media Index

Native macOS storage and media inventory, built for local libraries spread across external drives and NAS shares.

## v0.5.0 — Multi-drive indexing

- **Index drives** discovers the currently mounted external drives and NAS shares, then presents a checklist of sources. Backup-named drives and sources assigned the Protected backup role are excluded by default; they can be explicitly opted in for read-only indexing.
- **Index folders** supports selecting multiple individual folders. The system root and /Volumes parent are refused; symlinks, hidden paths, package descendants and separately mounted filesystems beneath a root are skipped when identified.
- Sources are indexed sequentially, with per-source live entry/video/error counts, completed-source progress, cooperative Stop and a source-results summary. Each source's results are checkpointed in the local catalog, including partial results when stopped. A disconnected/unavailable source is reported; saved catalog entries are not removed. Re-indexing merges by file path instead of adding duplicate path entries; it still enumerates the selected folders and is not a content-diff scan or automatic resume.
- The index records filenames, file sizes and modification dates; it does not decode video, identify actual movie titles with certainty, verify content duplicates or move/delete media.

## v0.4.1 — App icon

MIND's simplified circular mark (four accent colors plus white) is included in the repository as `assets/MIND.png`. The macOS packaging script generates a native multi-resolution ICNS with `sips` and `iconutil`, and includes it in the signed app bundle.

## v0.4.0 — Storage inspector (preview)

- Compact two-line storage rows preserve the selected drive's full inspector and fit more sources on screen.
- Expanded manufacturer-linked exact model catalog: Seagate Enterprise Capacity ST10000NM0046, WD Red Plus WD80EFZZ, WD_BLACK SN750, Samsung T5/T7 and Kingston XS1000. Published single transfer ceilings are distinct from separate read/write ratings.
- Show heuristic large-file read/write ranges, reported USB link ceilings when available, and assumptions about missing link rates and Thunderbolt performance. No measurements are invented; actual throughput remains unmeasured.
- Optional **Read SMART** calls the locally installed smartctl read-only, with no administrator elevation, driver installation, self-test, unmount or SMART enablement. Unavailable SMART data is not evidence that the disk lacks SMART or is healthy.
- **Configure NAS** records a user-confirmed NAS and one pool with identical backing disks, RAID if known, link rate if known and shares mapped by local mount path. Raw capacity is not usable capacity; share free space is not additive. No automatic NAS connection or health monitoring.
- Full Xcode is not required for packaging if standalone Apple Command Line Tools provide the needed Swift/SDK version. XCTest may require full Xcode; it may be skipped locally (CI runs tests).

## v0.3.0 — Film curation (preview)

- Filter the Movies catalog by specific preservation distinctions, awards, curated collections and personal tags.
- Added Criterion Collection, the two BFI Sight & Sound polls, Academy Awards (winner, nominee, cinematography), Cannes, Venice and Berlinale prizes alongside FBW and the US National Film Registry.
- **Find curation leads** optionally sends only a confirmed IMDb ID to Wikidata and returns candidate Criterion film IDs/spine numbers, selected direct film awards, Oscar nominations and registry designations when present. Users verify candidates against official sources; absence of a match is not evidence of absence.
- **Import curation** locally imports previously reviewed TSV evidence by uniquely matched, confirmed IMDb title ID. Existing tags are preserved.
- Criterion film identity, release selection and the provenance of the local video edition are distinct. No edition or archive quality is established from curation alone.

See [curation sources and import format](docs/movie-metadata.md).

## v0.2.0 — Local movie catalog (preview)

The Movies tab adds user-selected read-only folder indexing, provisional movie groups by title/year, on-device persistence, source-linked reception scores, and cultural preservation notes. File groups are candidates only; they do not prove title identity, file equality, or remux equivalence.

- Choose **Index folder** to record video file paths and sizes without reading movie content.
- Choose **Import IMDb** and select decompressed `title.basics.tsv` and `title.ratings.tsv` downloaded from [IMDb's official non-commercial datasets](https://developer.imdb.com/non-commercial-datasets/). Review candidate identities before accepting scores. Existing confirmed IMDb IDs refresh on subsequent imports. Initial matching uses primary/original title and year; localized AKA matching is not yet implemented.
- Rotten Tomatoes critics' and audience scores and Letterboxd ratings are user-entered, source-linked and dated until authorized provider access is available. Do not scrape sources or share imported IMDb data.
- Add source-backed FBW or National Film Registry distinctions, or your own cultural/historical/artistic tags. Official distinctions are user-confirmed, not independently verified. Tags add preservation priority, never deletion approval.
- Local index: `~/Library/Application Support/MIND/movies.json`. Catalog updates are atomic; disconnected paths are retained. The local index is not uploaded; optional curation discovery sends the confirmed IMDb ID as described above. This first file index is JSON, not SQLite, and is not a content hash database.

See [movie metadata policy](docs/movie-metadata.md).

## v0.1.0 — Storage foundation

- Discover mounted external volumes and network shares and list otherwise unmapped external physical disks.
- Resolve APFS logical volumes to physical stores when macOS exposes the mapping.
- Read local hardware model, interface, capacity and SMART status when available.
- Match a small, sourced hardware catalog; distinguish manufacturer evidence, community reports and unknown results.
- Suggest storage roles and free-space reserves; save role overrides locally for UUID-backed volumes.
- No background file crawl, media modifications, format changes, move or delete commands. No telemetry or online lookup.
- An unmounted or unresolved disk may have no available-space reading. APFS volumes can share capacity; totals are deliberately not summed. Model names and SMART support depend on hardware bridges.

## Build and run

Requires macOS 13 or later and compatible Apple Command Line Tools (Swift 5.9+). On macOS:

```sh
# Optional: swift test (requires an XCTest-capable toolchain)
bash scripts/build-macos.sh arm64
open dist/MIND.app
```

The packaged app is ad-hoc signed, not notarized. GitHub Actions compiles the Apple Silicon ZIP and publishes it as a workflow artifact. If Gatekeeper blocks it, review the source and build locally instead of disabling security features globally.

## Data policy

The seed catalog contains independently recorded model facts, source URLs and evidence levels, not a downloaded copy of third-party lists. Match physical model IDs, never marketing capacities or user volume labels. Community evidence is explicitly unconfirmed; unknown stays unknown. See [docs/hardware-sources.md](docs/hardware-sources.md).

## Roadmap

1. Confirm real macOS discovery on diverse local devices, expand catalog and add user-confirmed hardware overrides.
2. Migrate the initial local JSON catalog to SQLite; track physical-volume identities and disconnected sources, improve title matching, and add incremental scan resumption.
3. Integrate Video Duplicate Finder CLI as an optional external tool with JSON import; verify version compatibility. Do not copy its AGPL code into this app without a licensing decision.
4. FFprobe/stream comparison to distinguish equivalent remuxes, encodes, HDR/audio/subtitle/chapter differences and alternate cuts. A visual match alone is never deletion evidence.
5. Capacity-aware playback/archival recommendations and backup protection. No file removal without explicitly approved, separately verified operations.
6. Optional benchmarks (read-only by default; writing only to an approved temporary test file).

This milestone implements inventory, local movie cataloging, rating import/manual entry and curation. Visual duplicate matching, technical remux verification, AI enrichment, benchmarks, wider authorized provider integrations, transfers and deletion review remain planned.
