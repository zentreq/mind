import Foundation

public struct SMARTAttribute: Identifiable, Equatable {
    public let id: Int
    public let name: String
    public let raw: String
    public let current: Int?
    public let threshold: Int?
}

public struct SMARTReport: Equatable {
    public let passed: Bool?
    public let available: Bool?
    public let enabled: Bool?
    public let temperature: Int?
    public let hours: Int?
    public let nvmePercentageUsed: Int?
    public let nvmeMediaErrors: Int?
    public let attributes: [SMARTAttribute]
    public let exitStatus: Int
    public var statusText: String {
        if passed == false { return "SMART reports failure — prioritize backup" }
        if passed == true { return "SMART self-assessment passed" }
        if available == false { return "SMART unavailable through this connection" }
        if enabled == false { return "SMART is disabled" }
        return "Health not reported"
    }
}

public enum SMARTProbe {
    public static var executable: String? {
        ["/opt/homebrew/sbin/smartctl", "/opt/homebrew/bin/smartctl",
         "/usr/local/sbin/smartctl", "/usr/local/bin/smartctl"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    public static func parse(_ data: Data, exitStatus: Int) throws -> SMARTReport {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MovieError.invalid("SMART output is not valid JSON.")
        }
        let status = json["smart_status"] as? [String: Any]
        let support = json["smart_support"] as? [String: Any]
        let temp = json["temperature"] as? [String: Any]
        let time = json["power_on_time"] as? [String: Any]
        let nvme = json["nvme_smart_health_information_log"] as? [String: Any]
        let ata = json["ata_smart_attributes"] as? [String: Any]
        let attributes: [SMARTAttribute] = (ata?["table"] as? [[String: Any]] ?? []).compactMap { row in
            guard let id = row["id"] as? Int, let name = row["name"] as? String else { return nil }
            let raw = row["raw"] as? [String: Any]
            let rawValue = raw?["string"] as? String ?? (raw?["value"] as? NSNumber)?.stringValue ?? "Not reported"
            return SMARTAttribute(id: id, name: name, raw: rawValue, current: row["value"] as? Int, threshold: row["thresh"] as? Int)
        }
        return SMARTReport(passed: status?["passed"] as? Bool, available: support?["available"] as? Bool,
                           enabled: support?["enabled"] as? Bool,
                           temperature: temp?["current"] as? Int ?? nvme?["temperature"] as? Int,
                           hours: time?["hours"] as? Int ?? nvme?["power_on_hours"] as? Int,
                           nvmePercentageUsed: nvme?["percentage_used"] as? Int,
                           nvmeMediaErrors: nvme?["media_errors"] as? Int,
                           attributes: attributes, exitStatus: exitStatus)
    }

    // Only read existing health records. No sudo, SMART enablement, self-test,
    // device unmounting, USB detach, kernel extension installation, or media I/O.
    public static func read(for item: StorageItem) throws -> SMARTReport {
        guard let executable else { throw MovieError.invalid("Optional smartctl not installed. Use Homebrew or the official smartmontools installer.") }
        guard item.transport != "Network", item.physicalIDs.count == 1, let disk = item.physicalIDs.first,
              disk.range(of: "^disk[0-9]+$", options: .regularExpression) != nil else {
            throw MovieError.invalid("Select a single locally attached physical disk.")
        }
        // Re-resolve the physical device from the current inventory, rather
        // than trusting a disk number saved before a connect/disconnect event.
        guard Inventory.discover().items.contains(where: {
            $0.id == item.id && $0.physicalIDs == item.physicalIDs && $0.model == item.model
        }) else { throw MovieError.invalid("The disk mapping changed. Refresh storage and try again.") }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-j", "-a", "/dev/" + disk]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 30, execute: timeout)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard process.terminationReason == .exit, !data.isEmpty, data.count < 2_000_000 else {
            throw MovieError.invalid("SMART query did not complete. The bridge or permissions may block access.")
        }
        // smartctl uses a bitmask exit code; nonzero can mean real health warnings.
        // Never discard a valid failing health report just because its exit status is nonzero.
        let result = try parse(data, exitStatus: Int(process.terminationStatus))
        guard result.passed != nil || result.available != nil || result.enabled != nil ||
              !result.attributes.isEmpty || result.temperature != nil || result.hours != nil ||
              result.nvmePercentageUsed != nil || result.nvmeMediaErrors != nil else {
            throw MovieError.invalid("No SMART health data exposed. macOS, the USB bridge or permissions may prevent access.")
        }
        return result
    }
}
