import Foundation

public enum RatingSource: String, Codable, CaseIterable, Identifiable {
    case imdb = "IMDb"
    case rtCritics = "Rotten Tomatoes · critics"
    case rtAudience = "Rotten Tomatoes · audience"
    case letterboxd = "Letterboxd"
    public var id: String { rawValue }
    public var maximum: Double {
        switch self { case .imdb: return 10; case .rtCritics, .rtAudience: return 100; case .letterboxd: return 5 }
    }
    public func accepts(_ value: Double) -> Bool { value.isFinite && value >= 0 && value <= maximum }
    public func acceptsURL(_ text: String) -> Bool {
        guard let url = URL(string: text), url.scheme == "https", let host = url.host?.lowercased() else { return false }
        let domain: String
        switch self { case .imdb: domain = "imdb.com"; case .rtCritics, .rtAudience: domain = "rottentomatoes.com"; case .letterboxd: domain = "letterboxd.com" }
        return host == domain || host.hasSuffix("." + domain)
    }
}

public struct FilmRating: Codable, Equatable, Identifiable {
    public var id: String { source.id }
    public let source: RatingSource
    public let value: Double
    public let votes: Int?
    public let url: String
    public let recorded: Date
    public let provenance: String
    public init?(source: RatingSource, value: Double, votes: Int? = nil, url: String, provenance: String = "User-entered", recorded: Date = Date()) {
        guard source.accepts(value), source.acceptsURL(url), votes.map({ $0 >= 0 }) ?? true else { return nil }
        self.source = source; self.value = value; self.votes = votes
        self.url = url; self.provenance = provenance; self.recorded = recorded
    }
}

public enum CurationKind: String, Codable, CaseIterable, Identifiable {
    case history = "Historically significant"
    case cinematography = "Outstanding cinematography"
    case filmHistory = "Important in film history"
    case innovation = "Artistic innovation"
    case documentary = "Historical documentation"
    case education = "Educational value"
    case rare = "Rare edition / restoration"
    case valuable = "MIND · Cultural value"
    case fbw = "FBW · Prädikat wertvoll"
    case fbwSpecial = "FBW · Prädikat besonders wertvoll"
    case registry = "National Film Registry"
    case criterion = "Criterion Collection"
    case criterionCatalog = "Criterion · catalog listing"
    case warnerArchive = "Warner Archive Collection"
    case mastersOfCinema = "Masters of Cinema"
    case arrowVideo = "Arrow Video"
    case kinoClassics = "Kino Lorber Studio Classics"
    case shoutSelect = "Shout Select"
    case bfiFlipside = "BFI Flipside"
    case bfiCritics = "Sight & Sound · Critics’ poll"
    case bfiDirectors = "Sight & Sound · Directors’ poll"
    case academyWinner = "Academy Awards · Winner"
    case academyNomination = "Academy Awards · Nomination"
    case academyCinematography = "Academy Awards · Cinematography"
    case cannesPalme = "Cannes · Palme d’Or"
    case cannesAward = "Cannes · Other award"
    case veniceGoldenLion = "Venice · Golden Lion"
    case veniceAward = "Venice · Other award"
    case berlinGoldenBear = "Berlinale · Golden Bear"
    case berlinAward = "Berlinale · Other award"
    public var id: String { rawValue }
    public var officialDomain: String? {
        switch self {
        case .fbw, .fbwSpecial: return "fbw-filmbewertung.com"
        case .registry: return "loc.gov"
        case .criterion, .criterionCatalog: return "criterion.com"
        case .warnerArchive: return "warnerbros.com"
        case .mastersOfCinema: return "eurekavideo.co.uk"
        case .arrowVideo: return "arrowfilms.com"
        case .kinoClassics: return "kinolorber.com"
        case .shoutSelect: return "shoutfactory.com"
        case .bfiFlipside: return "bfi.org.uk"
        case .bfiCritics, .bfiDirectors: return "bfi.org.uk"
        case .academyWinner, .academyNomination, .academyCinematography: return "oscars.org"
        case .cannesPalme, .cannesAward: return "festival-cannes.com"
        case .veniceGoldenLion, .veniceAward: return "labiennale.org"
        case .berlinGoldenBear, .berlinAward: return "berlinale.de"
        default: return nil
        }
    }
    public var officialSource: URL? {
        let address: String
        switch self {
        case .fbw, .fbwSpecial: address = "https://www.fbw-filmbewertung.com/"
        case .registry: address = "https://www.loc.gov/programs/national-film-preservation-board/film-registry/"
        case .criterion, .criterionCatalog: address = "https://www.criterion.com/shop/browse/list?popular=criterion"
        case .warnerArchive: address = "https://www.warnerbros.com/collections/warner-archive"
        case .mastersOfCinema: address = "https://eurekavideo.co.uk/"
        case .arrowVideo: address = "https://www.arrowfilms.com/"
        case .kinoClassics: address = "https://kinolorber.com/"
        case .shoutSelect: address = "https://shoutfactory.com/"
        case .bfiFlipside: address = "https://www.bfi.org.uk/"
        case .bfiCritics, .bfiDirectors: address = "https://www.bfi.org.uk/news/revealed-results-2022-sight-sound-greatest-films-all-time-poll"
        case .academyWinner, .academyNomination, .academyCinematography: address = "https://awardsdatabase.oscars.org/"
        case .cannesPalme, .cannesAward: address = "https://www.festival-cannes.com/en/retrospective/awards/"
        case .veniceGoldenLion, .veniceAward: address = "https://www.labiennale.org/en/cinema"
        case .berlinGoldenBear, .berlinAward: address = "https://www.berlinale.de/en/archive/archive-overview/welcome.html"
        default: return nil
        }
        return URL(string: address)
    }
    public var evidenceGuidance: String {
        switch self {
        case .criterion: return "Confirm a Criterion Collection release (not just streaming or a film page). Record the edition and spine number if available. This does not identify your local file’s edition."
        case .criterionCatalog: return "Confirm the film's Criterion catalog page. A listing is not proof of a numbered disc release."
        case .warnerArchive, .mastersOfCinema, .arrowVideo, .kinoClassics, .shoutSelect, .bfiFlipside:
            return "Confirm a release under the exact label; the local file's edition is unknown."
        case .bfiCritics, .bfiDirectors: return "Record poll year and position; distinguish the critics’ poll from the directors’ poll."
        case .academyWinner, .academyNomination, .academyCinematography: return "Record ceremony year, category, winner or nominee, and credited recipient if applicable."
        case .cannesPalme, .cannesAward, .veniceGoldenLion, .veniceAward, .berlinGoldenBear, .berlinAward: return "Record festival year and exact prize. Selection or competition entry alone is not an award."
        case .registry: return "Record induction year and the official registry entry."
        case .fbw, .fbwSpecial: return "Confirm the exact official FBW distinction on the film page."
        default: return "Explain why this film merits preservation."
        }
    }

}
public struct CurationTag: Codable, Equatable, Identifiable {
    public var id: String { kind.id }
    public let kind: CurationKind
    public let reason: String
    public let url: String?
    public let recorded: Date
    // Optional for compatibility with existing user-reviewed catalog entries.
    public let provenance: String?
    public let officialURL: String?
    public var isAutomatic: Bool { provenance != nil }
    public init?(kind: CurationKind, reason: String, url: String?) {
        guard !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let domain = kind.officialDomain {
            guard let url, let link = URL(string: url), link.scheme == "https",
                  let host = link.host?.lowercased(), host == domain || host.hasSuffix("." + domain),
                  (!link.path.isEmpty && link.path != "/") || (link.query?.isEmpty == false) else { return nil }
        } else if let url, !url.isEmpty {
            guard let link = URL(string: url), link.scheme == "https", link.host != nil else { return nil }
        }
        if (kind == .criterion || kind == .criterionCatalog), let url, let link = URL(string: url), !link.path.hasPrefix("/films/") { return nil }
        self.kind = kind; self.reason = reason; self.url = url; self.recorded = Date()
        self.provenance = nil; self.officialURL = nil
    }

    /// Internal evidence factories use known source URLs, rather than passing
    /// community data off as a user's primary-source confirmation.
    init(automatic kind: CurationKind, reason: String, evidence: URL, official: URL?, provenance: String) {
        self.kind = kind; self.reason = reason; self.url = evidence.absoluteString
        self.recorded = Date(); self.provenance = provenance
        self.officialURL = official?.absoluteString
    }
}

public enum MediaKind: String, Codable, CaseIterable, Identifiable {
    case movie = "Movie"
    case tvSeries = "TV series"
    case clip = "Clip"
    case unknown = "Unknown"
    public var id: String { rawValue }

    /// Filename/parent-folder hints, not content analysis.
    public static func hint(for path: String) -> MediaKind {
        let url = URL(fileURLWithPath: path)
        let stem = url.deletingPathExtension().lastPathComponent
        if stem.range(of: #"(?i)(?:^|[^a-z0-9])(?:trailer|teaser|sample|clip|featurette)(?:$|[^a-z0-9])"#, options: .regularExpression) != nil { return .clip }
        if stem.range(of: #"(?i)(?:^|[^a-z0-9])(?:s[0-9]{1,3}e[0-9]{1,3}|[0-9]{1,2}x[0-9]{1,3})(?:$|[^0-9])"#, options: .regularExpression) != nil { return .tvSeries }
        let folders = url.deletingLastPathComponent().pathComponents
        if folders.contains(where: { $0.range(of: #"(?i)^(season[ ._-]*[0-9]+|tv[ ._-]*(shows|series))$"#, options: .regularExpression) != nil }) { return .tvSeries }
        return .unknown
    }
}
public enum CatalogGrouping: String, CaseIterable, Identifiable {
    case title = "Title"
    case kind = "Media kind"
    case format = "File type"
    case size = "Combined size"
    case volume = "Volume"
    public var id: String { rawValue }
    public static let sizeBuckets = ["Under 1 GB", "1–5 GB", "5–20 GB", "20–50 GB", "50 GB and up"]
    public func key(for film: Film) -> String {
        switch self {
        case .title: return "All media"
        case .kind: return film.kind.rawValue
        case .format: return film.formatsLabel
        case .size:
            let size = film.combinedBytes
            let thresholds: [Int64] = [1_000_000_000, 5_000_000_000, 20_000_000_000, 50_000_000_000]
            return Self.sizeBuckets[thresholds.firstIndex(where: { size < $0 }) ?? thresholds.count]
        case .volume: return film.volumesLabel
        }
    }
    public func ordered(_ keys: [String]) -> [String] {
        let order: [String]
        switch self {
        case .kind: order = MediaKind.allCases.map(\.rawValue)
        case .size: order = Self.sizeBuckets
        default: return keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        return order.filter { keys.contains($0) }
    }
}

public struct MediaVersion: Codable, Equatable, Identifiable, Sendable {
    public var id: String { path }
    public let path: String
    public let bytes: Int64
    public let modified: Date?
    public var format: String { URL(fileURLWithPath: path).pathExtension.uppercased() }
    public init(path: String, bytes: Int64, modified: Date? = nil) {
        self.path = path; self.bytes = bytes; self.modified = modified
    }
}
public struct FilmMatch: Codable, Equatable, Identifiable {
    public var id: String { imdbID }
    public let imdbID: String
    public let title: String
    public let year: Int
    public var rating: FilmRating?
    public init(imdbID: String, title: String, year: Int, rating: FilmRating? = nil) {
        self.imdbID = imdbID; self.title = title; self.year = year; self.rating = rating
    }
}
public struct Film: Codable, Equatable, Identifiable {
    public let id: UUID
    public var title: String
    public var year: Int?
    public var imdbID: String?
    public var versions: [MediaVersion]
    public var ratings: [FilmRating]
    public var tags: [CurationTag]
    public var candidates: [FilmMatch]
    /// nil = not looked up, [] = checked without a match.
    public var externalMatches: [ExternalFilmMatch]?
    public var embeddedMetadata: EmbeddedMovieMetadata?
    public var appleMetadata: AppleMovieMetadata?
    public var tmdbMetadata: TMDbMovieMetadata?
    public var metadataRevision: Int?
    public var curationCheckpoint: AutomaticCurationCheckpoint?
    public var identitySource: String?
    public var kindOverride: MediaKind?
    public var kind: MediaKind { kindOverride ?? inferredKind }
    public var catalogTitle: String {
        if (kind == .tvSeries || kind == .clip), let version = versions.first, versions.count == 1, kindOverride == nil {
            return URL(fileURLWithPath: version.path).deletingPathExtension().lastPathComponent
        }
        return title
    }
    public var inferredKind: MediaKind {
        let hints = Set(versions.map { MediaKind.hint(for: $0.path) }.filter { $0 != .unknown })
        if hints.count > 1 { return .unknown }
        if let hint = hints.first { return hint }
        if imdbID != nil { return .movie }
        // A plausible non-numeric title with year is a candidate, not an identification.
        let clean = MovieIdentity.normalize(title).replacingOccurrences(of: #"(?i)\b[0-9]{3,4}[pi]\b"#, with: "", options: .regularExpression)
        return year != nil && clean.rangeOfCharacter(from: .letters) != nil ? .movie : .unknown
    }
    public var combinedBytes: Int64 { versions.reduce(0) { sum, version in
        let (total, overflow) = sum.addingReportingOverflow(max(0, version.bytes))
        return overflow ? Int64.max : total
    } }
    public var formatsLabel: String {
        let formats = Set(versions.map(\.format).filter { !$0.isEmpty }).sorted()
        return formats.isEmpty ? "Unknown format" : formats.joined(separator: " + ")
    }
    public var volumesLabel: String {
        let volumes = Set(versions.map { version -> String in
            let parts = URL(fileURLWithPath: version.path).pathComponents
            return parts.count > 2 && parts[1] == "Volumes" ? parts[2] : "Local folders"
        })
        return volumes.count == 1 ? volumes.first! : volumes.isEmpty ? "Unknown volume" : "Multiple volumes"
    }
    public init(title: String, year: Int?, versions: [MediaVersion]) {
        self.id = UUID(); self.title = title; self.year = year; self.versions = versions
        self.ratings = []; self.tags = []; self.candidates = []; self.kindOverride = nil
    }
    public mutating func setRating(_ rating: FilmRating) {
        ratings.removeAll { $0.source == rating.source }
        ratings.append(rating)
    }
    public mutating func accept(_ match: FilmMatch) {
        if imdbID != match.imdbID {
            ratings.removeAll { $0.source == .imdb }
            tags.removeAll { $0.isAutomatic }
            curationCheckpoint = nil
        }
        if let matches = externalMatches, !matches.contains(where: { $0.imdbID == match.imdbID }) { externalMatches = nil }
        imdbID = match.imdbID
        identitySource = nil
        if let rating = match.rating { setRating(rating) }
        candidates = []
    }
}

public enum MovieIdentity {
    public static func normalize(_ title: String) -> String {
        title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    public static func key(_ title: String, _ year: Int?) -> String? {
        guard let year else { return nil }
        let name = normalize(title)
        return name.isEmpty ? nil : "\(name)|\(year)"
    }
    public static func parse(_ file: String) -> (title: String, year: Int?) {
        let stem = URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
        let regex = try! NSRegularExpression(pattern: "(?<![0-9])(18[89][0-9]|19[0-9]{2}|20[0-9]{2})(?![0-9])")
        let source = stem as NSString
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".-_(["))
        for match in regex.matches(in: stem, range: NSRange(location: 0, length: source.length)) {
            let prefix = source.substring(to: match.range.location).trimmingCharacters(in: trim)
            guard !prefix.isEmpty, let year = Int(source.substring(with: match.range)), year <= Calendar.current.component(.year, from: Date()) + 1 else { continue }
            return (prefix.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " "), year)
        }
        return (stem.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " "), nil)
    }
    public static func validIMDbID(_ id: String) -> Bool {
        id.range(of: "^tt[0-9]{7,}$", options: .regularExpression) != nil
    }
}

public struct MovieLibrary: Codable, Equatable {
    public static let didSaveNotification = Notification.Name("MIND.MovieLibrary.didSave")
    public var films: [Film] = []
    public var indexJob: MovieIndexJob?
    public init() {}
    public mutating func merge(_ files: [MediaVersion]) {
        var pathIndex: [String: (Int, Int)] = [:]
        var keyIndex: [String: [Int]] = [:]
        for (i, film) in films.enumerated() {
            for (j, version) in film.versions.enumerated() { pathIndex[version.path] = (i, j) }
            if film.kind != .tvSeries && film.kind != .clip, let key = MovieIdentity.key(film.title, film.year) { keyIndex[key, default: []].append(i) }
        }
        for file in files {
            if let (i, j) = pathIndex[file.path] {
                if films[i].versions[j] != file {
                    films[i].versions[j] = file
                    // A changed file may contain new identity evidence.
                    films[i].metadataRevision = nil
                }
                continue
            }
            let parsed = MovieIdentity.parse(file.path)
            let hint = MediaKind.hint(for: file.path)
            let key = hint == .tvSeries || hint == .clip ? nil : MovieIdentity.key(parsed.title, parsed.year)
            let matches = key.flatMap { keyIndex[$0] } ?? []
            if matches.count == 1, let i = matches.first {
                pathIndex[file.path] = (i, films[i].versions.count)
                films[i].versions.append(file)
                films[i].metadataRevision = nil
            } else {
                let i = films.count
                films.append(Film(title: parsed.title, year: parsed.year, versions: [file]))
                pathIndex[file.path] = (i, 0)
                if let key { keyIndex[key, default: []].append(i) }
            }
        }
    }
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MIND/movies.json")
    }
    public static func load(from url: URL = defaultURL) throws -> MovieLibrary {
        guard FileManager.default.fileExists(atPath: url.path) else { return MovieLibrary() }
        return try JSONDecoder().decode(MovieLibrary.self, from: Data(contentsOf: url))
    }
    /// Replaces only the local catalog with an empty index. A requested backup
    /// preserves the original bytes, including an unreadable or older catalog.
    @discardableResult
    public static func resetIndex(makeBackup: Bool, at url: URL = defaultURL) throws -> URL? {
        var backup: URL?
        if makeBackup && FileManager.default.fileExists(atPath: url.path) {
            let target = url.deletingLastPathComponent().appendingPathComponent("movies-backup-" + UUID().uuidString + ".json")
            try FileManager.default.copyItem(at: url, to: target)
            backup = target
        }
        try MovieLibrary().save(to: url)
        return backup
    }
    public func save(to url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
        if url == Self.defaultURL { NotificationCenter.default.post(name: Self.didSaveNotification, object: nil) }
    }
}

public struct MovieScanProgress: Equatable, Sendable {
    public let visited: Int
    public let videos: Int
    public let unreadable: Int
}

public struct MovieScanResult {
    public let files: [MediaVersion]
    public let unreadable: Int
    public let visited: Int
    public let cancelled: Bool
}

/// A cooperative, thread-safe stop request. An in-flight filesystem call
/// cannot be interrupted, but the next directory entry honors the request.
public final class MovieScanControl: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    public init() {}
    public func cancel() { lock.lock(); stopped = true; lock.unlock() }
    public var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
}

public struct MovieScanSource: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let folder: URL
    public let mountedStorageID: String?
    public let protectedBackup: Bool

    public init(folder: URL) {
        self.folder = folder.standardizedFileURL
        self.id = self.folder.path
        self.name = self.folder.lastPathComponent
        self.mountedStorageID = nil
        self.protectedBackup = false
    }

    private init(item: StorageItem, mount: String, role: StorageRole) {
        let folder = URL(fileURLWithPath: mount, isDirectory: true).standardizedFileURL
        self.folder = folder
        self.id = folder.path
        self.name = item.name
        self.mountedStorageID = item.id
        let lower = item.name.lowercased()
        self.protectedBackup = role == .backup || lower.contains("backup") || lower.contains("time machine") || lower.contains("timemachine")
    }
    public static func drives(from items: [StorageItem], roleOverrides: [String: String] = [:]) -> [MovieScanSource] {
        var seen = Set<String>()
        return items.compactMap { item in
            guard let mount = item.mount, mount.hasPrefix("/"), mount != "/", mount != "/Volumes" else { return nil }
            let role = roleOverrides[item.id].flatMap(StorageRole.init(rawValue:)) ?? item.recommended
            let source = MovieScanSource(item: item, mount: mount, role: role)
            return seen.insert(source.id).inserted ? source : nil
        }
    }
    // Preserve selection order while removing identical normalized paths.
    // Nested folders remain explicit; the catalog deduplicates by file path.
    public static func unique(_ sources: [MovieScanSource]) -> [MovieScanSource] {
        var seen = Set<String>()
        return sources.filter { source in
            seen.insert(source.id).inserted
        }
    }

    public func validateMountedRoot() throws {
        guard let storageID = mountedStorageID else { return }
        let mounts = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeUUIDStringKey], options: []) ?? []
        guard let live = mounts.first(where: { $0.standardizedFileURL.path == folder.path }) else {
            throw MovieError.invalid("Drive or share is no longer mounted. Reconnect and retry.")
        }
        if storageID.hasPrefix("volume:"), let uuid = try? live.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString,
           storageID.caseInsensitiveCompare("volume:" + uuid) != .orderedSame {
            throw MovieError.invalid("The mounted volume's identity changed. Refresh the drive list.")
        }
    }
}

public enum MovieScanner {
    public static let videoExtensions = Set(["mkv", "mp4", "m4v", "mov", "avi", "m2ts", "ts", "webm", "mpg", "mpeg", "wmv", "mts", "vob", "mxf", "flv", "asf", "divx", "ogv"])
    public static func scan(folder: URL, control: MovieScanControl = MovieScanControl(),
                            progress: ((MovieScanProgress) -> Void)? = nil) throws -> MovieScanResult {
        let extensions = videoExtensions
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey, .volumeURLKey]
        let folder = folder.standardizedFileURL
        guard folder.path != "/", folder.path != "/Volumes", !folder.path.hasPrefix("/System/"), folder.path != "/System" else {
            throw MovieError.invalid("Select specific drives or media folders, not the system root or the /Volumes parent.")
        }
        let folderValues = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .volumeURLKey])
        guard folderValues.isDirectory == true, folderValues.isSymbolicLink != true else {
            throw MovieError.invalid("The scan source is not a real directory.")
        }
        let volumePath = folderValues.volume?.standardizedFileURL.path
        var unreadable = 0
        var visited = 0
        var results: [MediaVersion] = []
        var lastUpdate = Date.distantPast
        func publish(force: Bool = false) {
            let now = Date()
            guard force || now.timeIntervalSince(lastUpdate) >= 0.4 else { return }
            lastUpdate = now
            progress?(MovieScanProgress(visited: visited, videos: results.count, unreadable: unreadable))
        }
        guard let iterator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in unreadable += 1; return !control.isCancelled }) else {
            throw MovieError.invalid("Unable to open the selected media folder.")
        }
        while !control.isCancelled, let url = iterator.nextObject() as? URL {
            visited += 1
            defer { publish() }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { unreadable += 1; continue }
            if values.isSymbolicLink == true { iterator.skipDescendants(); continue }
            // Do not silently enter another filesystem mounted under a selected drive.
            if let volumePath, let entryPath = values.volume?.standardizedFileURL.path, entryPath != volumePath {
                if values.isDirectory == true { iterator.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true, extensions.contains(url.pathExtension.lowercased()), let size = values.fileSize else { continue }
            results.append(MediaVersion(path: url.standardizedFileURL.path, bytes: Int64(size), modified: values.contentModificationDate))
        }
        publish(force: true)
        return MovieScanResult(files: results, unreadable: unreadable, visited: visited, cancelled: control.isCancelled)
    }
}
public enum MovieError: LocalizedError {
    case invalid(String)
    public var errorDescription: String? { switch self { case .invalid(let message): return message } }
}

// Read only local, user-supplied IMDb non-commercial TSVs. No web scraping,
// network calls, database redistribution or automatic identity confirmation.
public enum IMDbImport {
    static func lines(at url: URL, body: (String) throws -> Void) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try lines(from: handle, body: body)
    }
    static func lines(from handle: FileHandle, body: (String) throws -> Void) throws {
        var tail = Data()
        while let chunk = try handle.read(upToCount: 65536), !chunk.isEmpty {
            tail.append(chunk)
            var start = tail.startIndex
            for index in tail.indices where tail[index] == 10 {
                try body(String(decoding: tail[start..<index], as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
                start = index + 1
            }
            tail = Data(tail[start...])
        }
        if !tail.isEmpty { try body(String(decoding: tail, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))) }
    }
    public static func enrich(_ films: [Film], basics: URL, ratings: URL) throws -> [Film] {
        let keys = Set(films.filter { $0.imdbID == nil && $0.kind != .tvSeries && $0.kind != .clip }.compactMap { MovieIdentity.key($0.title, $0.year) })
        let years = Set(films.compactMap(\.year))
        var matches: [String: [FilmMatch]] = [:]
        var wanted = Set(films.compactMap(\.imdbID).filter(MovieIdentity.validIMDbID))
        var headerSeen = false
        try lines(at: basics) { line in
            let col = line.split(separator: "\t", omittingEmptySubsequences: false)
            if !headerSeen {
                guard col.count >= 6, col[0] == "tconst", col[1] == "titleType", col[2] == "primaryTitle", col[3] == "originalTitle", col[5] == "startYear" else { throw MovieError.invalid("Expected IMDb title.basics.tsv (decompressed).") }
                headerSeen = true; return
            }
            guard col.count >= 6, col[1] == "movie" || col[1] == "tvMovie",
                  let year = Int(col[5]), years.contains(year), MovieIdentity.validIMDbID(String(col[0])) else { return }
            let candidateKeys = Set([MovieIdentity.key(String(col[2]), year), MovieIdentity.key(String(col[3]), year)].compactMap { $0 }).intersection(keys)
            guard !candidateKeys.isEmpty else { return }
            let id = String(col[0])
            for key in candidateKeys {
                // Cap at ten potential identities per title; never silently accept one.
                if (matches[key]?.count ?? 0) < 10 {
                    matches[key, default: []].append(FilmMatch(imdbID: id, title: String(col[2]), year: year, rating: nil))
                    wanted.insert(id)
                }
            }
        }
        guard headerSeen else { throw MovieError.invalid("Empty IMDb basics file.") }
        var values: [String: FilmRating] = [:]
        headerSeen = false
        try lines(at: ratings) { line in
            let col = line.split(separator: "\t", omittingEmptySubsequences: false)
            if !headerSeen {
                guard col.count >= 3, col[0] == "tconst", col[1] == "averageRating", col[2] == "numVotes" else { throw MovieError.invalid("Expected IMDb title.ratings.tsv (decompressed).") }
                headerSeen = true; return
            }
            guard col.count >= 3, wanted.contains(String(col[0])), let rating = Double(col[1]), let votes = Int(col[2]) else { return }
            let id = String(col[0])
            values[id] = FilmRating(source: .imdb, value: rating, votes: votes, url: "https://www.imdb.com/title/\(id)/", provenance: "IMDb non-commercial dataset (local import)")
        }
        guard headerSeen else { throw MovieError.invalid("Empty IMDb ratings file.") }
        return films.map { current in
            var film = current
            if let id = film.imdbID {
                if let rating = values[id] { film.setRating(rating) }
            } else if film.kind != .tvSeries && film.kind != .clip, let key = MovieIdentity.key(film.title, film.year) {
                film.candidates = (matches[key] ?? []).map { match in
                    var m = match; m.rating = values[m.imdbID]; return m
                }
            }
            return film
        }
    }
}


