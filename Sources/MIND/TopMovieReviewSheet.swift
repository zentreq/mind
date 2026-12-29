import SwiftUI
import AppKit
import MindCore

struct TopMovieReviewSheet: View {
    let movie: TopMovie
    let candidates: [TopMovieReviewCandidate]
    let ready: Bool
    let canConfirm: Bool
    let confirm: (TopMovieReviewCandidate) -> Bool
    let close: () -> Void
    @State private var selected: UUID?
    @State private var error = ""

    private var chosen: TopMovieReviewCandidate? {
        candidates.first { $0.id == selected }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Review IMDb match").font(.title2.bold())
            HStack(alignment: .firstTextBaseline) {
                Link(movie.title + " (" + String(movie.year) + ")", destination: movie.imdbURL)
                    .font(.headline)
                Spacer()
                Text(String(format: "%.1f / 10", movie.rating)).fontWeight(.semibold)
            }
            Text("Choose the indexed movie group that really belongs to this IMDb title. Confirming assigns its IMDb identity to the group; video files are not changed.")
                .foregroundStyle(.secondary)
            if !ready {
                ProgressView("Opening movie index…")
            } else if candidates.isEmpty {
                Text("No unresolved candidate remains. The group may already have been matched, changed or removed.").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(candidates) { candidate in
                            VStack(alignment: .leading, spacing: 6) {
                                Button {
                                    selected = candidate.id
                                    error = ""
                                } label: {
                                    HStack {
                                        Image(systemName: selected == candidate.id ? "largecircle.fill.circle" : "circle")
                                            .foregroundStyle(selected == candidate.id ? Color.accentColor : Color.secondary)
                                        Text(candidate.title + (candidate.year.map { " (" + String($0) + ")" } ?? ""))
                                            .fontWeight(.medium)
                                        Spacer()
                                        Text("\(candidate.versions.count) files").font(.caption).foregroundStyle(.secondary)
                                    }
                                }.buttonStyle(.plain)
                                ForEach(candidate.versions) { version in
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(URL(fileURLWithPath: version.path).lastPathComponent).font(.callout)
                                            Text(version.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                            Text(ByteCountFormatter.string(fromByteCount: version.bytes, countStyle: .decimal)).font(.caption2).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button {
                                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: version.path)])
                                        } label: { Image(systemName: "folder") }
                                            .buttonStyle(.borderless)
                                            .disabled(!FileManager.default.fileExists(atPath: version.path))
                                            .help("Reveal in Finder")
                                    }.padding(.leading, 22)
                                }
                            }.padding(9)
                            .background(selected == candidate.id ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }.frame(minHeight: 140, maxHeight: 310)
            }
            if ready && !canConfirm { Text("Wait for the current exclusive catalog operation to finish.").font(.caption).foregroundStyle(.secondary) }
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Confirm match") {
                    guard let chosen else { return }
                    if !confirm(chosen) { error = "The indexed group changed or could not be saved. Review the current files and try again." }
                }.buttonStyle(.borderedProminent).disabled(!ready || !canConfirm || chosen == nil)
            }
        }.padding(20).frame(width: 650)
        .onAppear { if candidates.count == 1 { selected = candidates.first?.id } }
        .onChange(of: candidates) { next in
            if !next.contains(where: { $0.id == selected }) { selected = next.count == 1 ? next.first?.id : nil }
        }
    }
}
