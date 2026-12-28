import Foundation
import XCTest
@testable import MindCore

final class MovieIndexResumeTests: XCTestCase {
    func testPauseSaveReloadAndResumeWithinSource() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source", isDirectory: true)
        let sub = source.appendingPathComponent("a-folder", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let a = sub.appendingPathComponent("First.2000.mp4")
        let b = source.appendingPathComponent("z-Second.2001.mkv")
        try Data([1]).write(to: a); try Data([2]).write(to: b)
        let selected = MovieScanSource(folder: source)
        let walker = MovieIndexWalker(source: selected)
        let first = try await walker.nextBatch(control: MovieScanControl(), maxEntries: 2, maxSeconds: 100)
        XCTAssertEqual(first.files.map { URL(fileURLWithPath: $0.path).lastPathComponent }, [a.lastPathComponent])
        XCTAssertFalse(first.cursor.isComplete)
        XCTAssertEqual(first.cursor.visited, 2)
        var library = MovieLibrary()
        library.indexJob = MovieIndexJob(sources: [selected])
        library.indexJob?.sources[0].cursor = first.cursor
        library.merge(first.files)
        let catalog = root.appendingPathComponent("movies.json")
        try library.save(to: catalog)
        var restored = try MovieLibrary.load(from: catalog)
        XCTAssertEqual(restored, library)
        let resumed = MovieIndexWalker(source: selected, cursor: restored.indexJob?.sources[0].cursor)
        let remaining = try await resumed.nextBatch(control: MovieScanControl(), maxEntries: 100, maxSeconds: 100)
        XCTAssertEqual(remaining.files.map { URL(fileURLWithPath: $0.path).lastPathComponent }, [b.lastPathComponent])
        XCTAssertTrue(remaining.cursor.isComplete)
        XCTAssertEqual(remaining.cursor.videos, 2)
        restored.indexJob?.sources[0].cursor = remaining.cursor
        restored.merge(remaining.files)
        XCTAssertTrue(restored.indexJob?.complete == true)
        XCTAssertEqual(restored.films.count, 2)
    }

    func testPauseBeforeAnyEntryAndCompletedSource() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data([1]).write(to: root.appendingPathComponent("a.mp4"))
        let source = MovieScanSource(folder: root)
        let stopped = MovieScanControl(); stopped.cancel()
        let walker = MovieIndexWalker(source: source)
        let paused = try await walker.nextBatch(control: stopped)
        XCTAssertEqual(paused.cursor.visited, 0)
        XCTAssertFalse(paused.cursor.isComplete)
        let complete = try await walker.nextBatch(control: MovieScanControl())
        XCTAssertEqual(complete.files.count, 1)
        XCTAssertTrue(complete.cursor.isComplete)
        let replay = MovieIndexWalker(source: source, cursor: complete.cursor)
        let result = try await replay.nextBatch(control: MovieScanControl())
        XCTAssertTrue(result.files.isEmpty)
        XCTAssertEqual(result.cursor, complete.cursor)
    }
}
