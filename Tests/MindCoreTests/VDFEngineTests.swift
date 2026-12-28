import Foundation
import XCTest
@testable import MindCore

final class VDFEngineTests: XCTestCase {
    func testReadOnlyProfilesAndArgumentBoundaries() throws {
        var options = VDFOptions()
        options.profile = .deep
        options.hashingWorkers = 2
        let db = URL(fileURLWithPath: "/tmp/vdf db")
        let output = URL(fileURLWithPath: "/tmp/vdf results.json")
        let args = try options.arguments(includes: ["/Volumes/My Movies", "/Volumes/My Movies"], excludes: ["/Volumes/Backup"], database: db, output: output)
        XCTAssertEqual(args.first, "scan-and-compare")
        XCTAssertTrue(args.contains("--combined-matching"))
        XCTAssertTrue(args.contains("--ai-matching"))
        XCTAssertTrue(args.contains("--ai-partial"))
        XCTAssertTrue(args.contains("--partial-clip-detection"))
        XCTAssertEqual(args.filter { $0 == "--include" }.count, 1)
        XCTAssertTrue(args.contains("/Volumes/My Movies"))
        XCTAssertTrue(args.contains("/Volumes/Backup"))
        XCTAssertFalse(args.contains("--action"))
        XCTAssertFalse(args.contains("--delete"))
        XCTAssertThrowsError(try options.arguments(includes: ["/"], excludes: [], database: db, output: output))
        options.profile = .near
        let near = try options.arguments(includes: ["/Volumes/Media"], excludes: [], database: db, output: output)
        XCTAssertFalse(near.contains("--combined-matching"))
        XCTAssertFalse(near.contains("--ai-matching"))
    }

    func testUpstreamJSONReportShape() throws {
        let example = """
        [{"GroupId":"b4817750-5ef1-428a-97d9-cbfb22221133","Items":[
        {"Path":"/Volumes/Movies/Test.mkv","SizeLong":1000,"Similarity":100,"Duration":"01:40:00","FrameSize":"1920x1080","Format":"h264","BitRateKbs":12000,"Flags":"None"},
        {"Path":"/Volumes/NAS/Test.mp4","SizeLong":600,"Similarity":97.5,"IsImage":false}
        ]}]
        """
        let groups = try VDFResults.parse(Data(example.utf8))
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.bytes, 1600)
        XCTAssertEqual(groups.first?.items.last?.similarity, 97.5)
        XCTAssertEqual(try VDFResults.parse(JSONEncoder().encode(groups)), groups)
        XCTAssertThrowsError(try VDFResults.parse(Data("{\"unexpected\":true}".utf8)))
    }
}
