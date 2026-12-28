import Foundation

public enum Technology: String, Codable, CaseIterable {
    case nvme = "NVMe SSD", ssd = "SSD", cmr = "CMR", smr = "SMR", hdd = "HDD · CMR/SMR unknown", unknown = "Unknown"
}
public enum Evidence: String, Codable {
    case manufacturer = "Manufacturer", community = "Community · unconfirmed", detected = "Detected locally", unknown = "Unknown"
}
public enum StorageRole: String, Codable, CaseIterable, Identifiable {
    case workspace = "High-speed workspace", fast = "Fast general storage", playback = "Playback library", archive = "Master archive", cold = "Cold storage", backup = "Protected backup", review = "Needs review"
    public var id: String { rawValue }
    public var reserve: Double {
        switch self {
        case .workspace: return 0.35
        case .fast: return 0.20
        case .archive: return 0.10
        case .cold: return 0.15
        case .playback: return 0.10
        case .backup, .review: return 0
        }
    }
}

public struct HardwareSpec: Codable, Equatable {
    public let model: String
    public let aliases: [String]
    public let technology: Technology
    public let evidence: Evidence
    public let source: String
    public let readMBps: Int?
    public let writeMBps: Int?
    public let rpm: Int?
    public let note: String
    // A vendor's undifferentiated transfer rating is not two measured speeds.
    public var sharedMaxMBps: Int? = nil
}

public enum HardwareCatalog {
    public static let version = "2026-12-28.3"
    public static let entries: [HardwareSpec] = [
        .init(model: "WD Red Plus WD80EFZZ", aliases: ["WD80EFZZ"],
              technology: .cmr, evidence: .manufacturer,
              source: "https://www.westerndigital.com/de-de/products/internal-drives/wd-red-plus-sata-3-5-hdd?sku=WD80EFZZ",
              readMBps: nil, writeMBps: nil, rpm: 5640, note: "8 TB NAS HDD, CMR. WD specifies up to 185 MB/s transfer per disk, not NAS share speed.", sharedMaxMBps: 185),
        .init(model: "Seagate ST10000NM0046", aliases: ["ST10000NM0046"],
              technology: .cmr, evidence: .manufacturer,
              source: "https://www.seagate.com/support/internal-hard-drives/enterprise-hard-drives/3-5-hdd-10tb/",
              readMBps: nil, writeMBps: nil, rpm: 7200,
              note: "10 TB Enterprise Capacity v6 SATA, helium, 7200 RPM. Seagate confirms CMR for this generation and lists 249 MB/s maximum sustained outer-diameter transfer. Separate read/write ratings are not stated.",
              sharedMaxMBps: 249),
        .init(model: "WD_BLACK SN750 2TB", aliases: ["WD_BLACK SN750 2TB", "WDS200T3X0C", "WDBRPG0020BNC"],
              technology: .nvme, evidence: .manufacturer,
              source: "https://documents.sandisk.com/content/dam/asset-library/en_us/assets/public/western-digital/product/internal-drives/wd-black-ssd/data-sheet-wd-black-sn-750-nvme-ssd-idk.pdf",
              readMBps: 3400, writeMBps: 2900, rpm: nil, note: "Internal PCIe sequential ratings, not measured Thunderbolt speeds."),
        .init(model: "Samsung Portable SSD T5", aliases: ["Samsung Portable SSD T5", "Samsung PSSD T5", "MU-PA1T0B"],
              technology: .ssd, evidence: .manufacturer,
              source: "https://www.samsung.com/ch/memory-storage/portable-ssd/portable-ssd-t5-1tb-black-mu-pa1t0b-eu/",
              readMBps: nil, writeMBps: nil, rpm: nil, note: "Original T5, not T5 EVO. Samsung specifies up to 540 MB/s transfer, with a USB 10 Gb/s connection.", sharedMaxMBps: 540),
        .init(model: "Samsung Portable SSD T7", aliases: ["Samsung Portable SSD T7", "Samsung PSSD T7", "MU-PC4T0T"],
              technology: .ssd, evidence: .manufacturer,
              source: "https://www.samsung.com/uk/memory-storage/portable-ssd/portable-ssd-t7-4tb-black-mu-pc4t0t-ww/",
              readMBps: 1050, writeMBps: 1000, rpm: nil, note: "USB 3.2 Gen 2 sequential peak ratings; host and UASP support matter."),
        .init(model: "Kingston XS1000", aliases: ["Kingston XS1000", "SXS1000", "SXS1000R"],
              technology: .ssd, evidence: .manufacturer,
              source: "https://www.kingston.com/datasheets/SXS1000_de.pdf",
              readMBps: 1050, writeMBps: 1000, rpm: nil, note: "Manufacturer sequential peak ratings for 1 TB and 2 TB; USB 10 Gb/s."),
        .init(model: "WD_BLACK SN770 2TB", aliases: ["WD_BLACK SN770 2TB", "WDS200T3X0E"],
              technology: .nvme, evidence: .manufacturer,
              source: "https://documents.sandisk.com/content/dam/asset-library/en_us/assets/public/western-digital/product/internal-drives/wd-black-ssd/product-brief-wd-black-sn770-nvme-ssd.pdf",
              readMBps: 5150, writeMBps: 4850, rpm: nil, note: "Internal PCIe ratings, not measured Thunderbolt speeds."),
        .init(model: "WD8002FZBX", aliases: ["WD8002FZBX"], technology: .cmr, evidence: .manufacturer,
              source: "https://documents.westerndigital.com/content/dam/doc-library/en_us/assets/public/western-digital/product/internal-drives/wd-black-hdd/product-brief-western-digital-wd-black-pc-hdd.pdf",
              readMBps: 267, writeMBps: nil, rpm: 7200, note: "WD datasheet identifies CMR, 7200 RPM and a maximum internal read transfer rate of 267 MB/s; separate write rating not stated."),
        .init(model: "WD50NDZW", aliases: ["WD50NDZW"], technology: .smr, evidence: .community,
              source: "https://community.wd.com/t/5tb-portable-2-5-comparison-specs/281051/4",
              readMBps: nil, writeMBps: nil, rpm: nil, note: "Community model-family report; confirm individual drive before relying on SMR."),
        .init(model: "Toshiba MQ04ABF100", aliases: ["MQ04ABF100"], technology: .smr, evidence: .manufacturer,
              source: "https://toshiba.semicon-storage.com/content/dam/toshiba-ss-v3/master/en/storage/product/internal-specialty/cHDD-MQ04AB_product-overview_r2s.pdf",
              readMBps: nil, writeMBps: nil, rpm: 5400, note: "Manufacturer confirms drive-managed SMR and 5400 RPM for this SKU."),
        .init(model: "WD40EFAX", aliases: ["WD40EFAX"], technology: .smr, evidence: .community,
              source: "https://www.truenas.com/community/resources/list-of-known-smr-drives.141/",
              readMBps: nil, writeMBps: nil, rpm: nil, note: "Listed as device-managed SMR; validate exact SKU."),
        .init(model: "WD40EFRX", aliases: ["WD40EFRX"], technology: .cmr, evidence: .community,
              source: "https://nascompares.com/answer/list-of-wd-cmr-and-smr-hard-drives-hdd/",
              readMBps: nil, writeMBps: nil, rpm: nil, note: "Model-specific secondary source.")
    ]
    public static func lookup(_ hardwareModel: String) -> HardwareSpec? {
        // Match complete model tokens; accept a firmware/model suffix separated by a hyphen.
        // Never use volume labels or capacity alone to infer SMR.
        let normalized = hardwareModel.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for entry in entries {
            if entry.model == "Samsung Portable SSD T5" && normalized.contains("EVO") { continue }
            if entry.model == "Samsung Portable SSD T7" && ["SHIELD", "TOUCH", "RESURRECTED"].contains(where: { normalized.contains($0) }) { continue }
            for alias in entry.aliases {
                let pattern = "(?<![A-Z0-9])" + NSRegularExpression.escapedPattern(for: alias.uppercased()) + "(?![A-Z0-9])"
                if normalized.range(of: pattern, options: .regularExpression) != nil { return entry }
            }
        }
        return nil
    }
    public static func recommend(technology: Technology, transport: String, network: Bool = false) -> StorageRole {
        if network { return .playback }
        switch technology {
        case .nvme:
            let t = transport.lowercased()
            return t.contains("thunderbolt") || t.contains("pci") || t.contains("usb4") ? .workspace : .fast
        case .ssd: return .fast
        case .cmr: return .archive
        // Cold storage is a conservative suggestion, not a confirmation or a deletion rule.
        case .smr: return .cold
        case .hdd, .unknown: return .review
        }
    }
}

public struct StorageItem: Identifiable, Codable, Equatable {
    public let id: String
    public let name: String
    public let mount: String?
    public let physicalIDs: [String]
    public let model: String
    public let transport: String
    public let filesystem: String
    public let total: Int64?
    public let free: Int64?
    public let technology: Technology
    public let evidence: Evidence
    public let spec: HardwareSpec?
    public let smart: String
    public let recommended: StorageRole
    // Maximum link rate reported by the USB profiler, when positively associated with the whole disk.
    public var reportedLinkGbps: Double? = nil
    public var macOSSmartDescription: String {
        if transport == "Network" { return "NAS-side health not visible" }
        if smart.lowercased().contains("not supported") { return "Not exposed by macOS" }
        return smart
    }
    public var usedFraction: Double? {
        guard let total, total > 0, let free else { return nil }
        return min(1, max(0, Double(total - free) / Double(total)))
    }
    public func shortage(for role: StorageRole) -> Int64? {
        guard let total, let free, total > 0 else { return nil }
        return max(0, Int64(Double(total) * role.reserve) - free)
    }
}
