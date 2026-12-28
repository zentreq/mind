import SwiftUI
import MindCore

/// Separate view keeps the already substantial FilmEditor type-checkable.
struct MediaLinkSuggestions: View {
    let film: Film
    let save: (Film) -> Void

    private var matches: [ExternalFilmMatch] {
        let candidates = film.externalMatches ?? []
        guard let id = film.imdbID else { return candidates }
        return candidates.filter { $0.imdbID == id }
    }

    private func confirm(_ match: ExternalFilmMatch) {
        guard film.imdbID == nil, let year = film.year else { return }
        var edited = film
        // Preserve a rating already imported through the official IMDb dataset.
        let local = film.candidates.first { $0.imdbID == match.imdbID }
        edited.accept(local ?? FilmMatch(imdbID: match.imdbID, title: film.title, year: year))
        save(edited)
    }

    var body: some View {
        GroupBox("Movie database links") {
            VStack(alignment: .leading, spacing: 9) {
                if matches.isEmpty {
                    if film.kind != .movie || film.year == nil {
                        Text("A movie title and release year are needed for automatic lookup.")
                    } else if film.externalMatches == nil {
                        Text("Use Find media links above to identify database pages automatically.")
                    } else {
                        Text("No matching database entry found. Check the title and year or retry unmatched titles.")
                    }
                } else {
                    if film.imdbID != nil {
                        Text("Links associated with your confirmed IMDb ID.")
                    } else if matches.count == 1 {
                        Text("Suggested identity from Wikidata — verify before confirming.")
                    } else {
                        Text("Multiple matches — review the database pages before confirming.")
                    }
                    ForEach(matches) { match in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(match.imdbID).font(.callout.monospaced())
                                Spacer()
                                if film.imdbID == nil {
                                    Button("Confirm identity") { confirm(match) }
                                }
                            }
                            HStack(spacing: 12) {
                                ForEach(match.links) { link in
                                    Link(link.id, destination: link.url)
                                }
                            }
                        }.padding(6).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                Text("Wikidata provides identifiers, not live IMDb, Rotten Tomatoes or Letterboxd ratings.")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(5)
        }
    }
}
