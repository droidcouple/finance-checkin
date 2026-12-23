import SwiftUI
import FinanceCore

/// Colours and shared styling.
enum Theme {
    static let palette: [Color] = [
        Color(red: 0.36, green: 0.42, blue: 0.98), // indigo
        Color(red: 0.12, green: 0.74, blue: 0.62), // teal
        Color(red: 0.98, green: 0.62, blue: 0.20), // saffron
        Color(red: 0.91, green: 0.33, blue: 0.53), // rose
        Color(red: 0.55, green: 0.40, blue: 0.95), // violet
        Color(red: 0.20, green: 0.62, blue: 0.95), // sky
        Color(red: 0.55, green: 0.75, blue: 0.25), // leaf
        Color(red: 0.95, green: 0.80, blue: 0.25), // gold
        Color(red: 0.60, green: 0.60, blue: 0.66), // slate
    ]

    static func color(_ index: Int) -> Color { palette[((index % palette.count) + palette.count) % palette.count] }

    static func color(for assetClass: AssetClass) -> Color {
        switch assetClass {
        case .stocks: return palette[0]
        case .mutualFunds: return palette[1]
        case .pms: return palette[4]
        case .epf: return palette[2]
        case .ppf: return palette[6]
        case .fixedDeposit: return palette[5]
        case .cash: return palette[7]
        }
    }

    static func color(for index: BenchmarkIndex) -> Color {
        switch index {
        case .nifty50: return Color(red: 0.95, green: 0.45, blue: 0.25)
        case .sensex: return Color(red: 0.75, green: 0.35, blue: 0.85)
        }
    }

    static let gain = Color(red: 0.13, green: 0.70, blue: 0.42)
    static let loss = Color(red: 0.92, green: 0.30, blue: 0.30)

    static func changeColor(_ value: Double) -> Color { value >= 0 ? gain : loss }

    static let heroGradient = LinearGradient(
        colors: [Color(red: 0.22, green: 0.25, blue: 0.75), Color(red: 0.45, green: 0.25, blue: 0.80), Color(red: 0.10, green: 0.55, blue: 0.65)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Rounded "card" container used across screens.
struct Card<Content: View>: View {
    var title: String?
    var subtitle: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.quaternary, lineWidth: 0.5))
    }
}

/// "+₹1.2 L (+4.3%)" pill.
struct ChangeBadge: View {
    var amount: Double?
    var percent: Double?
    var compact = true

    var body: some View {
        let reference = amount ?? percent ?? 0
        HStack(spacing: 4) {
            Image(systemName: reference >= 0 ? "arrow.up.right" : "arrow.down.right")
                .font(.caption2.weight(.bold))
            if let amount { Text(compact ? INRFormat.signedCompact(amount) : INRFormat.full(amount)) }
            if let percent { Text(amount == nil ? INRFormat.percent(percent, signed: true) : "(\(INRFormat.percent(percent, signed: true)))") }
        }
        .font(.callout.weight(.semibold).monospacedDigit())
        .foregroundStyle(Theme.changeColor(reference))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Theme.changeColor(reference).opacity(0.12), in: Capsule())
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var detail: String?
    var symbol: String?
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).foregroundStyle(tint) }
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            Text(value).font(.title2.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.quaternary, lineWidth: 0.5))
    }
}

struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String
    var actions: AnyView?

    init(symbol: String, title: String, message: String) {
        self.symbol = symbol; self.title = title; self.message = message; self.actions = nil
    }

    init<A: View>(symbol: String, title: String, message: String, @ViewBuilder actions: () -> A) {
        self.symbol = symbol; self.title = title; self.message = message; self.actions = AnyView(actions())
    }

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            if let actions { actions }
        }
    }
}

extension Date {
    private static let indianStyle: Date.FormatStyle = {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "en_IN"), calendar: IndianCalendar.calendar)
        style.timeZone = IndianCalendar.timeZone
        return style
    }()

    /// "21 Dec 2026", always in Indian Standard Time (all stored dates are IST days).
    var shortIndian: String { formatted(Self.indianStyle) }
}

extension View {
    func monoDigits() -> some View { self.monospacedDigit() }
}
