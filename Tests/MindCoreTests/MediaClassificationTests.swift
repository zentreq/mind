import Foundation
import XCTest
@testable import MindCore

final class MediaClassificationTests: XCTestCase {
    func testUnknownAndHintClassification() {
        var catalog = MovieLibrary()
        catalog.merge([
            MediaVersion(path: "/Volumes/A/17625 720p.mp4", bytes: 100),
            MediaVersion(path: "/Volumes/B/Film.Name.2020.mkv", bytes: 2_000_000_000),
            MediaVersion(path: "/Volumes/C/Film.Name.2020.mp4", bytes: 1_000_000_000),
            MediaVersion(path: "/Volumes/B/Film.Name.2020.trailer.mp4", bytes: 100),
            MediaVersion(path: "/Volumes/C/Series.2020.S01E01.mkv", bytes: 200),
            MediaVersion(path: "/Volumes/C/Series.2020.S01E02.mkv", bytes: 200)
        ])
        XCTAssertEqual(catalog.films.count, 5)
        XCTAssertEqual(catalog.films.map(\.kind), [.unknown, .movie, .clip, .tvSeries, .tvSeries])
        XCTAssertEqual(catalog.films[1].formatsLabel, "MKV + MP4")
        XCTAssertEqual(catalog.films[1].volumesLabel, "Multiple volumes")
        XCTAssertEqual(CatalogGrouping.size.key(for: catalog.films[1]), "1–5 GB")
        catalog.films[0].kindOverride = .clip
        XCTAssertEqual(catalog.films[0].kind, .clip)
    }

    func testStoredCatalogCompatibleAndOverridePreserved() throws {
        var film = Film(title: "17625 720p", year: nil, versions: [])
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(film)) as? [String: Any])
        old.removeValue(forKey: "kindOverride")
        let decoded = try JSONDecoder().decode(Film.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(decoded.kind, .unknown)
        film.kindOverride = .tvSeries
        XCTAssertEqual(try JSONDecoder().decode(Film.self, from: JSONEncoder().encode(film)).kind, .tvSeries)
    }
}
