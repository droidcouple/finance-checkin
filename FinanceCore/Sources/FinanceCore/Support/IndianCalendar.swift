import Foundation

/// All dates in the app are calendar days in Indian Standard Time.
public enum IndianCalendar {
    public static let timeZone = TimeZone(identifier: "Asia/Kolkata")!

    public static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.locale = Locale(identifier: "en_IN")
        return c
    }()

    public static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    public static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public static func days(from a: Date, to b: Date) -> Int {
        calendar.dateComponents([.day], from: startOfDay(a), to: startOfDay(b)).day ?? 0
    }

    /// Indian financial year (April–March) containing `date`, identified by its starting year.
    public static func financialYear(containing date: Date) -> Int {
        let c = calendar.dateComponents([.year, .month], from: date)
        return (c.month ?? 1) >= 4 ? (c.year ?? 0) : (c.year ?? 0) - 1
    }

    public static func financialYearRange(startingIn year: Int) -> ClosedRange<Date> {
        date(year, 4, 1)...date(year + 1, 3, 31)
    }

    public static func financialYearLabel(startingIn year: Int) -> String {
        "FY \(year)-\(String(format: "%02d", (year + 1) % 100))"
    }
}
