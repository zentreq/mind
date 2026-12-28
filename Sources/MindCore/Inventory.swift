import Foundation

public struct DiscoveryResult {
    public let items: [StorageItem]
    public let notices: [String]
}

public enum Inventory {
    typealias PropertyMap = [String: Any]
    private static func command(_ executable: String, _ arguments: [String]) -> Data? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? data : nil
        } catch { return nil }
    }
    private static func plist(_ args: [String]) -> PropertyMap? {
        guard let data = command("/usr/sbin/diskutil", args) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? PropertyMap
    }
    private static func info(_ name: String) -> PropertyMap { plist(["info", "-plist", name]) ?? [:] }

    // APFS logical container/volume identifiers are not physical disk identifiers.
    static func apfsStores(_ data: PropertyMap) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for c in data["Containers"] as? [PropertyMap] ?? [] {
            let stores = (c["PhysicalStores"] as? [PropertyMap] ?? []).compactMap { $0["DeviceIdentifier"] as? String }
            if let ref = c["ContainerReference"] as? String { result[ref] = stores }
            for v in c["Volumes"] as? [PropertyMap] ?? [] {
                if let id = v["DeviceIdentifier"] as? String { result[id] = stores }
            }
        }
        return result
    }
    static func wholeDisk(_ id: String) -> String {
        let text = id.replacingOccurrences(of: "/dev/", with: "")
        guard let range = text.range(of: "^disk[0-9]+", options: .regularExpression) else { return text }
        return String(text[range])
    }
    // system_profiler can reveal actual disk media names even when the enclosure
    // has a different product name. Associate only names with explicit BSD IDs.
    static func mediaNames(_ object: Any) -> [String: String] {
        var result: [String: String] = [:]
        func visit(_ current: Any) {
            if let node = current as? PropertyMap {
                if let id = (node["bsd_name"] ?? node["bsdName"]) as? String,
                   id.range(of: "^disk[0-9]+$", options: .regularExpression) != nil,
                   let name = (node["device_model"] ?? node["_name"]) as? String,
                   !name.isEmpty {
                    result[id] = name
                }
                for value in node.values { visit(value) }
            } else if let list = current as? [Any] {
                for value in list { visit(value) }
            }
        }
        visit(object)
        return result
    }

    public static func discover() -> DiscoveryResult {
        var notices: [String] = []
        let listing = plist(["list", "-plist", "external", "physical"])
        if listing == nil { notices.append("Could not read the external physical disk list.") }
        let externalIDs = Set((listing?["AllDisksAndPartitions"] as? [PropertyMap] ?? []).compactMap { $0["DeviceIdentifier"] as? String })
        let apfs = plist(["apfs", "list", "-plist"])
        if apfs == nil { notices.append("APFS mapping unavailable; some local volumes may be absent.") }
        let stores = apfsStores(apfs ?? [:])
        var names: [String: String] = [:]
        if let data = command("/usr/sbin/system_profiler", ["-json", "-timeout", "15", "SPUSBDataType", "SPNVMeDataType", "SPSerialATADataType"]),
           let obj = try? JSONSerialization.jsonObject(with: data) {
            names = mediaNames(obj)
        } else { notices.append("Hardware profiler unavailable; model names may be generic.") }

        var physical = [String: PropertyMap]()
        for id in externalIDs { physical[id] = info(id) }

        func make(_ id: String, name: String, mount: String?, physicalIDs: [String], volume: PropertyMap, total: Int64?, free: Int64?, network: Bool) -> StorageItem {
            let physicalInfo = physicalIDs.count == 1 ? physical[physicalIDs[0]] ?? [:] : [:]
            let model = physicalIDs.count == 1 ? (names[physicalIDs[0]] ?? physicalInfo["MediaName"] as? String ?? "Unknown") : (network ? "Network share" : "Unknown")
            let transport = network ? "Network" : (physicalInfo["BusProtocol"] as? String ?? volume["BusProtocol"] as? String ?? "Unknown")
            // Match only the hardware model, never the friendly user volume name.
            let spec = HardwareCatalog.lookup(model)
            let solid = physicalInfo["SolidState"] as? Bool ?? volume["SolidState"] as? Bool
            let technology = spec?.technology ?? (solid == true ? .ssd : solid == false ? .hdd : .unknown)
            let evidence = spec?.evidence ?? (solid == nil ? .unknown : .detected)
            let role = HardwareCatalog.recommend(technology: technology, transport: transport, network: network)
            return StorageItem(id: id, name: name, mount: mount, physicalIDs: physicalIDs, model: model,
                               transport: transport, filesystem: volume["FilesystemType"] as? String ?? "Unknown",
                               total: total, free: free, technology: technology, evidence: evidence, spec: spec,
                               smart: physicalInfo["SMARTStatus"] as? String ?? "Not reported", recommended: role)
        }

        let keys: [URLResourceKey] = [.volumeNameKey, .volumeUUIDStringKey, .volumeIsLocalKey,
                                      .volumeIsInternalKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var items: [StorageItem] = []
        var seenPhysical = Set<String>()
        var seenIDs = Set<String>()
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let network = values.volumeIsLocal == false
            // Never scan the system volume or arbitrary internal mounts.
            if !network && values.volumeIsInternal == true { continue }
            let v = network ? [:] : info(url.path)
            let device = v["DeviceIdentifier"] as? String ?? ""
            let parent = v["ParentWholeDisk"] as? String ?? device
            let container = v["APFSContainerReference"] as? String ?? ""
            let backing = stores[device] ?? stores[container] ?? stores[parent] ?? [parent]
            let ids = Array(Set(backing.map(wholeDisk))).filter { externalIDs.contains($0) }.sorted()
            if !network && ids.isEmpty { continue }
            let stable = values.volumeUUIDString ?? v["VolumeUUID"] as? String
            // No persistence claim for a share without a UUID; its mount path may change.
            let id = stable.map { "volume:" + $0 } ?? "mount:" + url.path
            guard seenIDs.insert(id).inserted else { continue }
            seenPhysical.formUnion(ids)
            items.append(make(id, name: values.volumeName ?? url.lastPathComponent, mount: url.path,
                              physicalIDs: ids, volume: v, total: values.volumeTotalCapacity.map(Int64.init),
                              free: values.volumeAvailableCapacity.map(Int64.init), network: network))
        }
        for id in externalIDs.subtracting(seenPhysical).sorted() {
            let p = physical[id] ?? [:]
            items.append(make("device:" + id, name: names[id] ?? p["MediaName"] as? String ?? id,
                              mount: nil, physicalIDs: [id], volume: p,
                              total: (p["TotalSize"] as? NSNumber)?.int64Value, free: nil, network: false))
        }
        return DiscoveryResult(items: items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, notices: notices)
    }
}
