import AppKit
import SwiftUI
import MindCore

struct MoviesView: View {
    @State private var library = MovieLibrary()
    @State private var selected: UUID?
    @State private var search = ""
    @State private var groupBy = CatalogGrouping.kind
    @State private var kindFilter: MediaKind?
    @State private var formatFilter: String?
    @State private var largestFirst = false
    @State private var busy = false
    @State private var status = "Select a movie folder to index."
    @State private var loadFailed = false
    @State private var loaded = false
    @State private var culturalOnly = false
    @State private var sourceFilter: CurationKind?
    @State private var showDrivePicker = false
    @State private var driveSources: [MovieScanSource] = []
    @State private var driveNotices: [String] = []
    @State private var scanControl: MovieScanControl?
    @State private var stopping = false
    @State private var scanGeneration = UUID()
    @State private var activeSource: String?
    @State private var scanTotal = 0
    @State private var scanFinished = 0
    @State private var scanCurrent = MovieScanProgressDisplay()
    @State private var scanSummaries: [ScanSummary] = []

    private var filtered: [Film] {
        library.films.filter { film in
            (!culturalOnly || !film.tags.isEmpty) &&
            (sourceFilter.map { kind in film.tags.contains { $0.kind == kind } } ?? true) &&
            (kindFilter == nil || film.kind == kindFilter) &&
            (formatFilter.map { format in film.versions.contains { $0.format == format } } ?? true) &&
            (search.isEmpty || film.title.localizedCaseInsensitiveContains(search) || String(film.year ?? 0).contains(search) || film.versions.contains { $0.path.localizedCaseInsensitiveContains(search) })
        }.sorted { lhs, rhs in
            if largestFirst && lhs.combinedBytes != rhs.combinedBytes { return lhs.combinedBytes > rhs.combinedBytes }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }
    private var formats: [String] { Array(Set(library.films.flatMap { $0.versions.map(\.format) })).filter { !$0.isEmpty }.sorted() }
    private struct CatalogSection: Identifiable {
        let id: String
        let films: [Film]
    }
    private var sections: [CatalogSection] {
        let groups = Dictionary(grouping: filtered) { groupBy.key(for: $0) }
        return groupBy.ordered(Array(groups.keys)).map { CatalogSection(id: $0, films: groups[$0] ?? []) }
    }
    private func reveal(_ version: MediaVersion) {
        guard version.path.hasPrefix("/"), FileManager.default.fileExists(atPath: version.path) else {
            status = "Original file is unavailable. Reconnect its drive or NAS share."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: version.path)])
    }
    private func resetIndex() {
        guard loaded, !busy else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Reset the movie index?"
        alert.informativeText = "This clears every indexed location, confirmed identity, rating and curation tag from the current catalog. It never removes your media files or changes storage settings. You can save the current catalog as a local backup first."
        alert.addButton(withTitle: "Back up and reset")
        alert.addButton(withTitle: "Delete index")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return }
        do {
            let backup = try MovieLibrary.resetIndex(makeBackup: response == .alertFirstButtonReturn)
            library = MovieLibrary()
            selected = nil
            loadFailed = false
            scanSummaries = []
            scanFinished = 0
            scanTotal = 0
            scanCurrent = MovieScanProgressDisplay()
            search = ""
            kindFilter = nil
            formatFilter = nil
            sourceFilter = nil
            culturalOnly = false
            if let backup {
                status = "Index reset. Backup saved: " + backup.path
            } else {
                status = "Index reset. Select drives or folders to scan again."
            }
        } catch {
            status = "Index reset failed: " + error.localizedDescription
        }
    }

    @discardableResult
    private func persist(_ next: MovieLibrary) -> Bool {
        guard !loadFailed else { return false }
        do { try next.save(); library = next; return true }
        catch { status = "Could not save library: \(error.localizedDescription)"; return false }
    }
    private func selectFile(_ message: String, directories: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.title = message
        panel.canChooseDirectories = directories
        panel.canChooseFiles = !directories
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
    private struct MovieScanProgressDisplay {
        var visited = 0
        var videos = 0
        var unreadable = 0
    }
    private struct ScanSummary: Identifiable {
        let id: String
        let text: String
        let warning: Bool
    }
    private func selectFolders() {
        guard !busy, !loadFailed, loaded else { return }
        let panel = NSOpenPanel()
        panel.title = "Select one or more movie folders or drives"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        startScan(panel.urls.map { MovieScanSource(folder: $0) })
    }
    private func selectDrives() {
        guard !busy, !loadFailed, loaded else { return }
        busy = true; status = "Discovering mounted external drives and NAS shares…"
        let overrides = UserDefaults.standard.dictionary(forKey: "mind.roles") as? [String: String] ?? [:]
        DispatchQueue.global(qos: .userInitiated).async {
            let discovery = Inventory.discover()
            let sources = MovieScanSource.drives(from: discovery.items, roleOverrides: overrides)
            DispatchQueue.main.async {
                driveSources = sources; driveNotices = discovery.notices
                busy = false; status = "Choose drives to index."
                showDrivePicker = true
            }
        }
    }
    private func startScan(_ selectedSources: [MovieScanSource]) {
        guard !busy, !loadFailed, loaded else { return }
        let sources = MovieScanSource.unique(selectedSources)
        guard !sources.isEmpty else { return }
        let control = MovieScanControl()
        let generation = UUID()
        scanGeneration = generation
        scanControl = control; stopping = false
        scanTotal = sources.count; scanFinished = 0
        scanSummaries = []; scanCurrent = MovieScanProgressDisplay()
        busy = true
        Task { @MainActor in
            var videos = 0
            var unreadable = 0
            var failures = 0
            var started = 0
            var saveFailed = false
            for source in sources {
                guard !control.isCancelled else { break }
                started += 1
                activeSource = source.id
                scanCurrent = MovieScanProgressDisplay()
                status = "Indexing \(source.name) (\(started) of \(sources.count))…"
                let result = await Task.detached(priority: .utility) {
                    Result {
                        try source.validateMountedRoot()
                        return try MovieScanner.scan(folder: source.folder, control: control) { progress in
                            DispatchQueue.main.async {
                                guard scanGeneration == generation, activeSource == source.id else { return }
                                scanCurrent = MovieScanProgressDisplay(visited: progress.visited, videos: progress.videos, unreadable: progress.unreadable)
                            }
                        }
                    }
                }.value
                activeSource = nil
                switch result {
                case .success(let found):
                    var next = library
                    next.merge(found.files)
                    // Checkpoint every completed or cooperatively cancelled source.
                    guard persist(next) else { saveFailed = true; break }
                    videos += found.files.count
                    unreadable += found.unreadable
                    scanSummaries.append(ScanSummary(id: source.id,
                        text: "\(source.name): \(found.files.count.formatted()) videos · \(found.unreadable.formatted()) unreadable" + (found.cancelled ? " · partial, saved" : " · saved"),
                        warning: found.unreadable > 0 || found.cancelled))
                    if !found.cancelled { scanFinished += 1 }
                    if selected == nil { selected = library.films.first?.id }
                case .failure(let error):
                    failures += 1
                    scanFinished += 1
                    scanSummaries.append(ScanSummary(id: source.id, text: "\(source.name): \(error.localizedDescription)", warning: true))
                }
                if saveFailed || control.isCancelled { break }
            }
            scanControl = nil; activeSource = nil; busy = false; stopping = false
            if !saveFailed {
                let prefix = control.isCancelled ? "Stopped; saved results retained." : "Indexing finished."
                status = "\(prefix) \(videos.formatted()) videos encountered · \(unreadable.formatted()) unreadable entries · \(failures) failed sources. Groups are provisional."
            }
        }
    }
    private func importIMDb() {
        guard !busy, !loadFailed, !library.films.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "IMDb local personal-use import"
        alert.informativeText = "Use only the official non-commercial datasets for your individual, personal, non-commercial library. No data will be uploaded. By continuing, you confirm that your use complies with IMDb’s dataset terms. Choose the decompressed title.basics.tsv and title.ratings.tsv files."
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn,
              let basics = selectFile("Choose title.basics.tsv"),
              let ratings = selectFile("Choose title.ratings.tsv") else { return }
        let current = library.films
        busy = true; status = "Reading local IMDb datasets. Large files can take a few minutes…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try IMDbImport.enrich(current, basics: basics, ratings: ratings) }
            DispatchQueue.main.async {
                busy = false
                switch result {
                case .success(let films):
                    var next = library; next.films = films
                    guard persist(next) else { return }
                    status = "IMDb import complete. Review suggested identities before accepting scores."
                case .failure(let error): status = error.localizedDescription
                }
            }
        }
    }
    private func importCuration() {
        guard !busy, !loadFailed, !library.films.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Import reviewed curation evidence"
        alert.informativeText = "Only import a TSV you have checked against official sources. Rows match confirmed IMDb IDs, never filenames. Existing tags are not overwritten. No files are changed."
        alert.addButton(withTitle: "Choose TSV")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, let url = selectFile("Choose curation evidence TSV") else { return }
        let current = library.films
        busy = true; status = "Reading local evidence…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try CurationImport.enrich(current, from: url) }
            DispatchQueue.main.async {
                busy = false
                switch result {
                case .success(let imported):
                    var next = library; next.films = imported.films
                    guard persist(next) else { return }
                    status = "Added \(imported.added) tags · \(imported.notMatched) unmatched/ambiguous rows · \(imported.alreadyPresent) existing tags kept."
                case .failure(let error): status = error.localizedDescription
                }
            }
        }
    }
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Search titles or paths", text: $search).textFieldStyle(.roundedBorder)
                Toggle("Curated collection", isOn: $culturalOnly).toggleStyle(.checkbox)
                Picker("Curation", selection: $sourceFilter) {
                    Text("All sources").tag(nil as CurationKind?)
                    ForEach(CurationKind.allCases) { kind in Text(kind.rawValue).tag(Optional(kind)) }
                }
                Picker("Group by", selection: $groupBy) {
                    ForEach(CatalogGrouping.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Kind", selection: $kindFilter) {
                    Text("All media").tag(nil as MediaKind?)
                    ForEach(MediaKind.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
                Picker("File type", selection: $formatFilter) {
                    Text("All file types").tag(nil as String?)
                    ForEach(formats, id: \.self) { Text($0).tag(Optional($0)) }
                }
                Toggle("Largest first", isOn: $largestFirst).toggleStyle(.checkbox)
                List(selection: $selected) {
                    ForEach(sections) { section in
                        Section(section.id + " · " + String(section.films.count)) {
                            ForEach(section.films) { film in
                                MovieCatalogRow(film: film, reveal: reveal)
                                    .tag(film.id)
                            }
                        }
                    }
                }
                Text("\(filtered.count) groups · \(filtered.reduce(0) { $0 + $1.versions.count }) files shown").font(.caption).foregroundStyle(.secondary)
                Button("Reset index…", action: resetIndex)
                    .disabled(busy || !loaded)
                    .help("Clear MIND's local movie index, not the original media")
            }.padding(10).navigationSplitViewColumnWidth(min: 260, ideal: 310)
        } detail: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button(action: selectDrives) { Label("Index drives", systemImage: "externaldrive.badge.plus") }.disabled(busy || loadFailed || !loaded)
                    Button(action: selectFolders) { Label("Index folders", systemImage: "folder.badge.plus") }.disabled(busy || loadFailed || !loaded)
                    Button(action: importIMDb) { Label("Import IMDb", systemImage: "tray.and.arrow.down") }.disabled(busy || loadFailed || library.films.isEmpty)
                    Button(action: importCuration) { Label("Import curation", systemImage: "list.bullet.rectangle") }.disabled(busy || loadFailed || library.films.isEmpty)
                    Link("IMDb datasets", destination: URL(string: "https://developer.imdb.com/non-commercial-datasets/")!)
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                }
                Text(status).font(.caption).foregroundStyle(.secondary)
                if let control = scanControl {
                    HStack {
                        ProgressView(value: Double(scanFinished), total: Double(max(1, scanTotal)))
                        Text("\(scanFinished)/\(scanTotal) sources").font(.caption.monospacedDigit())
                        Button(stopping ? "Stopping…" : "Stop") { stopping = true; control.cancel() }.disabled(stopping)
                    }
                    Text("\(scanCurrent.visited.formatted()) entries checked · \(scanCurrent.videos.formatted()) videos · \(scanCurrent.unreadable.formatted()) unreadable (current source)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !scanSummaries.isEmpty {
                    DisclosureGroup("Source results (\(scanSummaries.count))") {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(scanSummaries) { summary in
                                    Text(summary.text).font(.caption).foregroundStyle(summary.warning ? Color.orange : Color.secondary)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(maxHeight: 140)
                    }
                }
                Divider()
                if let selected, let film = library.films.first(where: { $0.id == selected }) {
                    FilmEditor(film: film) { edited in
                        if let index = library.films.firstIndex(where: { $0.id == edited.id }) {
                            var next = library; next.films[index] = edited; persist(next)
                        }
                    }.id(film.id).disabled(busy || loadFailed)
                } else {
                    Spacer()
                    Text("No film selected").font(.title2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    Text("Index connected drives or selected folders. MIND reads video filenames and file sizes only.").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    Spacer()
                }
                Text("Information courtesy of IMDb (https://www.imdb.com). Used with permission. Local personal-use imports only.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding(16)
        }
        .sheet(isPresented: $showDrivePicker) {
            DriveScanPicker(sources: driveSources, notices: driveNotices) { chosen in
                showDrivePicker = false
                startScan(chosen)
            }
        }
        .task {
            guard !loaded else { return }
            loaded = true
            do { library = try MovieLibrary.load(); selected = library.films.first?.id }
            catch { loadFailed = true; status = "Library could not be read; editing disabled to protect the existing file. \(error.localizedDescription)" }
        }
    }
}

struct FilmEditor: View {
    let film: Film
    let save: (Film) -> Void
    @State private var title: String
    @State private var year: String
    @State private var source = RatingSource.letterboxd
    @State private var score = ""
    @State private var ratingURL = ""
    @State private var tag = CurationKind.valuable
    @State private var reason = ""
    @State private var evidenceURL = ""
    @State private var notice = ""
    @State private var pendingIdentityReset = false
    @State private var suggestions: [CurationSuggestion] = []
    @State private var lookupGeneration = UUID()
    @State private var lookingUp = false
    @State private var lookupNotice = ""

    init(film: Film, save: @escaping (Film) -> Void) {
        self.film = film; self.save = save
        _title = State(initialValue: film.title)
        _year = State(initialValue: film.year.map(String.init) ?? "")
    }
    private func findCuration() {
        guard !lookingUp, let id = film.imdbID else { return }
        let generation = UUID()
        lookupGeneration = generation
        lookingUp = true; suggestions = []; lookupNotice = ""
        Task { @MainActor in
            do {
                let found = try await CurationLookup.lookup(imdbID: id)
                guard lookupGeneration == generation else { return }
                suggestions = found
                lookupNotice = found.isEmpty ? "No supported Wikidata signals found. Missing data does not mean a film lacks cultural significance." : "Review these community-data leads against primary sources."
            } catch {
                guard lookupGeneration == generation else { return }
                lookupNotice = error.localizedDescription
            }
            lookingUp = false
        }
    }
    private func clearCurationLookup() {
        lookupGeneration = UUID()
        suggestions = []; lookingUp = false; lookupNotice = ""
        reason = ""; evidenceURL = ""
    }
    private func applyIdentity(_ clean: String, _ parsed: Int?) {
        var next = film
        if next.title != clean || next.year != parsed {
            next.candidates = []
            next.imdbID = nil
            next.ratings = []
            next.tags = []
            clearCurationLookup()
        }
        next.title = clean; next.year = parsed
        save(next)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(film.title).font(.title.bold())
                Text("Filename grouping is provisional. No file is approved for deletion.").font(.caption).foregroundStyle(.secondary)
                Picker("Media kind", selection: Binding<MediaKind?>(
                    get: { film.kindOverride },
                    set: { value in var edited = film; edited.kindOverride = value; save(edited) }
                )) {
                    Text("Automatic · " + film.inferredKind.rawValue).tag(nil as MediaKind?)
                    ForEach(MediaKind.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
                Text("Automatic classification uses filename, folder and confirmed movie identity hints.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    TextField("Title", text: $title)
                    TextField("Year", text: $year).frame(width: 80)
                    Button("Save title") {
                        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let parsed = Int(year)
                        guard !clean.isEmpty, year.isEmpty || (parsed.map { (1880...2100).contains($0) } ?? false) else { notice = "Enter a title and valid year."; return }
                        if (film.title != clean || film.year != parsed) && (film.imdbID != nil || !film.ratings.isEmpty || !film.tags.isEmpty) {
                            pendingIdentityReset = true
                        } else {
                            applyIdentity(clean, parsed)
                        }
                    }
                }
                .alert("Change film identity?", isPresented: $pendingIdentityReset) {
                    Button("Change and clear attached metadata", role: .destructive) {
                        applyIdentity(title.trimmingCharacters(in: .whitespacesAndNewlines), Int(year))
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("Existing scores, curation tags and the IMDb identity will be cleared to prevent misattribution. Video files will not be modified.") }
                if let id = film.imdbID { Link("Verified by you: \(id)", destination: URL(string: "https://www.imdb.com/title/\(id)/")!) }
                if !film.candidates.isEmpty {
                    GroupBox("Suggested IMDb identities — confirm before assigning ratings") {
                        ForEach(film.candidates) { match in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("\(match.title) (\(match.year))")
                                    Text(match.imdbID + (match.rating.map { String(format: " · %.1f/10", $0.value) } ?? "")).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Confirm") { var next = film; next.accept(match); save(next) }
                            }
                        }
                    }
                }
                GroupBox("Public reception") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(RatingSource.allCases) { kind in
                            HStack {
                                Text(kind.rawValue)
                                Spacer()
                                if let value = film.ratings.first(where: { $0.source == kind }) {
                                    VStack(alignment: .trailing) {
                                        if let url = URL(string: value.url) { Link(String(format: "%.1f / %.0f", value.value, kind.maximum), destination: url) }
                                        Text("\(value.provenance) · \(value.recorded.formatted(date: .abbreviated, time: .omitted))" + (value.votes.map { " · \($0) votes" } ?? "")).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Button(role: .destructive) { var next = film; next.ratings.removeAll { $0.source == kind }; save(next) } label: { Image(systemName: "xmark.circle") }.buttonStyle(.borderless)
                                } else { Text("Not rated").foregroundStyle(.secondary) }
                            }
                        }
                        Divider()
                        Picker("Source", selection: $source) { ForEach(RatingSource.allCases.filter { $0 != .imdb }) { Text($0.rawValue).tag($0) } }
                        HStack {
                            TextField("Score / \(Int(source.maximum))", text: $score).frame(width: 130)
                            TextField("Direct HTTPS movie page", text: $ratingURL)
                            Button("Add score") {
                                guard let value = Double(score.replacingOccurrences(of: ",", with: ".")),
                                      let rating = FilmRating(source: source, value: value, url: ratingURL) else { notice = "Enter a score within the source's range and a link on its official domain."; return }
                                var next = film; next.setRating(rating); save(next); score = ""; ratingURL = ""; notice = ""
                            }.disabled(source == .imdb)
                        }
                        Text("IMDb scores use official local dataset import; Rotten Tomatoes and Letterboxd entries are manually supplied pending authorized provider access.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(5)
                }
                GroupBox("Cultural & archival value") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(film.tags) { existing in
                            HStack(alignment: .top) {
                                VStack(alignment: .leading) {
                                    Text(existing.kind.rawValue).fontWeight(.medium)
                                    Text(existing.reason).font(.callout)
                                    if let text = existing.url, let url = URL(string: text) { Link("User-supplied evidence", destination: url).font(.caption) }
                                }
                                Spacer()
                                Button(role: .destructive) { var next = film; next.tags.removeAll { $0.kind == existing.kind }; save(next) } label: { Image(systemName: "xmark.circle") }.buttonStyle(.borderless)
                            }
                        }
                        Divider()
                        HStack {
                            Button(action: findCuration) { Label("Find curation leads", systemImage: "magnifyingglass") }
                                .disabled(film.imdbID == nil || lookingUp)
                            if lookingUp { ProgressView().controlSize(.small) }
                        }
                        Text(film.imdbID == nil ? "Confirm the IMDb identity first." : "Optional query to Wikidata sends the confirmed IMDb ID only, not filenames, paths or scores.")
                            .font(.caption).foregroundStyle(.secondary)
                        if !lookupNotice.isEmpty { Text(lookupNotice).font(.caption).foregroundStyle(.secondary) }
                        ForEach(suggestions) { suggestion in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(suggestion.kind.rawValue).fontWeight(.medium)
                                Text(suggestion.detail).font(.caption)
                                HStack {
                                    Link("Wikidata lead", destination: suggestion.wikidataURL)
                                    Link("Check official source", destination: suggestion.officialURL)
                                    Spacer()
                                    Button("Review tag") {
                                        tag = suggestion.kind
                                        reason = ""; evidenceURL = ""
                                        notice = "Confirm the primary source; enter the specific award or edition and its evidence URL."
                                    }
                                }.font(.caption)
                            }.padding(6).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                        }
                        if !film.tags.isEmpty {
                            Label("Archive priority: preserve the best available version; review before cleanup.", systemImage: "archivebox")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Picker("Tag", selection: $tag) { ForEach(CurationKind.allCases) { Text($0.rawValue).tag($0) } }
                        if let official = tag.officialSource {
                            Link("Open official source", destination: official)
                            Text(tag.evidenceGuidance).font(.caption).foregroundStyle(.secondary)
                        }
                        TextField("Reason / source confirmation", text: $reason)
                        TextField("Evidence URL (required for official distinctions)", text: $evidenceURL)
                        Button("Add curation tag") {
                            guard let value = CurationTag(kind: tag, reason: reason, url: evidenceURL.isEmpty ? nil : evidenceURL) else { notice = "A reason is required; official distinctions also need an appropriate source page."; return }
                            var next = film; next.tags.removeAll { $0.kind == tag }; next.tags.append(value); save(next)
                            reason = ""; evidenceURL = ""; notice = ""
                        }
                        Text("Official selections, awards and preservation distinctions are user-confirmed and source-linked. Wikidata leads are not verified tags. Other tags are personal curation, not awards.").font(.caption).foregroundStyle(.secondary)
                    }.padding(5)
                }
                if !notice.isEmpty { Text(notice).foregroundStyle(.orange).font(.callout) }
                GroupBox("File versions — unverified") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(film.versions) { version in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text("\(version.format) · \(ByteCountFormatter.string(fromByteCount: version.bytes, countStyle: .decimal))").fontWeight(.medium)
                                    Spacer()
                                    Button("Reveal in Finder") {
                                        guard version.path.hasPrefix("/"), FileManager.default.fileExists(atPath: version.path) else {
                                            notice = "Original file is unavailable. Reconnect its drive or NAS share."; return
                                        }
                                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: version.path)])
                                    }
                                }
                                Text(version.path).font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                            }
                        }
                        Text("Locations are retained even if a disk is disconnected. File equality has not been checked.").font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
                }
            }.padding(.trailing, 8)
        }
    }
}


private struct MovieCatalogRow: View {
    let film: Film
    let reveal: (MediaVersion) -> Void

    private var formatSummary: String {
        let size = ByteCountFormatter.string(fromByteCount: film.combinedBytes, countStyle: .decimal)
        return film.formatsLabel + " · " + size
    }

    private var kindSummary: String {
        var summary = "\(film.kind.rawValue) · \(film.versions.count) files"
        if let year = film.year { summary += " · \(year)" }
        return summary
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(film.catalogTitle).fontWeight(.medium).lineLimit(1)
                Text(formatSummary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(kindSummary).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            MovieCatalogRevealButton(versions: film.versions, reveal: reveal)
        }
        .contextMenu {
            MovieCatalogRevealItems(versions: film.versions, reveal: reveal)
        }
    }
}

private struct MovieCatalogRevealItems: View {
    let versions: [MediaVersion]
    let reveal: (MediaVersion) -> Void

    var body: some View {
        ForEach(versions) { version in
            Button(action: { reveal(version) }) {
                Text("Reveal " + version.path + " in Finder")
            }
        }
    }
}

private struct MovieCatalogRevealButton: View {
    let versions: [MediaVersion]
    let reveal: (MediaVersion) -> Void

    @ViewBuilder
    var body: some View {
        if let version = versions.first {
            if versions.count == 1 {
                Button(action: { reveal(version) }) {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Reveal original in Finder")
            } else {
                Menu {
                    MovieCatalogRevealItems(versions: versions, reveal: reveal)
                } label: {
                    Image(systemName: "folder")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Reveal a specific version in Finder")
            }
        }
    }
}
