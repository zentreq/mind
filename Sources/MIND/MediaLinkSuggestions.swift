import SwiftUI
import MindCore

struct MediaLinkSuggestions: View {
    let film: Film
    let editingLocked: Bool
    let save: (Film) -> Void

    private var matches: [ExternalFilmMatch] {
        let candidates = film.externalMatches ?? []
        guard let id = film.imdbID else { return candidates }
        return candidates.filter { $0.imdbID == id }
    }

    private func confirm(_ match: ExternalFilmMatch) {
        guard film.imdbID == nil else { return }
        var edited = film
        let local = film.candidates.first { $0.imdbID == match.imdbID }
        let year = film.year ?? film.embeddedMetadata?.year ?? film.appleMetadata?.year ?? film.tmdbMetadata?.year ?? match.releaseYear
        if let year {
            edited.accept(local ?? FilmMatch(imdbID: match.imdbID, title: film.title, year: year))
            if edited.year == nil { edited.year = year }
        } else {
            edited.imdbID = match.imdbID
            edited.identitySource = nil
            edited.candidates = []
        }
        save(edited)
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let apple = film.appleMetadata {
                HStack {
                    Label("Apple movie catalog", systemImage: "appletv")
                        .fontWeight(.semibold)
                    Spacer()
                    Link("Open in Apple TV / iTunes", destination: apple.storeURL)
                }
                Text(apple.title + (apple.year.map { " (\($0))" } ?? ""))
                if let genre = apple.genre { Text("Genre: " + genre) }
                if let artist = apple.creditedArtist { Text("Credited artist: " + artist) }
                if let seconds = apple.durationSeconds { Text("Catalog runtime: \(seconds / 60) min") }
                Text("Storefront: " + apple.storefront).foregroundStyle(.secondary)
                Divider()
            } else if let tmdb = film.tmdbMetadata {
                HStack {
                    Label("TMDb fallback", systemImage: "film")
                    Spacer()
                    Link("Open TMDb", destination: tmdb.url)
                }
                Text(tmdb.title + (tmdb.year.map { " (\($0))" } ?? ""))
                Text("Movie data provided by TMDb. MIND is not endorsed by TMDb.").foregroundStyle(.secondary)
                Divider()
            }
            if let tags = film.embeddedMetadata, tags.inspected > 0 {
                Text("Embedded metadata · \(tags.inspected) file version(s) inspected").fontWeight(.medium)
                if let title = tags.title { Text("Title: " + title) }
                if let year = tags.year { Text("Year: " + String(year)) }
                if let id = tags.imdbID { Text("IMDb tag: " + id) }
                if let id = tags.tmdbID { Text("TMDb tag: " + id) }
                if let id = tags.itunesID { Text("iTunes content ID: " + id) }
                if tags.conflicting {
                    Label("Conflicting embedded metadata — review before accepting an identity.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                Divider()
            }
        }
    }

    var body: some View {
        GroupBox("Movie identity & database links") {
            VStack(alignment: .leading, spacing: 9) {
                metadata
                if matches.isEmpty {
                    if film.kind == .tvSeries || film.kind == .clip {
                        Text("Movie matching is not applied to series or clips.")
                    } else if film.metadataRevision == nil {
                        Text("Enable Automatic matching or choose Match metadata.")
                    } else {
                        Text("No reliable cross-database identity found. Check the metadata or retry unmatched.")
                    }
                } else {
                    if film.imdbID != nil {
                        Label(film.identitySource ?? "Confirmed identity", systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    } else if matches.count == 1 {
                        Text("Review this suggested identity before confirming.")
                    } else {
                        Text("Several possible matches — select the correct database identity.")
                    }
                    ForEach(matches) { match in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(match.imdbID).font(.callout.monospaced())
                                if let year = match.releaseYear { Text(String(year)).foregroundStyle(.secondary) }
                                Spacer()
                                if film.imdbID == nil { Button("Confirm identity") { confirm(match) }.disabled(editingLocked) }
                            }
                            HStack(spacing: 10) {
                                ForEach(match.links) { link in Link(link.id, destination: link.url) }
                            }
                        }.padding(6).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                Text("Database identity does not verify video content or file equivalence. Links are not live ratings.")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(5)
        }
    }
}
