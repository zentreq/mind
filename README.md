# MIND — Media Index

Native macOS storage and media inventory, built for local libraries spread across external drives and NAS shares.

## v0.9.1 — Year range, flexible countries, and review matches

- Replace the fixed period picker with a two-handle range slider using five-year boundaries, inclusive end-year labels and a current-year endpoint. Dragging previews the selection and only commits on release. Existing fixed/rolling selections migrate to the enclosing five-year range.
- Add 150,000 and 200,000 minimum-vote thresholds.
- Select several excluded production countries from a searchable dropdown. Wikidata supplies the dynamic country directory and observed historical origins; cached names and starter options work offline. Exclude any co-production with a selected origin. Existing India preference migrates, and selecting no countries disables the origin filter. Apply changes together without downloading IMDb data again.
- **Review match** is now a clickable status. Inspect the possible title/year or provider candidates, their paths, file sizes and Finder links. Explicitly confirm a group to assign its IMDb ID through the Movies tab's existing library writer; a stale, changed, or already identified group is rejected instead of overwritten. No video files are modified.

## v0.9.0 — Top Movies and compact ratings

- A new **Top Movies** tab downloads the official IMDb non-commercial title and ratings datasets on first use and builds a compact local catalog of non-adult feature films with at least 1,000 votes. No IMDb datasets are bundled or redistributed. The default Top 1,000 uses at least 10,000 votes, with adjustable list sizes up to 10,000 and adjustable vote thresholds, all years, rolling 10/20/30 calendar-year windows and individual decades. Rankings use IMDb's dataset rating, then vote count, then title ID (not the IMDb Top 250 algorithm).
- India-origin films (including co-productions) are excluded by default using Wikidata country-of-origin statements, not language or assumed voter nationality. This is an editable collection preference. Missing/ambiguous country data is excluded unless **Include unknown origin** is enabled. Country lookups are batched by IMDb ID and cached; the ranking advances only over the resolved prefix. Pause/resume retains the country cache, and Refresh data updates the ranking snapshot and retries unknown/old origin records.
- Light-red rows indicate titles absent from the existing local index; exact IMDb IDs count as indexed even when a drive is offline. Unconfirmed title/year matches are marked for review. **Not indexed only** retains original ranks. Indexed files can be revealed in Finder. Rescanning and metadata matching update the status; no media is changed.
- Public reception no longer embeds Letterboxd. The existing automatic curation job also imports explicitly dated Letterboxd and Tomatometer score statements from Wikidata when available, with provenance and a provider link. These snapshots are not live ratings and coverage is incomplete. Manual scores are preserved; an absent score can be entered using the existing provider link or a direct URL. No Letterboxd page scraping or API access is required.

## v0.8.4 — Packaging license recovery

- Verify that LICENSE and NOTICE can be obtained before compiling. If a local checkout is missing either file, package its committed Git copy without changing the working tree; fail if the required legal text is unavailable or empty.
- A missing tracked license file can also be restored with `git restore --source=HEAD -- LICENSE`.

## v0.8.3 — macOS compilation fix

- Removed an out-of-scope detail-editor state reference from the catalog's media-kind filter. Filtering remains available while background jobs run.
- Isolated the async Apple catalog lookup helper to the main actor, where the matching pause state lives.
- Existing indexes, ratings, curation tags and scan checkpoints are unchanged.

## v0.8.2 — Automatic collection, archive and cultural tags

- **Automatic curation** is enabled by default for recognized movies and runs independently of indexing, matching and ratings. It backfills the existing index, checks newly identified movies, saves an identity-bound checkpoint even for zero results, and rechecks after 30 days. Pause or disable it; **Check curation** resumes, and **Refresh curation** rechecks existing matches without reindexing media. Only confirmed IMDb IDs are sent to public Wikidata in small, paced batches. Temporary service failures are retried; no file paths or media are sent.
- **Warner Archive Collection:** exact normalized title and release-year matches against UCLA's public historical [2013 Warner Archive DVD inventory](https://www.cinema.ucla.edu/sites/default/files/WAC_2013.pdf) (2011 fallback). The PDF is downloaded and parsed locally using PDFKit, cached for 30 days, and not redistributed. The source's collection is incomplete and historical; it is not Warner's current complete catalog. The tag links to its evidence and [official Warner collection](https://www.warnerbros.com/collections/warner-archive).
- Wikidata also supplies explicit Criterion film IDs and spine numbers, official FBW score statements qualified by FBW as issuer, National Film Registry designations, selected Oscars and festival prizes, and explicit exact-label distribution/series statements for Warner Archive, Masters of Cinema, Arrow Video, Kino Lorber Studio Classics, Shout Select and BFI Flipside, where recorded. Catalog-only Criterion listings remain distinct from numbered releases. Missing data is not proof of non-membership. Other festival prizes and Sight & Sound polls remain manual/reviewed imports.
- Tags show evidence, provenance, source link and check date; community data is not independently verified. Existing manually reviewed tags are preserved, and collections refer to a movie rather than the edition of a local file. Tags are visible in movie rows and the Curation filter. Nothing is moved or deleted automatically.

## v0.8.1 — Concurrent indexing, matching and ratings

- Index drives/folders and identify movies at the same time. Each job has its own progress and pause control. Matching picks up newly indexed movies and rechecks groups whose file versions changed. Checkpoints, identities and existing ratings survive updates.
- **Enable IMDb ratings** once to review the personal-use terms and automatically download/cache just the official IMDb ratings dataset. Confirmed IMDb IDs (including previously matched movies) receive scores and vote counts; future matches use the same local cache. Refresh on app launch if older than 24 hours, or manually. No movie filenames or titles are sent to IMDb; the dataset is not bundled or distributed.
- (Historical; superseded in v0.9.0.) **Show live Letterboxd rating** enabled the official [Letterboxd ratings widget](https://letterboxd.com/about/embed-our-ratings/) for the selected confirmed movie. The IMDb ID is sent to Letterboxd; scores are not scraped or cached by MIND. Rotten Tomatoes links remain available but numerical scores require authorized data or manual entry.
- Database links and Finder reveal remain usable while jobs are running; catalog edits/import/reset wait until they are paused.

## v0.8.0 — Apple-first automatic movie metadata

- **Automatic matching** runs on opening an existing catalog or completing an index, after one explicit opt-in. Match metadata starts/resumes immediately; the selected film is checked first. Results are saved in the movie index; prior v0.7 lookup results are revisited once with the new matcher. Pause and Retry unmatched remain available.
- Read existing MP4/M4V/MOV and MKV container title, release-date, IMDb, TMDb and iTunes content-ID tags with the locally detected FFprobe. At most two available versions per group are probed, with a 12-second per-file timeout. Unavailable FFprobe/files fall back to the catalog title and year. No source file is modified. Unknown files are not searched by title unless there is movie-folder or embedded metadata evidence.
- Prefer Apple's public [iTunes Search API](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/) movie catalog; US first (Wikidata's iTunes ID is US-specific), then Germany for unmatched title searches. Store factual title/year/genre/credited artist/runtime and direct catalog link; no artwork, previews or synopsis downloads. Requests are paced to roughly 20/minute, so the first pass through a large library can take hours.
- Optional **TMDb token…** enables direct TMDb API movie-search fallback when Apple does not match; provide your own API Read Access Token, stored in the macOS Keychain. Movie data provided by TMDb; MIND is not endorsed by TMDb. No token is committed to this public repository.
- Wikidata supplies cross-links to Apple TV, IMDb, TMDb, Rotten Tomatoes, Letterboxd and TheTVDB where identifiers exist. Direct TheTVDB API metadata is not enabled (requires authorized project access); episodic TV matching is not implemented. IMDb ratings still use official local dataset import; Rotten Tomatoes/Letterboxd links do not supply live ratings.
- A unique title/year or matching catalog identifier attaches the IMDb identity automatically, with provenance shown. Conflicting metadata and ambiguous candidates remain for review; a manually confirmed identity or existing curation is not overwritten. Title grouping remains provisional and none of these matches proves identical video content.
- Corrected the resume regression fixture so directory order reflects its UTF-8 sort order. The earlier test expected a lowercase directory to sort before an uppercase filename.

## v0.7.0 — Resume indexing and automatic movie links

- **Pause / Resume indexing** saves the ordered source queue, directory cursor, counters and indexed records atomically. Checkpoints are written after up to 3,000 entries or roughly five seconds of traversal, and when pausing. Reopening MIND or reconnecting an unavailable source lets you continue from the last saved position rather than repeat completed sources or directories. A slow filesystem operation can delay pause/checkpoints; if the directory tree changes while paused, run a fresh index to discover new or moved entries before the cursor. Discarding a resume position retains indexed records. Reset index also clears the pending job.
- Older catalogs load without migration; a scan started on an older version has no durable cursor to restore.
- **Find media links** locates IMDb, TMDb, Rotten Tomatoes and Letterboxd IDs through public Wikidata statements. Optional **Find links after indexing** starts the pass automatically after a successful index. A one-time or per-pass opt-in sends candidate movie titles/years or confirmed IMDb IDs, never full paths or file contents. Batches and empty results are cached in the local catalog; pause and continue without requesting already checked titles, or retry unmatched titles.
- Matching uses exact English/German labels and aliases with the release year, or an already confirmed IMDb ID. Incorrect or incomplete matches remain possible; candidates must be confirmed before attaching the IMDb identity. TV series, clips and unknown items are excluded. This discovers links, not live ratings; IMDb ratings still use official local dataset import and other ratings require authorized data or manual entries.

## v0.6.3 — Fix macOS package assembly

- Fixed the order of the macOS `lipo` architecture-check arguments for both the bundled VDF executable and CI. The previous build downloaded the correct, verified engine but stopped at this check before copying VDF into MIND.
- Build in a temporary staging directory and publish the app/ZIP only after both executables and the signed bundle pass verification. A failed build no longer leaves an incomplete new app under `dist/MIND.app`.
- After building, the script prints the verified VDF executable path. Quit any running copy before launching the freshly built app.

## v0.6.2 — Built-in VDF duplicate engine

- The macOS packaging script downloads the official Native AOT Video Duplicate Finder **v4.2.0** CLI for the selected architecture, verifies the published SHA-256, includes the unchanged executable and its corresponding upstream source, and checks its signature and architecture. No separately installed VDF GUI or .NET SDK is required.
- The Duplicates tab automatically uses this packaged engine. On first scan MIND stages it in a private versioned folder under Application Support, keeping writable VDF state/optional AI downloads outside the signed app and away from the original desktop VDF database.
- FFmpeg/FFprobe are detected automatically in standard locations or existing VDF tool folders. If absent, install FFmpeg once (e.g. `brew install ffmpeg`) and click Recheck. The build does not install system packages.
- Builds need network access to obtain the pinned release and source archive once. The existing catalog, storage profiles and prior MIND VDF result/database locations are unchanged.

## v0.6.1 — Catalog build fix and scan reset

- Split movie catalog rows into small SwiftUI views with precomputed labels to fix the Swift compiler's type-check timeout. Declare the value-only scan-progress snapshot Sendable.
- **Movies → Reset index…** offers “Back up and reset” (copies the existing catalog to a uniquely named `movies-backup-*.json` in MIND's Application Support folder) or “Delete index” (no new backup). Reset removes all indexed records and attached ratings and curation tags from the active catalog, not the original media. To restore a backup, quit MIND and copy the saved backup over `~/Library/Application Support/MIND/movies.json`.
- **Duplicates → Reset scan…** clears the last results, or clears results and MIND's private VDF fingerprint cache for a fresh scan. The separately installed VDF desktop database, storage profiles and media are unaffected. Reset actions are disabled during active scans in the corresponding view.

## v0.6.0 — VDF engine integration and catalog browsing

- **Duplicates** calls the separately installed upstream Video Duplicate Finder CLI for classic, perceptual, AI and audio-fingerprint matching. Choose sources, review candidate groups and reveal originals in Finder; import/export VDF JSON. Install the upstream CLI and FFmpeg separately. This is an engine integration, not the complete VDF desktop UI or a replacement for all VDF features.
- **Movies** groups by media kind (Movie, TV series, Clip, Unknown), file type combination, combined size, volume or title, and sorts largest-first. Media kind is provisional, editable, and conservatively inferred from filenames/folders and confirmed movie identity. Existing indexes remain compatible. Ambiguous numbered files stay Unknown.
- Reveal the original in Finder directly from each movie row (choose the exact version when several exist), the detail view, and duplicate results.
- New rounded-square macOS icon; retains the five-color palette.
- MIND is licensed AGPL-3.0-or-later, with upstream credit. See [VDF setup, modes and limitations](docs/vdf-integration.md).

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
- Rotten Tomatoes critics' and audience scores and locally stored Letterboxd ratings are user-entered, source-linked and dated; the optional official Letterboxd embed provides live ratings for the selected movie. Do not scrape sources or share imported IMDb data.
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
3. Expand VDF integration: test real scans, integrate duplicate groups with movie identities, and expose more review functions.
4. FFprobe/stream comparison to distinguish equivalent remuxes, encodes, HDR/audio/subtitle/chapter differences and alternate cuts. A visual match alone is never deletion evidence.
5. Capacity-aware playback/archival recommendations and backup protection. No file removal without explicitly approved, separately verified operations.
6. Optional benchmarks (read-only by default; writing only to an approved temporary test file).

The CLI integration exposes existing VDF matching modes, but full desktop VDF feature parity and technical remux verification, AI identity enrichment, benchmarks, wider authorized provider integrations, transfers and deletion review remain planned.

## License

MIND is free and open-source software under [AGPL-3.0-or-later](LICENSE).
See [NOTICE](NOTICE) for upstream attribution and third-party data terms.
The packaged app includes the unmodified VDF v4.2.0 CLI and its corresponding source; its source and releases also remain available from the upstream project.


