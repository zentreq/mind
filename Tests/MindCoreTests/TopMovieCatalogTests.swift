import Foundation
import XCTest
@testable import MindCore

final class TopMovieCatalogTests: XCTestCase {
    private func movie(_ number: Int, _ title: String = "Sample", year: Int = 1995) -> TopMovie {
        TopMovie(id: String(format: "tt%07d", number), title: title, originalTitle: title, year: year, rating: 8.5, votes: 20000)
    }

    func testIMDbJoinFiltersSeriesAdultAndLowVotesAndSorts() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let basics = directory.appendingPathComponent("basics.tsv")
        let ratings = directory.appendingPathComponent("ratings.tsv")
        let titles = [
            "tconst\ttitleType\tprimaryTitle\toriginalTitle\tisAdult\tstartYear",
            "tt0000001\tmovie\tA\tA\t0\t1970",
            "tt0000002\tmovie\tB\tB\t0\t1980",
            "tt0000003\tmovie\tC\tC\t0\t1990",
            "tt0000004\ttvSeries\tD\tD\t0\t1990",
            "tt0000005\tmovie\tE\tE\t1\t1990",
            "tt0000006\tmovie\tF\tF\t0\t1990"
        ].joined(separator: "\n")
        let scores = [
            "tconst\taverageRating\tnumVotes",
            "tt0000001\t8.5\t20000",
            "tt0000002\t8.5\t30000",
            "tt0000003\t8.8\t1000",
            "tt0000004\t9.9\t50000",
            "tt0000005\t9.9\t50000",
            "tt0000006\t9.9\t999"
        ].joined(separator: "\n")
        try Data(titles.utf8).write(to: basics)
        try Data(scores.utf8).write(to: ratings)
        let result = try TopMovieCatalog.read(basics: basics, ratings: IMDbRatingIndex(tsv: ratings, recorded: Date()))
        XCTAssertEqual(result.map(\.title), ["C", "B", "A"])
        XCTAssertEqual(result.map(\.year), [1990, 1980, 1970])
    }

    func testCountryFilteringNeverSkipsUnresolvedPrefix() {
        let films = (1...6).map { movie($0) }
        let origins = [
            films[0].id: MovieOrigin(countries: ["Q668", "Q30"]),
            films[1].id: MovieOrigin(countries: ["Q30"]),
            films[2].id: MovieOrigin(countries: []),
            films[4].id: MovieOrigin(countries: ["Q183"])
        ]
        let partial = TopMovieRanking.plan(candidates: films, limit: 3, origins: origins, excludeIndia: true, includeUnknown: false)
        XCTAssertEqual(partial.rows.map(\.id), [films[1].id])
        XCTAssertEqual(partial.pending, [films[3].id, films[5].id])
        XCTAssertEqual(partial.excludedIndia, 1)
        XCTAssertEqual(partial.unknown, 1)
        let all = origins.merging([films[3].id: MovieOrigin(countries: ["Q142"]), films[5].id: MovieOrigin(countries: ["Q145"])]) { _, new in new }
        let complete = TopMovieRanking.plan(candidates: films, limit: 3, origins: all, excludeIndia: true, includeUnknown: false)
        XCTAssertEqual(complete.rows.map(\.id), [films[1].id, films[3].id, films[4].id])
        XCTAssertEqual(complete.rows.map(\.rank), [1,2,3])
        XCTAssertTrue(complete.pending.isEmpty)
        let withUnknown = TopMovieRanking.plan(candidates: films, limit: 3, origins: all, excludeIndia: true, includeUnknown: true)
        XCTAssertEqual(withUnknown.rows.map(\.id), [films[1].id, films[2].id, films[3].id])
        let unfiltered = TopMovieRanking.plan(candidates: films, limit: 3, origins: [:], excludeIndia: false, includeUnknown: false)
        XCTAssertEqual(unfiltered.rows.map(\.id), Array(films.prefix(3)).map(\.id))
    }

    func testLargeListsAreNotHardCappedAt1000() {
        let films = (1...2500).map { movie($0) }
        let result = TopMovieRanking.plan(candidates: films, limit: 2000, origins: [:], excludeIndia: false, includeUnknown: false)
        XCTAssertEqual(result.rows.count, 2000)
        XCTAssertEqual(result.rows.last?.rank, 2000)
    }

    func testOwnershipSeparatesExactIdentityPossibleMatchAndMissing() {
        var library = MovieLibrary()
        let known = movie(1, "Known")
        let possible = movie(2, "Possible")
        let file = MediaVersion(path: "/Volumes/Offline/Known.mkv", bytes: 42)
        var film = Film(title: "Localized", year: known.year, versions: [file])
        film.imdbID = known.id
        library.films = [film, Film(title: possible.title, year: possible.year, versions: [file])]
        let ownership = MovieOwnership(library: library)
        XCTAssertEqual(ownership.status(for: known), .indexed)
        XCTAssertEqual(ownership.versions(for: known), [file])
        XCTAssertEqual(ownership.status(for: possible), .possible)
        XCTAssertEqual(ownership.status(for: movie(3, "Missing")), .missing)
        XCTAssertEqual(MovieOwnership().status(for: known), .unavailable)
    }

    func testDatedReceptionAndManualPreservation() throws {
        let id = "tt0000001"
        let rows: [[String: [String: String]]] = [
            ["imdb": ["value": id], "film": ["value": "http://www.wikidata.org/entity/Q1"],
             "kind": ["value": "letterboxdScore"], "value": ["value": "3.3/5"],
             "date": ["value": "2025-01-01T00:00:00Z"], "slug": ["value": "example-film"]],
            ["imdb": ["value": id], "film": ["value": "http://www.wikidata.org/entity/Q1"],
             "kind": ["value": "letterboxdScore"], "value": ["value": "3.1/5"],
             "date": ["value": "2024-01-01T00:00:00Z"], "slug": ["value": "example-film"]],
            ["imdb": ["value": id], "film": ["value": "http://www.wikidata.org/entity/Q1"],
             "kind": ["value": "rtCriticsScore"], "value": ["value": "90%"],
             "date": ["value": "2025-01-01T00:00:00Z"], "slug": ["value": "m/example_film"]]
        ]
        let data = try JSONSerialization.data(withJSONObject: ["results": ["bindings": rows]])
        let result = try CurationLookup.parseBatchDetails(data, ids: [id])
        let scores = try XCTUnwrap(result.reception[id])
        XCTAssertEqual(scores.first(where: { $0.source == .letterboxd })?.value, 3.3)
        XCTAssertEqual(scores.first(where: { $0.source == .rtCritics })?.value, 90)
        var film = Film(title: "Example", year: 2000, versions: [])
        film.imdbID = id
        let manual = try XCTUnwrap(FilmRating(source: .letterboxd, value: 4, url: "https://letterboxd.com/film/example-film/"))
        film.setRating(manual)
        XCTAssertEqual(CurationLookup.applyReception(scores, to: &film), 1)
        XCTAssertEqual(film.ratings.first(where: { $0.source == .letterboxd }), manual)
    }

    func testYearRangeFiveYearBoundariesAndMigration() {
        let decade = MovieYearRange(stored: "", legacyPeriod: 1970, currentYear: 2026)
        XCTAssertEqual(decade.years, 1970...1979)
        let rolling = MovieYearRange(stored: "", legacyPeriod: -30, currentYear: 2026)
        XCTAssertEqual(rolling.years, 1995...2026)
        XCTAssertEqual(rolling.stored, "1995:0")
        XCTAssertEqual(MovieYearRange(stored: rolling.stored, legacyPeriod: 0, currentYear: 2027).years, 1995...2027)
        let cross = MovieYearRange(lower: 1995, upperExclusive: 1985, currentYear: 2026)
        XCTAssertEqual(cross.years, 1995...1999)
        let all = MovieYearRange(stored: "", legacyPeriod: 0, currentYear: 2026)
        XCTAssertEqual(all.years, 1870...2026)
    }

    func testMultiCountrySelectionMigrationAndCoProductions() {
        XCTAssertEqual(MovieCountryCatalog.selection(stored: "unset", legacyExcludeIndia: true), ["Q668"])
        XCTAssertTrue(MovieCountryCatalog.selection(stored: "", legacyExcludeIndia: true).isEmpty)
        let selected = MovieCountryCatalog.selection(stored: "Q668,Q30,invalid", legacyExcludeIndia: false)
        XCTAssertEqual(selected, ["Q668", "Q30"])
        let films = (1...4).map { movie($0) }
        let origins = [
            films[0].id: MovieOrigin(countries: ["Q30", "Q142"]),
            films[1].id: MovieOrigin(countries: ["Q668"]),
            films[2].id: MovieOrigin(countries: ["Q183"]),
            films[3].id: MovieOrigin(countries: [])
        ]
        let result = TopMovieRanking.plan(candidates: films, limit: 10, origins: origins,
                                          excludedCountries: selected, includeUnknown: false)
        XCTAssertEqual(result.rows.map(\.id), [films[2].id])
        XCTAssertEqual(result.excludedOrigin, 2)
        XCTAssertEqual(result.unknown, 1)
        XCTAssertTrue(result.pending.isEmpty)
    }

    func testReviewCandidatesAndConfirmationRequireFreshUnidentifiedGroup() throws {
        let ranked = movie(7, "Example", year: 1995)
        let file = MediaVersion(path: "/Volumes/Archive/Example.1995.mkv", bytes: 42)
        var library = MovieLibrary()
        let film = Film(title: "Example", year: 1995, versions: [file])
        library.films = [film]
        let candidates = MovieOwnership(library: library).reviewCandidates(for: ranked)
        let candidate = try XCTUnwrap(candidates.first)
        XCTAssertEqual(candidate.id, film.id)
        XCTAssertEqual(candidate.versions, [file])
        var changed = library
        changed.films[0].versions.append(MediaVersion(path: "/Volumes/Another/Example.mp4", bytes: 10))
        XCTAssertFalse(changed.confirmTopMovie(ranked, candidate: candidate))
        XCTAssertTrue(library.confirmTopMovie(ranked, candidate: candidate))
        XCTAssertEqual(library.films[0].imdbID, ranked.id)
        XCTAssertEqual(MovieOwnership(library: library).status(for: ranked), .indexed)
        XCTAssertFalse(library.confirmTopMovie(movie(8, "Example", year: 1995), candidate: candidate))
    }
}
