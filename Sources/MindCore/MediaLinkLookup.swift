import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Wikidata links are discovery evidence, not proof of a local file's identity.
public struct ExternalFilmMatch: Codable, Equatable, Identifiable, Sendable {
    public var id: String { wikidataID + ":" + imdbID }
    public let wikidataID: String
    public let imdbID: String
    public let tmdbID: String?
    public let rottenTomatoesID: String?
    public let letterboxdID: String?
    public let recorded: Date

    public struct MediaLink: Identifiable {
        public let id: String
        public let url: URL
    }

    private static func valid(_ value: String, _ pattern: String) -> Bool {
        value.count <= 200 && value.range(of: pattern, options: .regularExpression) != nil
    }
    public var links: [MediaLink] {
        var result: [MediaLink] = []
        func add(_ name: String, _ value: String?, _ pattern: String, _ prefix: String, _ suffix: String = "") {
            guard let value, Self.valid(value, pattern), let url = URL(string: prefix + value + suffix) else { return }
            result.append(MediaLink(id: name, url: url))
        }
        add("IMDb", imdbID, #"^tt[0-9]{7,16}$"#, "https://www.imdb.com/title/", "/")
        add("TMDb", tmdbID, #"^[0-9]{1,12}$"#, "https://www.themoviedb.org/movie/")
        add("Rotten Tomatoes", rottenTomatoesID, #"^m/[A-Za-z0-9_-]+$"#, "https://www.rottentomatoes.com/")
        add("Letterboxd", letterboxdID, #"^[A-Za-z0-9_-]+$"#, "https://letterboxd.com/film/", "/")
        add("Wikidata", wikidataID, #"^Q[1-9][0-9]{0,15}$"#, "https://www.wikidata.org/wiki/")
        return result
    }
}

public enum MediaLinkLookup {
    public struct Input: Sendable {
        public let title: String
        public let year: Int
        public let imdbID: String?
        public init?(film: Film) {
            guard film.kind == .movie, let year = film.year, (1880...2100).contains(year),
                  !film.title.isEmpty, film.title.count <= 200 else { return nil }
            self.title = film.title; self.year = year
            self.imdbID = film.imdbID.flatMap { MovieIdentity.validIMDbID($0) ? $0 : nil }
        }
        public init(title: String, year: Int, imdbID: String? = nil) {
            self.title = title; self.year = year; self.imdbID = imdbID
        }
    }

    private struct ResultSet: Decodable {
        struct Results: Decodable { let bindings: [Row] }
        struct Term: Decodable { let value: String }
        struct Row: Decodable {
            let index: Term
            let item: Term
            let imdb: Term
            let tmdb: Term?
            let rt: Term?
            let letterboxd: Term?
        }
        let results: Results
    }
    public static let batchSize = 10

    private static func literal(_ value: String) throws -> String {
        // JSON string escaping is also valid SPARQL string escaping; do not
        // escape forward slashes, which SPARQL does not recognize as escapes.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let data = try encoder.encode(value)
        guard let result = String(data: data, encoding: .utf8) else { throw MovieError.invalid("Invalid title") }
        return result
    }

    public static func request(for inputs: [Input]) throws -> URLRequest {
        guard !inputs.isEmpty, inputs.count <= batchSize else { throw MovieError.invalid("Invalid media lookup batch.") }
        var titles: [String] = []
        var ids: [String] = []
        for (index, input) in inputs.enumerated() {
            if let imdb = input.imdbID, imdb.range(of: #"^tt[0-9]{7,16}$"#, options: .regularExpression) != nil {
                ids.append("(\(index) \(try literal(imdb)))")
            } else {
                guard !input.title.isEmpty, input.title.count <= 200, (1880...2100).contains(input.year) else {
                    throw MovieError.invalid("Invalid media lookup title or year.")
                }
                let name = try literal(input.title)
                for language in ["en", "de"] {
                    titles.append("(\(index) \(name)@\(language) \(input.year))")
                }
            }
        }
        var branches: [String] = []
        if !titles.isEmpty {
            branches.append("""
            { VALUES (?index ?title ?year) { \(titles.joined(separator: " ")) }
              ?item (rdfs:label|skos:altLabel) ?title; wdt:P345 ?imdb; wdt:P577 ?released .
              FILTER(YEAR(?released) = ?year)
              ?item wdt:P31/wdt:P279* wd:Q11424 .
            }
            """)
        }
        if !ids.isEmpty {
            branches.append("""
            { VALUES (?index ?imdb) { \(ids.joined(separator: " ")) }
              ?item wdt:P345 ?imdb .
            }
            """)
        }
        let query = """
        PREFIX wd: <http://www.wikidata.org/entity/>
        PREFIX wdt: <http://www.wikidata.org/prop/direct/>
        PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
        PREFIX skos: <http://www.w3.org/2004/02/skos/core#>
        SELECT DISTINCT ?index ?item ?imdb ?tmdb ?rt ?letterboxd WHERE {
          \(branches.joined(separator: "\nUNION\n"))
          OPTIONAL { ?item wdt:P4947 ?tmdb }
          OPTIONAL { ?item wdt:P1258 ?rt }
          OPTIONAL { ?item wdt:P6127 ?letterboxd }
        }
        LIMIT 501
        """
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "query", value: query), URLQueryItem(name: "format", value: "json")]
        guard let body = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8) else {
            throw MovieError.invalid("Could not encode media lookup.")
        }
        var request = URLRequest(url: URL(string: "https://query.wikidata.org/sparql")!, timeoutInterval: 35)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        request.setValue("MIND/0.7 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
        return request
    }

    public static func lookup(_ inputs: [Input]) async throws -> [[ExternalFilmMatch]] {
        let (data, response) = try await URLSession.shared.data(for: request(for: inputs))
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.url?.host == "query.wikidata.org", data.count <= 2_000_000 else {
            throw MovieError.invalid("Wikidata link lookup unavailable or rate-limited. Saved results are retained; try again later.")
        }
        return try parse(data, inputs: inputs)
    }

    public static func parse(_ data: Data, inputs: [Input]) throws -> [[ExternalFilmMatch]] {
        let rows = try JSONDecoder().decode(ResultSet.self, from: data).results.bindings
        guard rows.count <= 500 else { throw MovieError.invalid("Too many lookup results; review titles manually.") }
        var results = Array(repeating: [ExternalFilmMatch](), count: inputs.count)
        var grouped: [Int: [String: [ResultSet.Row]]] = [:]
        for row in rows {
            guard let index = Int(row.index.value), inputs.indices.contains(index),
                  row.item.value.range(of: #"^https?://www\.wikidata\.org/entity/Q[1-9][0-9]{0,15}$"#, options: .regularExpression) != nil,
                  row.imdb.value.range(of: #"^tt[0-9]{7,16}$"#, options: .regularExpression) != nil,
                  inputs[index].imdbID == nil || inputs[index].imdbID == row.imdb.value else {
                throw MovieError.invalid("Invalid media lookup response.")
            }
            grouped[index, default: [:]][row.item.value + ":" + row.imdb.value, default: []].append(row)
        }
        for (index, groups) in grouped {
            for group in groups.values {
                guard let first = group.first, let qid = URL(string: first.item.value)?.lastPathComponent else { continue }
                func unique(_ values: [String], pattern: String) -> String? {
                    let set = Set(values)
                    guard set.count == 1, let value = set.first, value.count <= 200,
                          value.range(of: pattern, options: .regularExpression) != nil else { return nil }
                    return value
                }
                results[index].append(ExternalFilmMatch(
                    wikidataID: qid, imdbID: first.imdb.value,
                    tmdbID: unique(group.compactMap { $0.tmdb?.value }, pattern: #"^[0-9]{1,12}$"#),
                    rottenTomatoesID: unique(group.compactMap { $0.rt?.value }, pattern: #"^m/[A-Za-z0-9_-]+$"#),
                    letterboxdID: unique(group.compactMap { $0.letterboxd?.value }, pattern: #"^[A-Za-z0-9_-]+$"#),
                    recorded: Date()))
            }
            results[index].sort { $0.id < $1.id }
        }
        return results
    }
}
