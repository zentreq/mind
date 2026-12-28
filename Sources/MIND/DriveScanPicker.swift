import SwiftUI
import MindCore

struct DriveScanPicker: View {
    let sources: [MovieScanSource]
    let notices: [String]
    let contentScan: Bool
    let start: ([MovieScanSource]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String>

    init(sources: [MovieScanSource], notices: [String], contentScan: Bool = false, start: @escaping ([MovieScanSource]) -> Void) {
        self.sources = sources
        self.notices = notices
        self.contentScan = contentScan
        self.start = start
        _selected = State(initialValue: Set(sources.filter { !$0.protectedBackup }.map(\.id)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(contentScan ? "Scan mounted drives with VDF" : "Index mounted drives").font(.title2.bold())
            Text(contentScan ? "VDF reads video content locally to compare visual similarity and optional audio or AI fingerprints. No originals are moved or deleted." : "Choose the connected drives and NAS shares. MIND indexes video filenames and sizes, one source at a time. No video contents are read or changed.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Select all non-backup sources") { selected = Set(sources.filter { !$0.protectedBackup }.map(\.id)) }
                Button("Deselect all") { selected.removeAll() }
                Spacer()
                Text("\(selected.count) selected").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(sources) { source in
                        Toggle(isOn: Binding(get: { selected.contains(source.id) }, set: { checked in
                            if checked { selected.insert(source.id) } else { selected.remove(source.id) }
                        })) {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(source.name).fontWeight(.medium)
                                    Text(source.folder.path).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if source.protectedBackup {
                                    Label("Backup · excluded by default", systemImage: "lock.shield").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }.toggleStyle(.checkbox)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 420)
            ForEach(notices, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
            if sources.isEmpty { Text("No mounted external disks or NAS shares were found. Connect a drive or choose Index folders instead.").foregroundStyle(.secondary) }
            if sources.contains(where: { $0.protectedBackup && selected.contains($0.id) }) {
                Text("Backup sources are explicitly selected for read-only indexing. No delete or move operation is available.").font(.caption).foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("\(contentScan ? "Use" : "Index") \(selected.count) sources") {
                    start(sources.filter { selected.contains($0.id) })
                }.keyboardShortcut(.defaultAction).disabled(selected.isEmpty)
            }
        }.padding(22).frame(width: 600, alignment: .leading)
    }
}
