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
    public var appleTVID: String?
    public var itunesID: String?
    public var tvdbID: String?
    public var releaseYear: Int?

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
        add("Apple TV", appleTVID, #"^umc\.cmc\.[a-z0-9]{22,25}$"#, "https://tv.apple.com/movie/")
        add("IMDb", imdbID, #"^tt[0-9]{7,16}$"#, "https://www.imdb.com/title/", "/")
        add("TMDb", tmdbID, #"^[0-9]{1,12}$"#, "https://www.themoviedb.org/movie/")
        add("Rotten Tomatoes", rottenTomatoesID, #"^m/[A-Za-z0-9_-]+$"#, "https://www.rottentomatoes.com/")
        add("Letterboxd", letterboxdID, #"^[A-Za-z0-9_-]+$"#, "https://letterboxd.com/film/", "/")
        add("TVDB", tvdbID, #"^[1-9][0-9]{0,15}$"#, "https://thetvdb.com/dereferrer/movie/")
        add("Wikidata", wikidataID, #"^Q[1-9][0-9]{0,15}$"#, "https://www.wikidata.org/wiki/")
        return result
    }
}

public enum MediaLinkLookup {
    public struct Input: Sendable {
        public let title: String
        public let year: Int?
        public let imdbID: String?
        public let tmdbID: String?
        public let itunesID: String?
        public init?(film: Film) {
            guard film.kind == .movie, let year = film.year, (1880...2100).contains(year),
                  !film.title.isEmpty, film.title.count <= 200 else { return nil }
            self.init(title: film.title, year: year, imdbID: film.imdbID)
        }
        public init(title: String, year: Int?, imdbID: String? = nil, tmdbID: String? = nil, itunesID: String? = nil) {
            self.title = title; self.year = year
            self.imdbID = imdbID.flatMap { $0.range(of: #"^tt[0-9]{7,16}$"#, options: .regularExpression) != nil ? $0 : nil }
            self.tmdbID = tmdbID.flatMap { $0.range(of: #"^[1-9][0-9]{0,15}$"#, options: .regularExpression) != nil ? $0 : nil }
            self.itunesID = itunesID.flatMap { $0.range(of: #"^[1-9][0-9]{0,15}$"#, options: .regularExpression) != nil ? $0 : nil }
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
            let apple: Term?
            let itunes: Term?
            let tvdb: Term?
            let releaseYear: Term?
        }
        let results: Results
    }
    public static let batchSize = 10
    public static func tmdbMatch(imdb: String, movie: TMDbMovieMetadata) -> ExternalFilmMatch {
        ExternalFilmMatch(wikidataID: "", imdbID: imdb, tmdbID: movie.id,
                          rottenTomatoesID: nil, letterboxdID: nil, recorded: Date(),
                          releaseYear: movie.year)
    }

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
        var tmdbIDs: [String] = []
        var appleIDs: [String] = []
        for (index, input) in inputs.enumerated() {
            if let imdb = input.imdbID {
                ids.append("(\(index) \(try literal(imdb)))")
                continue
            }
            if let tmdb = input.tmdbID {
                tmdbIDs.append("(\(index) \(try literal(tmdb)))")
                continue
            }
            if let itunes = input.itunesID {
                appleIDs.append("(\(index) \(try literal(itunes)))")
            }
            if let year = input.year, (1880...2100).contains(year), MovieMetadataMatcher.plausibleTitle(input.title) {
                let name = try literal(input.title)
                for language in ["en", "de"] {
                    titles.append("(\(index) \(name)@\(language) \(year))")
                }
            } else if input.itunesID == nil {
                throw MovieError.invalid("Invalid media lookup title or year.")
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
        if !tmdbIDs.isEmpty {
            branches.append("""
            { VALUES (?index ?tmdbKey) { \(tmdbIDs.joined(separator: " ")) }
              ?item wdt:P4947 ?tmdbKey; wdt:P345 ?imdb .
            }
            """)
        }
        if !appleIDs.isEmpty {
            branches.append("""
            { VALUES (?index ?itunesKey) { \(appleIDs.joined(separator: " ")) }
              ?item wdt:P6398 ?itunesKey; wdt:P345 ?imdb .
            }
            """)
        }
        guard !branches.isEmpty else { throw MovieError.invalid("No searchable titles.") }
        let query = """
        PREFIX wd: <http://www.wikidata.org/entity/>
        PREFIX wdt: <http://www.wikidata.org/prop/direct/>
        PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
        PREFIX skos: <http://www.w3.org/2004/02/skos/core#>
        SELECT DISTINCT ?index ?item ?imdb ?tmdb ?rt ?letterboxd ?apple ?itunes ?tvdb ?releaseYear WHERE {
          \(branches.joined(separator: "\nUNION\n"))
          OPTIONAL { ?item wdt:P4947 ?tmdb }
          OPTIONAL { ?item wdt:P1258 ?rt }
          OPTIONAL { ?item wdt:P6127 ?letterboxd }
          OPTIONAL { ?item wdt:P9586 ?apple }
          OPTIONAL { ?item wdt:P6398 ?itunes }
          OPTIONAL { ?item wdt:P12196 ?tvdb }
          OPTIONAL { ?item wdt:P577 ?date . BIND(YEAR(?date) AS ?releaseYear) }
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
        request.setValue("MIND/0.8 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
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
                    recorded: Date(),
                    appleTVID: unique(group.compactMap { $0.apple?.value }, pattern: #"^umc\.cmc\.[a-z0-9]{22,25}$"#),
                    itunesID: unique(group.compactMap { $0.itunes?.value }, pattern: #"^[1-9][0-9]{0,15}$"#),
                    tvdbID: unique(group.compactMap { $0.tvdb?.value }, pattern: #"^[1-9][0-9]{0,15}$"#),
                    releaseYear: group.compactMap { $0.releaseYear.flatMap { Int($0.value) } }.filter { (1880...2100).contains($0) }.min()))
            }
            results[index].sort { $0.id < $1.id }
        }
        return results
    }
}
