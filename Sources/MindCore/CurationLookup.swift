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
    /// The observed statement is a community-data signal, not primary-source verification.
    public var automaticTag: CurationTag {
        CurationTag(automatic: kind, reason: detail, evidence: wikidataURL, official: officialURL,
                    provenance: "Wikidata · automatic, not independently verified")
    }
}

public struct CurationBatchResult {
    public let suggestions: [String: [CurationSuggestion]]
    public let reception: [String: [FilmRating]]
}

public enum CurationLookup {
    private struct ResultSet: Decodable {
        struct Results: Decodable { let bindings: [Row] }
        struct Term: Decodable { let value: String }
        struct Row: Decodable { let film: Term; let kind: Term?; let value: Term?; let imdb: Term?; let date: Term?; let slug: Term? }
        let results: Results
    }

    private static let prizes: [(id: String, kind: CurationKind, name: String)] = [
        ("Q102427", .academyWinner, "Academy Award for Best Picture"),
        ("Q131520", .academyCinematography, "Academy Award for Best Cinematography"),
        ("Q179808", .cannesPalme, "Palme d’Or"),
        ("Q209459", .veniceGoldenLion, "Golden Lion"),
        ("Q154590", .berlinGoldenBear, "Golden Bear")
    ]

    private static let collections: [(label: String, kind: CurationKind)] = [
        ("Warner Archive Collection", .warnerArchive),
        ("Masters of Cinema", .mastersOfCinema),
        ("Arrow Video", .arrowVideo),
        ("Kino Lorber Studio Classics", .kinoClassics),
        ("Shout Select", .shoutSelect),
        ("BFI Flipside", .bfiFlipside)
    ]

    public static func request(for imdbID: String) throws -> URLRequest {
        try request(for: [imdbID])
    }

    public static func request(for imdbIDs: [String]) throws -> URLRequest {
        guard !imdbIDs.isEmpty, imdbIDs.count <= AutomaticCuration.batchSize,
              imdbIDs.allSatisfy({ MovieIdentity.validIMDbID($0) && $0.utf8.allSatisfy({ (48...57).contains($0) || $0 == 116 }) && $0.count <= 18 }) else {
            throw MovieError.invalid("Confirmed IMDb title IDs are required.")
        }
        let ids = Set(imdbIDs).sorted().map { "\"" + $0 + "\"" }.joined(separator: " ")
        let awardIDs = prizes.map { "wd:" + $0.id }.joined(separator: " ")
        let labels = collections.map { "\"" + $0.label + "\"@en" }.joined(separator: " ")
        let query = """
        PREFIX wd: <http://www.wikidata.org/entity/>
        PREFIX wdt: <http://www.wikidata.org/prop/direct/>
        PREFIX p: <http://www.wikidata.org/prop/>
        PREFIX ps: <http://www.wikidata.org/prop/statement/>
        PREFIX pq: <http://www.wikidata.org/prop/qualifier/>
        PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
        PREFIX wikibase: <http://wikiba.se/ontology#>
        SELECT DISTINCT ?imdb ?film ?kind ?value ?date ?slug WHERE {
          VALUES ?imdb { \(ids) }
          ?film wdt:P345 ?imdb .
          OPTIONAL {
            { ?film wdt:P9584 ?value . BIND("criterionID" AS ?kind) }
            UNION { ?film wdt:P12279 ?value . BIND("criterionSpine" AS ?kind) }
            UNION { VALUES ?value { \(awardIDs) } ?film wdt:P166 ?value . BIND("award" AS ?kind) }
            UNION { VALUES ?value { wd:Q102427 wd:Q131520 } ?film wdt:P1411 ?value . BIND("nomination" AS ?kind) }
            UNION { ?film (wdt:P1435|wdt:P166) wd:Q823422 . BIND("registry" AS ?kind) BIND("National Film Registry" AS ?value) }
            UNION {
              ?film (wdt:P750|wdt:P179) ?collection .
              ?collection rdfs:label ?value .
              VALUES ?value { \(labels) }
              BIND("collection" AS ?kind)
            }
            UNION {
              ?film p:P444 ?review .
              ?review ps:P444 ?value ; pq:P447 wd:Q1202529 .
              FILTER NOT EXISTS { ?review wikibase:rank wikibase:DeprecatedRank }
              BIND("fbwScore" AS ?kind)
            }
            UNION { ?film wdt:P12684 ?value . BIND("fbwID" AS ?kind) }
            UNION {
              ?film p:P444 ?review ; wdt:P6127 ?slug .
              ?review ps:P444 ?value ; pq:P447 wd:Q18709181 ; pq:P585 ?date .
              FILTER NOT EXISTS { ?review wikibase:rank wikibase:DeprecatedRank }
              BIND("letterboxdScore" AS ?kind)
            }
            UNION {
              ?film p:P444 ?review ; wdt:P1258 ?slug .
              ?review ps:P444 ?value ; pq:P447 wd:Q105584 ; pq:P585 ?date ; pq:P459 wd:Q108403393 .
              FILTER NOT EXISTS { ?review wikibase:rank wikibase:DeprecatedRank }
              BIND("rtCriticsScore" AS ?kind)
            }
          }
        }
        LIMIT \(100 * imdbIDs.count + 1)
        """
        var components = URLComponents(string: "https://query.wikidata.org/sparql")!
        components.queryItems = [URLQueryItem(name: "query", value: query), URLQueryItem(name: "format", value: "json")]
        guard let url = components.url else { throw MovieError.invalid("Could not construct curation lookup.") }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        request.setValue("MIND/0.8.2 (https://github.com/zentreq/mind)", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func fetch(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.url?.host == "query.wikidata.org", data.count <= 2_000_000 else {
            throw MovieError.invalid("Wikidata lookup unavailable. Try again later.")
        }
        return data
    }

    public static func lookup(imdbID: String) async throws -> [CurationSuggestion] {
        let data = try await fetch(request(for: imdbID))
        return try parse(data)
    }

    public static func lookup(imdbIDs: [String]) async throws -> [String: [CurationSuggestion]] {
        let data = try await fetch(request(for: imdbIDs))
        return try parseBatch(data, ids: imdbIDs)
    }

    public static func lookupBatch(imdbIDs: [String]) async throws -> CurationBatchResult {
        let data = try await fetch(request(for: imdbIDs))
        return try parseBatchDetails(data, ids: imdbIDs)
    }

    public static func parseBatch(_ data: Data, ids: [String]) throws -> [String: [CurationSuggestion]] {
        try parseBatchDetails(data, ids: ids).suggestions
    }

    public static func parseBatchDetails(_ data: Data, ids: [String]) throws -> CurationBatchResult {
        let rows = try JSONDecoder().decode(ResultSet.self, from: data).results.bindings
        let expected = Set(ids)
        guard rows.count <= 100 * expected.count,
              rows.allSatisfy({ $0.imdb.map { expected.contains($0.value) } == true }) else {
            throw MovieError.invalid("Incomplete or unexpected curation batch response.")
        }
        let grouped = Dictionary(grouping: rows, by: { $0.imdb!.value })
        var result: [String: [CurationSuggestion]] = [:]
        var reception: [String: [FilmRating]] = [:]
        for id in expected {
            let filmRows = grouped[id] ?? []
            if Set(filmRows.map { $0.film.value }).count > 1 { result[id] = []; continue }
            result[id] = try parseRows(filmRows)
            reception[id] = parseReception(filmRows)
        }
        return CurationBatchResult(suggestions: result, reception: reception)
    }

    private static func parseReception(_ rows: [ResultSet.Row]) -> [FilmRating] {
        let dateFormat = ISO8601DateFormatter()
        var values: [RatingSource: [FilmRating]] = [:]
        for row in rows {
            guard let text = row.value?.value.trimmingCharacters(in: .whitespacesAndNewlines),
                  let stamp = row.date?.value, let recorded = dateFormat.date(from: stamp), recorded <= Date(),
                  let slug = row.slug?.value else { continue }
            let source: RatingSource
            let url: String
            let number: String
            switch row.kind?.value {
            case "letterboxdScore":
                guard text.hasSuffix("/5"), slug.range(of: #"^[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil else { continue }
                source = .letterboxd
                url = "https://letterboxd.com/film/" + slug + "/"
                number = String(text.dropLast(2))
            case "rtCriticsScore":
                guard text.hasSuffix("%"), slug.range(of: #"^m/[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil else { continue }
                source = .rtCritics
                url = "https://www.rottentomatoes.com/" + slug
                number = String(text.dropLast())
            default: continue
            }
            guard let score = Double(number.trimmingCharacters(in: .whitespaces)),
                  let rating = FilmRating(source: source, value: score, url: url,
                    provenance: "Wikidata · dated score snapshot", recorded: recorded) else { continue }
            values[source, default: []].append(rating)
        }
        // Never conflate community ratings and critics' ratings or choose between conflicting same-date values.
        return RatingSource.allCases.compactMap { source in
            guard let ratings = values[source], let latest = ratings.map(\.recorded).max() else { return nil }
            let current = ratings.filter { $0.recorded == latest }
            guard Set(current.map(\.value)).count == 1, Set(current.map(\.url)).count == 1 else { return nil }
            return current.first
        }
    }

    @discardableResult
    public static func applyReception(_ ratings: [FilmRating], to film: inout Film) -> Int {
        var count = 0
        for rating in ratings where rating.source != .imdb {
            if let prior = film.ratings.first(where: { $0.source == rating.source }),
               (!prior.provenance.hasPrefix("Wikidata ·") || prior.recorded >= rating.recorded) { continue }
            film.setRating(rating)
            count += 1
        }
        return count
    }

    public static func parse(_ data: Data) throws -> [CurationSuggestion] {
        try parseRows(JSONDecoder().decode(ResultSet.self, from: data).results.bindings)
    }

    private static func parseRows(_ rows: [ResultSet.Row]) throws -> [CurationSuggestion] {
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
            add(spines.isEmpty ? .criterionCatalog : .criterion, detail + " Your local copy’s edition is unknown.", filmPage)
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
        for collection in collections where values("collection").contains(collection.label) {
            add(collection.kind, "Wikidata explicitly lists \(collection.label) as distributor or series. Local edition unknown; check the official collection.")
        }
        let scores = Set(values("fbwScore").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let recognized = scores.intersection(["wertvoll", "besonders wertvoll"])
        let fbwIDs = values("fbwID").filter { $0.range(of: #"^[a-zA-Z0-9_-]{1,160}$"#, options: .regularExpression) != nil }
        if recognized.count == 1, let rating = recognized.first {
            let link = fbwIDs.count == 1 ? URL(string: "https://www.fbw-filmbewertung.com/film/" + fbwIDs[0]) : nil
            add(rating == "wertvoll" ? .fbw : .fbwSpecial,
                "Wikidata reports the FBW distinction: Prädikat " + rating + ". Verify the source film page.", link)
        }
        return found
    }
}


