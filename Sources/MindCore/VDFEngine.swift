import Foundation

// MIND's interface to the bundled, unmodified upstream Video Duplicate Finder CLI.
// See scripts/bundle-vdf.sh and docs/vdf-integration.md.
public enum DuplicateProfile: String, CaseIterable, Identifiable {
    case near = "Near duplicates"
    case visual = "Visual & altered"
    case ai = "AI visual & clips"
    case deep = "Visual, AI & audio"
    public var id: String { rawValue }
    public var usesAI: Bool { self == .ai || self == .deep }
    public var detail: String {
        switch self {
        case .near: return "VDF classic visual frame matching, including re-encodes."
        case .visual: return "Both classic grayscale and perceptual hashes."
        case .ai: return "Classic matching plus local AI embeddings and visual clip detection."
        case .deep: return "Classic and AI passes plus audio-fingerprint clip detection."
        }
    }
}

public struct VDFOptions {
    public var profile: DuplicateProfile = .visual
    public var similarity: Int = 96
    public var hashingWorkers: Int = 1
    public var includeImages = false
    public var recursive = true
    public var aiSimilarity: Int = 94
    public init() {}

    public func arguments(includes: [String], excludes: [String], database: URL, output: URL) throws -> [String] {
        let paths = Array(Set(includes)).sorted()
        guard !paths.isEmpty, paths.allSatisfy({ $0.hasPrefix("/") && $0 != "/" && $0 != "/Volumes" && $0 != "/System" && !$0.hasPrefix("/System/") }),
              excludes.allSatisfy({ $0.hasPrefix("/") && $0 != "/" }) else {
            throw MovieError.invalid("Select specific valid media directories.")
        }
        guard (50...100).contains(similarity), (1...16).contains(hashingWorkers),
              (50...100).contains(aiSimilarity) else { throw MovieError.invalid("Invalid VDF scan settings.") }
        var result = ["scan-and-compare", "--db", database.path, "--format", "json", "--output", output.path,
                      "--percent", String(similarity), "--parallelism", String(hashingWorkers),
                      "--checkpoint-interval", "5"]
        for path in paths { result += ["--include", path] }
        for path in Array(Set(excludes)).sorted() { result += ["--exclude", path] }
        if profile != .near { result += ["--combined-matching"] }
        if profile.usesAI { result += ["--ai-matching", "--ai-partial", "--ai-percent", String(aiSimilarity)] }
        if profile == .deep { result += ["--partial-clip-detection"] }
        if includeImages { result += ["--include-images"] }
        if !recursive { result += ["--no-subdirs"] }
        // Never set --action, --delete, --delete-permanent or arbitrary command strings.
        return result
    }
}

public struct VDFDuplicateItem: Codable, Equatable, Identifiable {
    public let path: String
    public let bytes: Int64
    public let similarity: Double
    public let duration: String?
    public let frameSize: String?
    public let format: String?
    public let bitrate: Double?
    public let hdr: String?
    public let audio: String?
    public let audioLanguages: String?
    public let subtitleLanguages: String?
    public let flags: String?
    public let partialOffset: String?
    public let isImage: Bool?
    public var id: String { path }
    public var name: String { URL(fileURLWithPath: path).lastPathComponent }

    enum CodingKeys: String, CodingKey {
        case path = "Path", bytes = "SizeLong", similarity = "Similarity", duration = "Duration"
        case frameSize = "FrameSize", format = "Format", bitrate = "BitRateKbs", hdr = "HdrFormat"
        case audio = "AudioFormat", audioLanguages = "AudioLanguages", subtitleLanguages = "SubtitleLanguages"
        case flags = "Flags", partialOffset = "PartialClipOffset", isImage = "IsImage"
    }
}

public struct VDFDuplicateGroup: Codable, Equatable, Identifiable {
    public let id: String
    public let items: [VDFDuplicateItem]
    enum CodingKeys: String, CodingKey { case id = "GroupId", items = "Items" }
    public var bytes: Int64 {
        // Saturate on oversized/malformed imported results.
        items.reduce(Int64(0)) { sum, item in
            let (total, overflow) = sum.addingReportingOverflow(item.bytes)
            return overflow ? Int64.max : total
        }
    }
}

public enum VDFResults {
    public static var directory: URL {
        MovieLibrary.defaultURL.deletingLastPathComponent().appendingPathComponent("VDF", isDirectory: true)
    }
    public static var report: URL { directory.appendingPathComponent("results.json") }
    public static var database: URL { directory.appendingPathComponent("engine-db", isDirectory: true) }

    /// Remove only MIND's saved report and, optionally, its private engine DB.
    /// No candidate paths from scan results are read or deleted.
    public static func reset(includeCache: Bool, in folder: URL = directory) throws {
        let manager = FileManager.default
        if includeCache {
            let db = folder.appendingPathComponent("engine-db", isDirectory: true)
            if manager.fileExists(atPath: db.path) { try manager.removeItem(at: db) }
        }
        let results = folder.appendingPathComponent("results.json")
        if manager.fileExists(atPath: results.path) { try manager.removeItem(at: results) }
    }

    public static func parse(_ data: Data) throws -> [VDFDuplicateGroup] {
        guard data.count <= 100_000_000 else { throw MovieError.invalid("VDF report exceeds 100 MB.") }
        let groups: [VDFDuplicateGroup]
        do { groups = try JSONDecoder().decode([VDFDuplicateGroup].self, from: data) }
        catch { throw MovieError.invalid("Unsupported JSON report. Use VDF CLI JSON group output (GroupId / Items).") }
        guard Set(groups.map(\.id)).count == groups.count,
              groups.allSatisfy({ group in
                  !group.id.isEmpty && group.items.count >= 2 &&
                  Set(group.items.map(\.path)).count == group.items.count &&
                  group.items.allSatisfy { !$0.path.isEmpty && $0.bytes >= 0 && $0.similarity.isFinite && (0...100).contains($0.similarity) }
              }) else { throw MovieError.invalid("Invalid or ambiguous VDF group data.") }
        return groups
    }
    public static func load(from url: URL = report) throws -> [VDFDuplicateGroup] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            if url == report { return [] }
            throw MovieError.invalid("Selected report no longer exists.")
        }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 100_000_000 else { throw MovieError.invalid("VDF report exceeds 100 MB.") }
        return try parse(Data(contentsOf: url))
    }
    public static func importReport(from url: URL) throws -> [VDFDuplicateGroup] {
        let groups = try load(from: url)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(groups).write(to: report, options: .atomic)
        return groups
    }
}

/// Process cancellation is cooperative: SIGINT lets VDF finish/checkpoint.
/// An interrupted run must not replace the prior valid report.
public final class VDFRunControl: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var process: Process?
    public init() {}
    public var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    public func start(_ process: Process) throws {
        lock.lock(); defer { lock.unlock() }
        guard !stopped else { throw MovieError.invalid("VDF scan was stopped.") }
        try process.run()
        self.process = process
    }
    public func stop() {
        lock.lock(); defer { lock.unlock() }
        stopped = true
        if let process, process.isRunning { process.interrupt() }
    }
    public func finish() { lock.lock(); process = nil; lock.unlock() }
}

public enum VDFEngine {
    public static func validExecutable(_ path: String) -> Bool {
        guard ["vdf-cli", "VDF.CLI"].contains(URL(fileURLWithPath: path).lastPathComponent) else { return false }
        return FileManager.default.isExecutableFile(atPath: path)
    }
    public static let bundledVersion = "4.2.0"

    public static var bundledExecutable: String? {
        guard let folder = Bundle.main.resourceURL else { return nil }
        let path = folder.appendingPathComponent("VDF-engine", isDirectory: true).appendingPathComponent("vdf-cli").path
        return validExecutable(path) ? path : nil
    }

    /// Keep VDF's portable-mode state and optional AI assets in Application Support,
    /// not in the signed application or the existing desktop VDF installation.
    private static let stagingLock = NSLock()
    public static func stageBundledEngine(from source: URL, in folder: URL = VDFResults.directory) throws -> URL {
        stagingLock.lock()
        defer { stagingLock.unlock() }
        guard validExecutable(source.path) else {
            throw MovieError.invalid("MIND's bundled VDF engine is missing or not executable. Rebuild the app.")
        }
        let manager = FileManager.default
        let runtime = folder.appendingPathComponent("engine-" + bundledVersion, isDirectory: true)
        try manager.createDirectory(at: runtime, withIntermediateDirectories: true)
        let releaseFolder = source.deletingLastPathComponent()
        let files = try manager.contentsOfDirectory(at: releaseFolder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        for file in files {
            // The upstream Native AOT executable and its shipped companion files
            // are regular files. Do not copy debug directories or runtime state.
            guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            let target = runtime.appendingPathComponent(file.lastPathComponent)
            if manager.fileExists(atPath: target.path) && manager.contentsEqual(atPath: file.path, andPath: target.path) { continue }
            // Only replace names present in the bundled upstream release.
            let temporary = runtime.appendingPathComponent(".stage-" + UUID().uuidString)
            defer { try? manager.removeItem(at: temporary) }
            try manager.copyItem(at: file, to: temporary)
            if manager.fileExists(atPath: target.path) { try manager.removeItem(at: target) }
            try manager.moveItem(at: temporary, to: target)
        }
        let executable = runtime.appendingPathComponent(source.lastPathComponent)
        guard validExecutable(executable.path) else { throw MovieError.invalid("Could not stage MIND's VDF engine.") }
        return executable
    }

    /// Finder launches use a minimal PATH. Detect locally installed FFmpeg
    /// without requiring a separately launched VDF app or altering the system.
    public static var mediaToolDirectories: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let known = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin",
                     "/opt/homebrew/opt/ffmpeg/bin", "/opt/homebrew/opt/ffmpeg@8/bin",
                     "/Applications/Video Duplicate Finder.app/Contents/MacOS/bin",
                     "/Applications/Video Duplicate Finder.app/Contents/MacOS",
                     home + "/Applications/Video Duplicate Finder.app/Contents/MacOS/bin",
                     home + "/Applications/Video Duplicate Finder.app/Contents/MacOS",
                     home + "/Downloads/Video Duplicate Finder.app/Contents/MacOS/bin",
                     home + "/Downloads/Video Duplicate Finder.app/Contents/MacOS",
                     home + "/bin", home + "/.local/bin", "/usr/bin", "/bin"]
        let inherited = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var seen = Set<String>()
        return (known + inherited).filter { $0.hasPrefix("/") && seen.insert($0).inserted }
    }

    public static var mediaToolsAvailable: Bool {
        let manager = FileManager.default
        return ["ffmpeg", "ffprobe"].allSatisfy { tool in
            mediaToolDirectories.contains { manager.isExecutableFile(atPath: URL(fileURLWithPath: $0).appendingPathComponent(tool).path) }
        }
    }

    public static func run(executable: String, sources: [MovieScanSource], excludes: [String],
                           options: VDFOptions, control: VDFRunControl,
                           log: @escaping (String) -> Void) throws -> [VDFDuplicateGroup] {
        guard validExecutable(executable) else { throw MovieError.invalid("MIND’s bundled VDF engine is missing. Rebuild the app.") }
        guard mediaToolsAvailable else { throw MovieError.invalid("FFmpeg/FFprobe are missing. Install FFmpeg (for example: brew install ffmpeg), then recheck.") }
        for source in sources { try source.validateMountedRoot() }
        let folder = VDFResults.directory
        let runtime = try stageBundledEngine(from: URL(fileURLWithPath: executable), in: folder)
        let db = VDFResults.database
        try FileManager.default.createDirectory(at: db, withIntermediateDirectories: true)
        let temporary = folder.appendingPathComponent("run-" + UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: temporary); control.finish() }
        let args = try options.arguments(includes: sources.map { $0.folder.path }, excludes: excludes, database: db, output: temporary)
        let process = Process()
        let pipe = Pipe()
        process.executableURL = runtime
        process.arguments = args
        process.currentDirectoryURL = folder
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = mediaToolDirectories.joined(separator: ":")
        process.environment = environment
        process.standardOutput = pipe
        process.standardError = pipe
        try control.start(process)
        var tail = ""
        var lastUpdate = Date.distantPast
        while true {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            let message = String(decoding: chunk, as: UTF8.self)
            tail += message.replacingOccurrences(of: "\r", with: "\n")
            if tail.count > 16_000 { tail = String(tail.suffix(16_000)) }
            let now = Date()
            if now.timeIntervalSince(lastUpdate) >= 0.4 { log(tail); lastUpdate = now }
        }
        process.waitUntilExit()
        log(tail)
        guard !control.cancelled else { throw MovieError.invalid("Stopped VDF. Previous report retained; VDF's own database may contain checkpoints.") }
        guard process.terminationStatus == 0 else {
            throw MovieError.invalid("VDF exited with code \(process.terminationStatus). Check the engine log, CLI version and FFmpeg installation.")
        }
        guard FileManager.default.fileExists(atPath: temporary.path) else { throw MovieError.invalid("VDF did not produce a JSON report.") }
        return try VDFResults.importReport(from: temporary)
    }
}
