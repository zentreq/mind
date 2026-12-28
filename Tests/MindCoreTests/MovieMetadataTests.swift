import Foundation
import XCTest
@testable import MindCore

final class MovieMetadataTests: XCTestCase {
    func testEmbeddedIDTitleAndDate() throws {
        let data = Data(#"{"format":{"tags":{"TITLE":"2 Fast 2 Furious","DATE_RELEASED":"2003-06-06","IMDB_ID":"tt0322259","TMDB":"584","cnID":"12345"}}}"#.utf8)
        let tags = try EmbeddedMovieMetadata.parse(data)
        XCTAssertEqual(tags.title, "2 Fast 2 Furious")
        XCTAssertEqual(tags.year, 2003)
        XCTAssertEqual(tags.imdbID, "tt0322259")
        XCTAssertEqual(tags.tmdbID, "584")
        XCTAssertEqual(tags.itunesID, "12345")
        XCTAssertFalse(tags.conflicting)
        let film = Film(title: "unhelpful name", year: nil, versions: [])
        let input = try XCTUnwrap(MovieMetadataMatcher.input(film: film, tags: tags, apple: nil))
        XCTAssertEqual(input.imdbID, "tt0322259")
        XCTAssertEqual(input.year, 2003)
    }
    func testAppleCatalogDisambiguatesRemakes() throws {
        let data = Data("""
        {"results":[
          {"kind":"feature-movie","trackId":123,"trackName":"3-Iron","releaseDate":"2004-01-01T00:00:00Z","trackViewUrl":"https://itunes.apple.com/us/movie/id123","primaryGenreName":"Drama","trackTimeMillis":5400000},
          {"kind":"feature-movie","trackId":124,"trackName":"3-Iron","releaseDate":"2024-01-01T00:00:00Z","trackViewUrl":"https://itunes.apple.com/us/movie/id124"}
        ]}
        """.utf8)
        let selected = try AppleMovieLookup.parse(data, title: "3 Iron", year: 2004, itunesID: nil)
        XCTAssertEqual(selected?.storeID, "123")
        XCTAssertEqual(selected?.durationSeconds, 5400)
        XCTAssertNil(try AppleMovieLookup.parse(data, title: "3 Iron", year: nil, itunesID: nil))
        XCTAssertEqual(try AppleMovieLookup.parse(data, title: "Other", year: nil, itunesID: "123")?.title, "3-Iron")
    }
    func testUniqueMatchIsAutomaticAndConflictStaysUnconfirmed() throws {
        let film = Film(title: "Example", year: 2003, versions: [])
        let input = try XCTUnwrap(MediaLinkLookup.Input(film: film))
        let candidate = ExternalFilmMatch(wikidataID: "Q123", imdbID: "tt0123456", tmdbID: "123",
                                          rottenTomatoesID: nil, letterboxdID: nil, recorded: Date())
        var automatic = film
        XCTAssertTrue(MovieMetadataMatcher.apply(film: &automatic, matches: [candidate], input: input, tags: nil, apple: nil))
        XCTAssertEqual(automatic.imdbID, "tt0123456")
        XCTAssertNotNil(automatic.identitySource)
        var conflicting = film
        XCTAssertFalse(MovieMetadataMatcher.apply(film: &conflicting, matches: [candidate], input: input,
            tags: EmbeddedMovieMetadata(conflicting: true), apple: nil))
        XCTAssertNil(conflicting.imdbID)
        var ambiguous = film
        let other = ExternalFilmMatch(wikidataID: "Q124", imdbID: "tt0123457", tmdbID: nil,
                                      rottenTomatoesID: nil, letterboxdID: nil, recorded: Date())
        XCTAssertFalse(MovieMetadataMatcher.apply(film: &ambiguous, matches: [candidate, other], input: input, tags: nil, apple: nil))
        XCTAssertNil(ambiguous.imdbID)
    }
    func testCleanTitleAndAppleCrossReference() throws {
        XCTAssertEqual(MovieMetadataMatcher.cleanedTitle("Example German DL 2160p BluRay x265"), "Example")
        let input = MediaLinkLookup.Input(title: "Example", year: 2003, itunesID: "1234")
        let request = try MediaLinkLookup.request(for: [input])
        let query = String(data: try XCTUnwrap(request.httpBody), encoding: .utf8)?.removingPercentEncoding ?? ""
        XCTAssertTrue(query.contains("P6398"))
        XCTAssertTrue(query.contains("1234"))
    }
}
