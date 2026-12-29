import SwiftUI
import AppKit
import MindCore

/// Two independently adjustable handles. During a drag, only the preview
/// changes; commit the filter once on release so country lookups aren't restarted.
struct YearRangeSlider: View {
    let range: MovieYearRange
    let onCommit: (MovieYearRange) -> Void
    private enum Handle { case lower, upper }
    @State private var active: Handle?
    @State private var preview: MovieYearRange?
    private var shown: MovieYearRange { preview ?? range }
    private var points: [Int] { MovieYearRange.boundaries(currentYear: range.currentYear) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Period").fontWeight(.medium)
                Text("\(shown.lower) – \(shown.upperExclusive - 1)")
                    .monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("All years") {
                    onCommit(MovieYearRange(lower: MovieYearRange.firstYear, upperExclusive: 0, currentYear: range.currentYear))
                }.buttonStyle(.borderless)
            }
            GeometryReader { proxy in
                let width = max(1, proxy.size.width - 22)
                let left = position(shown.lower, width: width)
                let right = position(shown.upperExclusive, width: width)
                ZStack(alignment: .topLeading) {
                    Capsule().fill(Color.secondary.opacity(0.20))
                        .frame(width: width, height: 5).offset(x: 11, y: 12)
                    Capsule().fill(Color.accentColor)
                        .frame(width: max(1, right - left), height: 5).offset(x: left, y: 12)
                    ForEach(points, id: \.self) { year in
                        Rectangle().fill(Color.secondary.opacity(0.35))
                            .frame(width: 1, height: year % 10 == 0 ? 6 : 3)
                            .offset(x: position(year, width: width), y: 20)
                    }
                    knob(handle: .lower).position(x: left, y: 14.5)
                    knob(handle: .upper).position(x: right, y: 14.5)
                    ForEach(axisYears, id: \.self) { year in
                        Text(String(year == range.currentYear + 1 ? range.currentYear : year))
                            .font(.caption2).foregroundStyle(.secondary)
                            .position(x: position(year, width: width), y: 36)
                    }
                    // Capture the complete track, including overlapping hit targets.
                    Rectangle().fill(Color.clear).contentShape(Rectangle())
                        .frame(height: 29)
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let x = value.location.x
                                let handle = active ?? (abs(value.startLocation.x - left) <= abs(value.startLocation.x - right) ? .lower : .upper)
                                active = handle
                                preview = moved(handle, to: nearest(x: x, width: width), from: shown)
                            }
                            .onEnded { _ in
                                if let preview { onCommit(preview) }
                                preview = nil
                                active = nil
                            })
                        .accessibilityHidden(true)
                }
            }.frame(height: 45).padding(.horizontal, 12)
        }
        .help("Drag either endpoint. Five-year steps; the last endpoint includes the current year.")
    }

    private var axisYears: [Int] {
        let current = range.currentYear
        let decades = [1870, 1900, 1930, 1960, 1990, 2020].filter { $0 < current - 12 }
        return decades + [current + 1]
    }
    private func position(_ year: Int, width: CGFloat) -> CGFloat {
        let index = points.firstIndex(of: year) ?? 0
        return 11 + CGFloat(index) / CGFloat(max(1, points.count - 1)) * width
    }
    private func nearest(x: CGFloat, width: CGFloat) -> Int {
        let fraction = min(1, max(0, (x - 11) / width))
        let index = Int((fraction * CGFloat(points.count - 1)).rounded())
        return points[index]
    }
    private func moved(_ handle: Handle, to year: Int, from value: MovieYearRange) -> MovieYearRange {
        switch handle {
        case .lower:
            let maxLower = points.last(where: { $0 < value.upperExclusive }) ?? MovieYearRange.firstYear
            return MovieYearRange(lower: min(year, maxLower), upperExclusive: value.upperExclusive, currentYear: value.currentYear)
        case .upper:
            let minUpper = points.first(where: { $0 > value.lower }) ?? value.currentYear + 1
            return MovieYearRange(lower: value.lower, upperExclusive: max(year, minUpper), currentYear: value.currentYear)
        }
    }
    private func knob(handle: Handle) -> some View {
        Circle().fill(Color(nsColor: .controlBackgroundColor))
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            .frame(width: 19, height: 19)
            .accessibilityLabel(Text(handle == .lower ? "From year" : "Through year"))
            .accessibilityValue(Text(String(handle == .lower ? shown.lower : shown.upperExclusive - 1)))
            .accessibilityAdjustableAction { direction in
                let value = handle == .lower ? range.lower : range.upperExclusive
                guard let index = points.firstIndex(of: value) else { return }
                let next: Int
                switch direction {
                case .increment: next = min(points.count - 1, index + 1)
                case .decrement: next = max(0, index - 1)
                @unknown default: return
                }
                onCommit(moved(handle, to: points[next], from: range))
            }
    }
}
