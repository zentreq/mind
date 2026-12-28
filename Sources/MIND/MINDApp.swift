import SwiftUI
import MindCore

@main
struct MINDApp: App {
    var body: some Scene {
        WindowGroup("MIND — Media Index") {
            TabView {
                InventoryView().tabItem { Label("Storage", systemImage: "externaldrive") }
                MoviesView().tabItem { Label("Movies", systemImage: "film") }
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
    // Only stable volume UUIDs are saved. Transient disk IDs are never used as persistent identity.
    @State private var overrides: [String: String] = UserDefaults.standard.dictionary(forKey: "mind.roles") as? [String: String] ?? [:]

    private func role(_ item: StorageItem) -> StorageRole {
        overrides[item.id].flatMap(StorageRole.init(rawValue:)) ?? item.recommended
    }
    private func refresh() {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Inventory.discover()
            DispatchQueue.main.async {
                items = result.items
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
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Image(systemName: item.mount == nil ? "externaldrive.badge.questionmark" : "externaldrive")
                                Text(item.name).fontWeight(.medium).lineLimit(1)
                                Spacer()
                            }
                            Text("\(item.technology.rawValue) · \(item.transport)").font(.caption).foregroundStyle(.secondary)
                            if let ratio = item.usedFraction {
                                ProgressView(value: ratio).tint(ratio > 0.95 ? .orange : .accentColor)
                            }
                            Text("\(size(item.free)) available").font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 5)
                        .tag(item.id)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 260, ideal: 310)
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
                        metric("Physical disks", "\(Set(items.flatMap(\.physicalIDs)).count)")
                        metric("Near full", "\(items.filter { ($0.usedFraction ?? 0) > 0.95 }.count)")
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
                            field("SMART", item.smart)
                            field("Rated read", item.spec?.readMBps.map { "\($0) MB/s" } ?? "Unknown")
                            field("Rated write", item.spec?.writeMBps.map { "\($0) MB/s" } ?? "Unknown")
                            field("Actual throughput", "Not measured")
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
            Button(action: refresh) { Label("Refresh", systemImage: "arrow.clockwise") }.disabled(busy)
        }
        .task { if !loaded { refresh() } }
        .frame(minWidth: 820, minHeight: 480)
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
