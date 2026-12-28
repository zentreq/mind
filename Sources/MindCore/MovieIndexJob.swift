import Foundation

/// A directory cursor contains filenames, not an unstable enumerator offset.
/// Completed directories are not reopened to re-index their content.
public struct MovieIndexFrame: Codable, Equatable, Sendable {
    public var components: [String]
    public var afterName: String?
    public init(components: [String], afterName: String? = nil) {
        self.components = components; self.afterName = afterName
    }
}
public struct MovieIndexCursor: Codable, Equatable, Sendable {
    public var frames: [MovieIndexFrame] = [MovieIndexFrame(components: [])]
    public var visited = 0
    public var videos = 0
    public var unreadable = 0
    public var volumePath: String?
    public var volumeUUID: String?
    public var isComplete: Bool { frames.isEmpty }

    public init(volumePath: String?, volumeUUID: String?) {
        self.volumePath = volumePath; self.volumeUUID = volumeUUID
    }
}
public struct MovieIndexSourceState: Codable, Equatable, Sendable, Identifiable {
    public var id: String { source.id }
    public let source: MovieScanSource
    public var cursor: MovieIndexCursor?
    public var lastError: String?
    public var complete: Bool { cursor?.isComplete == true }
    public init(source: MovieScanSource) { self.source = source }
}
public struct MovieIndexJob: Codable, Equatable, Sendable {
    public var sources: [MovieIndexSourceState]
    public var finished: Int { sources.filter(\.complete).count }
    public var videos: Int { sources.reduce(0) { $0 + ($1.cursor?.videos ?? 0) } }
    public var unreadable: Int { sources.reduce(0) { $0 + ($1.cursor?.unreadable ?? 0) } }
    public var complete: Bool { finished == sources.count }
    public init(sources: [MovieScanSource]) {
        self.sources = MovieScanSource.unique(sources).map { MovieIndexSourceState(source: $0) }
    }
}

public struct MovieIndexBatch: Sendable {
    public let files: [MediaVersion]
    public let cursor: MovieIndexCursor
}

/// A single actor holds the active directory listings in memory; the durable
/// DFS stack contains only the last processed filename in each open directory.
/// Pausing/relaunching re-lists those open directories, not completed subtrees.
public actor MovieIndexWalker {
    private let source: MovieScanSource
    private var cursor: MovieIndexCursor?
    private struct Listing {
        let entries: [URL]
        var next: Int
    }
    private var listings: [[String]: Listing] = [:]
    private let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
                                             .fileSizeKey, .contentModificationDateKey, .volumeURLKey, .volumeUUIDStringKey]
    public init(source: MovieScanSource, cursor: MovieIndexCursor? = nil) {
        self.source = source; self.cursor = cursor
    }
    private func nameLess(_ a: String, _ b: String) -> Bool {
        a.utf8.lexicographicallyPrecedes(b.utf8)
    }
    private func validName(_ s: String) -> Bool {
        !s.isEmpty && s != "." && s != ".." && !s.contains("/") && !s.contains("\u{0}")
    }
    private func validate(_ saved: MovieIndexCursor) throws {
        guard saved.visited >= 0, saved.videos >= 0, saved.unreadable >= 0,
              saved.videos <= saved.visited, saved.frames.first?.components.isEmpty != false else {
            throw MovieError.invalid("The saved indexing checkpoint is invalid.")
        }
        for (i, frame) in saved.frames.enumerated() {
            guard frame.components.allSatisfy(validName), frame.afterName.map(validName) ?? true else {
                throw MovieError.invalid("Invalid directory cursor.")
            }
            if i > 0 {
                let parent = saved.frames[i - 1]
                guard let name = parent.afterName, frame.components == parent.components + [name] else {
                    throw MovieError.invalid("Invalid directory stack.")
                }
            }
        }
    }
    private func rootState() throws -> (String?, String?) {
        let root = source.folder.standardizedFileURL
        guard root.isFileURL, root.path.hasPrefix("/"), root.path != "/", root.path != "/Volumes",
              root.path != "/System", !root.path.hasPrefix("/System/") else {
            throw MovieError.invalid("Select a specific drive or media folder.")
        }
        try source.validateMountedRoot()
        // A selected subfolder of an external volume must not resume into an
        // empty local mountpoint after the volume is disconnected.
        let parts = root.pathComponents
        if parts.count >= 3 && parts[1] == "Volumes" {
            let mount = "/Volumes/" + parts[2]
            let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) ?? []
            guard mounted.contains(where: { $0.standardizedFileURL.path == mount }) else {
                throw MovieError.invalid("Reconnect the original drive or NAS share before resuming.")
            }
        }
        let values = try URL(fileURLWithPath: root.path).resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .volumeURLKey, .volumeUUIDStringKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw MovieError.invalid("The selected directory is unavailable.") }
        return (values.volume?.standardizedFileURL.path, values.volumeUUIDString)
    }
    private func validateRoot(_ saved: MovieIndexCursor) throws {
        let (volume, uuid) = try rootState()
        if let expected = saved.volumePath, volume != expected {
            throw MovieError.invalid("The source volume changed. Reconnect the original volume.")
        }
        if let expected = saved.volumeUUID, uuid?.caseInsensitiveCompare(expected) != .orderedSame {
            throw MovieError.invalid("The source volume identity changed. Reconnect the original volume.")
        }
    }
    private func directory(_ components: [String], state: MovieIndexCursor) throws -> URL {
        var url = source.folder
        for component in components {
            url = url.appendingPathComponent(component, isDirectory: true)
            let values = try url.resourceValues(forKeys: keys)
            guard values.isDirectory == true, values.isSymbolicLink != true, values.isPackage != true,
                  state.volumePath == nil || values.volume == nil || values.volume?.standardizedFileURL.path == state.volumePath else {
                throw MovieError.invalid("A saved subdirectory moved or is no longer safe to traverse.")
            }
        }
        return url
    }
    public func nextBatch(control: MovieScanControl, maxEntries: Int = 3000, maxSeconds: TimeInterval = 5) throws -> MovieIndexBatch {
        var state: MovieIndexCursor
        if let cursor {
            state = cursor
            try validate(state)
            try validateRoot(state)
        } else {
            let (volume, uuid) = try rootState()
            state = MovieIndexCursor(volumePath: volume, volumeUUID: uuid)
        }
        let start = Date()
        let previousCount = state.visited
        var files: [MediaVersion] = []
        while !state.frames.isEmpty && !control.isCancelled {
            if state.visited - previousCount >= max(1, maxEntries) || (state.visited > previousCount && Date().timeIntervalSince(start) >= maxSeconds) { break }
            let frameIndex = state.frames.count - 1
            let frame = state.frames[frameIndex]
            var listing: Listing
            if let cached = listings[frame.components] {
                listing = cached
            } else {
                do {
                    let dir = try directory(frame.components, state: state)
                    let entries = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
                        .sorted { nameLess($0.lastPathComponent, $1.lastPathComponent) }
                    let next = frame.afterName.map { name in entries.firstIndex(where: { nameLess(name, $0.lastPathComponent) }) ?? entries.count } ?? 0
                    listing = Listing(entries: entries, next: next)
                } catch {
                    // Inaccessible roots are retryable, not completed sources.
                    try validateRoot(state)
                    if frame.components.isEmpty { throw error }
                    state.unreadable += 1
                    state.frames.removeLast()
                    continue
                }
            }
            guard listing.next < listing.entries.count else {
                listings.removeValue(forKey: frame.components)
                state.frames.removeLast()
                continue
            }
            let url = listing.entries[listing.next]
            listing.next += 1
            listings[frame.components] = listing
            let name = url.lastPathComponent
            state.frames[frameIndex].afterName = name
            state.visited += 1
            guard let values = try? url.resourceValues(forKeys: keys) else { state.unreadable += 1; continue }
            if values.isSymbolicLink == true || (state.volumePath != nil && values.volume != nil && values.volume?.standardizedFileURL.path != state.volumePath) { continue }
            if values.isDirectory == true && values.isPackage != true {
                state.frames.append(MovieIndexFrame(components: frame.components + [name]))
            } else if values.isRegularFile == true, MovieScanner.videoExtensions.contains(url.pathExtension.lowercased()), let size = values.fileSize {
                files.append(MediaVersion(path: url.standardizedFileURL.path, bytes: Int64(size), modified: values.contentModificationDate))
                state.videos += 1
            }
        }
        // If a drive went offline mid-batch, throw without committing its
        // cursor or files; the last atomic catalog checkpoint remains intact.
        try validateRoot(state)
        cursor = state
        return MovieIndexBatch(files: files, cursor: state)
    }
}
