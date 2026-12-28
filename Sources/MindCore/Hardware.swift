import Foundation

public enum Technology: String, Codable, CaseIterable {
    case nvme = "NVMe SSD", ssd = "SSD", cmr = "CMR", smr = "SMR", hdd = "HDD · recording unknown", unknown = "Unknown"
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
}

public enum HardwareCatalog {
    public static let version = "2026-12-28.2"
    public static let entries: [HardwareSpec] = [
        .init(model: "WD_BLACK SN770 2TB", aliases: ["WD_BLACK SN770 2TB", "WDS200T3X0E"],
              technology: .nvme, evidence: .manufacturer,
              source: "https://documents.sandisk.com/content/dam/asset-library/en_us/assets/public/western-digital/product/internal-drives/wd-black-ssd/product-brief-wd-black-sn770-nvme-ssd.pdf",
              readMBps: 5150, writeMBps: 4850, rpm: nil, note: "Internal PCIe ratings, not measured Thunderbolt speeds."),
        .init(model: "WD8002FZBX", aliases: ["WD8002FZBX"], technology: .cmr, evidence: .manufacturer,
              source: "https://documents.westerndigital.com/content/dam/doc-library/en_us/assets/public/western-digital/product/internal-drives/wd-black-hdd/product-brief-western-digital-wd-black-pc-hdd.pdf",
              readMBps: nil, writeMBps: nil, rpm: 7200, note: "WD datasheet identifies CMR and 7200 RPM performance class."),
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
    public var usedFraction: Double? {
        guard let total, total > 0, let free else { return nil }
        return min(1, max(0, Double(total - free) / Double(total)))
    }
    public func shortage(for role: StorageRole) -> Int64? {
        guard let total, let free, total > 0 else { return nil }
        return max(0, Int64(Double(total) * role.reserve) - free)
    }
}
