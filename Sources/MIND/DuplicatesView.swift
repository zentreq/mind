import AppKit
import SwiftUI
import MindCore

struct DuplicatesView: View {
    @AppStorage("mind.vdf.cli") private var savedCLI = ""
    @AppStorage("mind.vdf.gui") private var savedGUI = ""
    @State private var choices: [MovieScanSource] = []
    @State private var excludedPaths: [String] = []
    @State private var selectedSources: [MovieScanSource] = []
    @State private var discoveryNotices: [String] = []
    @State private var showPicker = false
    @State private var discovering = false
    @State private var options = VDFOptions()
    @State private var running = false
    @State private var stopping = false
    @State private var control: VDFRunControl?
    @State private var engineLog = ""
    @State private var status = "Connect the official VDF CLI or import its JSON report."
    @State private var groups: [VDFDuplicateGroup] = []
    @State private var selection: String?
    @State private var search = ""
    @State private var loaded = false

    private var cli: String? {
        VDFEngine.validExecutable(savedCLI) ? savedCLI : VDFEngine.discoveredExecutable
    }
    private var visible: [VDFDuplicateGroup] {
        groups.filter { group in
            search.isEmpty || group.items.contains { $0.path.localizedCaseInsensitiveContains(search) }
        }.sorted { $0.bytes > $1.bytes }
    }
    private func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .decimal) }

    private func selectCLI() {
        let panel = NSOpenPanel()
        panel.title = "Choose official VDF CLI executable (vdf-cli)"
        panel.canChooseFiles = true; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard VDFEngine.validExecutable(url.path) else { status = "Choose the extracted executable named vdf-cli or VDF.CLI. It must be executable."; return }
        savedCLI = url.path; status = "VDF CLI selected."
    }
    private func openGUI() {
        if !savedGUI.isEmpty, FileManager.default.fileExists(atPath: savedGUI) {
            NSWorkspace.shared.open(URL(fileURLWithPath: savedGUI)); return
        }
        let paths = ["/Applications/Video Duplicate Finder.app", FileManager.default.homeDirectoryForCurrentUser.path + "/Applications/Video Duplicate Finder.app"]
        if let path = paths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            savedGUI = path; NSWorkspace.shared.open(URL(fileURLWithPath: path)); return
        }
        let panel = NSOpenPanel()
        panel.title = "Locate Video Duplicate Finder.app"
        panel.canChooseFiles = true; panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url, url.pathExtension == "app" {
            savedGUI = url.path; NSWorkspace.shared.open(url)
        }
    }
    private func chooseDrives() {
        guard !running, !discovering else { return }
        discovering = true
        let overrides = UserDefaults.standard.dictionary(forKey: "mind.roles") as? [String: String] ?? [:]
        DispatchQueue.global(qos: .userInitiated).async {
            let discovery = Inventory.discover()
            let sources = MovieScanSource.drives(from: discovery.items, roleOverrides: overrides)
            DispatchQueue.main.async {
                choices = sources; discoveryNotices = discovery.notices
                discovering = false; showPicker = true
            }
        }
    }
    private func chooseFolders() {
        let panel = NSOpenPanel()
        panel.title = "Select media folders for VDF"
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            selectedSources = MovieScanSource.unique(panel.urls.map { MovieScanSource(folder: $0) })
            excludedPaths = []
        }
    }
    private func scan() {
        guard !running, let executable = cli, !selectedSources.isEmpty else { return }
        if options.profile.usesAI {
            let alert = NSAlert()
            alert.messageText = "Enable VDF's local AI matching?"
            alert.informativeText = "VDF may download its ONNX Runtime and model on first use. VDF scans your video frames locally; MIND does not upload media. Continue?"
            alert.addButton(withTitle: "Scan"); alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let run = VDFRunControl()
        let sources = selectedSources; let excludes = excludedPaths; let settings = options
        control = run; running = true; stopping = false; engineLog = ""; status = "VDF is scanning selected sources…"
        DispatchQueue.global(qos: .utility).async {
            let result = Result {
                try VDFEngine.run(executable: executable, sources: sources, excludes: excludes, options: settings, control: run) { text in
                    DispatchQueue.main.async { if control === run { engineLog = text } }
                }
            }
            DispatchQueue.main.async {
                running = false; control = nil; stopping = false
                switch result {
                case .success(let found): groups = found; selection = found.first?.id; status = "VDF found \(found.count.formatted()) candidate groups. Review every version; no deletion approval."
                case .failure(let error): status = error.localizedDescription
                }
            }
        }
    }
    private func importReport() {
        let panel = NSOpenPanel()
        panel.title = "Import VDF CLI JSON results"
        panel.canChooseFiles = true; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { groups = try VDFResults.importReport(from: url); selection = groups.first?.id; status = "Imported \(groups.count) candidate groups." }
        catch { status = error.localizedDescription }
    }
    private func exportReport() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "VDF-results.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try JSONEncoder().encode(groups).write(to: url, options: .atomic); status = "Report saved." }
        catch { status = error.localizedDescription }
    }

    private func resetScan() {
        guard loaded, !running else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Clear previous duplicate scan?"
        alert.informativeText = "Clear the saved results only and keep VDF's fingerprint cache, or reset both to start a fresh scan. This does not delete media, change your source selections or touch the separate VDF desktop app's database."
        alert.addButton(withTitle: "Clear results")
        alert.addButton(withTitle: "Clear results and cache")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return }
        let includeCache = response == .alertSecondButtonReturn
        do {
            try VDFResults.reset(includeCache: includeCache)
            groups = []
            selection = nil
            search = ""
            engineLog = ""
            status = includeCache ? "Results and MIND's VDF cache cleared. Next scan starts fresh." : "Previous results cleared. Engine cache retained."
        } catch {
            status = "Could not clear previous scan: " + error.localizedDescription
        }
    }

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Filter candidate paths", text: $search)
                Text("\(groups.count.formatted()) duplicate groups").font(.caption).foregroundStyle(.secondary)
                Button("Reset scan…", action: resetScan)
                    .disabled(running || !loaded)
                    .help("Clear saved results, or clear both results and the engine cache")
                List(selection: $selection) {
                    ForEach(visible) { group in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(group.items.first?.name ?? "Group").lineLimit(1).fontWeight(.medium)
                            Text("\(group.items.count) versions · \(bytes(group.bytes)) combined").font(.caption).foregroundStyle(.secondary)
                        }.tag(group.id)
                    }
                }
            }.padding(10).navigationSplitViewColumnWidth(min: 260, ideal: 310)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Content duplicates").font(.title2.bold())
                        Spacer()
                        Button("Open VDF desktop") { openGUI() }
                        Link("Upstream", destination: URL(string: "https://github.com/0x90d/videoduplicatefinder")!)
                    }
                    GroupBox("Video Duplicate Finder engine") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(cli.map { URL(fileURLWithPath: $0).path } ?? "VDF CLI not connected").font(.caption).lineLimit(1)
                                Spacer()
                                Button("Choose CLI…") { selectCLI() }.disabled(running)
                                Link("Get macOS ARM64 CLI", destination: URL(string: "https://github.com/0x90d/videoduplicatefinder/releases")!)
                            }
                            HStack {
                                Button("Choose drives…") { chooseDrives() }.disabled(running || discovering)
                                Button("Choose folders…") { chooseFolders() }.disabled(running || discovering)
                                Text("\(selectedSources.count) sources").foregroundStyle(.secondary)
                                if discovering { ProgressView().controlSize(.small) }
                            }
                            if !selectedSources.isEmpty {
                                DisclosureGroup("Selected locations") {
                                    ForEach(selectedSources) { source in Text(source.folder.path).font(.caption).textSelection(.enabled) }
                                }
                            }
                            Picker("Matching mode", selection: $options.profile) {
                                ForEach(DuplicateProfile.allCases) { mode in Text(mode.rawValue).tag(mode) }
                            }.disabled(running)
                            Text(options.profile.detail).font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Stepper("Similarity: \(options.similarity)%", value: $options.similarity, in: 50...100)
                                Stepper("Hash workers: \(options.hashingWorkers)", value: $options.hashingWorkers, in: 1...16)
                            }.disabled(running)
                            if options.profile.usesAI {
                                Stepper("AI threshold: \(options.aiSimilarity)%", value: $options.aiSimilarity, in: 50...100).disabled(running)
                            }
                            HStack {
                                Toggle("Include images", isOn: $options.includeImages)
                                Toggle("Include subfolders", isOn: $options.recursive)
                            }.disabled(running)
                            HStack {
                                Button(action: scan) { Label("Scan and compare", systemImage: "play.fill") }.disabled(running || cli == nil || selectedSources.isEmpty)
                                if running {
                                    ProgressView().controlSize(.small)
                                    Button(stopping ? "Stopping…" : "Stop") { stopping = true; control?.stop() }.disabled(stopping)
                                }
                                Spacer()
                                Button("Import JSON…") { importReport() }.disabled(running)
                                Button("Export JSON…") { exportReport() }.disabled(running || groups.isEmpty)
                            }
                            Text(status).font(.caption).foregroundStyle(.secondary)
                            if !engineLog.isEmpty {
                                DisclosureGroup("VDF engine log") {
                                    ScrollView { Text(engineLog).font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 150)
                                }
                            }
                        }.padding(5)
                    }
                    if let id = selection, let group = groups.first(where: { $0.id == id }) {
                        Text("Review \(group.items.count) matching files").font(.headline)
                        Text("VDF similarity is not proof of identical streams, edition, cut or safe deletion.").font(.caption).foregroundStyle(.secondary)
                        ForEach(group.items) { item in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .top) {
                                    Text(item.name).fontWeight(.medium)
                                    Spacer()
                                    Text(String(format: "%.1f%%", item.similarity)).monospacedDigit()
                                    Button { reveal(item.path) } label: { Image(systemName: "folder") }
                                        .buttonStyle(.borderless).help("Reveal original in Finder")
                                }
                                Text(item.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                Text([bytes(item.bytes), item.frameSize, item.format, item.duration, item.bitrate.map { $0.formatted(.number.precision(.fractionLength(0))) + " kb/s" }, item.hdr, item.audio].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption)
                                if let languages = item.audioLanguages, !languages.isEmpty { Text("Audio: " + languages).font(.caption2) }
                                if let subtitles = item.subtitleLanguages, !subtitles.isEmpty { Text("Subtitles: " + subtitles).font(.caption2) }
                                if let flags = item.flags, !flags.isEmpty { Text("Match flags: " + flags + (item.partialOffset.map { " · offset " + $0 } ?? "")).font(.caption2).foregroundStyle(.secondary) }
                            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                        }
                    } else { Text("Select a VDF duplicate group to compare its original files.").foregroundStyle(.secondary) }
                    Text("Powered by Video Duplicate Finder (AGPL-3.0-or-later). MIND does not invoke VDF deletion or auto-mark actions.").font(.caption2).foregroundStyle(.secondary)
                }.padding(16)
            }
        }.sheet(isPresented: $showPicker) {
            DriveScanPicker(sources: choices, notices: discoveryNotices, contentScan: true) { selected in
                selectedSources = selected
                excludedPaths = choices.filter { choice in !selected.contains(where: { $0.id == choice.id }) }.map { $0.folder.path }
                showPicker = false
            }
        }.task {
            guard !loaded else { return }; loaded = true
            do { groups = try VDFResults.load(); selection = groups.first?.id }
            catch { status = error.localizedDescription }
        }
    }
    private func reveal(_ path: String) {
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else { status = "Original file is offline or unavailable."; return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
