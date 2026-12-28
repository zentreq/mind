import Foundation

/// User-confirmed topology; not a discovered NAS configuration. Kept only in local preferences.
public struct NASProfile: Codable, Equatable {
    public var name: String = ""
    public var pool: String = ""
    public var driveModel: String = ""
    public var driveCount: Int = 0
    public var driveSizeTB: Double = 0
    public var raid: String = ""
    public var linkGbps: Double = 0
    public var shareMounts: [String] = []

    public init() {}
    public var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !pool.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (1...128).contains(driveCount) && driveSizeTB.isFinite && driveSizeTB > 0 && driveSizeTB <= 1000 &&
        linkGbps.isFinite && linkGbps >= 0 && linkGbps <= 100 && !shareMounts.isEmpty
    }
    public var rawTB: Double { Double(driveCount) * driveSizeTB }
    public var spec: HardwareSpec? { HardwareCatalog.lookup(driveModel) }
    public var networkRawMBps: Double? { linkGbps > 0 ? linkGbps * 125 : nil }
    public func matches(_ item: StorageItem) -> Bool {
        item.transport == "Network" && item.mount.map { shareMounts.contains($0) } == true
    }
}
