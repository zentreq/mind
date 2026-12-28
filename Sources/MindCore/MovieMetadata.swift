import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Darwin)
import Darwin
#endif

/// Only explicitly named container tags are used. No media is modified.
public struct EmbeddedMovieMetadata: Codable, Equatable, Sendable {
    public var title: String?
    public var year: Int?
    public var imdbID: String?
    public var tmdbID: String?
    public var itunesID: String?
    public var conflicting: Bool
    public var inspected: Int
    public init(title: String? = nil, year: Int? = nil, imdbID: String? = nil,
                tmdbID: String? = nil, itunesID: String? = nil, conflicting: Bool = false, inspected: Int = 0) {
        self.title = title; self.year = year; self.imdbID = imdbID
        self.tmdbID = tmdbID; self.itunesID = itunesID; self.conflicting = conflicting; self.inspected = inspected
    }

    private struct Result: Decodable {
        struct Format: Decodable { let tags: [String: String]? }
        let format: Format?
    }
    public static func parse(_ data: Data) throws -> EmbeddedMovieMetadata {
        let tags = try JSONDecoder().decode(Result.self, from: data).format?.tags ?? [:]
        func values(_ keys: Set<String>) -> [String] {
            tags.compactMap { key, value in
                let normalized = key.lowercased().filter { $0.isLetter || $0.isNumber }
                guard keys.contains(normalized) else { return nil }
                let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return clean.isEmpty ? nil : clean
            }
        }
        let titles = Set(values(["title", "movietitle"]).filter { MovieMetadataMatcher.plausibleTitle($0) })
        let years = Set(values(["year", "date", "releasedate", "datereleased", "originaldate", "originalreleasedate"]).compactMap { value -> Int? in
            guard let year = Int(value.prefix(4)), (1880...2100).contains(year) else { return nil }
            return year
        })
        let imdbs = Set(values(["imdb", "imdbid", "imdbtitleid"]).compactMap { value -> String? in
            if value.range(of: #"^tt[0-9]{7,16}$"#, options: .regularExpression) != nil { return value }
            guard let u = URL(string: value), ["www.imdb.com", "imdb.com"].contains(u.host ?? ""),
                  u.pathComponents.count >= 3, u.pathComponents[1] == "title" else { return nil }
            let id = u.pathComponents[2]
            return id.range(of: #"^tt[0-9]{7,16}$"#, options: .regularExpression) != nil ? id : nil
        })
        func numbers(_ names: Set<String>) -> Set<String> {
            Set(values(names).filter { $0.range(of: #"^[1-9][0-9]{0,15}$"#, options: .regularExpression) != nil })
        }
        let tmdb = numbers(["tmdb", "tmdbid", "themoviedbid"])
        let itunes = numbers(["cnid", "itunesid", "itunesmovieid", "applecatalogid"])
        return EmbeddedMovieMetadata(title: titles.count == 1 ? titles.first : nil,
            year: years.count == 1 ? years.first : nil,
            imdbID: imdbs.count == 1 ? imdbs.first : nil,
            tmdbID: tmdb.count == 1 ? tmdb.first : nil,
            itunesID: itunes.count == 1 ? itunes.first : nil,
            conflicting: titles.count > 1 || years.count > 1 || imdbs.count > 1 || tmdb.count > 1 || itunes.count > 1,
            inspected: 1)
    }

    public static var ffprobe: String? {
        VDFEngine.mediaToolDirectories.map { URL(fileURLWithPath: $0).appendingPathComponent("ffprobe").path }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    /// Read at most two available versions, preferring MP4/M4V (Apple tags).
    /// Bounded local ffprobe; protocol whitelist prevents remote media access.
    public static func inspect(_ versions: [MediaVersion]) -> EmbeddedMovieMetadata {
        guard let executable = ffprobe else { return .init() }
        var result = EmbeddedMovieMetadata()
        let sorted = versions.sorted { lhs, rhs in
            let a = ["MP4", "M4V", "MOV"].contains(lhs.format)
            let b = ["MP4", "M4V", "MOV"].contains(rhs.format)
            if a != b { return a }
            return lhs.path < rhs.path
        }
        var attempts = 0
        for version in sorted {
            if attempts >= 2 { break }
            guard version.path.hasPrefix("/"), FileManager.default.fileExists(atPath: version.path) else { continue }
            attempts += 1
            guard let parsed = try? probe(version.path, executable: executable) else { continue }
            func merge<T: Equatable>(_ a: T?, _ b: T?) -> T? {
                if let a, let b, a != b { result.conflicting = true; return a }
                return a ?? b
            }
            if let a = result.title, let b = parsed.title,
               MovieIdentity.normalize(a) != MovieIdentity.normalize(b) {
                // Localized title variations are not identity proof.
                result.conflicting = true
            }
            result.title = result.title ?? parsed.title
            result.year = merge(result.year, parsed.year)
            result.imdbID = merge(result.imdbID, parsed.imdbID)
            result.tmdbID = merge(result.tmdbID, parsed.tmdbID)
            result.itunesID = merge(result.itunesID, parsed.itunesID)
            result.conflicting = result.conflicting || parsed.conflicting
            result.inspected += 1
        }
        return result
    }
    private static func probe(_ path: String, executable: String) throws -> EmbeddedMovieMetadata {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("mind-probe-" + UUID().uuidString)
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw MovieError.invalid("Could not create metadata probe output.")
        }
        defer { try? FileManager.default.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        let appleOptions = ["mp4", "m4v", "mov"].contains(ext) ? ["-export_all", "1"] : []
        p.arguments = ["-v", "error", "-protocol_whitelist", "file", "-show_entries", "format_tags", "-of", "json"] + appleOptions + ["-i", path]
        p.standardOutput = handle
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        try p.run()
        let deadline = Date().addingTimeInterval(12)
        while p.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if p.isRunning {
            #if canImport(Darwin)
            kill(p.processIdentifier, SIGKILL)
            #else
            p.terminate()
            #endif
            throw MovieError.invalid("Metadata probe timed out.")
        }
        guard p.terminationStatus == 0,
            let size = try? temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            size <= 1_000_000 else { throw MovieError.invalid("Container metadata unavailable.") }
        return try parse(Data(contentsOf: temporary))
    }
}

/// Public Apple movie-store catalog. No artwork, synopsis, preview or file content is downloaded.
public struct AppleMovieMetadata: Codable, Equatable, Sendable {
    public let storeID: String
    public let title: String
    public let year: Int?
    public let genre: String?
    public let creditedArtist: String?
    public let durationSeconds: Int?
    public let storeURL: URL
    public let storefront: String
}

public enum AppleMovieLookup {
    private struct Response: Decodable {
        struct Track: Decodable {
            let kind: String?
            let trackId: Int?
            let trackName: String?
            let releaseDate: String?
            let primaryGenreName: String?
            let artistName: String?
            let trackTimeMillis: Int?
            let trackViewUrl: String?
        }
        let results: [Track]
    }
    public static func request(title: String, itunesID: String?, country: String = "US") throws -> URLRequest {
        let id = itunesID.flatMap { $0.range(of: #"^[1-9][0-9]{0,15}$"#, options: .regularExpression) != nil ? $0 : nil }
        guard id != nil || MovieMetadataMatcher.plausibleTitle(title) else { throw MovieError.invalid("No searchable movie title.") }
        var url = URLComponents(string: "https://itunes.apple.com/" + (id == nil ? "search" : "lookup"))!
        url.queryItems = [URLQueryItem(name: "country", value: country), URLQueryItem(name: "media", value: "movie"),
                          URLQueryItem(name: "entity", value: "movie"), URLQueryItem(name: "limit", value: "25"),
                          URLQueryItem(name: id == nil ? "term" : "id", value: id ?? title)]
        // Force plus encoding as URLComponents leaves literal '+' unescaped.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let address = url.url else { throw MovieError.invalid("Invalid Apple search URL.") }
        var request = URLRequest(url: address, timeoutInterval: 20)
        request.setValue("MIND/0.8 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
        return request
    }
    public static func lookup(title: String, year: Int?, itunesID: String?, country: String = "US") async throws -> AppleMovieMetadata? {
        let (data, response) = try await URLSession.shared.data(for: request(title: title, itunesID: itunesID, country: country))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "itunes.apple.com", data.count <= 3_000_000 else {
            throw MovieError.invalid("Apple movie catalog unavailable or rate-limited.")
        }
        return try parse(data, title: title, year: year, itunesID: itunesID, country: country)
    }
    public static func parse(_ data: Data, title: String, year: Int?, itunesID: String?, country: String = "US") throws -> AppleMovieMetadata? {
        let rows = try JSONDecoder().decode(Response.self, from: data).results
        var matches: [AppleMovieMetadata] = []
        var nearby: [AppleMovieMetadata] = []
        for track in rows {
            guard track.kind == "feature-movie", let id = track.trackId, id > 0,
                  let name = track.trackName, let address = track.trackViewUrl,
                  let url = URL(string: address), url.scheme == "https",
                  ["itunes.apple.com", "tv.apple.com", "movies.apple.com"].contains(url.host ?? "") else { continue }
            let release = track.releaseDate.flatMap { Int($0.prefix(4)) }
            if let itunesID {
                guard String(id) == itunesID else { continue }
            } else {
                guard MovieIdentity.normalize(name) == MovieIdentity.normalize(title) else { continue }
                if let year, let release, abs(year - release) > 1 { continue }
                if year != nil && release == nil { continue }
            }
            let item = AppleMovieMetadata(storeID: String(id), title: name, year: release,
                genre: track.primaryGenreName, creditedArtist: track.artistName,
                durationSeconds: track.trackTimeMillis.map { $0 / 1000 }, storeURL: url, storefront: country)
            if itunesID != nil || year == nil || year == release {
                if !matches.contains(where: { $0.storeID == item.storeID }) { matches.append(item) }
            } else if !nearby.contains(where: { $0.storeID == item.storeID }) { nearby.append(item) }
        }
        if !matches.isEmpty { return matches.count == 1 ? matches.first : nil }
        return nearby.count == 1 ? nearby.first : nil
    }
}

public enum MovieMetadataMatcher {
    public static let revision = 1
    public static func cleanedTitle(_ title: String) -> String {
        var clean = title.replacingOccurrences(of: "_", with: " ")
        if let marker = clean.range(of: #"(?i)\b(?:2160p|1080p|720p|480p|x264|x265|h264|h265|hevc|remux|blu[ .-]?ray|web[ .-]?dl|web[ .-]?rip)\b"#, options: .regularExpression) {
            clean = String(clean[..<marker.lowerBound])
            clean = clean.replacingOccurrences(of: #"(?i)\b(?:german|english|multi|dual)(?:[ ._-]+(?:dl|dubbed|audio|multi))*[ ._-]*$"#, with: "", options: .regularExpression)
        }
        return clean.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "._-([ ")))
    }
    public static func hasMovieFolder(_ film: Film) -> Bool {
        film.versions.contains { version in
            URL(fileURLWithPath: version.path).deletingLastPathComponent().pathComponents.contains {
                ["movies", "films", "filme", "matroska video files"].contains(MovieIdentity.normalize($0))
            }
        }
    }
    public static func plausibleTitle(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 200 &&
            trimmed.rangeOfCharacter(from: .letters) != nil &&
            !trimmed.contains("/") && !trimmed.contains("\\") &&
            trimmed.range(of: #"(?i)\b(?:1080p|720p|2160p|x264|x265|hevc|remux|bluray|web-dl)\b"#, options: .regularExpression) == nil &&
            trimmed.range(of: #"(?i)^(?:video|movie|untitled|clip|sample|unknown|track|img|dsc|mov|vid)(?:[ _.-]*[0-9]*)$"#, options: .regularExpression) == nil
    }

    public static func input(film: Film, tags: EmbeddedMovieMetadata?, apple: AppleMovieMetadata?, tmdbMetadata: TMDbMovieMetadata? = nil) -> MediaLinkLookup.Input? {
        guard film.kind != .tvSeries, film.kind != .clip else { return nil }
        let title = cleanedTitle(tags?.title ?? film.title)
        let year = tags?.year ?? film.year ?? apple?.year ?? tmdbMetadata?.year
        let imdb = film.imdbID ?? tags?.imdbID ?? tmdbMetadata?.imdbID
        let tmdb = tags?.tmdbID ?? tmdbMetadata?.id
        let appleID = apple?.storefront == "US" ? apple?.storeID : nil
        guard imdb != nil || tmdb != nil || appleID != nil || (plausibleTitle(title) && year != nil) else { return nil }
        return .init(title: apple?.title ?? tmdbMetadata?.title ?? title, year: year, imdbID: imdb, tmdbID: tmdb, itunesID: appleID)
    }

    /// Accept only a unique title-year or matching provider ID, never a conflicting
    /// embedded tag set, user-confirmed different identity or multiple candidates.
    @discardableResult
    public static func apply(film: inout Film, matches: [ExternalFilmMatch], input: MediaLinkLookup.Input,
                             tags: EmbeddedMovieMetadata?, apple: AppleMovieMetadata?) -> Bool {
        film.embeddedMetadata = tags; film.appleMetadata = apple
        film.externalMatches = matches
        film.metadataRevision = revision
        guard film.imdbID == nil, tags?.conflicting != true else { return false }
        // A disagreement with an explicitly embedded year requires review.
        if let fileYear = film.year, let tagYear = tags?.year, abs(fileYear - tagYear) > 1 { return false }
        let exact = matches.filter { match in
            if let id = input.imdbID { return match.imdbID == id }
            if let id = input.tmdbID { return match.tmdbID == id }
            if let id = input.itunesID, match.itunesID == id { return true }
            return false
        }
        let candidates = exact.isEmpty ? matches : exact
        guard candidates.count == 1, let winner = candidates.first,
              !exact.isEmpty || (input.imdbID == nil && input.tmdbID == nil && input.year != nil) else { return false }
        if let id = tags?.tmdbID, let found = winner.tmdbID, found != id { return false }
        if let id = tags?.imdbID, winner.imdbID != id { return false }
        if let apple, apple.storefront == "US", let id = winner.itunesID, id != apple.storeID { return false }
        if let year = film.year, let appleYear = apple?.year, abs(year - appleYear) > 1 { return false }
        // Keep user-entered scores, curation and local file grouping separate.
        guard film.ratings.isEmpty || film.candidates.contains(where: { $0.imdbID == winner.imdbID }),
              film.tags.isEmpty else { return false }
        let year = input.year ?? film.year ?? apple?.year
        let local = film.candidates.first { $0.imdbID == winner.imdbID }
        if let year = year ?? local?.year ?? winner.releaseYear {
            film.accept(local ?? FilmMatch(imdbID: winner.imdbID, title: apple?.title ?? input.title, year: year))
            if film.year == nil { film.year = year }
        } else if !exact.isEmpty {
            film.imdbID = winner.imdbID
            film.candidates = []
        } else { return false }
        film.identitySource = exact.isEmpty ? "Automatic · title and release year" : "Automatic · catalog identifier"
        return true
    }
}
