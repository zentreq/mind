import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Public, structured discovery only. A suggestion is never a confirmed tag.
public struct CurationSuggestion: Equatable, Identifiable {
    public let kind: CurationKind
    public let detail: String
    public let wikidataURL: URL
    public let officialURL: URL
    public var id: String { kind.id }
}

public enum CurationLookup {
    private struct ResultSet: Decodable {
        struct Results: Decodable { let bindings: [Row] }
        struct Term: Decodable { let value: String }
        struct Row: Decodable { let film: Term; let kind: Term?; let value: Term? }
        let results: Results
    }

    private static let prizes: [(id: String, kind: CurationKind, name: String)] = [
        ("Q102427", .academyWinner, "Academy Award for Best Picture"),
        ("Q131520", .academyCinematography, "Academy Award for Best Cinematography"),
        ("Q179808", .cannesPalme, "Palme d’Or"),
        ("Q209459", .veniceGoldenLion, "Golden Lion"),
        ("Q154590", .berlinGoldenBear, "Golden Bear")
    ]

    public static func request(for imdbID: String) throws -> URLRequest {
        guard MovieIdentity.validIMDbID(imdbID), imdbID.utf8.allSatisfy({ (48...57).contains($0) || $0 == 116 }),
              imdbID.count <= 20 else { throw MovieError.invalid("A confirmed IMDb title ID is required.") }
        let awardIDs = prizes.map { "wd:" + $0.id }.joined(separator: " ")
        let query = """
        PREFIX wd: <http://www.wikidata.org/entity/>
        PREFIX wdt: <http://www.wikidata.org/prop/direct/>
        SELECT DISTINCT ?film ?kind ?value WHERE {
          ?film wdt:P345 "\(imdbID)" .
          OPTIONAL {
            { ?film wdt:P9584 ?value . BIND("criterionID" AS ?kind) }
            UNION { ?film wdt:P12279 ?value . BIND("criterionSpine" AS ?kind) }
            UNION { VALUES ?value { \(awardIDs) } ?film wdt:P166 ?value . BIND("award" AS ?kind) }
            UNION { VALUES ?value { wd:Q102427 wd:Q131520 } ?film wdt:P1411 ?value . BIND("nomination" AS ?kind) }
            UNION { ?film (wdt:P1435|wdt:P166) wd:Q823422 . BIND("registry" AS ?kind) BIND("National Film Registry" AS ?value) }
          }
        }
        LIMIT 101
        """
        var components = URLComponents(string: "https://query.wikidata.org/sparql")!
        components.queryItems = [URLQueryItem(name: "query", value: query), URLQueryItem(name: "format", value: "json")]
        guard let url = components.url else { throw MovieError.invalid("Could not construct curation lookup.") }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        request.setValue("MIND/0.3 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
        return request
    }

    public static func lookup(imdbID: String) async throws -> [CurationSuggestion] {
        let (data, response) = try await URLSession.shared.data(for: request(for: imdbID))
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.url?.host == "query.wikidata.org", data.count <= 1_000_000 else {
            throw MovieError.invalid("Wikidata lookup unavailable. Try again later or use an official source.")
        }
        return try parse(data)
    }

    public static func parse(_ data: Data) throws -> [CurationSuggestion] {
        let rows = try JSONDecoder().decode(ResultSet.self, from: data).results.bindings
        let entities = Set(rows.map { $0.film.value })
        guard rows.count <= 100, entities.count <= 1 else {
            throw MovieError.invalid("Ambiguous or incomplete Wikidata result; verify the identity manually.")
        }
        guard let entity = entities.first else { return [] }
        guard entity.range(of: "^https?://www\\.wikidata\\.org/entity/Q[1-9][0-9]*$", options: .regularExpression) != nil,
              let qid = URL(string: entity)?.lastPathComponent,
              let reference = URL(string: "https://www.wikidata.org/wiki/" + qid) else {
            throw MovieError.invalid("Invalid Wikidata entity.")
        }
        func values(_ kind: String) -> [String] {
            Array(Set(rows.filter { $0.kind?.value == kind }.compactMap { $0.value?.value })).sorted()
        }
        func digits(_ value: String) -> Bool {
            !value.isEmpty && value.count <= 12 && value.utf8.allSatisfy { (48...57).contains($0) }
        }
        var found: [CurationSuggestion] = []
        func add(_ kind: CurationKind, _ detail: String, _ link: URL? = nil) {
            guard let official = link ?? kind.officialSource else { return }
            found.append(CurationSuggestion(kind: kind, detail: detail, wikidataURL: reference, officialURL: official))
        }
        let criterionIDs = values("criterionID").filter(digits)
        let spines = values("criterionSpine").filter(digits)
        if !criterionIDs.isEmpty || !spines.isEmpty {
            let filmPage = criterionIDs.count == 1 ? URL(string: "https://www.criterion.com/films/" + criterionIDs[0]) : nil
            let detail = spines.isEmpty
                ? "Wikidata lists a Criterion film ID; a numbered Collection release has not been established."
                : "Wikidata reports Criterion spine number(s): " + spines.joined(separator: ", ") + ". Verify the release and edition."
            add(.criterion, detail + " Your local copy’s edition is unknown.", filmPage)
        }
        let awards = Set(values("award"))
        let nominations = Set(values("nomination"))
        func contains(_ set: Set<String>, _ id: String) -> Bool {
            set.contains("http://www.wikidata.org/entity/" + id) || set.contains("https://www.wikidata.org/entity/" + id)
        }
        for prize in prizes where contains(awards, prize.id) {
            add(prize.kind, "Wikidata reports a direct film award: " + prize.name + ". Verify the year, category and recipient.")
        }
        let nominated = prizes.filter { contains(nominations, $0.id) }.map(\.name)
        if !nominated.isEmpty {
            add(.academyNomination, "Wikidata reports nomination(s): " + nominated.joined(separator: "; ") + ". Confirm separately from winning.")
        }
        if values("registry").contains("National Film Registry") {
            add(.registry, "Wikidata reports National Film Registry designation. Verify the official induction year.")
        }
        return found
    }
}
