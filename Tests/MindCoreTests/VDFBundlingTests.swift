import Foundation
import XCTest
@testable import MindCore

final class VDFBundlingTests: XCTestCase {
    func testStageEngineInPrivateWritableLocationAndRetainAIState() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("bundle", isDirectory: true)
        let state = root.appendingPathComponent("state", isDirectory: true)
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        let cli = source.appendingPathComponent("vdf-cli")
        try Data("fixture engine".utf8).write(to: cli)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        let companion = source.appendingPathComponent("companion.dat")
        try Data("fixture resource".utf8).write(to: companion)
        let staged = try VDFEngine.stageBundledEngine(from: cli, in: state)
        XCTAssertNotEqual(staged, cli)
        XCTAssertEqual(try Data(contentsOf: staged), try Data(contentsOf: cli))
        XCTAssertEqual(try Data(contentsOf: staged.deletingLastPathComponent().appendingPathComponent("companion.dat")), Data("fixture resource".utf8))
        let ai = staged.deletingLastPathComponent().appendingPathComponent("ai", isDirectory: true)
        try fm.createDirectory(at: ai, withIntermediateDirectories: true)
        let model = ai.appendingPathComponent("model")
        try Data("model cache".utf8).write(to: model)
        // Restaging restores the packaged executable if its bytes differ.
        try Data("old bytes".utf8).write(to: staged)
        XCTAssertEqual(try VDFEngine.stageBundledEngine(from: cli, in: state), staged)
        XCTAssertEqual(try Data(contentsOf: staged), Data("fixture engine".utf8))
        XCTAssertEqual(try Data(contentsOf: model), Data("model cache".utf8))
    }
}
