import Foundation
import XCTest
@testable import MindCore

final class ScanResetTests: XCTestCase {
    private func testDirectory() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func testResetMovieIndexBacksUpCatalogAndLeavesMediaUntouched() throws {
        let folder = try testDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let media = folder.appendingPathComponent("film.mkv")
        let index = folder.appendingPathComponent("movies.json")
        try Data("test media".utf8).write(to: media)
        var catalog = MovieLibrary()
        catalog.merge([MediaVersion(path: media.path, bytes: 10)])
        try catalog.save(to: index)
        let backup = try XCTUnwrap(try MovieLibrary.resetIndex(makeBackup: true, at: index))
        XCTAssertEqual(try MovieLibrary.load(from: backup), catalog)
        XCTAssertTrue(try MovieLibrary.load(from: index).films.isEmpty)
        XCTAssertEqual(try Data(contentsOf: media), Data("test media".utf8))
        try catalog.save(to: index)
        XCTAssertNil(try MovieLibrary.resetIndex(makeBackup: false, at: index))
        XCTAssertTrue(try MovieLibrary.load(from: index).films.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: media.path))
    }

    func testVDFResetOnlyTouchesMINDReportAndCache() throws {
        let folder = try testDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let report = folder.appendingPathComponent("results.json")
        let cache = folder.appendingPathComponent("engine-db", isDirectory: true)
        let unrelated = folder.appendingPathComponent("original.mp4")
        let desktop = folder.appendingPathComponent("desktop-db")
        try Data("[]".utf8).write(to: report)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data("fingerprints".utf8).write(to: cache.appendingPathComponent("db"))
        try Data("original".utf8).write(to: unrelated)
        try Data("other database".utf8).write(to: desktop)
        try VDFResults.reset(includeCache: false, in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: report.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: cache.path))
        try Data("[]".utf8).write(to: report)
        try VDFResults.reset(includeCache: true, in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: report.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: desktop.path))
    }
}
