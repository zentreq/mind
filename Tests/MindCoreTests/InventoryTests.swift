import XCTest
@testable import MindCore

final class InventoryTests: XCTestCase {
    func testExactModelAndSuffix() {
        XCTAssertEqual(HardwareCatalog.lookup("WDC WD8002FZBX-00ABC")?.technology, .cmr)
        XCTAssertEqual(HardwareCatalog.lookup("WDC WD50NDZW-00ABC")?.evidence, .community)
        XCTAssertNil(HardwareCatalog.lookup("WD8002FZBXX"))
        XCTAssertNil(HardwareCatalog.lookup("WD Elements 5TB"))
        XCTAssertEqual(HardwareCatalog.lookup("WD_BLACK SN770 2TB")?.readMBps, 5150)
        XCTAssertNil(HardwareCatalog.lookup("WD_BLACK SN770 1TB"))
    }
    func testRoleDecisions() {
        XCTAssertEqual(HardwareCatalog.recommend(technology: .nvme, transport: "Thunderbolt"), .workspace)
        XCTAssertEqual(HardwareCatalog.recommend(technology: .nvme, transport: "USB"), .fast)
        XCTAssertEqual(HardwareCatalog.recommend(technology: .hdd, transport: "USB"), .review)
        XCTAssertEqual(HardwareCatalog.recommend(technology: .smr, transport: "USB"), .cold)
        XCTAssertEqual(HardwareCatalog.recommend(technology: .unknown, transport: "Network", network: true), .playback)
    }
    func testAPFSResolvesPhysicalStore() {
        let sample: [String: Any] = ["Containers": [
            ["ContainerReference": "disk10", "PhysicalStores": [["DeviceIdentifier": "disk4s2"]],
             "Volumes": [["DeviceIdentifier": "disk10s1"]]]
        ]]
        XCTAssertEqual(Inventory.apfsStores(sample)["disk10s1"], ["disk4s2"])
        XCTAssertEqual(Inventory.wholeDisk("disk4s2"), "disk4")
    }
    func testProfilerMediaName() {
        let sample: [String: Any] = ["SPUSBDataType": [["_name": "USB bridge", "Media": [
            ["_name": "WDC WD8002FZBX", "bsd_name": "disk4", "Volumes": [
                ["_name": "User volume", "bsd_name": "disk4s1"]]]]]]]
        XCTAssertEqual(Inventory.mediaNames(sample), ["disk4": "WDC WD8002FZBX"])
    }
}
