# Video Duplicate Finder engine

MIND is a native macOS app with an integration of the existing
[Video Duplicate Finder](https://github.com/0x90d/videoduplicatefinder) (VDF)
CLI. This is not a fork of the complete Avalonia desktop UI. The integration
invokes the upstream executable directly, with fixed read-only scan arguments,
and reads its structured group results. MIND is AGPL-3.0-or-later, matching
upstream's license, and retains upstream attribution.

## Setup

1. Download the matching macOS ARM64 CLI package from
   [VDF releases](https://github.com/0x90d/videoduplicatefinder/releases).
   Extract the full archive (keep any companion files). Use a release that
   supports `scan-and-compare`, JSON group output, and the matching flags below.
   If your browser or macOS security checks block it, verify the upstream
   release rather than disabling system security.
2. Install FFmpeg/FFprobe if needed. With an existing Homebrew installation:
   `brew install ffmpeg`. MIND adds common Homebrew locations to the CLI PATH.
3. In MIND > Duplicates, click **Choose CLI…** and choose the extracted
   `vdf-cli` (or `VDF.CLI`) executable. If needed, make the verified file
   executable with `chmod +x /path/to/vdf-cli`.
4. Choose mounted drives and NAS shares, or individual folders. Exclude
   backups unless intentionally scanning them. Pick a mode and start.
   The first index can be slow. AI modes may download a model/runtime through
   the VDF CLI itself, after user confirmation.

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

The VDF desktop app is accessible via **Open VDF desktop**. Advanced VDF GUI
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

Upstream CLI compatibility needs verification with the installed release and
macOS; the CLI may evolve independently. See upstream documentation for full
features and supported platforms.
