import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(PDFKit)
import PDFKit
#endif

/// Durable, identity-bound coverage marker. Absence of a record is not proof
/// that a film has no cultural importance or collection membership.
public struct AutomaticCurationCheckpoint: Codable, Equatable, Sendable {
    public let imdbID: String
    public let revision: Int
    public let checked: Date
}

public enum AutomaticCuration {
    public static let revision = 2
    public static let batchSize = 12

    public static func eligible(_ film: Film) -> Bool {
        guard let id = film.imdbID, MovieIdentity.validIMDbID(id), id.count <= 18,
              film.kind != .tvSeries, film.kind != .clip else { return false }
        return true
    }

    public static func pending(in library: MovieLibrary, priority: UUID? = nil, now: Date = Date()) -> [String] {
        let films = library.films.filter { film in
            guard eligible(film), let id = film.imdbID else { return false }
            guard let stamp = film.curationCheckpoint, stamp.imdbID == id, stamp.revision == revision else { return true }
            return now.timeIntervalSince(stamp.checked) >= 30 * 86400
        }
        let sorted = films.filter { $0.id == priority } + films.filter { $0.id != priority }
        var seen = Set<String>()
        return sorted.compactMap(\.imdbID).filter { seen.insert($0).inserted }
    }

    @discardableResult
    public static func add(_ tag: CurationTag, to film: inout Film) -> Bool {
        // Never overwrite reviewed evidence (or create multiple same-kind tags).
        if let index = film.tags.firstIndex(where: { $0.kind == tag.kind }) {
            // Prefer archive inventory evidence over a prior Wikidata statement.
            if tag.kind == .warnerArchive, film.tags[index].isAutomatic,
               film.tags[index].provenance?.hasPrefix("Wikidata") == true,
               tag.provenance?.hasPrefix("UCLA") == true {
                film.tags[index] = tag
                return true
            }
            return false
        }
        if tag.kind == .criterion {
            film.tags.removeAll { $0.kind == .criterionCatalog && $0.isAutomatic }
        }
        if tag.kind == .criterionCatalog, film.tags.contains(where: { $0.kind == .criterion }) { return false }
        // Do not automatically assign contradictory official ratings.
        if tag.kind == .fbw || tag.kind == .fbwSpecial {
            guard !film.tags.contains(where: { $0.kind == .fbw || $0.kind == .fbwSpecial }) else { return false }
        }
        film.tags.append(tag)
        return true
    }

    /// A successful response is persisted even when it contains no positive
    /// signals. Never write a response to a different or unidentified movie.
    @discardableResult
    public static func apply(imdbID: String, suggestions: [CurationSuggestion], to film: inout Film, now: Date = Date()) -> Int {
        guard eligible(film), film.imdbID == imdbID else { return 0 }
        var added = 0
        for suggestion in suggestions {
            if add(suggestion.automaticTag, to: &film) { added += 1 }
        }
        film.curationCheckpoint = AutomaticCurationCheckpoint(imdbID: imdbID, revision: revision, checked: now)
        return added
    }
}

/// Public UCLA inventory of Warner Archive DVDs; downloaded locally instead of
/// shipping a copied catalog. Exact title AND release-year matches only.
public struct WarnerArchiveIndex: Sendable {
    public static let source = URL(string: "https://www.cinema.ucla.edu/sites/default/files/WAC_2013.pdf")!
    public static let fallback = URL(string: "https://www.cinema.ucla.edu/sites/default/files/WBA.pdf")!
    public static let cacheURL = MovieLibrary.defaultURL.deletingLastPathComponent().appendingPathComponent("warner-archive-ucla.pdf")
    private let entries: [String: String]
    public let evidenceURL: URL
    public var count: Int { entries.count }

    public init(text: String, source: URL = WarnerArchiveIndex.source) throws {
        // Match a complete single title/year inventory row. Reject multi-disc,
        // series, uncertain dates, ranges, and box-set descriptions.
        let pattern = #"(?i)\b(DVD\s*\d+)\s+([^\[\]<>]{1,250}?)\s*\[(18\d{2}|19\d{2}|20\d{2})\](?=\s|DVD|$)"#
        let regex = try NSRegularExpression(pattern: pattern)
        let ns = text as NSString
        var entries: [String: String] = [:]
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let item = ns.substring(with: match.range(at: 1)).replacingOccurrences(of: " ", with: "").uppercased()
            let title = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.localizedCaseInsensitiveContains("DVD"),
                  !title.localizedCaseInsensitiveContains("DISC "),
                  let year = Int(ns.substring(with: match.range(at: 3))),
                  let key = Self.key(title: title, year: year) else { continue }
            entries[key] = item
        }
        guard !entries.isEmpty else { throw MovieError.invalid("No valid Warner Archive catalog rows found.") }
        self.entries = entries; evidenceURL = source
    }

    private static func key(title: String, year: Int) -> String? {
        var title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for article in ["THE", "AN", "A"] {
            let suffix = ", " + article
            if title.uppercased().hasSuffix(suffix) {
                title = article + " " + String(title.dropLast(suffix.count))
                break
            }
        }
        // Normalize curly/straight apostrophes consistently but never fuzzy-match.
        return MovieIdentity.key(title.replacingOccurrences(of: "’", with: "'"), year)
    }

    public func tag(for film: Film) -> CurationTag? {
        guard AutomaticCuration.eligible(film), let year = film.year else { return nil }
        var titles = [film.title]
        if let apple = film.appleMetadata, apple.year == year { titles.append(apple.title) }
        if let tmdb = film.tmdbMetadata, tmdb.year == year { titles.append(tmdb.title) }
        // An existing confirmed movie must match the exact title AND year.
        for title in titles {
            if let key = Self.key(title: title, year: year), let item = entries[key] {
                return CurationTag(automatic: .warnerArchive,
                                   reason: "Exact title/year match in UCLA’s historical Warner Archive DVD inventory: \(title) (\(year)), \(item). Local edition not identified.",
                                   evidence: evidenceURL, official: CurationKind.warnerArchive.officialSource,
                                   provenance: "UCLA archive inventory · automatic")
            }
        }
        return nil
    }

    #if canImport(PDFKit)
    private static func parsePDF(_ data: Data, source: URL) throws -> WarnerArchiveIndex {
        guard data.starts(with: Array("%PDF-".utf8)), data.count <= 20_000_000,
              let pdf = PDFDocument(data: data), (1...200).contains(pdf.pageCount) else {
            throw MovieError.invalid("Warner Archive source is not a valid catalog PDF.")
        }
        let pages = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }
        let catalog = try WarnerArchiveIndex(text: pages.joined(separator: "\n"), source: source)
        guard catalog.count >= 100 else { throw MovieError.invalid("Warner Archive catalog could not be reliably parsed.") }
        return catalog
    }

    public static func load(force: Bool = false) async throws -> WarnerArchiveIndex {
        // Store the URL alongside the PDF so evidence always refers to the
        // actual list used, including the older fallback list.
        let sourceFile = cacheURL.appendingPathExtension("source")
        func cached() throws -> WarnerArchiveIndex {
            let data = try Data(contentsOf: cacheURL)
            let saved = try String(contentsOf: sourceFile, encoding: .utf8)
            let origin = saved == fallback.absoluteString ? fallback : source
            return try parsePDF(data, source: origin)
        }
        if !force, let values = try? cacheURL.resourceValues(forKeys: [.contentModificationDateKey]),
           let date = values.contentModificationDate, Date().timeIntervalSince(date) < 30 * 86400,
           let value = try? cached() { return value }
        for origin in [source, fallback] {
            do {
                var request = URLRequest(url: origin, timeoutInterval: 25)
                request.setValue("MIND/0.8.2 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let host = http.url?.host, host == "cinema.ucla.edu" || host == "www.cinema.ucla.edu" else { continue }
                let index = try parsePDF(data, source: origin)
                try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: cacheURL, options: .atomic)
                try origin.absoluteString.write(to: sourceFile, atomically: true, encoding: .utf8)
                return index
            } catch { continue }
        }
        if let old = try? cached() { return old }
        throw MovieError.invalid("UCLA Warner Archive list unavailable; retry later.")
    }
    #endif
}

