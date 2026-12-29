import SwiftUI
import AppKit
import MindCore

@main
struct MINDApp: App {
    @State private var tab = 0
    @State private var reviewMovie: TopMovie?
    var body: some Scene {
        WindowGroup("MIND — Media Index") {
            TabView(selection: $tab) {
                InventoryView().tabItem { Label("Storage", systemImage: "externaldrive") }.tag(0)
                MoviesView(reviewMovie: $reviewMovie, onReviewClosed: { tab = 2 })
                    .tabItem { Label("Movies", systemImage: "film") }.tag(1)
                TopMoviesView { movie in
                    reviewMovie = movie
                    tab = 1
                }.tabItem { Label("Top Movies", systemImage: "star") }.tag(2)
                DuplicatesView().tabItem { Label("Duplicates", systemImage: "square.on.square") }.tag(3)
            }
        }
            .defaultSize(width: 1080, height: 680)
    }
}

struct InventoryView: View {
    @State private var items: [StorageItem] = []
    @State private var notices: [String] = []
    @State private var selection: String?
    @State private var busy = false
    @State private var loaded = false
    @State private var smartReports: [String: SMARTReport] = [:]
    @State private var smartErrors: [String: String] = [:]
    @State private var smartBusy = false
    @State private var editingNAS = false
    @State private var nas: NASProfile? = UserDefaults.standard.data(forKey: "mind.nas.profile").flatMap { try? JSONDecoder().decode(NASProfile.self, from: $0) }
    // Only stable volume UUIDs are saved. Transient disk IDs are never used as persistent identity.
    @State private var overrides: [String: String] = UserDefaults.standard.dictionary(forKey: "mind.roles") as? [String: String] ?? [:]

    private func role(_ item: StorageItem) -> StorageRole {
        overrides[item.id].flatMap(StorageRole.init(rawValue:)) ?? item.recommended
    }
    private func refresh() {
        guard !busy, !smartBusy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Inventory.discover()
            DispatchQueue.main.async {
                items = result.items
                smartReports = [:]; smartErrors = [:]
                notices = result.notices
                if !items.contains(where: { $0.id == selection }) { selection = items.first?.id }
                busy = false
                loaded = true
            }
        }
    }
    private func size(_ bytes: Int64?) -> String {
        guard let bytes else { return "Unknown" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .decimal)
    }
    private var selected: StorageItem? { items.first { $0.id == selection } }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Storage sources") {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Image(systemName: item.transport == "Network" ? "server.rack" : (item.mount == nil ? "externaldrive.badge.questionmark" : "externaldrive"))
                                    .font(.caption)
                                Text(item.name).font(.callout.weight(.medium)).lineLimit(1)
                                Spacer(minLength: 4)
                                if let ratio = item.usedFraction {
                                    ProgressView(value: ratio).tint(ratio > 0.95 ? .orange : .accentColor)
                                        .frame(width: 50)
                                }
                            }
                            HStack(spacing: 4) {
                                Text(sidebarTechnology(item))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("\(size(item.free)) free").lineLimit(1)
                            }.font(.caption2).foregroundStyle(.secondary)
                        }
                        .help("\(item.name) · \(item.technology.rawValue) · \(item.transport) · \(size(item.free)) available")
                        .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                        .tag(item.id)
                    }
                }
            }
            .environment(\.defaultMinListRowHeight, 29)
            .navigationSplitViewColumnWidth(min: 280, ideal: 340)
            .overlay {
                if busy && items.isEmpty { ProgressView("Discovering storage…") }
                else if loaded && items.isEmpty { Text("No external storage detected").foregroundStyle(.secondary) }
            }
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Media Index").font(.largeTitle.bold())
                            Text("Local storage inventory").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Label("Read-only", systemImage: "lock.shield").foregroundStyle(.green).font(.callout)
                    }
                    HStack(spacing: 16) {
                        metric("Sources", "\(items.count)")
                        metric("Local disks", "\(Set(items.flatMap(\.physicalIDs)).count)")
                        metric("Near-full sources", "\(items.filter { ($0.usedFraction ?? 0) > 0.95 }.count)")
                    }
                    if let nas {
                        HStack(spacing: 8) {
                            Label("\(nas.name) · \(nas.pool)", systemImage: "server.rack")
                            Spacer()
                            Text("\(nas.driveCount) NAS disks · \(nas.rawTB.formatted()) TB raw").foregroundStyle(.secondary)
                            Button("Edit NAS") { editingNAS = true }
                        }.font(.callout)
                        Text("NAS shares may use the same pool. Free space is not additive; usable capacity and health are not inferred from raw disk size.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if items.contains(where: { $0.transport == "Network" }) {
                        HStack {
                            Text("Network shares: capacity may be shared.").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Configure NAS") { editingNAS = true }
                        }
                    }
                    ForEach(notices, id: \.self) { note in
                        Label(note, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                    }
                    if let item = selected {
                        Divider()
                        Text(item.name).font(.title2.bold())
                        if let ratio = item.usedFraction {
                            ProgressView(value: ratio).tint(ratio > 0.95 ? .orange : .accentColor)
                            Text("\(size(item.free)) free of \(size(item.total))").foregroundStyle(.secondary)
                        }
                        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                            field("Hardware model", item.model)
                            field("Technology", item.technology.rawValue)
                            field("Evidence", item.evidence.rawValue)
                            field("Connection", item.transport)
                            field("Physical disk", item.physicalIDs.isEmpty ? "Not applicable" : item.physicalIDs.joined(separator: ", "))
                            field("Filesystem", item.filesystem)
                            field("Mount", item.mount ?? "Not mounted / not mapped")
                            field("macOS SMART", item.macOSSmartDescription)
                            if item.smart.lowercased().contains("not supported") && item.transport != "Network" {
                                field("SMART availability", "Not exposed by this macOS query; drive support may differ.")
                            }
                            field("Rated read", item.spec?.readMBps.map { "\($0) MB/s" } ?? "Unknown")
                            field("Rated write", item.spec?.writeMBps.map { "\($0) MB/s" } ?? "Unknown")
                            if let peak = item.spec?.sharedMaxMBps { field("Rated transfer maximum", "\(peak) MB/s (vendor does not specify separate read/write)") }
                            if let rpm = item.spec?.rpm { field("Spindle speed", "\(rpm) RPM") }
                            if let speed = item.reportedLinkGbps { field("USB reported link ceiling", "\(speed.formatted()) Gb/s") }
                            let estimate = ThroughputEstimate.forItem(item)
                            field("Expected read", speedText(estimate.read))
                            field("Expected write", speedText(estimate.write))
                            field("Actual throughput", "Not measured")
                        }
                        Text(ThroughputEstimate.forItem(item).basis).font(.caption).foregroundStyle(.secondary)
                        if let nas, nas.matches(item) {
                            nasDetails(nas)
                        }
                        if item.transport != "Network", item.physicalIDs.count == 1 {
                            smartDetails(item)
                        }
                        if let spec = item.spec {
                            Text(spec.note).font(.callout).foregroundStyle(.secondary)
                            if let url = URL(string: spec.source) { Link("View evidence source", destination: url) }
                        }
                        Divider()
                        Text("Storage policy").font(.headline)
                        Picker("Role", selection: Binding(get: { role(item) }, set: { newRole in
                            overrides[item.id] = newRole.rawValue
                            // Persist UUID-based selections only; fallback IDs are session-only.
                            UserDefaults.standard.set(overrides.filter { $0.key.hasPrefix("volume:") }, forKey: "mind.roles")
                        })) {
                            ForEach(StorageRole.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Text("Suggested: \(item.recommended.rawValue)").font(.caption).foregroundStyle(.secondary)
                        if let shortage = item.shortage(for: role(item)), shortage > 0 {
                            Label("\(size(shortage)) below the suggested free-space reserve.", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                        if role(item) == .backup {
                            Label("Protected backup — never a cleanup target.", systemImage: "shield.checkered")
                        }
                    } else {
                        Text("Connect a storage device and refresh to inspect its hardware and suggested role.")
                            .foregroundStyle(.secondary).padding(.vertical, 20)
                    }
                    Spacer(minLength: 0)
                    Text("Catalog \(HardwareCatalog.version) · No media files are opened, moved, or deleted.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(24)
            }
        }
        .toolbar {
            Button(action: refresh) { Label("Refresh", systemImage: "arrow.clockwise") }.disabled(busy || smartBusy)
        }
        .sheet(isPresented: $editingNAS) {
            NASProfileEditor(profile: nas ?? NASProfile(), shares: items.filter { $0.transport == "Network" }) { edited in
                nas = edited
                if let edited, let data = try? JSONEncoder().encode(edited) { UserDefaults.standard.set(data, forKey: "mind.nas.profile") }
                else { UserDefaults.standard.removeObject(forKey: "mind.nas.profile") }
                editingNAS = false
            }
        }
        .task { if !loaded { refresh() } }
        .frame(minWidth: 820, minHeight: 480)
    }
    private func sidebarTechnology(_ item: StorageItem) -> String {
        if let nas, nas.matches(item) { return "NAS · " + nas.pool }
        let technology = item.technology == .hdd ? "HDD · CMR/SMR ?" : item.technology.rawValue
        return technology + " · " + item.transport
    }
    private func speedText(_ range: ClosedRange<Int>?) -> String {
        guard let range else { return "Unknown" }
        return "\(range.lowerBound.formatted())–\(range.upperBound.formatted()) MB/s (estimate)"
    }
    private func readSMART(_ item: StorageItem) {
        guard !smartBusy, !busy else { return }
        smartBusy = true; smartErrors[item.id] = nil; smartReports[item.id] = nil
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try SMARTProbe.read(for: item) }
            DispatchQueue.main.async {
                smartBusy = false
                switch result {
                case .success(let report): smartReports[item.id] = report
                case .failure(let error): smartErrors[item.id] = error.localizedDescription
                }
            }
        }
    }
    @ViewBuilder private func smartDetails(_ item: StorageItem) -> some View {
        GroupBox("Drive health · optional SMART") {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Button(action: { readSMART(item) }) { Label("Read SMART", systemImage: "waveform.path.ecg") }
                        .disabled(smartBusy || busy || SMARTProbe.executable == nil)
                    if smartBusy { ProgressView().controlSize(.small) }
                    if SMARTProbe.executable == nil {
                        Link("Install smartmontools (optional)", destination: URL(string: "https://www.smartmontools.org/")!)
                    }
                }
                Text("Reads existing health records only; may wake a sleeping drive. USB passthrough depends on macOS and the bridge. No self-tests, mounting changes or administrator elevation.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error = smartErrors[item.id] { Text(error).font(.caption).foregroundStyle(.orange) }
                if let report = smartReports[item.id] {
                    Text(report.statusText).fontWeight(.medium)
                        .foregroundStyle(report.passed == false ? Color.red : Color.primary)
                    if report.exitStatus != 0 { Text("smartctl exit bitmask: \(report.exitStatus). Some data may be unavailable or indicate errors.").font(.caption).foregroundStyle(.orange) }
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                        field("Temperature", report.temperature.map { "\($0) °C" } ?? "Not reported")
                        field("Power-on hours", report.hours.map { $0.formatted() } ?? "Not reported")
                        if let used = report.nvmePercentageUsed { field("NVMe percentage used", "\(used)%") }
                        if let errors = report.nvmeMediaErrors { field("NVMe media errors", "\(errors)") }
                    }
                    if !report.attributes.isEmpty {
                        DisclosureGroup("ATA attributes (\(report.attributes.count))") {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(report.attributes) { attribute in
                                    HStack {
                                        Text("\(attribute.id) · \(attribute.name)").font(.caption)
                                        Spacer()
                                        Text(attribute.raw).font(.caption.monospacedDigit()).textSelection(.enabled)
                                    }
                                    if let current = attribute.current, let threshold = attribute.threshold {
                                        Text("Normalized: \(current) · threshold: \(threshold)").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }.padding(.top, 5)
                        }
                    }
                    Text("A passing SMART assessment does not guarantee drive reliability; preserve backups.").font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
        }
    }
    @ViewBuilder private func nasDetails(_ profile: NASProfile) -> some View {
        GroupBox("NAS pool · user-confirmed") {
            VStack(alignment: .leading, spacing: 6) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 5) {
                    field("NAS", profile.name)
                    field("Pool", profile.pool)
                    field("Backing disks", "\(profile.driveCount) × \(profile.driveSizeTB.formatted()) TB · \(profile.driveModel.isEmpty ? "Unknown model" : profile.driveModel)")
                    field("Raw disk capacity", "\(profile.rawTB.formatted()) TB (before RAID)")
                    field("RAID", profile.raid.isEmpty ? "Not confirmed" : profile.raid)
                    field("Recording", profile.spec?.technology.rawValue ?? "Unknown")
                    field("Per-disk rated transfer", profile.spec?.sharedMaxMBps.map { "\($0) MB/s" } ?? "Unknown")
                    field("Network link", profile.linkGbps > 0 ? "\(profile.linkGbps.formatted()) Gb/s (user-entered)" : "Not confirmed")
                    if let ceiling = profile.networkRawMBps {
                        field("Network raw ceiling", "\(ceiling.formatted()) MB/s, before overhead")
                        field("Network-only planning range", "\(Int(ceiling * 0.7))–\(Int(ceiling * 0.9)) MB/s (not RAID speed)")
                    }
                    field("NAS SMART", "Check NAS management UI; no live query")
                }
                if let spec = profile.spec, let url = URL(string: spec.source) { Link("Backing disk evidence", destination: url) }
                Text("These shares are grouped by your confirmation, not auto-detected. Raw disk rates do not establish SMB or RAID throughput.").font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
        }
    }
    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title.bold()).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }
    private func field(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

