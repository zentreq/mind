import Foundation

public struct CurationImportResult {
    public let films: [Film]
    public let added: Int
    public let notMatched: Int
    public let alreadyPresent: Int
}

/// Import a locally prepared, user-reviewed evidence list. Never guess a title,
/// overwrite existing tags, or assign a row to ambiguous local identities.
public enum CurationImport {
    public static func enrich(_ films: [Film], from url: URL) throws -> CurationImportResult {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 10_000_000 else { throw MovieError.invalid("Curation TSV must be under 10 MB.") }
        let contents = try String(contentsOf: url, encoding: .utf8)
        return try parse(films, text: contents)
    }

    public static func parse(_ films: [Film], text: String) throws -> CurationImportResult {
        let lines = text.components(separatedBy: .newlines)
        guard lines.first == "imdb_id\tkind\treason\tevidence_url" else {
            throw MovieError.invalid("Expected TSV header: imdb_id, kind, reason, evidence_url (tab-separated).")
        }
        var result = films
        var index: [String: [Int]] = [:]
        for (i, film) in films.enumerated() {
            if let id = film.imdbID { index[id, default: []].append(i) }
        }
        var added = 0, notMatched = 0, alreadyPresent = 0
        for (offset, line) in lines.dropFirst().enumerated() where !line.isEmpty {
            let columns = line.components(separatedBy: "\t")
            guard columns.count == 4, MovieIdentity.validIMDbID(columns[0]),
                  let kind = CurationKind(rawValue: columns[1]),
                  let tag = CurationTag(kind: kind, reason: columns[2], url: columns[3].isEmpty ? nil : columns[3]) else {
                throw MovieError.invalid("Invalid curation TSV row \(offset + 2). No changes were imported.")
            }
            guard let matches = index[columns[0]], matches.count == 1, let i = matches.first else { notMatched += 1; continue }
            guard !result[i].tags.contains(where: { $0.kind == kind }) else { alreadyPresent += 1; continue }
            result[i].tags.append(tag)
            added += 1
        }
        return CurationImportResult(films: result, added: added, notMatched: notMatched, alreadyPresent: alreadyPresent)
    }
}
