import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct TMDbMovieMetadata: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let year: Int?
    public let imdbID: String?
    public var url: URL { URL(string: "https://www.themoviedb.org/movie/" + id)! }
}

public enum TMDbMovieLookup {
    private struct SearchResult: Decodable {
        struct Movie: Decodable {
            let id: Int
            let title: String
            let original_title: String?
            let release_date: String?
        }
        let results: [Movie]
    }
    private struct Identifiers: Decodable { let imdb_id: String? }
    private static func get(_ path: String, parameters: [URLQueryItem], token: String) async throws -> Data {
        guard !token.isEmpty, token.allSatisfy({ !$0.isWhitespace && !$0.isNewline }) else {
            throw MovieError.invalid("TMDb API read access token missing or invalid.")
        }
        var components = URLComponents(string: "https://api.themoviedb.org/3/" + path)!
        components.queryItems = parameters
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw MovieError.invalid("Invalid TMDb request.") }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == "api.themoviedb.org", data.count <= 3_000_000 else {
            throw MovieError.invalid("TMDb lookup unavailable. Check your API access token.")
        }
        return data
    }
    public static func lookup(title: String, year: Int?, token: String) async throws -> TMDbMovieMetadata? {
        guard MovieMetadataMatcher.plausibleTitle(title) else { return nil }
        var query = [URLQueryItem(name: "query", value: title), URLQueryItem(name: "include_adult", value: "false")]
        if let year { query.append(.init(name: "year", value: String(year))) }
        let data = try await get("search/movie", parameters: query, token: token)
        guard let movie = try match(data, title: title, year: year) else { return nil }
        let ids = try await get("movie/" + String(movie.id) + "/external_ids", parameters: [], token: token)
        let imdbID = try JSONDecoder().decode(Identifiers.self, from: ids).imdb_id.flatMap {
            $0.range(of: #"^tt[0-9]{7,16}$"#, options: .regularExpression) != nil ? $0 : nil
        }
        return TMDbMovieMetadata(id: String(movie.id), title: movie.title,
                                  year: movie.release_date.flatMap { Int($0.prefix(4)) }, imdbID: imdbID)
    }
    private static func match(_ data: Data, title: String, year: Int?) throws -> SearchResult.Movie? {
        let rows = try JSONDecoder().decode(SearchResult.self, from: data).results
        let normalized = MovieIdentity.normalize(title)
        let matches = rows.filter { item in
            item.id > 0 && (MovieIdentity.normalize(item.title) == normalized ||
                           item.original_title.map(MovieIdentity.normalize) == normalized) &&
            (year == nil || item.release_date.flatMap { Int($0.prefix(4)) } == year)
        }
        return matches.count == 1 ? matches.first : nil
    }
}
