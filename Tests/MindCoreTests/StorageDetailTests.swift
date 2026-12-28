import XCTest
@testable import MindCore

final class StorageDetailTests: XCTestCase {
    private func item(_ model: String, transport: String = "USB", rate: Double? = nil, fallback: Technology = .hdd) -> StorageItem {
        let spec = HardwareCatalog.lookup(model)
        return StorageItem(id: "sample", name: "Example", mount: "/sample",
                           physicalIDs: ["disk4"], model: model, transport: transport,
                           filesystem: "exfat", total: 1_000_000, free: 500_000,
                           technology: spec?.technology ?? fallback, evidence: spec?.evidence ?? .detected,
                           spec: spec, smart: "Not Supported", recommended: .review, reportedLinkGbps: rate)
    }
    func testExactHardwareRatings() {
        let seagate = HardwareCatalog.lookup("TerraMaster ST10000NM0046 Media")
        XCTAssertEqual(seagate?.technology, .cmr)
        XCTAssertEqual(seagate?.sharedMaxMBps, 249)
        XCTAssertNil(seagate?.writeMBps)
        XCTAssertEqual(HardwareCatalog.lookup("WDC WD80EFZZ-68BTXN0")?.sharedMaxMBps, 185)
        XCTAssertEqual(HardwareCatalog.lookup("WDC WD80EFZZ-68BTXN0")?.technology, .cmr)
        XCTAssertEqual(HardwareCatalog.lookup("WD_BLACK SN750 2TB")?.writeMBps, 2900)
        XCTAssertEqual(HardwareCatalog.lookup("Samsung PSSD T7")?.readMBps, 1050)
        XCTAssertEqual(HardwareCatalog.lookup("Kingston XS1000")?.writeMBps, 1000)
        XCTAssertNil(HardwareCatalog.lookup("Samsung Portable SSD T5 EVO"))
        XCTAssertNil(HardwareCatalog.lookup("ST10000NM00460"))
    }

    func testEstimatesAreCappedAndUnknownRemainsUnknown() {
        let drive = item("WD_BLACK SN770 2TB", transport: "PCI-Express")
        XCTAssertLessThanOrEqual(ThroughputEstimate.forItem(drive).read!.upperBound, 2800)
        let slowLink = item("Samsung PSSD T7", rate: 5)
        XCTAssertLessThanOrEqual(ThroughputEstimate.forItem(slowLink).read!.upperBound, 468)
        XCTAssertLessThanOrEqual(ThroughputEstimate.forItem(slowLink).write!.upperBound, 468)
        let unknown = item("Unidentified HDD")
        XCTAssertNil(ThroughputEstimate.forItem(unknown).read)
        XCTAssertNil(ThroughputEstimate.forItem(unknown).write)
        XCTAssertEqual(unknown.macOSSmartDescription, "Not exposed by macOS")
    }

    func testUSBPathRate() {
        let fixture: [String: Any] = ["SPUSBDataType": [
            ["speed": "up_to_10_gb_per_sec", "_items": [
                ["speed": "Up to 5 Gb/s", "Media": [
                    ["bsd_name": "disk4", "_name": "Example"]
                ]],
                ["speed": "up_to_480_mb_per_sec", "Media": [
                    ["bsd_name": "disk5", "_name": "Example 2"]
                ]]
            ]]
        ]]
        XCTAssertEqual(Inventory.usbLinkRates(fixture), ["disk4": 5, "disk5": 0.48])
        XCTAssertNil(Inventory.parseUSBRate("5 GB capacity"))
    }

    func testSMARTFailureIsNotDiscarded() throws {
        let json = """
        {"smart_status":{"passed":false},"temperature":{"current":34},
        "power_on_time":{"hours":12571},"ata_smart_attributes":{"table":[
        {"id":5,"name":"Reallocated_Sector_Ct","value":10,"thresh":36,"raw":{"value":15,"string":"15"}}]}}
        """
        let report = try SMARTProbe.parse(Data(json.utf8), exitStatus: 8)
        XCTAssertEqual(report.passed, false)
        XCTAssertEqual(report.hours, 12571)
        XCTAssertEqual(report.attributes.first?.raw, "15")
        XCTAssertTrue(report.statusText.contains("failure"))
        let unknown = try SMARTProbe.parse(Data("{}".utf8), exitStatus: 2)
        XCTAssertNil(unknown.passed)
        XCTAssertEqual(unknown.statusText, "Health not reported")
    }

    func testNASRawCapacityIsNotUsableCapacity() {
        var nas = NASProfile()
        nas.name = "Example NAS"; nas.pool = "Example pool"; nas.driveModel = "WD80EFZZ"
        nas.driveCount = 4; nas.driveSizeTB = 8; nas.shareMounts = ["/sample"]
        XCTAssertTrue(nas.valid)
        XCTAssertEqual(nas.rawTB, 32)
        XCTAssertEqual(nas.spec?.technology, .cmr)
        XCTAssertNil(nas.networkRawMBps)
        XCTAssertTrue(nas.matches(item("Unknown", transport: "Network")))
        XCTAssertFalse(nas.matches(item("WD80EFZZ")))
        nas.linkGbps = 2.5
        XCTAssertEqual(nas.networkRawMBps, 312.5)
    }
}
