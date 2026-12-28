# Video Duplicate Finder engine

MIND is a native macOS app with an integration of the existing
[Video Duplicate Finder](https://github.com/0x90d/videoduplicatefinder) (VDF)
CLI. This is not a fork of the complete Avalonia desktop UI. The integration
invokes the upstream executable directly, with fixed read-only scan arguments,
and reads its structured group results. MIND is AGPL-3.0-or-later, matching
upstream's license, and retains upstream attribution.

## Setup

Build MIND with `bash scripts/build-macos.sh arm64` (or `x86_64` for Intel).
The packaging step fetches the fixed [VDF v4.2.0 release](https://github.com/0x90d/videoduplicatefinder/releases/tag/v4.2.0),
verifies the published SHA-256 for the selected platform, checks the executable
architecture and signature, and packages it together with its corresponding
source archive. Only the CLI is packaged; no desktop or .NET installation is needed.
The build requires an internet connection on first use and caches the downloads.

In MIND > Duplicates, the bundled engine appears automatically. FFmpeg and
FFprobe are still required; the app detects installed versions in standard
locations and common existing VDF application tool folders. If they are
missing and Homebrew is installed, run `brew install ffmpeg` and click Recheck.
MIND uses the upstream command-line FFmpeg wrapper (not the optional native
FFmpeg bindings). It does not install or redistribute FFmpeg.

Choose mounted drives/NAS shares or media folders, choose a matching mode and
scan. AI modes may download a model and runtime through VDF on first use,
after confirmation. The engine is staged under
`~/Library/Application Support/MIND/VDF/engine-4.2.0` so its portable-mode
writable assets never alter the signed app or the VDF desktop installation.
The fingerprint DB and results remain under the existing MIND VDF directory.

## Current integration

| Mode | Upstream flags |
| --- | --- |
| Near duplicates | Classic VDF visual matching |
| Visual & altered | `--combined-matching` |
| AI visual & clips | combined matching, `--ai-matching --ai-partial` |
| Visual, AI & audio | AI mode plus `--partial-clip-detection` |

Similarity, parallel workers, optional images, recursive scanning, engine log,
stop via SIGINT, JSON import/export and path-specific Finder reveal are exposed.
MIND uses a separate VDF database directory under
`~/Library/Application Support/MIND/VDF/engine-db`. It does not import or alter
the desktop VDF database. The last valid JSON result is saved separately.
If a scan fails or is stopped, that previous report remains available. **Reset scan…** clears the saved report; choose **Clear results and cache** to remove MIND's private engine database too. Stop active scans first. This cannot remove original media or the VDF desktop app's database.
VDF's own database may be checkpointed; restart behavior depends on upstream.

No separate VDF desktop app is launched or required for scanning. Advanced VDF GUI
features such as thumbnail review, playback comparison, per-file auto-marking
and file operations are not ported into MIND yet. The initial integration is
not fully feature-equivalent to VDF and results are separate from movie
identity groups. MIND does not request automatic deletion, moving or marking.
Visual or audio similarity cannot establish that an MKV is safe to remove:
lossless compressed remux streams, language tracks, subtitles, HDR metadata,
chapters and alternate editions need explicit verification.

New catalog groupings and media kind are based on local metadata only until
additional stream analysis is implemented; classifications can be corrected
manually. Existing movie records and confirmed ratings are retained.

The pinned CLI is checked at packaging for architecture, signature and supported command options. CI additionally runs a synthetic duplicate scan. AI and audio modes and large-library behavior still require live macOS validation. See upstream documentation for full features and supported platforms.
