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
