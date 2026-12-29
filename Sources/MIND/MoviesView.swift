import AppKit
import SwiftUI
import MindCore

struct MoviesView: View {
    @Binding var reviewMovie: TopMovie?
    let onReviewClosed: () -> Void
    @State private var library = MovieLibrary()
    @State private var selected: UUID?
    @State private var search = ""
    @State private var groupBy = CatalogGrouping.kind
    @State private var kindFilter: MediaKind?
    @State private var formatFilter: String?
    @State private var largestFirst = false
    @State private var exclusiveBusy = false
    @State private var discoveringDrives = false
    @State private var indexStatus = ""
    @State private var matchingStatus = ""
    @AppStorage("mind.metadataPausedV3") private var matchingPaused = false
    @AppStorage("mind.autoIMDbRatings") private var autoIMDbRatings = false
    @State private var imdbRatingsIndex: IMDbRatingIndex?
    @State private var ratingsLoading = false
    @State private var ratingsStatus = ""
    // Curation is on by default because it uses the already-recognized IMDb ID.
    // The preference is persistent, and the user may pause or disable it.
    @AppStorage("mind.autoCuration") private var autoCuration = true
    @AppStorage("mind.curationPaused") private var curationPaused = false
    @State private var curating = false
    @State private var curationFailed = false
    @State private var curationStatus = ""
    @State private var curationDone = 0
    @State private var curationTotal = 0
    @State private var archiveIndex: WarnerArchiveIndex?
    @State private var archiveAttempted = false
    @State private var archiveStatus = ""
    // Imports and destructive catalog operations remain exclusive. Indexing and
    // matching can run together, committing fresh snapshots on the main actor.
    private var busy: Bool { exclusiveBusy || discoveringDrives || showDrivePicker || scanControl != nil || linking || ratingsLoading || curating }
    private var indexLocked: Bool { exclusiveBusy || discoveringDrives || scanControl != nil || showDrivePicker }
    private var matchingLocked: Bool { exclusiveBusy || linking }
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
    @State private var activeSource: String?
    @State private var scanTotal = 0
    @State private var scanFinished = 0
    @State private var scanCurrent = MovieScanProgressDisplay()
    @State private var scanSummaries: [ScanSummary] = []
    @AppStorage("mind.autoMetadataV2") private var autoMediaLinks = false
    @AppStorage("mind.metadataPromptedV2") private var metadataPrompted = false
    @State private var linking = false
    @State private var stopLinks = false
    @State private var linksDone = 0
    @State private var linksTotal = 0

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
        alert.informativeText = "This clears every indexed location, any pending scan checkpoint, confirmed identity, rating and curation tag from the current catalog. It never removes your media files or changes storage settings. You can save the current catalog as a local backup first."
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
            indexStatus = ""; matchingStatus = ""
            curationStatus = ""; curationDone = 0; curationTotal = 0
            linksDone = 0; linksTotal = 0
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
        do {
            try next.save()
            library = next
            offerAutomaticCuration()
            return true
        }
        catch { status = "Could not save library: \(error.localizedDescription)"; return false }
    }
    private func confirmReview(_ movie: TopMovie, _ candidate: TopMovieReviewCandidate) -> Bool {
        guard loaded, !loadFailed, !exclusiveBusy else { return false }
        var next = library
        guard next.confirmTopMovie(movie, candidate: candidate),
              let index = next.films.firstIndex(where: { $0.id == candidate.id }) else { return false }
        imdbRatingsIndex?.apply(to: &next.films[index])
        guard persist(next) else { return false }
        selected = candidate.id
        reviewMovie = nil
        return true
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
        guard !indexLocked, !loadFailed, loaded, library.indexJob == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "Select one or more movie folders or drives"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        startScan(panel.urls.map { MovieScanSource(folder: $0) })
    }
    private func selectDrives() {
        guard !indexLocked, !loadFailed, loaded, library.indexJob == nil else { return }
        discoveringDrives = true; indexStatus = "Discovering mounted external drives and NAS shares…"
        let overrides = UserDefaults.standard.dictionary(forKey: "mind.roles") as? [String: String] ?? [:]
        DispatchQueue.global(qos: .userInitiated).async {
            let discovery = Inventory.discover()
            let sources = MovieScanSource.drives(from: discovery.items, roleOverrides: overrides)
            DispatchQueue.main.async {
                driveSources = sources; driveNotices = discovery.notices
                discoveringDrives = false; indexStatus = "Choose drives to index."
                showDrivePicker = true
            }
        }
    }
    private func startScan(_ selectedSources: [MovieScanSource]) {
        guard !indexLocked, !loadFailed, loaded, library.indexJob == nil else { return }
        let job = MovieIndexJob(sources: selectedSources)
        guard !job.sources.isEmpty else { return }
        var next = library
        next.indexJob = job
        guard persist(next) else { return }
        resumeScan()
    }
    private func updateScanDisplay(_ job: MovieIndexJob) {
        scanTotal = job.sources.count
        scanFinished = job.finished
        scanSummaries = job.sources.compactMap { state in
            guard state.cursor != nil || state.lastError != nil else { return nil }
            let count = state.cursor?.videos ?? 0
            let errors = state.cursor?.unreadable ?? 0
            let suffix = state.lastError.map { " · " + $0 } ?? (state.complete ? " · complete" : " · checkpoint saved")
            return ScanSummary(id: state.id, text: "\(state.source.name): \(count.formatted()) videos · \(errors.formatted()) unreadable" + suffix,
                               warning: errors > 0 || state.lastError != nil || !state.complete)
        }
    }
    private func discardScan() {
        guard !indexLocked, library.indexJob != nil, !loadFailed else { return }
        let alert = NSAlert()
        alert.messageText = "Discard the unfinished indexing job?"
        alert.informativeText = "The saved resume position will be removed. Already indexed files, ratings and curation tags remain. The next index will start from the beginning of its selected locations."
        alert.addButton(withTitle: "Discard resume position")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        var next = library; next.indexJob = nil
        if persist(next) {
            scanSummaries = []; scanTotal = 0; scanFinished = 0
            indexStatus = "Resume position discarded. Existing catalog retained."
        }
    }
    private func resumeScan() {
        guard !indexLocked, !loadFailed, loaded, let initial = library.indexJob else { return }
        let control = MovieScanControl()
        scanControl = control
        stopping = false
        status = ""
        updateScanDisplay(initial)
        if autoMediaLinks && !matchingPaused { startLinkLookup() }
        Task { @MainActor in
            var failureSaving = false
            for index in initial.sources.indices {
                guard !control.isCancelled, !failureSaving, let state = library.indexJob?.sources[index] else { break }
                if state.complete { continue }
                activeSource = state.id
                scanCurrent = MovieScanProgressDisplay(visited: state.cursor?.visited ?? 0, videos: state.cursor?.videos ?? 0, unreadable: state.cursor?.unreadable ?? 0)
                indexStatus = "Indexing \(state.source.name) · \(scanFinished) of \(scanTotal) sources complete…"
                let walker = MovieIndexWalker(source: state.source, cursor: state.cursor)
                while !control.isCancelled {
                    do {
                        let batch = try await walker.nextBatch(control: control)
                        var next = library
                        next.merge(batch.files)
                        guard var job = next.indexJob else { failureSaving = true; break }
                        job.sources[index].cursor = batch.cursor
                        job.sources[index].lastError = nil
                        next.indexJob = job
                        // Atomic catalog + resume token: never advance the
                        // checkpoint without saving all files from its batch.
                        guard persist(next) else { failureSaving = true; break }
                        scanCurrent = MovieScanProgressDisplay(visited: batch.cursor.visited, videos: batch.cursor.videos, unreadable: batch.cursor.unreadable)
                        updateScanDisplay(job)
                        if selected == nil { selected = library.films.first?.id }
                        // Start on the first discovered movies, not at end of the scan.
                        if autoMediaLinks && !matchingPaused && !linking { startLinkLookup() }
                        if batch.cursor.isComplete { break }
                    } catch {
                        var next = library
                        if var job = next.indexJob {
                            job.sources[index].lastError = error.localizedDescription
                            next.indexJob = job
                            if persist(next) { updateScanDisplay(job) } else { failureSaving = true }
                        }
                        break
                    }
                }
                activeSource = nil
            }
            if !failureSaving, let job = library.indexJob {
                if job.complete {
                    var next = library; next.indexJob = nil
                    if persist(next) {
                        indexStatus = "Indexing finished. \(job.videos.formatted()) videos encountered · \(job.unreadable.formatted()) unreadable."
                    }
                } else {
                    indexStatus = control.isCancelled ? "Paused. Checkpoint saved; Resume indexing continues from here." : "Some sources remain unfinished. Reconnect any offline drives, then Resume indexing."
                }
            }
            scanControl = nil; activeSource = nil; stopping = false
            if failureSaving { indexStatus = "Indexing paused: catalog save failed. Resume to retry." }
            if !failureSaving, library.indexJob == nil { offerAutomaticMetadata() }
        }
    }
    private func allowLinkLookup() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Automatically identify your movies?"
        alert.informativeText = "MIND reads existing container metadata locally with FFprobe when available, and searches Apple’s public movie catalog first. If configured, TMDb is the fallback; Wikidata resolves cross-database IDs. Only candidate titles, release years and media identifiers are sent. Full paths and media contents stay local. High-confidence matches are attached to your catalog automatically; uncertain matches remain for review."
        alert.addButton(withTitle: "Enable automatic matching")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func offerAutomaticMetadata() {
        guard !matchingLocked, loaded, !loadFailed, !library.films.isEmpty, !matchingPaused else { return }
        if autoMediaLinks { startLinkLookup(); return }
        guard !metadataPrompted else { return }
        metadataPrompted = true
        if allowLinkLookup() { autoMediaLinks = true; startLinkLookup() }
    }

    private struct PreparedMetadata {
        let work: MovieMetadataWork
        let tags: EmbeddedMovieMetadata
        let apple: AppleMovieMetadata?
        let tmdb: TMDbMovieMetadata?
        let input: MediaLinkLookup.Input
    }

    private func startLinkLookup(retryUnmatched: Bool = false) {
        guard !matchingLocked, loaded, !loadFailed else { return }
        let pending = MovieMetadataQueue.pending(in: library, priority: selected, retryUnmatched: retryUnmatched)
        guard !pending.isEmpty || scanControl != nil else {
            matchingStatus = "All eligible movies have been checked. Use Retry unmatched to try again."
            return
        }
        if !autoMediaLinks {
            guard allowLinkLookup() else { return }
            autoMediaLinks = true; metadataPrompted = true
        }
        matchingPaused = false
        linking = true; stopLinks = false; linksDone = 0; linksTotal = pending.count
        status = ""
        matchingStatus = "Reading movie metadata…"
        let token = MetadataCredentials.token()
        Task { @MainActor in
            var failure = false
            var checked: [UUID: MovieMetadataWork] = [:]
            var attached = 0
            var suggested = 0
            var appleUnavailable = false
            var tmdbUnavailable = false
            var lastAppleRequest = Date.distantPast
            @MainActor
            func appleSearch(_ title: String, _ year: Int?, _ id: String?, _ country: String) async -> AppleMovieMetadata? {
                guard !stopLinks, !appleUnavailable else { return nil }
                let delay = 3.2 - Date().timeIntervalSince(lastAppleRequest)
                if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                guard !stopLinks else { return nil }
                lastAppleRequest = Date()
                do { return try await AppleMovieLookup.lookup(title: title, year: year, itunesID: id, country: country) }
                catch { appleUnavailable = true; return nil }
            }
            // Indexing may append movies or new versions while awaiting network
            // responses. Refresh the queue before every small batch.
            while !stopLinks && !failure {
                let pending = MovieMetadataQueue.pending(in: library, checked: checked, priority: selected, retryUnmatched: retryUnmatched)
                linksTotal = Set(pending).union(checked.keys).count
                linksDone = checked.count
                if pending.isEmpty {
                    if scanControl != nil {
                        matchingStatus = "Waiting for newly indexed movies…"
                        try? await Task.sleep(nanoseconds: 750_000_000)
                        continue
                    }
                    break
                }
                var prepared: [PreparedMetadata] = []
                for id in pending.prefix(4) {
                    guard !stopLinks, let film = library.films.first(where: { $0.id == id }) else { break }
                    let work = MovieMetadataWork(film)
                    matchingStatus = "Identifying \(film.title) · \(linksDone.formatted()) / \(linksTotal.formatted())"
                    let versions = film.versions
                    let tags = await Task.detached(priority: .utility) { EmbeddedMovieMetadata.inspect(versions) }.value
                    if stopLinks { break }
                    let title = MovieMetadataMatcher.cleanedTitle(tags.title ?? film.title)
                    let year = tags.year ?? film.year
                    let movieCandidate = film.kind == .movie || tags.imdbID != nil ||
                        tags.tmdbID != nil || tags.itunesID != nil || (tags.title != nil && year != nil) || MovieMetadataMatcher.hasMovieFolder(film)
                    var apple = film.appleMetadata
                    var tmdb = film.tmdbMetadata
                    if movieCandidate && !tags.conflicting && (MovieMetadataMatcher.plausibleTitle(title) || tags.itunesID != nil) {
                        if apple == nil {
                            apple = await appleSearch(title, year, tags.itunesID, "US")
                            if apple == nil && !appleUnavailable && tags.itunesID == nil {
                                apple = await appleSearch(title, year, nil, "DE")
                            }
                        }
                        if apple == nil, tmdb == nil, let token, !tmdbUnavailable, !stopLinks {
                            do { tmdb = try await TMDbMovieLookup.lookup(title: title, year: year, token: token) }
                            catch { tmdbUnavailable = true }
                        }
                    }
                    if stopLinks { break }
                    // If the scanner added/changed a version during probing,
                    // return this film to the queue rather than apply stale evidence.
                    guard let index = library.films.firstIndex(where: { $0.id == work.id }),
                          work.isCurrent(library.films[index]) else { continue }
                    var next = library
                    next.films[index].embeddedMetadata = tags
                    next.films[index].appleMetadata = apple
                    next.films[index].tmdbMetadata = tmdb
                    if movieCandidate, let input = MovieMetadataMatcher.input(film: film, tags: tags, apple: apple, tmdbMetadata: tmdb) {
                        prepared.append(PreparedMetadata(work: work, tags: tags, apple: apple, tmdb: tmdb, input: input))
                    } else {
                        next.films[index].externalMatches = []
                        next.films[index].metadataRevision = MovieMetadataMatcher.revision
                        imdbRatingsIndex?.apply(to: &next.films[index])
                        checked[id] = MovieMetadataWork(next.films[index])
                    }
                    guard persist(next) else { failure = true; break }
                }
                if failure { break }
                if !prepared.isEmpty {
                    do {
                        let found = try await MediaLinkLookup.lookup(prepared.map(\.input))
                        var next = library
                        for (entry, candidates) in zip(prepared, found) {
                            guard let index = next.films.firstIndex(where: { $0.id == entry.work.id }),
                                  entry.work.isCurrent(next.films[index]) else { continue }
                            var choices = candidates
                            if choices.isEmpty, let tmdb = entry.tmdb,
                               let imdb = tmdb.imdbID, entry.input.imdbID == imdb {
                                choices = [MediaLinkLookup.tmdbMatch(imdb: imdb, movie: tmdb)]
                            }
                            if MovieMetadataMatcher.apply(film: &next.films[index], matches: choices,
                                                          input: entry.input, tags: entry.tags, apple: entry.apple) { attached += 1 }
                            else if !choices.isEmpty && next.films[index].imdbID == nil { suggested += 1 }
                            imdbRatingsIndex?.apply(to: &next.films[index])
                            if autoCuration && !curationPaused, let archiveIndex, let tag = archiveIndex.tag(for: next.films[index]) {
                                AutomaticCuration.add(tag, to: &next.films[index])
                            }
                            checked[entry.work.id] = MovieMetadataWork(next.films[index])
                        }
                        guard persist(next) else { failure = true; break }
                    } catch {
                        matchingStatus = "Metadata matching paused: " + error.localizedDescription
                        failure = true; break
                    }
                }
                linksDone = checked.count
                matchingStatus = "\(linksDone.formatted()) / \(linksTotal.formatted()) checked · \(attached.formatted()) matched automatically · \(suggested.formatted()) to review"
                if !stopLinks && !failure { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            }
            if !failure {
                matchingStatus = stopLinks ? "Matching paused. Match metadata resumes unchecked titles." :
                    "Metadata matching finished · \(attached.formatted()) automatic identities · \(suggested.formatted()) to review."
                if appleUnavailable { matchingStatus += " Apple service unavailable; retry unmatched later." }
                if tmdbUnavailable { matchingStatus += " TMDb fallback unavailable; check token." }
            }
            if failure { matchingStatus = "Matching paused. " + (status.isEmpty ? matchingStatus : status) }
            if failure || stopLinks { matchingPaused = true }
            linking = false; stopLinks = false
        }
    }

    private func loadIMDbRatings(force: Bool = false) {
        guard loaded, !loadFailed, !exclusiveBusy, !ratingsLoading else { return }
        if !autoIMDbRatings {
            let alert = NSAlert()
            alert.messageText = "Enable automatic IMDb ratings?"
            alert.informativeText = "Download the official IMDb non-commercial ratings dataset for your own personal, non-commercial use. It stays on this Mac, is not distributed with MIND, and matches ratings by IMDb ID only. Review IMDb’s dataset terms before continuing. No movie titles, paths or media are uploaded."
            alert.addButton(withTitle: "Agree and download")
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Read dataset terms")
            let response = alert.runModal()
            if response == .alertThirdButtonReturn {
                NSWorkspace.shared.open(URL(string: "https://developer.imdb.com/non-commercial-datasets/")!)
                return
            }
            guard response == .alertFirstButtonReturn else { return }
            autoIMDbRatings = true
        }
        ratingsLoading = true
        ratingsStatus = "Loading IMDb ratings dataset…"
        Task { @MainActor in
            defer { ratingsLoading = false }
            do {
                let cache = try await IMDbRatingCache.loadOrRefresh(force: force)
                imdbRatingsIndex = cache
                var next = library
                var updated = 0
                for index in next.films.indices {
                    if cache.apply(to: &next.films[index]) { updated += 1 }
                }
                if updated > 0 && !persist(next) {
                    ratingsStatus = "IMDb ratings loaded, but catalog save failed. Refresh to retry."
                    return
                }
                ratingsStatus = "IMDb ratings: \(updated.formatted()) updated · dataset \(cache.recorded.formatted(date: .abbreviated, time: .omitted))"
            } catch {
                ratingsStatus = "IMDb ratings unavailable: " + error.localizedDescription
            }
        }
    }

    private func offerAutomaticCuration() {
        guard loaded, !loadFailed, !exclusiveBusy, !curating, autoCuration, !curationPaused, !curationFailed else { return }
        guard library.films.contains(where: AutomaticCuration.eligible) else { return }
        if !archiveAttempted || !AutomaticCuration.pending(in: library, priority: selected).isEmpty {
            startCuration()
        } else if curationStatus.isEmpty {
            curationStatus = "Curation up to date for recognized movies."
        }
    }

    private func startCuration(force: Bool = false) {
        guard loaded, !loadFailed, !exclusiveBusy, !curating else { return }
        guard library.films.contains(where: AutomaticCuration.eligible) else {
            curationStatus = "Waiting for recognized movies…"
            return
        }
        autoCuration = true
        curationPaused = false
        curationFailed = false
        curating = true
        curationDone = 0
        curationTotal = 0
        Task { @MainActor in
            defer { curating = false }
            if force {
                var next = library
                for index in next.films.indices { next.films[index].curationCheckpoint = nil }
                guard persist(next) else {
                    curationStatus = "Curation paused: could not save checkpoint."
                    curationPaused = true
                    return
                }
                archiveAttempted = false
            }
            if !archiveAttempted && !curationPaused && autoCuration {
                archiveAttempted = true
                curationStatus = "Loading Warner Archive's historical UCLA inventory…"
                do {
                    archiveIndex = try await WarnerArchiveIndex.load(force: force)
                    archiveStatus = "UCLA Warner Archive: \(archiveIndex?.count ?? 0) catalog titles"
                } catch {
                    archiveStatus = "UCLA archive unavailable · Refresh curation to retry"
                }
                if curationPaused || !autoCuration {
                    archiveAttempted = false
                }
                if !curationPaused && autoCuration, let archiveIndex {
                    // Local, exact title/year backfill of ALL recognized movies,
                    // including those already checked through Wikidata.
                    var next = library
                    var added = 0
                    for index in next.films.indices {
                        if let tag = archiveIndex.tag(for: next.films[index]),
                           AutomaticCuration.add(tag, to: &next.films[index]) { added += 1 }
                    }
                    if added > 0 && !persist(next) {
                        curationStatus = "Curation paused: could not save Warner Archive matches."
                        curationPaused = true
                        return
                    }
                }
            }
            var newTags = 0
            var consecutiveErrors = 0
            // Recompute after each request to include movies recognized while
            // indexing/matching is still progressing. No stale catalog snapshots.
            while autoCuration && !curationPaused {
                let pending = AutomaticCuration.pending(in: library, priority: selected)
                let total = Set(library.films.filter(AutomaticCuration.eligible).compactMap(\.imdbID)).count
                curationTotal = total
                curationDone = max(0, total - pending.count)
                guard !pending.isEmpty else { break }
                let ids = Array(pending.prefix(AutomaticCuration.batchSize))
                curationStatus = "Checking collections and distinctions · \(curationDone.formatted()) / \(total.formatted())"
                do {
                    let result = try await CurationLookup.lookupBatch(imdbIDs: ids)
                    var next = library
                    for index in next.films.indices {
                        guard let id = next.films[index].imdbID, let suggestions = result.suggestions[id], AutomaticCuration.eligible(next.films[index]) else { continue }
                        // Prefer the actual archive inventory over community data.
                        if let archiveIndex, let tag = archiveIndex.tag(for: next.films[index]),
                           AutomaticCuration.add(tag, to: &next.films[index]) { newTags += 1 }
                        newTags += AutomaticCuration.apply(imdbID: id, suggestions: suggestions, to: &next.films[index])
                        CurationLookup.applyReception(result.reception[id] ?? [], to: &next.films[index])
                    }
                    guard persist(next) else { throw MovieError.invalid("Could not save curation checkpoint.") }
                    consecutiveErrors = 0
                    curationDone = max(0, total - AutomaticCuration.pending(in: library).count)
                    curationStatus = "Curation · \(curationDone.formatted()) / \(total.formatted()) checked · \(newTags.formatted()) new tags"
                } catch {
                    consecutiveErrors += 1
                    if curationPaused || !autoCuration { break }
                    if consecutiveErrors >= 3 {
                        // Transient network errors block only this session.
                        // A fresh launch resumes automatically.
                        curationFailed = true
                        curationStatus = "Curation temporarily unavailable: " + error.localizedDescription + " · Check curation to retry"
                        return
                    }
                    curationStatus = "Curation service unavailable; retrying…"
                    try? await Task.sleep(nanoseconds: UInt64(consecutiveErrors * 8) * 1_000_000_000)
                    continue
                }
                // Respect the public query service; one small batch at a time.
                if !curationPaused && autoCuration {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
            if curationPaused || !autoCuration {
                curationStatus = "Curation paused · saved results retained."
            } else {
                curationStatus = "Curation up to date · \(curationDone.formatted()) recognized movies checked"
            }
        }
    }

    private var curationControls: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("Automatic curation", isOn: Binding(
                    get: { autoCuration },
                    set: { enabled in
                        autoCuration = enabled
                        curationPaused = !enabled
                        if enabled { offerAutomaticCuration() }
                    }
                )).toggleStyle(.checkbox).disabled(exclusiveBusy || curating)
                    .help("Check recognized IMDb IDs against public collection and award records. No file paths or media are sent.")
                if curating {
                    Button(curationPaused ? "Pausing…" : "Pause curation") { curationPaused = true }.disabled(curationPaused)
                } else {
                    Button("Check curation") { startCuration() }.disabled(exclusiveBusy || loadFailed || !loaded)
                    Button("Refresh curation") { startCuration(force: true) }.disabled(exclusiveBusy || loadFailed || !loaded)
                }
                Spacer()
                Text("\(library.films.filter { !$0.tags.isEmpty }.count.formatted()) tagged").font(.caption).foregroundStyle(.secondary)
            }
            if curating && curationTotal > 0 {
                ProgressView(value: Double(curationDone), total: Double(max(1, curationTotal)))
            }
            if !curationStatus.isEmpty { Text(curationStatus).font(.caption).foregroundStyle(.secondary) }
            if !archiveStatus.isEmpty { Text(archiveStatus).font(.caption2).foregroundStyle(.secondary) }
        }
    }

    private var metadataControls: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Button { startLinkLookup() } label: { Label("Match metadata", systemImage: "sparkles") }
                    .disabled(matchingLocked || loadFailed || !loaded || (library.films.isEmpty && scanControl == nil))
                Button("Retry unmatched") { startLinkLookup(retryUnmatched: true) }
                    .disabled(matchingLocked || loadFailed || !loaded || (library.films.isEmpty && scanControl == nil))
                Toggle("Automatic matching", isOn: Binding(
                    get: { autoMediaLinks },
                    set: { value in
                        if !value { autoMediaLinks = false; matchingPaused = true; if linking { stopLinks = true } }
                        else if allowLinkLookup() { autoMediaLinks = true; metadataPrompted = true; matchingPaused = false; startLinkLookup() }
                    }
                )).toggleStyle(.checkbox).disabled(exclusiveBusy)
                Button("TMDb token…") {
                    if let message = MetadataCredentials.configure() { status = message }
                }.disabled(matchingLocked)
                Spacer()
            }
            if linking {
                HStack {
                    ProgressView(value: Double(linksDone), total: Double(max(1, linksTotal)))
                    Text("\(linksDone)/\(linksTotal)").font(.caption.monospacedDigit())
                    Button(stopLinks ? "Pausing…" : "Pause matching") { matchingPaused = true; stopLinks = true }.disabled(stopLinks)
                }
            }
            if !matchingStatus.isEmpty {
                Text(matchingStatus).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var ratingsControls: some View {
        HStack {
            Button(autoIMDbRatings ? "Refresh IMDb ratings" : "Enable IMDb ratings") {
                loadIMDbRatings(force: autoIMDbRatings)
            }.disabled(exclusiveBusy || ratingsLoading || loadFailed || !loaded)
            if ratingsLoading { ProgressView().controlSize(.small) }
            if !ratingsStatus.isEmpty {
                Text(ratingsStatus).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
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
        exclusiveBusy = true; status = "Reading local IMDb datasets. Large files can take a few minutes…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try IMDbImport.enrich(current, basics: basics, ratings: ratings) }
            DispatchQueue.main.async {
                exclusiveBusy = false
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
        exclusiveBusy = true; status = "Reading local evidence…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try CurationImport.enrich(current, from: url) }
            DispatchQueue.main.async {
                exclusiveBusy = false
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
                    Button(action: selectDrives) { Label("Index drives", systemImage: "externaldrive.badge.plus") }.disabled(indexLocked || loadFailed || !loaded || library.indexJob != nil)
                    Button(action: selectFolders) { Label("Index folders", systemImage: "folder.badge.plus") }.disabled(indexLocked || loadFailed || !loaded || library.indexJob != nil)
                    Button(action: importIMDb) { Label("Import IMDb", systemImage: "tray.and.arrow.down") }.disabled(busy || loadFailed || library.films.isEmpty)
                    Button(action: importCuration) { Label("Import curation", systemImage: "list.bullet.rectangle") }.disabled(busy || loadFailed || library.films.isEmpty)
                    Link("IMDb datasets", destination: URL(string: "https://developer.imdb.com/non-commercial-datasets/")!)
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                }
                if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
                if !indexStatus.isEmpty { Text(indexStatus).font(.caption).foregroundStyle(.secondary) }
                if let control = scanControl {
                    HStack {
                        ProgressView(value: Double(scanFinished), total: Double(max(1, scanTotal)))
                        Text("\(scanFinished)/\(scanTotal) sources").font(.caption.monospacedDigit())
                        Button(stopping ? "Pausing…" : "Pause indexing") { stopping = true; control.cancel() }.disabled(stopping)
                    }
                    Text("\(scanCurrent.visited.formatted()) entries checked · \(scanCurrent.videos.formatted()) videos · \(scanCurrent.unreadable.formatted()) unreadable (current source)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if library.indexJob != nil && scanControl == nil {
                    HStack {
                        Button(action: resumeScan) { Label("Resume indexing", systemImage: "play.fill") }
                            .disabled(indexLocked || loadFailed)
                        Button("Discard resume position…", action: discardScan).disabled(indexLocked || loadFailed)
                        Text("\(scanFinished) of \(scanTotal) sources complete").font(.caption).foregroundStyle(.secondary)
                    }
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
                metadataControls
                ratingsControls
                curationControls
                Divider()
                if let selected, let film = library.films.first(where: { $0.id == selected }) {
                    FilmEditor(film: film, editingLocked: busy || loadFailed, imdbCacheLoaded: imdbRatingsIndex != nil) { edited in
                        guard !busy, !loadFailed else { return }
                        if let index = library.films.firstIndex(where: { $0.id == edited.id }) {
                            var next = library; next.films[index] = edited
                            imdbRatingsIndex?.apply(to: &next.films[index])
                            if autoCuration && !curationPaused, let archiveIndex, let tag = archiveIndex.tag(for: next.films[index]) {
                                AutomaticCuration.add(tag, to: &next.films[index])
                            }
                            persist(next)
                        }
                    }.id(film.id.uuidString + "|" + (film.year.map(String.init) ?? ""))
                } else {
                    Spacer()
                    Text("No film selected").font(.title2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    Text("Index connected drives or selected folders. Index filenames and file sizes, then identify movies using read-only metadata.").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    Spacer()
                }
                Text("Information courtesy of IMDb (https://www.imdb.com). Used with permission. Local personal-use imports only.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding(16)
        }
        .sheet(item: $reviewMovie, onDismiss: onReviewClosed) { movie in
            TopMovieReviewSheet(movie: movie, candidates: MovieOwnership(library: library).reviewCandidates(for: movie),
                                ready: loaded, canConfirm: !loadFailed && !exclusiveBusy,
                                confirm: { confirmReview(movie, $0) }, close: { reviewMovie = nil })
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
            do {
                library = try MovieLibrary.load(); selected = library.films.first?.id
                if !library.films.isEmpty { status = "" }
                if autoIMDbRatings { loadIMDbRatings() }
                if let job = library.indexJob {
                    updateScanDisplay(job)
                    indexStatus = "An unfinished indexing job was saved. Resume indexing to continue."
                }
                offerAutomaticMetadata()
                offerAutomaticCuration()
            }
            catch { loadFailed = true; status = "Library could not be read; editing disabled to protect the existing file. \(error.localizedDescription)" }
        }
    }
}

struct FilmEditor: View {
    let film: Film
    let editingLocked: Bool
    let imdbCacheLoaded: Bool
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

    init(film: Film, editingLocked: Bool = false, imdbCacheLoaded: Bool = false, save: @escaping (Film) -> Void) {
        self.film = film; self.save = save
        self.editingLocked = editingLocked; self.imdbCacheLoaded = imdbCacheLoaded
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
            next.externalMatches = nil
            next.embeddedMetadata = nil
            next.appleMetadata = nil
            next.tmdbMetadata = nil
            next.metadataRevision = nil
            next.identitySource = nil
            next.imdbID = nil
            next.ratings = []
            next.tags = []
            next.curationCheckpoint = nil
            clearCurationLookup()
        }
        next.title = clean; next.year = parsed
        save(next)
    }
    private func providerLink(_ kind: RatingSource) -> URL? {
        guard let id = film.imdbID else { return nil }
        if kind == .imdb { return URL(string: "https://www.imdb.com/title/\(id)/") }
        let name = kind == .letterboxd ? "Letterboxd" : "Rotten Tomatoes"
        return film.externalMatches?.first(where: { $0.imdbID == id })?.links.first(where: { $0.id == name })?.url
    }

    private func absentRatingLabel(_ kind: RatingSource) -> String {
        guard film.imdbID != nil else { return "Identify movie first" }
        switch kind {
        case .imdb: return imdbCacheLoaded ? "No score in dataset" : "IMDb cache not loaded"
        case .letterboxd: return "No score available"
        case .rtCritics, .rtAudience: return "No score available"
        }
    }

    private var reception: some View {
        GroupBox("Public reception") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(RatingSource.allCases) { kind in
                    HStack {
                        Text(kind.rawValue)
                        Spacer()
                        if let value = film.ratings.first(where: { $0.source == kind }) {
                            VStack(alignment: .trailing) {
                                if let url = URL(string: value.url) {
                                    Link(String(format: "%.1f / %.0f", value.value, kind.maximum), destination: url)
                                }
                                Text("\(value.provenance) · \(value.recorded.formatted(date: .abbreviated, time: .omitted))" + (value.votes.map { " · \($0.formatted()) votes" } ?? ""))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Button(role: .destructive) {
                                var next = film; next.ratings.removeAll { $0.source == kind }; save(next)
                            } label: { Image(systemName: "xmark.circle") }
                                .buttonStyle(.borderless).disabled(editingLocked || (kind == .imdb && imdbCacheLoaded))
                        } else {
                            Text(absentRatingLabel(kind)).foregroundStyle(.secondary)
                            if let url = providerLink(kind) { Link("Open", destination: url) }
                        }
                    }
                }
                Divider()
                Picker("Source", selection: $source) {
                    ForEach(RatingSource.allCases.filter { $0 != .imdb }) { Text($0.rawValue).tag($0) }
                }.disabled(editingLocked)
                HStack {
                    TextField("Score / \(Int(source.maximum))", text: $score).frame(width: 130)
                    TextField(providerLink(source) == nil ? "Direct HTTPS movie page" : "Movie page (optional)", text: $ratingURL)
                    Button("Add score") {
                        guard let value = Double(score.replacingOccurrences(of: ",", with: ".")),
                              let rating = FilmRating(source: source, value: value, url: ratingURL.isEmpty ? (providerLink(source)?.absoluteString ?? "") : ratingURL) else { notice = "Enter a score within the source's range and a link on its official domain."; return }
                        var next = film; next.setRating(rating); save(next); score = ""; ratingURL = ""; notice = ""
                    }.disabled(source == .imdb)
                }.disabled(editingLocked)
                Text("IMDb uses its official local dataset. Letterboxd and Tomatometer use dated Wikidata scores when available; other scores may be entered manually.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(5)
        }
    }

    private var curationDetail: some View {
    GroupBox("Cultural & archival value") {
        VStack(alignment: .leading, spacing: 8) {
            if let stamp = film.curationCheckpoint, stamp.imdbID == film.imdbID {
                Text("Automatically checked " + stamp.checked.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(.secondary)
            } else if film.imdbID != nil {
                Text("Waiting for automatic curation.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(film.tags) { existing in
                HStack(alignment: .top) {
                    VStack(alignment: .leading) {
                        Text(existing.kind.rawValue).fontWeight(.medium)
                        Text(existing.reason).font(.callout)
                        if let provenance = existing.provenance {
                            Text(provenance).font(.caption2).foregroundStyle(.secondary)
                        }
                        HStack {
                            if let text = existing.url, let url = URL(string: text) {
                                Link(existing.isAutomatic ? "Evidence" : "User-supplied evidence", destination: url)
                            }
                            if let text = existing.officialURL, let url = URL(string: text) {
                                Link("Official collection / award", destination: url)
                            }
                        }.font(.caption)
                    }
                    Spacer()
                    Button(role: .destructive) { var next = film; next.tags.removeAll { $0.kind == existing.kind }; save(next) } label: { Image(systemName: "xmark.circle") }.buttonStyle(.borderless).disabled(editingLocked)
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
            Picker("Tag", selection: $tag) { ForEach(CurationKind.allCases) { Text($0.rawValue).tag($0) } }.disabled(editingLocked)
            if let official = tag.officialSource {
                Link("Open official source", destination: official)
                Text(tag.evidenceGuidance).font(.caption).foregroundStyle(.secondary)
            }
            TextField("Reason / source confirmation", text: $reason).disabled(editingLocked)
            TextField("Evidence URL (required for official distinctions)", text: $evidenceURL).disabled(editingLocked)
            Button("Add curation tag") {
                guard let value = CurationTag(kind: tag, reason: reason, url: evidenceURL.isEmpty ? nil : evidenceURL) else { notice = "A reason is required; official distinctions also need an appropriate source page."; return }
                var next = film; next.tags.removeAll { $0.kind == tag }; next.tags.append(value); save(next)
                reason = ""; evidenceURL = ""; notice = ""
            }.disabled(editingLocked)
            Text("Automatic tags link to evidence and distinguish archive inventories from community data. Missing tags do not establish non-membership. A collection tag refers to the movie, not the edition of your local file.").font(.caption).foregroundStyle(.secondary)
        }.padding(5)
    }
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
                }.disabled(editingLocked)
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
                .disabled(editingLocked)
                .alert("Change film identity?", isPresented: $pendingIdentityReset) {
                    Button("Change and clear attached metadata", role: .destructive) {
                        applyIdentity(title.trimmingCharacters(in: .whitespacesAndNewlines), Int(year))
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("Existing scores, curation tags and the IMDb identity will be cleared to prevent misattribution. Video files will not be modified.") }
                if let id = film.imdbID { Link((film.identitySource ?? "Verified by you") + ": " + id, destination: URL(string: "https://www.imdb.com/title/\(id)/")!) }
                if !film.candidates.isEmpty {
                    GroupBox("Suggested IMDb identities — confirm before assigning ratings") {
                        ForEach(film.candidates) { match in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("\(match.title) (\(match.year))")
                                    Text(match.imdbID + (match.rating.map { String(format: " · %.1f/10", $0.value) } ?? "")).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Confirm") { var next = film; next.accept(match); save(next) }.disabled(editingLocked)
                            }
                        }
                    }
                }
                MediaLinkSuggestions(film: film, editingLocked: editingLocked, save: save)
                reception
                curationDetail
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
                if let first = film.tags.first {
                    Text(first.kind.rawValue + (film.tags.count > 1 ? " +\(film.tags.count - 1)" : ""))
                        .font(.caption2.weight(.medium)).foregroundStyle(Color.accentColor).lineLimit(1)
                }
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


