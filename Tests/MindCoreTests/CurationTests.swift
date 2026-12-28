import XCTest
@testable import MindCore

final class CurationTests: XCTestCase {
    let criterionPage = "https://www.criterion.com/films/1234-example"
    func testSourceEvidence() {
        for kind in CurationKind.allCases where kind.officialDomain != nil {
            XCTAssertNotNil(kind.officialSource)
            XCTAssertNil(CurationTag(kind: kind, reason: "Example", url: nil))
            XCTAssertNil(CurationTag(kind: kind, reason: "Example", url: "https://example.org/evidence"))
        }
        XCTAssertNil(CurationTag(kind: .criterion, reason: "Example", url: "https://www.criterion.com/shop/browse/list"))
        XCTAssertNil(CurationTag(kind: .criterion, reason: "Example", url: "https://www.criterion.com.evil.example/films/1234"))
        XCTAssertNotNil(CurationTag(kind: .criterion, reason: "Reviewed release", url: criterionPage))
        XCTAssertNotNil(CurationTag(kind: .academyNomination, reason: "Example category and year", url: "https://awardsdatabase.oscars.org/Search/Nominations"))
    }

    private func fixture(_ rows: [(String, String?, String?)]) throws -> Data {
        let bindings = rows.map { row -> [String: [String: String]] in
            var value = ["film": ["value": "http://www.wikidata.org/entity/" + row.0]]
            if let kind = row.1 { value["kind"] = ["value": kind] }
            if let result = row.2 { value["value"] = ["value": result] }
            return value
        }
        return try JSONSerialization.data(withJSONObject: ["results": ["bindings": bindings]])
    }

    func testLookupSeparatesSpineListingAwardsAndNominations() throws {
        let rows: [(String, String?, String?)] = [
            ("Q1234", "criterionID", "1234"),
            ("Q1234", "criterionSpine", "34"),
            ("Q1234", "award", "http://www.wikidata.org/entity/Q179808"),
            ("Q1234", "nomination", "http://www.wikidata.org/entity/Q102427"),
            ("Q1234", "registry", "National Film Registry")
        ]
        let actual = try CurationLookup.parse(fixture(rows))
        XCTAssertEqual(Set(actual.map(\.kind)), Set([.criterion, .cannesPalme, .academyNomination, .registry]))
        let criterion = try XCTUnwrap(actual.first(where: { $0.kind == .criterion }))
        XCTAssertTrue(criterion.detail.contains("34"))
        XCTAssertEqual(criterion.officialURL.absoluteString, "https://www.criterion.com/films/1234")
        let listing = try CurationLookup.parse(fixture([("Q1234", "criterionID", "1234")]))
        XCTAssertTrue(try XCTUnwrap(listing.first).detail.contains("has not been established"))
        XCTAssertThrowsError(try CurationLookup.parse(fixture([("Q1234", nil, nil), ("Q5678", nil, nil)])))
        XCTAssertTrue(try CurationLookup.parse(fixture([("Q1234", nil, nil)])).isEmpty)
    }

    func testRequestSendsOnlyConfirmedID() throws {
        let request = try CurationLookup.request(for: "tt1234567")
        XCTAssertEqual(request.url?.host, "query.wikidata.org")
        XCTAssertTrue(request.url?.absoluteString.contains("tt1234567") == true)
        XCTAssertThrowsError(try CurationLookup.request(for: "tt1234567\" }"))
        XCTAssertThrowsError(try CurationLookup.request(for: "tt1234567\n"))
    }

    func testReviewedImportRequiresUniqueIdentityAndRetainsExistingEvidence() throws {
        var film = Film(title: "Example", year: 2000, versions: [])
        film.imdbID = "tt1234567"
        let unidentified = Film(title: "Example", year: 2000, versions: [])
        let tsv = "imdb_id\tkind\treason\tevidence_url\n" +
            "tt1234567\tCriterion Collection\tReviewed release\t" + criterionPage + "\n" +
            "tt9999999\tCriterion Collection\tReviewed release\t" + criterionPage + "\n"
        let result = try CurationImport.parse([film, unidentified], text: tsv)
        XCTAssertEqual(result.added, 1)
        XCTAssertEqual(result.notMatched, 1)
        XCTAssertTrue(result.films[1].tags.isEmpty)
        let repeatImport = try CurationImport.parse(result.films, text: tsv)
        XCTAssertEqual(repeatImport.alreadyPresent, 1)
        XCTAssertEqual(repeatImport.films, result.films)
        let ambiguous = try CurationImport.parse([film, film], text: tsv)
        XCTAssertEqual(ambiguous.added, 0)
        XCTAssertEqual(ambiguous.notMatched, 2)
        XCTAssertThrowsError(try CurationImport.parse([film], text: tsv + "invalid"))
    }
}
