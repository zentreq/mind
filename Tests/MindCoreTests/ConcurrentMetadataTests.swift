import Foundation
import XCTest
@testable import MindCore

final class ConcurrentMetadataTests: XCTestCase {
    func testNewlyIndexedMoviesJoinQueueAndChangedVersionsInvalidateEvidence() {
        var library = MovieLibrary()
        let first = MediaVersion(path: "/Volumes/A/Example.2016.mkv", bytes: 100)
        library.merge([first])
        let id = library.films[0].id
        library.films[0].imdbID = "tt1179933"
        library.films[0].metadataRevision = MovieMetadataMatcher.revision
        let checked = [id: MovieMetadataWork(library.films[0])]
        XCTAssertTrue(MovieMetadataQueue.pending(in: library, checked: checked).isEmpty)
        library.merge([MediaVersion(path: "/Volumes/B/Other.2020.mp4", bytes: 200)])
        XCTAssertEqual(MovieMetadataQueue.pending(in: library, checked: checked), [library.films[1].id])
        library.merge([MediaVersion(path: "/Volumes/B/Example.2016.mp4", bytes: 120)])
        XCTAssertNil(library.films[0].metadataRevision)
        XCTAssertEqual(library.films[0].imdbID, "tt1179933")
        XCTAssertFalse(checked[id]!.isCurrent(library.films[0]))
        XCTAssertEqual(MovieMetadataQueue.pending(in: library, checked: checked, priority: id), [id, library.films[1].id])
        let snapshot = MovieMetadataWork(library.films[0])
        library.merge([first])
        XCTAssertTrue(snapshot.isCurrent(library.films[0]))
        XCTAssertEqual(library.films[0].versions.count, 2)
        library.merge([MediaVersion(path: first.path, bytes: 101)])
        XCTAssertFalse(snapshot.isCurrent(library.films[0]))
    }

    func testRatingsCacheBackfillsOnlyConfirmedIDsAndKeepsNewerScores() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try "tconst\taverageRating\tnumVotes\ntt1179933\t7.2\t12345\ntt0000001\t6.1\t23\n".write(to: file, atomically: true, encoding: .utf8)
        let date = Date(timeIntervalSince1970: 100)
        let cache = try IMDbRatingIndex(tsv: file, recorded: date)
        XCTAssertEqual(cache.count, 2)
        var film = Film(title: "Example", year: 2016, versions: [])
        XCTAssertFalse(cache.apply(to: &film))
        film.imdbID = "tt1179933"
        XCTAssertTrue(cache.apply(to: &film))
        XCTAssertEqual(film.ratings[0].value, 7.2)
        XCTAssertEqual(film.ratings[0].votes, 12345)
        XCTAssertEqual(film.ratings[0].recorded, date)
        XCTAssertFalse(cache.apply(to: &film))
        let newer = try XCTUnwrap(FilmRating(source: .imdb, value: 8.0, url: "https://www.imdb.com/title/tt1179933/", recorded: date.addingTimeInterval(1)))
        film.setRating(newer)
        XCTAssertFalse(cache.apply(to: &film))
        XCTAssertEqual(film.ratings[0].value, 8)
        XCTAssertNil(cache.rating(for: "invalid"))
    }

    func testMalformedRatingDatasetRejected() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try "not a ratings dataset".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try IMDbRatingIndex(tsv: file, recorded: Date()))
    }
}
