import Foundation

/// Transparent planning ranges, never a benchmark or manufacturer guarantee.
public struct ThroughputEstimate: Equatable {
    public let read: ClosedRange<Int>?
    public let write: ClosedRange<Int>?
    public let basis: String

    public static func forItem(_ item: StorageItem) -> ThroughputEstimate {
        let transport = item.transport.lowercased()
        let spec = item.spec
        let isUSB = transport.contains("usb")
        let isExternalPCIe = transport.contains("pci") || transport.contains("thunderbolt")
            || transport.contains("usb4")
        let isSATA = transport.contains("sata") || transport.contains("serial ata")
        if transport == "network" {
            return .init(read: nil, write: nil, basis: "Unknown NAS/network bottleneck; measure later. Share capacities may be shared.")
        }

        // Raw link rate is not payload. 75% of the reported raw link is a conservative planning cap.
        // When it is missing, use explicit common connection assumptions, not a purported measured link.
        let cap: Int
        let linkNote: String
        if let gbps = item.reportedLinkGbps, gbps.isFinite, gbps > 0, gbps <= 80 {
            cap = max(1, Int(gbps * 125 * 0.75))
            linkNote = "Reported USB link ceiling \(gbps.formatted(.number)) Gb/s; planning cap allows protocol overhead."
        } else if isUSB {
            cap = spec?.technology == .ssd || spec?.technology == .nvme ? 900 : 350
            linkNote = "USB link speed not reported; assumes USB 3.x (10 Gb/s for the SSD estimate). Slower ports can reduce this substantially."
        } else if isExternalPCIe {
            cap = 2800
            linkNote = "Assumes a 40 Gb/s Thunderbolt 3/4 external PCIe path, not native PCIe bandwidth. Actual enclosure/link is unverified."
        } else if isSATA {
            cap = 500
            linkNote = "Assumes SATA 6 Gb/s; actual link is unverified."
        } else {
            return .init(read: nil, write: nil, basis: "Transport speed not known; no reliable planning range.")
        }

        func range(_ low: Int, _ high: Int) -> ClosedRange<Int> {
            let upper = max(1, min(high, cap))
            return min(upper, max(1, min(low, Int(Double(upper) * 0.8))))...upper
        }
        let maxR = spec?.readMBps ?? spec?.sharedMaxMBps
        let maxW = spec?.writeMBps ?? spec?.sharedMaxMBps
        switch item.technology {
        case .nvme, .ssd:
            guard let maxR else { return .init(read: nil, write: nil, basis: "No matched sequential rating. " + linkNote) }
            let r = range(Int(Double(maxR) * 0.75), Int(Double(maxR) * 0.95))
            let w = maxW.map { range(Int(Double($0) * 0.65), Int(Double($0) * 0.9)) }
            return .init(read: r, write: w, basis: "Heuristic for one large sequential file; not a benchmark. Cache, heat and fullness can lower writes. " + linkNote)
        case .cmr:
            let peak = maxR ?? 180
            let writePeak = maxW ?? max(80, Int(Double(peak) * 0.9))
            return .init(read: range(Int(Double(peak) * 0.5), Int(Double(peak) * 0.95)),
                         write: range(Int(Double(writePeak) * 0.45), Int(Double(writePeak) * 0.9)),
                         basis: "Estimated large-file CMR transfer, varies across platter zones and workload. Separate write peaks may not be published. " + linkNote)
        case .smr:
            return .init(read: range(60, min(maxR ?? 135, 135)), write: range(10, min(maxW ?? 100, 100)),
                         basis: "Broad SMR planning estimate, not model-specific measurement. Prolonged overwrites and nearly full drives may fall below 10 MB/s. " + linkNote)
        case .hdd, .unknown:
            return .init(read: nil, write: nil, basis: "Insufficient model or recording-technology evidence; no invented speed estimate. " + linkNote)
        }
    }
}
