# Film metadata and curation

## Ratings
- IMDb: [non-commercial datasets](https://developer.imdb.com/non-commercial-datasets/) and [conditions](https://help.imdb.com/article/imdb/general-information/can-i-use-imdb-data-in-my-software/G5JTRESSHJBBHTGX). Download the official gzipped files yourself, decompress them (for example `gunzip -k title.basics.tsv.gz`), and import the two TSVs from the Movies tab. Only individual personal, non-commercial use; no scraping, bundling or republishing of the data. The app records the source, score, votes, import date and corresponding title link. Candidate title/year identity requires confirmation.
- Rotten Tomatoes: [licensing](https://www.rottentomatoes.com/help_desk/licensing). Integration requires authorization; keep critic and audience scores separate. Currently manually entered with corresponding film link.
- Letterboxd: [API access](https://letterboxd.com/api-beta/access/) and [ratings guidance](https://support.letterboxd.com/hc/en-us/articles/17815623056911-Can-I-display-or-embed-Letterboxd-ratings-on-my-site-or-app). Restricted API access; currently manual source-linked entries. No scraping or API workaround is implemented.

Ratings are different measurements with different populations. No combined score is claimed; missing ratings remain missing. Information courtesy of IMDb (https://www.imdb.com). Used with permission for individual personal-use dataset imports subject to its conditions.

## Cultural and archival significance

Separate source-backed official distinctions from personal labels. A rating is not evidence that an official award was granted. MIND requires the user to confirm a source page and give a reason; the app itself does not verify that page's award content.

- [FBW](https://www.fbw-filmbewertung.com/aufgaben_ziele): real historical German distinctions "wertvoll" and "besonders wertvoll". Use the individual film's award source, not a generic FBW page.
- [National Film Registry](https://www.loc.gov/programs/national-film-preservation-board/film-registry/frequently-asked-questions/): American preservation significance, not popularity.
- Personal MIND tags: historical significance, cinematography, film history, artistic innovation, documentary value, educational value, rare editions/restorations, and cultural value. Record specific reasons. Future local AI suggestions must carry evidence, remain reviewable and never impersonate a real award.

Curation raises review priority for keeping the best available edition. Never delete on popularity, low rating, file size, filename similarity or AI suggestion alone.


## Expanded curation sources (v0.3)

| Source | Evidence to record |
| --- | --- |
| [Criterion Collection](https://www.criterion.com/shop/browse/list?popular=criterion) | Specific film/release page, edition and spine number if available. A Criterion page alone does not establish a Collection disc release, nor does Collection membership establish the local file edition. |
| [BFI Sight & Sound](https://www.bfi.org.uk/news/revealed-results-2022-sight-sound-greatest-films-all-time-poll) | Critics or directors, poll year, and rank. These are curated polls, not competitive awards. |
| [Academy Awards](https://awardsdatabase.oscars.org/) | Ceremony, category, winner vs nominee and recipient. Cinematography has its own tag. |
| [Cannes](https://www.festival-cannes.com/en/retrospective/awards/) | Palme d’Or or other actual award and year. |
| [Venice](https://www.labiennale.org/en/cinema) | Golden Lion or other actual award and year. |
| [Berlinale](https://www.berlinale.de/en/archive/archive-overview/welcome.html) | Golden Bear or other actual award and year. |

The source links open primary sources for review. The tag is user-confirmed; the app validates the domain and requires a reason but does not independently verify the source page's contents.

### Optional linked-data discovery

After confirming a film's IMDb identity, **Find curation leads** makes an explicit request to the [Wikidata Query Service](https://query.wikidata.org/) using only the IMDb title ID. It does not send local paths, file contents, scores or the full catalog. Wikidata structured data is [CC0](https://www.wikidata.org/wiki/Wikidata:Licensing). Results are unverified leads with links to the Wikidata item and relevant primary source. The query checks direct film statements for Criterion film ID (P9584) and Criterion spine number (P12279), Best Picture and Best Cinematography Oscar awards and nominations, Palme d’Or, Golden Lion, Golden Bear, and National Film Registry designation. Other awards, person-level recipient credits, FBW and BFI poll entries are not automatically discovered in this initial implementation. No match does not establish lack of a distinction. Ambiguous identities are rejected; network failures leave the library unchanged.

### Offline reviewed evidence import

Prepare a UTF-8 TSV with the four columns below, strictly tab-separated. Each row represents a source-backed tag you have checked yourself. Use the exact tag label shown in the app as `kind` (see `CurationKind` in the source). Example header (literal tab separators):

```tsv
imdb_id	kind	reason	evidence_url
```

Choose **Import curation** in Movies. Only uniquely matched confirmed IMDb identities are eligible; unknown/ambiguous IDs are skipped. Existing tags are not replaced. A malformed row rejects the entire import. Official sources require a relevant HTTPS evidence page; Criterion requires a film page. Never import unreviewed claims or redistribute third-party lists without permission. The feature makes no network requests and never changes video files.
