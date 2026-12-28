import Foundation

/// A provider reply is valid only for the same catalog identity and file
/// versions which were inspected. Indexing may change the group while waiting.
public struct MovieMetadataWork: Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let year: Int?
    public let imdbID: String?
    public let versions: [MediaVersion]
    public let kind: String

    public init(_ film: Film) {
        id = film.id; title = film.title; year = film.year; imdbID = film.imdbID
        versions = film.versions; kind = film.kind.rawValue
    }

    public func isCurrent(_ film: Film) -> Bool { self == MovieMetadataWork(film) }
}

public enum MovieMetadataQueue {
    /// Recompute from the latest catalog between batches; never rely on array
    /// offsets captured before asynchronous filesystem or network work.
    public static func pending(in library: MovieLibrary, checked: [UUID: MovieMetadataWork] = [:],
                               priority: UUID? = nil, retryUnmatched: Bool = false) -> [UUID] {
        let eligible = library.films.filter { film in
            film.kind != .tvSeries && film.kind != .clip &&
            (checked[film.id]?.isCurrent(film) != true) &&
            (film.metadataRevision != MovieMetadataMatcher.revision ||
             (retryUnmatched && (film.imdbID == nil || film.appleMetadata == nil)))
        }
        let first = eligible.filter { $0.id == priority }
        let movies = eligible.filter { $0.id != priority && $0.kind == .movie }
        let others = eligible.filter { $0.id != priority && $0.kind != .movie }
        return (first + movies + others).map(\.id)
    }
}
