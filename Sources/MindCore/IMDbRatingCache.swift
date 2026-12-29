import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Compact index of the official personal-use IMDb ratings dataset. No title
/// search queries or library data are transmitted to IMDb.
public struct IMDbRatingIndex: Sendable {
    private struct Score: Sendable {
        let tenths: UInt8
        let votes: UInt32
    }
    private let scores: [UInt64: Score]
    public let recorded: Date
    public var count: Int { scores.count }

    public init(tsv: URL, recorded: Date) throws {
        var values: [UInt64: Score] = [:]
        var headerSeen = false
        try IMDbImport.lines(at: tsv) { line in
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            if !headerSeen {
                guard columns.count == 3, columns[0] == "tconst", columns[1] == "averageRating", columns[2] == "numVotes" else {
                    throw MovieError.invalid("Unexpected IMDb ratings dataset header.")
                }
                headerSeen = true
                return
            }
            guard columns.count == 3, let key = Self.key(String(columns[0])),
                  let average = Double(columns[1]), average.isFinite, (1...10).contains(average),
                  let votes = UInt32(columns[2]), votes > 0 else { return }
            values[key] = Score(tenths: UInt8((average * 10).rounded()), votes: votes)
        }
        guard headerSeen, !values.isEmpty else { throw MovieError.invalid("No valid IMDb ratings in dataset.") }
        self.scores = values; self.recorded = recorded
    }

    private static func key(_ id: String) -> UInt64? {
        guard id.hasPrefix("tt"), id.count >= 9, id.count <= 18,
              id.dropFirst(2).utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return UInt64(id.dropFirst(2))
    }

    public func summary(for id: String) -> (rating: Double, votes: Int)? {
        guard let key = Self.key(id), let score = scores[key] else { return nil }
        return (Double(score.tenths) / 10, Int(score.votes))
    }

    public func rating(for id: String) -> FilmRating? {
        guard let key = Self.key(id), let score = scores[key] else { return nil }
        return FilmRating(source: .imdb, value: Double(score.tenths) / 10, votes: Int(score.votes),
                          url: "https://www.imdb.com/title/\(id)/",
                          provenance: "IMDb non-commercial dataset (local cache)", recorded: recorded)
    }

    @discardableResult
    public func apply(to film: inout Film) -> Bool {
        guard let id = film.imdbID, let value = rating(for: id) else { return false }
        if let prior = film.ratings.first(where: { $0.source == .imdb }),
           prior.recorded >= recorded { return false }
        film.setRating(value)
        return true
    }
}

public enum IMDbRatingCache {
    public static let url = MovieLibrary.defaultURL.deletingLastPathComponent().appendingPathComponent("imdb-title-ratings.tsv")
    public static let downloadURL = URL(string: "https://datasets.imdbws.com/title.ratings.tsv.gz")!
    private static func date(at url: URL) throws -> Date {
        try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
    }
    public static func loadOrRefresh(force: Bool = false) async throws -> IMDbRatingIndex {
        let destination = url
        if !force, let cachedDate = try? date(at: destination), Date().timeIntervalSince(cachedDate) < 86400,
           let cached = try? await Task.detached(priority: .utility, operation: {
               try IMDbRatingIndex(tsv: destination, recorded: cachedDate)
           }).value {
            return cached
        }
        // Download only the ratings file, never the large title database.
        do {
            var request = URLRequest(url: downloadURL, timeoutInterval: 90)
            request.setValue("MIND/0.8.1 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.host == "datasets.imdbws.com", data.count < 100_000_000,
                  data.starts(with: [0x1f, 0x8b]) else {
                throw MovieError.invalid("IMDb ratings download was not a valid gzip file.")
            }
            return try await Task.detached(priority: .utility) {
                try install(data, at: destination)
            }.value
        } catch {
            // Keep the last working dataset if the new download fails.
            if let cachedDate = try? date(at: destination),
               let cached = try? await Task.detached(priority: .utility, operation: {
                   try IMDbRatingIndex(tsv: destination, recorded: cachedDate)
               }).value { return cached }
            throw error
        }
    }

    private static func install(_ data: Data, at destination: URL) throws -> IMDbRatingIndex {
        let directory = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temp = directory.appendingPathComponent(".imdb-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let gzip = temp.appendingPathComponent("ratings.tsv.gz")
        let tsv = temp.appendingPathComponent("ratings.tsv")
        try data.write(to: gzip)
        guard FileManager.default.createFile(atPath: tsv.path, contents: nil) else {
            throw MovieError.invalid("Could not create IMDb cache.")
        }
        let out = try FileHandle(forWritingTo: tsv)
        defer { try? out.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        process.arguments = ["-dc", gzip.path]
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let size = try tsv.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size < 250_000_000 else { throw MovieError.invalid("Could not decompress IMDb ratings.") }
        let recorded = Date()
        let parsed = try IMDbRatingIndex(tsv: tsv, recorded: recorded)
        try Data(contentsOf: tsv).write(to: destination, options: .atomic)
        return parsed
    }
}

