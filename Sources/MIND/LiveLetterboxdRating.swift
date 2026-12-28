import SwiftUI
import WebKit
import MindCore

/// Uses Letterboxd's official ratings widget; no page parsing or local score
/// extraction. The selected confirmed IMDb ID is the only library identifier sent.
struct LiveLetterboxdRating: View {
    let imdbID: String
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("mind.liveLetterboxdRatings") private var enabled = false

    var body: some View {
        GroupBox("Letterboxd · live community rating") {
            VStack(alignment: .leading, spacing: 8) {
                if enabled, MovieIdentity.validIMDbID(imdbID),
                   let url = URL(string: "https://embed.letterboxd.com/imdb/\(imdbID)/embed-histogram/" + (colorScheme == .light ? "?theme=light" : "")) {
                    LetterboxdWebView(url: url)
                        .id(url)
                        .frame(height: 250)
                    HStack {
                        Button("Hide live rating") { enabled = false }
                        Spacer()
                        Link("About Letterboxd ratings embeds", destination: URL(string: "https://letterboxd.com/about/embed-our-ratings/")!)
                    }
                } else {
                    Button("Show live Letterboxd rating") { enabled = true }
                    Text("Loads Letterboxd’s official widget for the selected IMDb ID. No media or file paths are sent.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
        }
    }
}

private struct LetterboxdWebView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
