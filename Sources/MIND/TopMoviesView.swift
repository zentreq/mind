import SwiftUI
import AppKit
import Combine
import MindCore

private struct RankingSettings: Equatable {
    let count: Int
    let years: ClosedRange<Int>
    let minimumVotes: Int
    let excludedCountries: Set<String>
    let includeUnknown: Bool
}

struct TopMoviesView: View {
    let onReview: (TopMovie) -> Void
    @AppStorage("mind.topMoviesConsent") private var consent = false
    @AppStorage("mind.topMoviesCount") private var limit = 1000
    @AppStorage("mind.topMoviesPeriod") private var legacyPeriod = 0
    @AppStorage("mind.topMoviesYearRange") private var storedYearRange = ""
    @AppStorage("mind.topMoviesMinVotes") private var minimumVotes = 10000
    @AppStorage("mind.topMoviesExcludeIndia") private var legacyExcludeIndia = true
    @AppStorage("mind.topMoviesExcludedCountries") private var storedCountries = "unset"
    @AppStorage("mind.topMoviesIncludeUnknownOrigin") private var includeUnknown = false
    @State private var missingOnly = false
    @State private var snapshot: TopMovieSnapshot?
    @State private var origins: [String: MovieOrigin] = [:]
    @State private var ownership = MovieOwnership()
    @State private var rows: [RankedMovie] = []
    @State private var loading = false
    @State private var checking = false
    @State private var initialized = false
    @State private var paused = false
    @State private var status = ""
    @State private var dataError = ""
    @State private var ownershipError = ""
    @State private var ownershipLoading = false
    @State private var ownershipDirty = false
    @State private var generation = UUID()
    @State private var rankingTask: Task<Void, Never>?
    private var yearRange: MovieYearRange {
        MovieYearRange(stored: storedYearRange, legacyPeriod: legacyPeriod,
                       currentYear: Calendar.current.component(.year, from: Date()))
    }
    private var excludedCountries: Set<String> {
        MovieCountryCatalog.selection(stored: storedCountries, legacyExcludeIndia: legacyExcludeIndia)
    }
    private var settings: RankingSettings {
        RankingSettings(count: limit, years: yearRange.years, minimumVotes: minimumVotes,
                        excludedCountries: excludedCountries, includeUnknown: includeUnknown)
    }
    private var visibleRows: [RankedMovie] {
        missingOnly ? rows.filter { ownership.status(for: $0.movie) == .missing } : rows
    }
    private var indexedCount: Int { rows.filter { ownership.status(for: $0.movie) == .indexed }.count }
    private var missingCount: Int { rows.filter { ownership.status(for: $0.movie) == .missing }.count }
    private var reviewCount: Int { rows.filter { ownership.status(for: $0.movie) == .possible }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Top Movies").font(.largeTitle.bold())
                    Text("IMDb-ranked feature films · compare with your local library").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh data") { load(force: true) }.disabled(!consent || loading)
            }
            controls
            if !consent {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Build your IMDb ranking").font(.headline)
                    Text("MIND downloads IMDb’s personal, non-commercial title and ratings datasets (the first download can be hundreds of MB), keeps a compact local catalog, and checks production country by IMDb ID through Wikidata. No filenames or storage paths are sent.")
                        .foregroundStyle(.secondary)
                    Button("Download & build ranking") {
                        consent = true
                        load(force: false)
                    }.buttonStyle(.borderedProminent)
                    Link("IMDb dataset terms", destination: URL(string: "https://developer.imdb.com/non-commercial-datasets/")!)
                }.padding(.vertical, 22)
                Spacer()
            } else {
                summary
                if let snapshot {
                    Text("IMDb ratings snapshot: \(snapshot.ratingsRecorded.formatted(date: .abbreviated, time: .omitted)) · \(snapshot.movies.count.formatted()) eligible titles cached")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if loading { ProgressView("Downloading and reading IMDb datasets…").controlSize(.small) }
                if !dataError.isEmpty { Text(dataError).foregroundStyle(.orange).font(.caption) }
                if !ownershipError.isEmpty { Text(ownershipError).foregroundStyle(.orange).font(.caption) }
                if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
                List(visibleRows) { row in
                    TopMovieRow(row: row, ownership: ownership, onReview: { onReview(row.movie) })
                        .listRowBackground(ownership.status(for: row.movie) == .missing ? Color.red.opacity(0.13) : Color.clear)
                }
                .listStyle(.plain)
                Text("Ranked by IMDb average rating, then vote count. Not IMDb’s official Top 250 algorithm. Not indexed does not guarantee a film is absent from unscanned storage.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(minWidth: 820, minHeight: 480)
        .task {
            reloadOwnership()
            if !initialized {
                initialized = true
                origins = MovieOriginLookup.load()
                if consent { load(force: false) }
            }
        }
        .onChange(of: settings) { _ in
            if snapshot != nil { rerank() }
        }
        .onReceive(NotificationCenter.default.publisher(for: MovieLibrary.didSaveNotification)
            .throttle(for: .seconds(2), scheduler: RunLoop.main, latest: true)) { _ in reloadOwnership() }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 18) {
                Picker("List size", selection: $limit) {
                    ForEach([100, 250, 500, 1000, 2000, 5000, 10000], id: \.self) { Text("Top \($0.formatted())").tag($0) }
                }.frame(maxWidth: 200)
                Picker("Minimum votes", selection: $minimumVotes) {
                    ForEach([1000, 5000, 10000, 25000, 50000, 100000, 150000, 200000], id: \.self) { Text($0.formatted()).tag($0) }
                }.frame(maxWidth: 240)
                Spacer()
            }
            YearRangeSlider(range: yearRange) { storedYearRange = $0.stored }
            HStack(spacing: 18) {
                MovieCountryPicker(selected: excludedCountries, observed: Set(origins.values.flatMap(\.countries))) { selection in
                    storedCountries = selection.sorted().joined(separator: ",")
                }
                Toggle("Include unknown origin", isOn: $includeUnknown).disabled(excludedCountries.isEmpty)
                Toggle("Not indexed only", isOn: $missingOnly)
                Spacer()
            }
        }.disabled(loading && snapshot == nil)
    }

    private var summary: some View {
        HStack(spacing: 14) {
            Text("\(rows.count.formatted()) ranked").fontWeight(.medium)
            Text("\(indexedCount.formatted()) indexed").foregroundStyle(.green)
            Text("\(missingCount.formatted()) not indexed").foregroundStyle(.red)
            if !rows.isEmpty && ownership.status(for: rows[0].movie) == .unavailable { Text("Index unavailable").foregroundStyle(.secondary) }
            if reviewCount > 0 { Text("\(reviewCount.formatted()) to review").foregroundStyle(.orange) }
            Spacer()
            if checking {
                ProgressView().controlSize(.small)
                Button("Pause country checks") { paused = true; rerank() }
            } else if paused {
                Button("Resume country checks") { paused = false; rerank() }
            }
            if snapshot != nil { Button("Refresh index status") { reloadOwnership() } }
        }.font(.callout)
    }

    private func reloadOwnership() {
        if ownershipLoading { ownershipDirty = true; return }
        ownershipLoading = true
        Task { @MainActor in
            defer {
                ownershipLoading = false
                if ownershipDirty { ownershipDirty = false; reloadOwnership() }
            }
            do {
                ownership = try await Task.detached(priority: .utility) {
                    let url = MovieLibrary.defaultURL
                    guard FileManager.default.fileExists(atPath: url.path) else { return MovieOwnership() }
                    return MovieOwnership(library: try MovieLibrary.load(from: url))
                }.value
                ownershipError = ""
            } catch {
                ownership = MovieOwnership()
                ownershipError = "Could not read the movie index. Ownership status is unavailable."
            }
        }
    }

    private func load(force: Bool) {
        guard !loading else { return }
        loading = true
        dataError = ""
        Task { @MainActor in
            do {
                snapshot = try await TopMovieCatalog.loadOrRefresh(force: force)
                paused = false
                // Refresh dated country evidence on explicit refresh, preserving newer results.
                if force {
                    let cutoff = Date().addingTimeInterval(-90 * 86400)
                    origins = origins.filter { $0.value.checked >= cutoff && $0.value.isKnown }
                    try? MovieOriginLookup.save(origins)
                }
                rerank()
            } catch {
                dataError = "IMDb catalog unavailable: " + error.localizedDescription
                if snapshot == nil, let cached = try? TopMovieCatalog.loadCached() {
                    snapshot = cached
                    rerank()
                }
            }
            loading = false
        }
    }

    private func rerank() {
        rankingTask?.cancel()
        let token = UUID()
        generation = token
        guard let snapshot else { checking = false; return }
        let current = settings
        let years = current.years
        let candidates = snapshot.movies.filter { years.contains($0.year) && $0.votes >= current.minimumVotes }
        checking = true
        rankingTask = Task { @MainActor in
            defer { if generation == token { checking = false } }
            while generation == token && !Task.isCancelled {
                let plan = TopMovieRanking.plan(candidates: candidates, limit: current.count, origins: origins,
                                                excludedCountries: current.excludedCountries, includeUnknown: current.includeUnknown)
                rows = plan.rows
                let counts = "\(plan.excludedOrigin.formatted()) excluded by country · \(plan.unknown.formatted()) origin unknown"
                if plan.pending.isEmpty {
                    status = !current.excludedCountries.isEmpty ? counts : "Production-country filter off."
                    if rows.count < current.count { status += " · Only \(rows.count.formatted()) eligible titles." }
                    break
                }
                if paused { status = "Country checks paused · " + counts; break }
                status = "Checking country of origin · \(rows.count.formatted()) / \(current.count.formatted()) ranked · " + counts
                do {
                    let result = try await MovieOriginLookup.lookup(plan.pending)
                    guard generation == token, !Task.isCancelled else { break }
                    origins.merge(result) { _, new in new }
                    try MovieOriginLookup.save(origins)
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                } catch {
                    guard generation == token, !Task.isCancelled else { break }
                    paused = true
                    status = "Country checks paused: " + error.localizedDescription
                    break
                }
            }
        }
    }
}

private struct TopMovieRow: View {
    let row: RankedMovie
    let ownership: MovieOwnership
    let onReview: () -> Void
    private var movie: TopMovie { row.movie }
    private var status: MovieOwnershipStatus { ownership.status(for: movie) }
    private var statusColor: Color {
        switch status {
        case .indexed: return .green
        case .possible: return .orange
        case .missing: return .red
        case .unavailable: return .secondary
        }
    }
    var body: some View {
        HStack(spacing: 14) {
            Text("\(row.rank)").monospacedDigit().foregroundStyle(.secondary).frame(width: 50, alignment: .trailing)
            VStack(alignment: .leading, spacing: 3) {
                Link(movie.title, destination: movie.imdbURL).font(.body.weight(.medium)).lineLimit(1)
                HStack {
                    Text(String(movie.year))
                    if movie.originalTitle != movie.title && movie.originalTitle != "\\N" { Text(movie.originalTitle).lineLimit(1) }
                    if row.origin?.isKnown == false { Text("Origin unknown") }
                }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(String(format: "%.1f / 10", movie.rating)).fontWeight(.semibold).monospacedDigit()
                Text("\(movie.votes.formatted()) votes").font(.caption).foregroundStyle(.secondary)
            }.frame(width: 120, alignment: .trailing)
            if status == .possible {
                Button(action: onReview) {
                    Label("Review match", systemImage: "questionmark.circle").font(.callout)
                }.buttonStyle(.borderless).foregroundStyle(.orange)
                    .frame(width: 135, alignment: .leading)
                    .help("Inspect the matching files and confirm the IMDb identity.")
            } else {
                Text(status.rawValue).font(.callout).foregroundStyle(statusColor).frame(width: 135, alignment: .leading)
            }
            if status == .indexed {
                Menu {
                    ForEach(ownership.versions(for: movie)) { version in
                        Button(version.path) {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: version.path)])
                        }.disabled(!FileManager.default.fileExists(atPath: version.path))
                    }
                } label: { Image(systemName: "folder") }
                .menuStyle(.borderlessButton).frame(width: 32)
                .help("Reveal indexed version in Finder")
            } else { Color.clear.frame(width: 32, height: 1) }
        }.padding(.vertical, 5)
    }
}
