import SwiftUI
import MindCore

struct NASProfileEditor: View {
    @State var profile: NASProfile
    let shares: [StorageItem]
    let save: (NASProfile?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Configure NAS pool").font(.title2.bold())
            Text("Record your NAS's documented configuration. This stays on your Mac; MIND does not contact the NAS administrator interface.").font(.callout).foregroundStyle(.secondary)
            Form {
                TextField("NAS model/name", text: $profile.name)
                TextField("Pool name", text: $profile.pool)
                TextField("Physical drive model", text: $profile.driveModel)
                TextField("Number of identical drives", value: $profile.driveCount, format: .number)
                TextField("Capacity per disk (TB)", value: $profile.driveSizeTB, format: .number)
                TextField("RAID level (optional)", text: $profile.raid)
                TextField("Confirmed network link (Gb/s; 0 = unknown)", value: $profile.linkGbps, format: .number)
            }
            Text("Shares backed by this pool").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(shares) { item in
                        if let path = item.mount {
                            Toggle(item.name, isOn: Binding(get: { profile.shareMounts.contains(path) }, set: { selected in
                                profile.shareMounts.removeAll { $0 == path }
                                if selected { profile.shareMounts.append(path) }
                            })).toggleStyle(.checkbox)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 150)
            Text("Mapping uses local mount paths; confirm again if a share is renamed or remounted at a different path. Only one manually configured NAS pool is supported in this release.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Clear profile", role: .destructive) { save(nil) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(profile) }.keyboardShortcut(.defaultAction).disabled(!profile.valid)
            }
        }.padding(24).frame(width: 560, alignment: .leading)
    }
}
