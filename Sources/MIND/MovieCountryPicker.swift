import SwiftUI
import MindCore

struct MovieCountryPicker: View {
    let selected: Set<String>
    let observed: Set<String>
    let onApply: (Set<String>) -> Void
    @State private var names = MovieCountryCatalog.load()
    @State private var draft: Set<String> = []
    @State private var search = ""
    @State private var open = false
    @State private var loading = false
    @State private var didFetch = false
    @State private var error = ""

    private var title: String {
        if selected.isEmpty { return "Exclude countries: None" }
        let labels = selected.map { names[$0] ?? $0 }.sorted()
        if labels.count <= 2 { return "Exclude: " + labels.joined(separator: ", ") }
        return "Exclude countries (\(labels.count))"
    }
    private var options: [MovieCountry] {
        let ids = Set(names.keys).union(observed).union(draft)
        return ids.map { MovieCountry(id: $0, name: names[$0] ?? $0) }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.id.localizedCaseInsensitiveContains(search) }
            .sorted {
                let lhs = draft.contains($0.id), rhs = draft.contains($1.id)
                if lhs != rhs { return lhs }
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
    }
    var body: some View {
        Button {
            draft = selected
            search = ""
            open = true
        } label: {
            HStack(spacing: 5) {
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
        }
        .help("Choose any number of production countries to exclude, including co-productions.")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("Exclude production countries").font(.headline)
                    Spacer()
                    Button { fetch() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless).disabled(loading).help("Refresh country directory")
                }
                TextField("Search countries", text: $search)
                if loading { ProgressView("Loading countries…").controlSize(.small) }
                if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.orange) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(options) { country in
                            Toggle(country.name, isOn: Binding(
                                get: { draft.contains(country.id) },
                                set: { enabled in
                                    if enabled { draft.insert(country.id) }
                                    else { draft.remove(country.id) }
                                }
                            )).toggleStyle(.checkbox)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
                }
                .frame(height: 285)
                Divider()
                HStack {
                    Text("\(draft.count) selected").font(.caption).foregroundStyle(.secondary)
                    Button("Clear all") { draft = [] }.buttonStyle(.borderless)
                    Spacer()
                    Button("Cancel") { open = false }
                    Button("Apply") { onApply(draft); open = false }.buttonStyle(.borderedProminent)
                }
            }.padding(14).frame(width: 350)
            .task {
                if !didFetch || !observed.isSubset(of: Set(names.keys)) { fetch() }
            }
        }
    }

    private func fetch() {
        guard !loading else { return }
        loading = true
        error = ""
        let ids = observed.union(selected)
        Task { @MainActor in
            defer { loading = false }
            do {
                let found = try await MovieCountryCatalog.fetch(observed: ids)
                names.merge(found) { _, new in new }
                try MovieCountryCatalog.save(names)
                didFetch = true
            } catch {
                self.error = "Unable to update country directory. Cached options remain available."
            }
        }
    }
}
