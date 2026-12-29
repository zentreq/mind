import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct MovieCountry: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public enum MovieCountryCatalog {
    private static let cacheURL = MovieLibrary.defaultURL.deletingLastPathComponent().appendingPathComponent("movie-country-catalog-v1.json")
    // Offline starter names, including the existing default. The full list is
    // dynamically fetched from Wikidata and augmented with observed origins.
    private static let starter: [String: String] = [
        "Q668": "India", "Q30": "United States", "Q145": "United Kingdom",
        "Q183": "Germany", "Q142": "France", "Q17": "Japan", "Q148": "China",
        "Q884": "South Korea", "Q159": "Russia", "Q29": "Spain", "Q38": "Italy",
        "Q16": "Canada", "Q408": "Australia", "Q96": "Mexico", "Q794": "Iran",
        "Q843": "Pakistan", "Q43": "Turkey", "Q155": "Brazil", "Q15180": "Soviet Union",
        "Q16957": "East Germany", "Q33946": "Czechoslovakia"
    ]
    private struct ResultSet: Decodable {
        struct Results: Decodable { let bindings: [Row] }
        struct Term: Decodable { let value: String }
        struct Row: Decodable { let country: Term; let name: Term }
        let results: Results
    }
    public static func validID(_ value: String) -> Bool {
        value.range(of: #"^Q[1-9][0-9]{0,15}$"#, options: .regularExpression) != nil
    }
    public static func load() -> [String: String] {
        let saved = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: cacheURL))) ?? [:]
        return starter.merging(saved) { _, new in new }
    }
    public static func save(_ names: [String: String]) throws {
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(names).write(to: cacheURL, options: .atomic)
    }
    public static func parse(_ data: Data) throws -> [String: String] {
        let rows = try JSONDecoder().decode(ResultSet.self, from: data).results.bindings
        guard rows.count <= 2000 else { throw MovieError.invalid("Incomplete country catalog.") }
        var result: [String: String] = [:]
        for row in rows {
            guard row.country.value.hasPrefix("http://www.wikidata.org/entity/") ||
                  row.country.value.hasPrefix("https://www.wikidata.org/entity/"),
                  let id = row.country.value.split(separator: "/").last.map(String.init), validID(id),
                  !row.name.value.isEmpty, row.name.value.count < 150 else { continue }
            result[id] = row.name.value
        }
        guard !result.isEmpty else { throw MovieError.invalid("No country names returned.") }
        return result
    }
    public static func fetch(observed: Set<String>) async throws -> [String: String] {
        let ids = observed.filter(validID).sorted()
        let values = Array(ids.prefix(300)).map { "wd:" + $0 }.joined(separator: " ")
        let query = """
        PREFIX wd: <http://www.wikidata.org/entity/>
        PREFIX wdt: <http://www.wikidata.org/prop/direct/>
        PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
        SELECT DISTINCT ?country ?name WHERE {
          { ?country wdt:P297 ?code . }
          UNION { VALUES ?country { \(values) } }
          ?country rdfs:label ?name .
          FILTER(LANG(?name) = "en")
        }
        LIMIT 2001
        """
        var components = URLComponents(string: "https://query.wikidata.org/sparql")!
        components.queryItems = [URLQueryItem(name: "query", value: query), URLQueryItem(name: "format", value: "json")]
        guard let url = components.url else { throw MovieError.invalid("Could not construct country catalog lookup.") }
        var request = URLRequest(url: url, timeoutInterval: 40)
        request.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        request.setValue("MIND/0.9.1 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "query.wikidata.org", data.count < 2_000_000 else {
            throw MovieError.invalid("Country directory unavailable; cached names retained.")
        }
        return try parse(data)
    }

    /// The selection is persisted by stable Wikidata IDs rather than by labels.
    public static func selection(stored: String, legacyExcludeIndia: Bool) -> Set<String> {
        if stored == "unset" { return legacyExcludeIndia ? ["Q668"] : [] }
        return Set(stored.split(separator: ",").map(String.init).filter(validID))
    }
}
