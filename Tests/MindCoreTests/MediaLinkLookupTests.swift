import Foundation
import XCTest
@testable import MindCore

final class MediaLinkLookupTests: XCTestCase {
    func testOldCatalogAndSavedMatches() throws {
        let old = Data(#"{"films":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(MovieLibrary.self, from: old).indexJob)
        let row = """
        {"results":{"bindings":[
          {"index":{"value":"0"},"item":{"value":"http://www.wikidata.org/entity/Q123"},"imdb":{"value":"tt0123456"},"tmdb":{"value":"123"},"rt":{"value":"m/example"},"letterboxd":{"value":"example"}},
          {"index":{"value":"1"},"item":{"value":"http://www.wikidata.org/entity/Q456"},"imdb":{"value":"tt1234567"}},
          {"index":{"value":"1"},"item":{"value":"http://www.wikidata.org/entity/Q789"},"imdb":{"value":"tt2345678"}}
        ]}}
        """
        let inputs = [MediaLinkLookup.Input(title: "Example", year: 2003),
                      MediaLinkLookup.Input(title: "Another", year: 2004),
                      MediaLinkLookup.Input(title: "Missing", year: 2005)]
        let result = try MediaLinkLookup.parse(Data(row.utf8), inputs: inputs)
        XCTAssertEqual(result.map { $0.count }, [1, 2, 0])
        XCTAssertEqual(result[0][0].links.map(\.id), ["IMDb", "TMDb", "Rotten Tomatoes", "Letterboxd", "Wikidata"])
        var film = Film(title: "Example", year: 2003, versions: [])
        film.externalMatches = result[0]
        XCTAssertNil(film.imdbID)
        let restored = try JSONDecoder().decode(Film.self, from: JSONEncoder().encode(film))
        XCTAssertEqual(restored, film)
    }
    func testRequestSendsNoLocalPathAndEscapesTitles() throws {
        let film = Film(title: "A + B \"quoted\"", year: 2003, versions: [MediaVersion(path: "/Volumes/Private/secret.mkv", bytes: 42)])
        let input = try XCTUnwrap(MediaLinkLookup.Input(film: film))
        let request = try MediaLinkLookup.request(for: [input])
        let data = try XCTUnwrap(request.httpBody)
        let body = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertEqual(request.url?.host, "query.wikidata.org")
        XCTAssertFalse(body.contains("Private"))
        XCTAssertFalse(body.contains("secret"))
        XCTAssertTrue(body.contains("%2B"))
        let decoded = body.removingPercentEncoding ?? ""
        XCTAssertTrue(decoded.contains(#"A + B \"quoted\""#))
        let confirmed = MediaLinkLookup.Input(title: "private title", year: 2003, imdbID: "tt0123456")
        let confirmedBody = String(data: try XCTUnwrap(MediaLinkLookup.request(for: [confirmed]).httpBody), encoding: .utf8) ?? ""
        XCTAssertFalse(confirmedBody.contains("private"))
        XCTAssertTrue(confirmedBody.contains("tt0123456"))
    }
    func testConflictingAndInvalidIdentifiersAreNotLinked() throws {
        let json = """
        {"results":{"bindings":[
          {"index":{"value":"0"},"item":{"value":"http://www.wikidata.org/entity/Q123"},"imdb":{"value":"tt0123456"},"tmdb":{"value":"12"},"rt":{"value":"https://other.example"},"letterboxd":{"value":"../bad"}},
          {"index":{"value":"0"},"item":{"value":"http://www.wikidata.org/entity/Q123"},"imdb":{"value":"tt0123456"},"tmdb":{"value":"13"}}
        ]}}
        """
        let results = try MediaLinkLookup.parse(Data(json.utf8), inputs: [.init(title: "Example", year: 2003)])
        XCTAssertEqual(results[0][0].links.map(\.id), ["IMDb", "Wikidata"])
    }
}
