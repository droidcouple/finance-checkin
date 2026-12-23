import Foundation

public enum BenchmarkIndex: String, Codable, CaseIterable, Identifiable, Sendable {
    case nifty50
    case sensex
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .nifty50: return "Nifty 50"
        case .sensex: return "BSE Sensex"
        }
    }
}

public struct IndexPoint: Codable, Hashable, Sendable {
    public var date: Date
    public var close: Double
    public init(date: Date, close: Double) {
        self.date = date
        self.close = close
    }
}

/// Daily closing values of an index, imported by the user from an NSE/BSE CSV.
public struct IndexSeries: Codable, Hashable, Sendable {
    public var index: BenchmarkIndex
    public private(set) var points: [IndexPoint]

    public init(index: BenchmarkIndex, points: [IndexPoint]) {
        self.index = index
        self.points = []
        merge(points)
    }

    /// Adds points, replacing any existing value for the same day, keeping the series sorted.
    public mutating func merge(_ newPoints: [IndexPoint]) {
        var byDay: [Date: IndexPoint] = [:]
        for p in points + newPoints { byDay[IndianCalendar.startOfDay(p.date)] = IndexPoint(date: IndianCalendar.startOfDay(p.date), close: p.close) }
        points = byDay.values.sorted { $0.date < $1.date }
    }

    public var range: ClosedRange<Date>? {
        guard let first = points.first, let last = points.last else { return nil }
        return first.date...last.date
    }

    /// Closing value on `date`, or the most recent close before it (weekends/holidays).
    /// Returns nil when the series doesn't cover the date (more than `tolerance` days gap).
    public func close(on date: Date, toleranceDays: Int = 7) -> Double? {
        guard !points.isEmpty else { return nil }
        let target = IndianCalendar.startOfDay(date)
        var lo = 0, hi = points.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if points[mid].date <= target { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        if found >= 0 {
            let gap = target.timeIntervalSince(points[found].date) / 86_400
            return gap <= Double(toleranceDays) ? points[found].close : nil
        }
        // Date is before the series starts: accept the first point if it's close enough.
        let gap = points[0].date.timeIntervalSince(target) / 86_400
        return gap <= Double(toleranceDays) ? points[0].close : nil
    }

    public func points(in range: ClosedRange<Date>) -> [IndexPoint] {
        points.filter { range.contains($0.date) }
    }
}
