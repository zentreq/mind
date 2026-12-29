import Foundation
import XCTest
@testable import MindCore

final class AutomaticCurationTests: XCTestCase {
    private func film(_ title: String, _ year: Int, id: String? = "tt1234567") -> Film {
        var film = Film(title: title, year: year, versions: [])
        film.imdbID = id
        return film
    }

    private func batch(_ rows: [(String, String, String, String)]) throws -> Data {
        let bindings = rows.map { (id, q, kind, value) in
            ["imdb": ["value": id], "film": ["value": "http://www.wikidata.org/entity/" + q],
             "kind": ["value": kind], "value": ["value": value]]
        }
        return try JSONSerialization.data(withJSONObject: ["results": ["bindings": bindings]])
    }

    func testWarnerArchiveExactTitleYearAndProvenance() throws {
        let source = """
        WARNER ARCHIVE DVD COLLECTION
        DVD1234 EXAMPLE, THE [1953]
        DVD1235 OTHER MOVIE [1954]
        DVD1236 SERIAL SHOW [DISC 1 OF 3] [1955]
        DVD1237 MOVIE
        ON TWO LINES [1960]
        """
        let index = try WarnerArchiveIndex(text: source)
        XCTAssertEqual(index.count, 3)
        let tag = try XCTUnwrap(index.tag(for: film("The Example", 1953)))
        XCTAssertEqual(tag.kind, .warnerArchive)
        XCTAssertTrue(tag.isAutomatic)
        XCTAssertTrue(tag.reason.contains("DVD1234"))
        XCTAssertEqual(tag.url, WarnerArchiveIndex.source.absoluteString)
        XCTAssertNil(index.tag(for: film("The Example", 1954)))
        XCTAssertNil(index.tag(for: film("The Example", 1953, id: nil)))
        XCTAssertNil(index.tag(for: film("Serial Show", 1955)))
    }

    func testBatchOnlyAppliesPositiveEvidenceToMatchingIdentity() throws {
        let a = "tt1234567", b = "tt7654321", c = "tt9999999"
        let rows: [(String, String, String, String)] = [
            (a, "Q123", "criterionID", "1234"),
            (a, "Q123", "criterionSpine", "45"),
            (a, "Q123", "fbwScore", "besonders wertvoll"),
            (a, "Q123", "fbwID", "example"),
            (a, "Q123", "collection", "Warner Archive Collection"),
            (b, "Q456", "criterionID", "999"),
            (b, "Q789", "criterionID", "1000")
        ]
        let result = try CurationLookup.parseBatch(batch(rows), ids: [a, b, c])
        XCTAssertEqual(Set(result[a]!.map(\.kind)), [.criterion, .fbwSpecial, .warnerArchive])
        XCTAssertEqual(result[b]?.count, 0) // ambiguous
        XCTAssertEqual(result[c]?.count, 0) // no result
        var item = film("Example", 1953)
        XCTAssertEqual(AutomaticCuration.apply(imdbID: b, suggestions: result[a]!, to: &item), 0)
        XCTAssertNil(item.curationCheckpoint)
        let manual = try XCTUnwrap(CurationTag(kind: .criterion, reason: "Reviewed edition", url: "https://www.criterion.com/films/1234-example"))
        item.tags = [manual]
        XCTAssertEqual(AutomaticCuration.apply(imdbID: a, suggestions: result[a]!, to: &item), 2)
        XCTAssertEqual(item.tags.first, manual)
        XCTAssertEqual(item.curationCheckpoint?.imdbID, a)
        XCTAssertEqual(AutomaticCuration.apply(imdbID: a, suggestions: result[a]!, to: &item), 0)
        var library = MovieLibrary()
        library.films = [item, film("Next", 2000, id: b)]
        XCTAssertEqual(AutomaticCuration.pending(in: library), [b])
        let oldData = try JSONEncoder().encode(library)
        let restored = try JSONDecoder().decode(MovieLibrary.self, from: oldData)
        XCTAssertEqual(restored.films, library.films)
    }

    func testCriterionListingAndConflictingFBWAreDistinct() throws {
        let id = "tt1234567"
        let rows: [(String, String, String, String)] = [
            (id, "Q123", "criterionID", "1234"),
            (id, "Q123", "fbwScore", "wertvoll"),
            (id, "Q123", "fbwScore", "besonders wertvoll"),
            (id, "Q123", "collection", "Warner Bros.")
        ]
        let result = try CurationLookup.parseBatch(batch(rows), ids: [id])
        XCTAssertEqual(result[id]?.map(\.kind), [.criterionCatalog])
    }
}
