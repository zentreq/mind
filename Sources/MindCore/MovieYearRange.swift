import Foundation

/// Half-open five-year boundaries give decade selections inclusive end years
/// (1970 to 1979), with a special rightmost "through this year" boundary.
public struct MovieYearRange: Equatable, Sendable {
    public static let firstYear = 1870
    public static let step = 5
    public let lower: Int
    public let upperExclusive: Int
    public let currentYear: Int

    public static func boundaries(currentYear: Int) -> [Int] {
        let year = max(firstYear, currentYear)
        return Array(stride(from: firstYear, through: year, by: step)) + [year + 1]
    }

    public init(lower: Int, upperExclusive: Int, currentYear: Int) {
        self.currentYear = max(Self.firstYear, currentYear)
        let points = Self.boundaries(currentYear: self.currentYear)
        let start = min(max(lower, Self.firstYear), points[points.count - 2])
        let snappedStart = points.last(where: { $0 <= start }) ?? Self.firstYear
        self.lower = snappedStart
        let end = upperExclusive == 0 ? self.currentYear + 1 : upperExclusive
        self.upperExclusive = points.first(where: { $0 >= end && $0 > snappedStart }) ?? points.last!
    }

    public init(stored: String, legacyPeriod: Int, currentYear: Int) {
        let fields = stored.split(separator: ":")
        if fields.count == 2, let lower = Int(fields[0]), let upper = Int(fields[1]) {
            self.init(lower: lower, upperExclusive: upper, currentYear: currentYear)
        } else if [-10, -20, -30].contains(legacyPeriod) {
            self.init(lower: currentYear + legacyPeriod + 1, upperExclusive: 0, currentYear: currentYear)
        } else if legacyPeriod >= Self.firstYear && legacyPeriod <= currentYear {
            self.init(lower: legacyPeriod, upperExclusive: legacyPeriod + 10, currentYear: currentYear)
        } else {
            self.init(lower: Self.firstYear, upperExclusive: 0, currentYear: currentYear)
        }
    }

    public var years: ClosedRange<Int> { lower...(upperExclusive - 1) }
    public var stored: String { "\(lower):\(upperExclusive == currentYear + 1 ? 0 : upperExclusive)" }
}
