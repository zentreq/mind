import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct TopMovie: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let originalTitle: String
    public let year: Int
    public let rating: Double
    public let votes: Int
    public init(id: String, title: String, originalTitle: String, year: Int, rating: Double, votes: Int) {
        self.id = id; self.title = title; self.originalTitle = originalTitle
        self.year = year; self.rating = rating; self.votes = votes
    }
    public var imdbURL: URL { URL(string: "https://www.imdb.com/title/\(id)/")! }
}

public struct TopMovieSnapshot: Codable, Sendable {
    public let movies: [TopMovie]
    public let recorded: Date
    public let ratingsRecorded: Date
}

public enum TopMovieCatalog {
    public static let minimumVotes = 1000
    public static let cacheURL = MovieLibrary.defaultURL.deletingLastPathComponent().appendingPathComponent("imdb-top-movies-v1.json")
    public static let downloadURL = URL(string: "https://datasets.imdbws.com/title.basics.tsv.gz")!
    public static func read(basics: URL, ratings: IMDbRatingIndex) throws -> [TopMovie] {
        let handle = try FileHandle(forReadingFrom: basics)
        defer { try? handle.close() }
        return try read(handle: handle, ratings: ratings)
    }

    private static func read(handle: FileHandle, ratings: IMDbRatingIndex) throws -> [TopMovie] {
        var movies: [TopMovie] = []
        var headerSeen = false
        try IMDbImport.lines(from: handle) { line in
            let col = line.split(separator: "\t", omittingEmptySubsequences: false)
            if !headerSeen {
                guard col.count >= 6, col[0] == "tconst", col[1] == "titleType", col[2] == "primaryTitle",
                      col[3] == "originalTitle", col[4] == "isAdult", col[5] == "startYear" else {
                    throw MovieError.invalid("Unexpected IMDb title.basics.tsv header.")
                }
                headerSeen = true
                return
            }
            guard col.count >= 6, col[1] == "movie", col[4] == "0",
                  let year = Int(col[5]), (1870...2200).contains(year),
                  col[2] != "\\N", !col[2].isEmpty,
                  let score = ratings.summary(for: String(col[0])), score.votes >= minimumVotes else { return }
            movies.append(TopMovie(id: String(col[0]), title: String(col[2]), originalTitle: String(col[3]),
                                   year: year, rating: score.rating, votes: score.votes))
        }
        guard headerSeen, !movies.isEmpty else { throw MovieError.invalid("No eligible IMDb feature films found.") }
        return movies.sorted {
            if $0.rating != $1.rating { return $0.rating > $1.rating }
            if $0.votes != $1.votes { return $0.votes > $1.votes }
            return $0.id < $1.id
        }
    }

    public static func loadCached() throws -> TopMovieSnapshot {
        try JSONDecoder().decode(TopMovieSnapshot.self, from: Data(contentsOf: cacheURL))
    }

    /// The full basics dataset is downloaded locally, streamed through gzip,
    /// then discarded. Only eligible title/score records are retained.
    public static func loadOrRefresh(force: Bool = false) async throws -> TopMovieSnapshot {
        if !force, let cached = try? loadCached() { return cached }
        let ratings = try await IMDbRatingCache.loadOrRefresh(force: force)
        var request = URLRequest(url: downloadURL, timeoutInterval: 180)
        request.setValue("MIND/0.9.0 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "datasets.imdbws.com",
              let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size < 1_500_000_000 else {
            throw MovieError.invalid("IMDb title dataset download was invalid.")
        }
        let result = try await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
            process.arguments = ["-dc", file.path]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try process.run()
            try? pipe.fileHandleForWriting.close()
            defer {
                if process.isRunning { process.terminate(); process.waitUntilExit() }
                try? pipe.fileHandleForReading.close()
            }
            let movies = try read(handle: pipe.fileHandleForReading, ratings: ratings)
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw MovieError.invalid("IMDb titles gzip decompression failed.") }
            let snapshot = TopMovieSnapshot(movies: movies, recorded: Date(), ratingsRecorded: ratings.recorded)
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: cacheURL, options: .atomic)
            return snapshot
        }.value
        return result
    }
}

public struct MovieOrigin: Codable, Equatable, Sendable {
    public let countries: [String]
    public let checked: Date
    public init(countries: [String], checked: Date = Date()) { self.countries = countries; self.checked = checked }
    public var includesIndia: Bool { countries.contains("Q668") }
    public var isKnown: Bool { !countries.isEmpty }
}

public enum MovieOriginLookup {
    public static let batchSize = 40
    public static let cacheURL = MovieLibrary.defaultURL.deletingLastPathComponent().appendingPathComponent("movie-origins-v1.json")
    public static func load() -> [String: MovieOrigin] {
        (try? JSONDecoder().decode([String: MovieOrigin].self, from: Data(contentsOf: cacheURL))) ?? [:]
    }
    public static func save(_ origins: [String: MovieOrigin]) throws {
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(origins).write(to: cacheURL, options: .atomic)
    }
    private struct ResultSet: Decodable {
        struct Results: Decodable { let bindings: [Row] }
        struct Term: Decodable { let value: String }
        struct Row: Decodable { let imdb: Term; let film: Term; let country: Term? }
        let results: Results
    }
    public static func parse(_ data: Data, ids: [String], now: Date = Date()) throws -> [String: MovieOrigin] {
        let rows = try JSONDecoder().decode(ResultSet.self, from: data).results.bindings
        let expected = Set(ids)
        guard rows.count <= 30 * expected.count, rows.allSatisfy({ expected.contains($0.imdb.value) }) else {
            throw MovieError.invalid("Incomplete or unexpected country response.")
        }
        let grouped = Dictionary(grouping: rows, by: { $0.imdb.value })
        return Dictionary(uniqueKeysWithValues: expected.map { id in
            let matches = grouped[id] ?? []
            let unique = Set(matches.map { $0.film.value }).count == 1
            let countries = unique ? Set(matches.compactMap { row -> String? in
                guard let country = row.country?.value,
                    country.range(of: #"^https?://www\.wikidata\.org/entity/Q[1-9][0-9]*$"#, options: .regularExpression) != nil else { return nil }
                return country.components(separatedBy: "/").last
            }).sorted() : []
            return (id, MovieOrigin(countries: countries, checked: now))
        })
    }
    public static func lookup(_ ids: [String]) async throws -> [String: MovieOrigin] {
        guard !ids.isEmpty, ids.count <= batchSize, ids.allSatisfy({ MovieIdentity.validIMDbID($0) && $0.range(of: #"^tt[0-9]{7,16}$"#, options: .regularExpression) != nil }) else {
            throw MovieError.invalid("Invalid country lookup IDs.")
        }
        let values = ids.map { "\"" + $0 + "\"" }.joined(separator: " ")
        let query = """
        PREFIX wdt: <http://www.wikidata.org/prop/direct/>
        SELECT DISTINCT ?imdb ?film ?country WHERE {
          VALUES ?imdb { \(values) }
          ?film wdt:P345 ?imdb .
          OPTIONAL { ?film wdt:P495 ?country }
        }
        LIMIT \(30 * ids.count + 1)
        """
        var components = URLComponents(string: "https://query.wikidata.org/sparql")!
        components.queryItems = [URLQueryItem(name: "query", value: query), URLQueryItem(name: "format", value: "json")]
        guard let url = components.url else { throw MovieError.invalid("Could not construct country lookup.") }
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        request.setValue("MIND/0.9.0 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url?.host == "query.wikidata.org", data.count < 2_000_000 else {
            throw MovieError.invalid("Country lookup unavailable. Retry later.")
        }
        return try parse(data, ids: ids)
    }
}

public struct RankedMovie: Identifiable, Sendable {
    public var id: String { movie.id }
    public let rank: Int
    public let movie: TopMovie
    public let origin: MovieOrigin?
}

public struct TopMoviePlan: Sendable {
    public let rows: [RankedMovie]
    public let pending: [String]
    public let excludedOrigin: Int
    public var excludedIndia: Int { excludedOrigin } // compatibility with the earlier India-only API
    public let unknown: Int
}

public enum TopMovieRanking {
    public static func plan(candidates: [TopMovie], limit: Int, origins: [String: MovieOrigin],
                            excludeIndia: Bool, includeUnknown: Bool) -> TopMoviePlan {
        plan(candidates: candidates, limit: limit, origins: origins,
             excludedCountries: excludeIndia ? ["Q668"] : [], includeUnknown: includeUnknown)
    }

    public static func plan(candidates: [TopMovie], limit: Int, origins: [String: MovieOrigin],
                            excludedCountries: Set<String>, includeUnknown: Bool) -> TopMoviePlan {
        var rows: [RankedMovie] = []
        var excluded = 0, unknown = 0
        var pending: [String] = []
        guard limit > 0 else { return TopMoviePlan(rows: [], pending: [], excludedOrigin: 0, unknown: 0) }
        for (index, movie) in candidates.enumerated() {
            if rows.count >= limit { break }
            let origin = origins[movie.id]
            if !excludedCountries.isEmpty {
                guard let origin else {
                    // Resolve the missing prefix before ranking later films.
                    pending = Array(candidates[index...].lazy.filter { origins[$0.id] == nil }.prefix(MovieOriginLookup.batchSize).map(\.id))
                    break
                }
                if !excludedCountries.isDisjoint(with: origin.countries) { excluded += 1; continue }
                if !origin.isKnown { unknown += 1; if !includeUnknown { continue } }
            }
            rows.append(RankedMovie(rank: rows.count + 1, movie: movie, origin: origin))
        }
        return TopMoviePlan(rows: rows, pending: pending, excludedOrigin: excluded, unknown: unknown)
    }
}

public enum MovieOwnershipStatus: String, Sendable {
    case indexed = "Indexed", possible = "Review match", missing = "Not indexed", unavailable = "Index unavailable"
}

public struct TopMovieReviewCandidate: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let year: Int?
    public let versions: [MediaVersion]
    public init(_ film: Film) {
        id = film.id; title = film.title; year = film.year; versions = film.versions
    }
}

public struct MovieOwnership: Sendable {
    private var confirmed: [String: [MediaVersion]] = [:]
    private var possible: [String: [TopMovieReviewCandidate]] = [:]
    private var suggested: [String: [TopMovieReviewCandidate]] = [:]
    private var available = false
    public init(library: MovieLibrary? = nil) {
        guard let library else { return }
        available = true
        for film in library.films where !film.versions.isEmpty && film.kind != .tvSeries && film.kind != .clip {
            if let id = film.imdbID { confirmed[id, default: []].append(contentsOf: film.versions) }
            else {
                let candidate = TopMovieReviewCandidate(film)
                if let key = MovieIdentity.key(film.title, film.year) { possible[key, default: []].append(candidate) }
                let ids = Set(film.candidates.map(\.imdbID) + (film.externalMatches ?? []).map(\.imdbID))
                for id in ids { suggested[id, default: []].append(candidate) }
            }
        }
    }
    public func versions(for movie: TopMovie) -> [MediaVersion] { confirmed[movie.id] ?? [] }
    public func reviewCandidates(for movie: TopMovie) -> [TopMovieReviewCandidate] {
        let keys = [movie.title, movie.originalTitle].compactMap { MovieIdentity.key($0, movie.year) }
        let matches = keys.flatMap { possible[$0] ?? [] } + (suggested[movie.id] ?? [])
        var seen = Set<UUID>()
        return matches.filter { seen.insert($0.id).inserted }
    }
    public func status(for movie: TopMovie) -> MovieOwnershipStatus {
        guard available else { return .unavailable }
        if confirmed[movie.id] != nil { return .indexed }
        if !reviewCandidates(for: movie).isEmpty { return .possible }
        return .missing
    }
}

extension MovieLibrary {
    /// Confirm only a still-unidentified, still-matching catalog group. Never
    /// overwrite a different IMDb identity or a changed set of file versions.
    @discardableResult
    public mutating func confirmTopMovie(_ movie: TopMovie, candidate: TopMovieReviewCandidate) -> Bool {
        guard MovieIdentity.validIMDbID(movie.id),
              let index = films.firstIndex(where: { $0.id == candidate.id }),
              films[index].imdbID == nil,
              MovieOwnership(library: self).reviewCandidates(for: movie).contains(candidate) else { return false }
        films[index].accept(FilmMatch(imdbID: movie.id, title: movie.title, year: movie.year))
        films[index].identitySource = "User confirmed from Top Movies"
        return true
    }
}
