import Foundation

/// Annualised internal rate of return for irregular cash flows (same as Excel's XIRR).
/// Amounts are from the investor's point of view: money paid in is negative,
/// money received (including the current value at the end) is positive.
public enum XIRR {
    public struct Flow: Hashable, Sendable {
        public var date: Date
        public var amount: Double
        public init(date: Date, amount: Double) {
            self.date = date
            self.amount = amount
        }
    }

    /// Returns nil when there isn't both a positive and a negative flow, when the
    /// period is shorter than a week, or when no rate solves the equation.
    public static func rate(_ flows: [Flow]) -> Double? {
        let flows = flows.filter { $0.amount != 0 }.sorted { $0.date < $1.date }
        guard let first = flows.first, let last = flows.last,
              flows.contains(where: { $0.amount > 0 }), flows.contains(where: { $0.amount < 0 }),
              last.date.timeIntervalSince(first.date) >= 7 * 86_400 else { return nil }
        let t = flows.map { $0.date.timeIntervalSince(first.date) / (365.0 * 86_400) }
        let a = flows.map(\.amount)

        func npv(_ r: Double) -> Double {
            var s = 0.0
            for i in a.indices { s += a[i] / pow(1 + r, t[i]) }
            return s
        }
        func dnpv(_ r: Double) -> Double {
            var s = 0.0
            for i in a.indices where t[i] != 0 { s -= t[i] * a[i] / pow(1 + r, t[i] + 1) }
            return s
        }

        // Newton–Raphson from a sensible guess.
        var r = 0.1
        for _ in 0..<100 {
            let f = npv(r), d = dnpv(r)
            guard d != 0, f.isFinite, d.isFinite else { break }
            let next = r - f / d
            if !next.isFinite || next <= -0.9999 { break }
            if abs(next - r) < 1e-9 { return next }
            r = next
        }
        // Fall back to bisection over a wide bracket.
        var lo = -0.9999, hi = 10.0
        var flo = npv(lo), fhi = npv(hi)
        guard flo.isFinite, fhi.isFinite, flo * fhi < 0 else { return nil }
        for _ in 0..<300 {
            let mid = (lo + hi) / 2
            let fm = npv(mid)
            if abs(fm) < 1e-7 || (hi - lo) < 1e-10 { return mid }
            if fm * flo < 0 { hi = mid; fhi = fm } else { lo = mid; flo = fm }
        }
        return (lo + hi) / 2
    }
}
