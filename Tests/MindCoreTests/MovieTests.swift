import XCTest
@testable import MindCore

final class MovieTests: XCTestCase {
    func testTitleParsingAndProvisionalGrouping() {
        var library = MovieLibrary()
        library.merge([
            MediaVersion(path: "/sample/Movie.Name.2020.2160p.mkv", bytes: 42),
            MediaVersion(path: "/other/Movie Name (2020).mp4", bytes: 12),
            MediaVersion(path: "/other/Movie Name (2010).mp4", bytes: 15),
            MediaVersion(path: "/one/no year.mp4", bytes: 12),
            MediaVersion(path: "/two/no year.mp4", bytes: 12)
        ])
        XCTAssertEqual(library.films.count, 4)
        XCTAssertEqual(library.films.first?.versions.count, 2)
        XCTAssertEqual(MovieIdentity.parse("/sample/1917.2019.mkv").year, 2019)
        library.merge([MediaVersion(path: "/sample/Movie.Name.2020.2160p.mkv", bytes: 40)])
        XCTAssertEqual(library.films.first?.versions.count, 2)
        XCTAssertEqual(library.films.first?.versions.first?.bytes, 40)
    }

    func testRatingsAndOfficialEvidence() {
        XCTAssertNil(FilmRating(source: .letterboxd, value: 8, url: "https://letterboxd.com/film/example/"))
        XCTAssertNil(FilmRating(source: .rtCritics, value: 90, url: "https://rottentomatoes.com.evil.example/"))
        XCTAssertNotNil(FilmRating(source: .rtCritics, value: 90, url: "https://www.rottentomatoes.com/m/example"))
        XCTAssertNil(CurationTag(kind: .fbw, reason: "I like it", url: nil))
        XCTAssertNil(CurationTag(kind: .fbw, reason: "award", url: "https://example.com/award"))
        XCTAssertNotNil(CurationTag(kind: .cinematography, reason: "Distinct lighting", url: nil))
    }

    func testLocalDatasetRequiresIdentityConfirmation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let basics = root.appendingPathComponent("title.basics.tsv")
        let scores = root.appendingPathComponent("title.ratings.tsv")
        try "tconst\ttitleType\tprimaryTitle\toriginalTitle\tisAdult\tstartYear\ntt1234567\tmovie\tExample\tExample\t0\t2020\ntt7654321\tmovie\tExample\tExample\t0\t2020\n".write(to: basics, atomically: true, encoding: .utf8)
        try "tconst\taverageRating\tnumVotes\ntt1234567\t7.5\t123\ntt7654321\t6.2\t9\n".write(to: scores, atomically: true, encoding: .utf8)
        let result = try IMDbImport.enrich([Film(title: "Example", year: 2020, versions: [])], basics: basics, ratings: scores)
        XCTAssertEqual(result.first?.candidates.count, 2)
        XCTAssertTrue(result[0].ratings.isEmpty)
        var film = result[0]
        film.accept(film.candidates[0])
        XCTAssertEqual(film.ratings.first?.value, 7.5)
        var library = MovieLibrary(); library.films = [film]
        let local = root.appendingPathComponent("movies.json")
        try library.save(to: local)
        XCTAssertEqual(try MovieLibrary.load(from: local), library)
    }
}
