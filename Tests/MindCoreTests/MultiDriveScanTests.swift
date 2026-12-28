import Foundation
import XCTest
@testable import MindCore

final class MultiDriveScanTests: XCTestCase {
    private func storage(_ name: String, path: String?, id: String? = nil, role: StorageRole = .archive) -> StorageItem {
        StorageItem(id: id ?? name, name: name, mount: path, physicalIDs: ["disk4"], model: "Sample",
                    transport: "USB", filesystem: "apfs", total: nil, free: nil, technology: .cmr,
                    evidence: .detected, spec: nil, smart: "Not reported", recommended: role)
    }
    func testDriveSelectionProtectsBackupAndSkipsUnmounted() {
        let items = [
            storage("Example", path: "/Volumes/Example"),
            storage("Backup", path: "/Volumes/Backup"),
            storage("Other", path: "/Volumes/Other", id: "volume:abc"),
            storage("Unmounted", path: nil),
            storage("Duplicate path", path: "/Volumes/Example"),
            storage("System", path: "/"),
            storage("Parent", path: "/Volumes")
        ]
        let sources = MovieScanSource.drives(from: items, roleOverrides: ["volume:abc": StorageRole.backup.rawValue])
        XCTAssertEqual(sources.count, 3)
        XCTAssertEqual(sources.filter { !$0.protectedBackup }.map(\.name), ["Example"])
        XCTAssertTrue(sources.first(where: { $0.name == "Backup" })?.protectedBackup == true)
        XCTAssertTrue(sources.first(where: { $0.name == "Other" })?.protectedBackup == true)
    }
    func testReadOnlyScanAndCheckpointMerge() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("DriveA", isDirectory: true)
        let second = root.appendingPathComponent("DriveB", isDirectory: true)
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        let mkv = first.appendingPathComponent("Example.2020.MKV")
        let mp4 = second.appendingPathComponent("Example (2020).mp4")
        let hidden = first.appendingPathComponent(".hidden.mp4")
        let doc = first.appendingPathComponent("document.txt")
        for file in [mkv, mp4, hidden, doc] { try Data([1, 2, 3]).write(to: file) }
        try FileManager.default.createSymbolicLink(at: first.appendingPathComponent("linked.mp4"), withDestinationURL: mp4)
        var last: MovieScanProgress?
        let a = try MovieScanner.scan(folder: first) { last = $0 }
        let b = try MovieScanner.scan(folder: second)
        XCTAssertEqual(a.files.count, 1)
        XCTAssertEqual(a.files.first?.path, mkv.standardizedFileURL.path)
        XCTAssertEqual(b.files.count, 1)
        XCTAssertEqual(last?.videos, 1)
        XCTAssertFalse(a.cancelled)
        var library = MovieLibrary()
        library.merge(a.files)
        library.merge(b.files)
        library.merge(a.files)
        XCTAssertEqual(library.films.count, 1)
        XCTAssertEqual(library.films.first?.versions.count, 2)
        XCTAssertEqual(try Data(contentsOf: mkv), Data([1, 2, 3]))
        XCTAssertEqual(MovieScanSource.unique([MovieScanSource(folder: first), MovieScanSource(folder: first)]).count, 1)
    }
    func testStopBeforeScan() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data([1]).write(to: root.appendingPathComponent("example.mp4"))
        let control = MovieScanControl()
        control.cancel()
        let result = try MovieScanner.scan(folder: root, control: control)
        XCTAssertTrue(result.cancelled)
        XCTAssertTrue(result.files.isEmpty)
        XCTAssertThrowsError(try MovieScanner.scan(folder: URL(fileURLWithPath: "/")))
        XCTAssertThrowsError(try MovieScanner.scan(folder: URL(fileURLWithPath: "/Volumes")))
    }
}
