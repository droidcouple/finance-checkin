import SwiftUI
import Charts
import FinanceCore

/// Pick anything (total, classes, PANs, single holdings, indices), a date range and a
/// view mode, and see them on one chart.
struct PlaygroundView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: [PlaygroundSeries] = [.total, .index(.nifty50)]
    @State private var mode: PlaygroundMode = .normalised
    @State private var preset: RangePreset = .all
    @State private var customStart = Date()
    @State private var customEnd = Date()
    @State private var chartStyle: ChartStyle = .line
    @State private var hovered: Date?
    @State private var holdingSearch = ""

    enum RangePreset: String, CaseIterable, Identifiable {
        case sixMonths = "6M", oneYear = "1Y", threeYears = "3Y", fiveYears = "5Y", all = "All", custom = "Custom"
        var id: String { rawValue }
    }

    enum ChartStyle: String, CaseIterable, Identifiable {
        case line = "Line", area = "Area", bar = "Bars"
        var id: String { rawValue }
    }

    var body: some View {
        let analytics = model.analytics
        let range = dateRange(analytics)
        let points = analytics.playground(selection, range: range, mode: mode)
        let labels = selection.map(analytics.label(for:))
        HSplitView {
            seriesPicker(analytics)
                .frame(minWidth: 240, idealWidth: 270, maxWidth: 320)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    controls
                    Card {
                        if points.isEmpty {
                            EmptyStateView(symbol: "chart.xyaxis.line", title: "Nothing to plot", message: "Pick some series on the left, or widen the date range. Index lines need imported index history.")
                                .frame(height: 380)
                        } else {
                            chart(points: points, labels: labels)
                        }
                    }
                    statsTable(analytics: analytics, range: range)
                }
                .padding(24)
            }
        }
        .navigationTitle("Chart Playground")
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 12) {
            Picker("Mode", selection: $mode) {
                ForEach(PlaygroundMode.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented).frame(width: 330)
            Picker("Style", selection: $chartStyle) {
                ForEach(ChartStyle.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).frame(width: 180)
            Spacer()
            Picker("Range", selection: $preset) {
                ForEach(RangePreset.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).frame(width: 300)
        }
        .overlay(alignment: .bottomTrailing) {
            if preset == .custom {
                HStack {
                    DatePicker("From", selection: $customStart, displayedComponents: .date)
                    DatePicker("To", selection: $customEnd, displayedComponents: .date)
                }
                .labelsHidden()
                .offset(y: 34)
            }
        }
        .padding(.bottom, preset == .custom ? 30 : 0)
    }

    private func seriesPicker(_ analytics: PortfolioAnalytics) -> some View {
        List {
            Section("Portfolio") {
                toggle(.total, label: "Net worth", color: Theme.palette[0])
                ForEach(AssetClass.allCases) { c in
                    toggle(.assetClass(c), label: c.displayName, color: Theme.color(for: c))
                }
            }
            if model.portfolio.profiles.count > 1 {
                Section("PANs") {
                    ForEach(model.portfolio.profiles) { p in toggle(.profile(p.id), label: p.name, color: Theme.color(p.colorIndex)) }
                }
            }
            Section("Benchmarks") {
                ForEach(BenchmarkIndex.allCases) { i in
                    toggle(.index(i), label: i.displayName + (model.portfolio.indices[i] == nil ? " (not imported)" : ""), color: Theme.color(for: i))
                }
            }
            Section("Holdings") {
                TextField("Filter", text: $holdingSearch).textFieldStyle(.roundedBorder)
                ForEach(analytics.allPositions().filter { holdingSearch.isEmpty || $0.name.localizedCaseInsensitiveContains(holdingSearch) }.prefix(200), id: \.key) { pos in
                    toggle(.holding(pos.key), label: pos.name, color: Theme.color(for: pos.assetClass))
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func toggle(_ s: PlaygroundSeries, label: String, color: Color) -> some View {
        Toggle(isOn: Binding(get: { selection.contains(s) }, set: { on in
            if on { selection.append(s) } else { selection.removeAll { $0 == s } }
        })) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
                Text(label).lineLimit(1)
            }
        }
        .toggleStyle(.checkbox)
    }

    // MARK: Chart

    @ViewBuilder
    private func chart(points: [SeriesPoint], labels: [String]) -> some View {
        let colors = selection.map(color(for:))
        Chart {
            ForEach(points) { p in
                switch chartStyle {
                case .line:
                    LineMark(x: .value("Date", p.date), y: .value(mode.displayName, p.value))
                        .foregroundStyle(by: .value("Series", p.series))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: isIndex(p.series) ? 1.5 : 2.5, dash: isIndex(p.series) ? [5, 3] : []))
                case .area:
                    AreaMark(x: .value("Date", p.date), y: .value(mode.displayName, p.value), stacking: .unstacked)
                        .foregroundStyle(by: .value("Series", p.series))
                        .opacity(0.35)
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Date", p.date), y: .value(mode.displayName, p.value))
                        .foregroundStyle(by: .value("Series", p.series))
                        .interpolationMethod(.monotone)
                case .bar:
                    if !isIndex(p.series) {
                        BarMark(x: .value("Date", p.date, unit: .month), y: .value(mode.displayName, p.value))
                            .foregroundStyle(by: .value("Series", p.series))
                            .position(by: .value("Series", p.series))
                    } else {
                        LineMark(x: .value("Date", p.date), y: .value(mode.displayName, p.value))
                            .foregroundStyle(by: .value("Series", p.series))
                    }
                }
            }
            if mode != .absolute {
                RuleMark(y: .value("Base", mode == .normalised ? 100.0 : 0.0))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            if let hovered {
                RuleMark(x: .value("Date", hovered))
                    .foregroundStyle(.secondary.opacity(0.35))
                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                        tooltip(points: points, at: hovered)
                    }
            }
        }
        .chartForegroundStyleScale(domain: labels, range: colors)
        .chartYAxis {
            AxisMarks { v in
                AxisGridLine()
                AxisValueLabel {
                    if let d = v.as(Double.self) { Text(format(d)) }
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: mode == .percentChange))
        .chartXSelection(value: $hovered)
        .chartLegend(position: .bottom, alignment: .leading, spacing: 12)
        .frame(height: 420)
    }

    private func tooltip(points: [SeriesPoint], at date: Date) -> some View {
        let nearest = Dictionary(grouping: points, by: \.series).values.compactMap { pts -> SeriesPoint? in
            pts.filter { $0.date <= date }.last ?? pts.first
        }
        .sorted { $0.value > $1.value }
        return VStack(alignment: .leading, spacing: 3) {
            Text(date.shortIndian).font(.caption).foregroundStyle(.secondary)
            ForEach(nearest) { p in
                HStack {
                    Circle().fill(color(forLabel: p.series)).frame(width: 7, height: 7)
                    Text(p.series).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(format(p.value)).monospacedDigit()
                }
                .font(.caption)
            }
        }
        .padding(8)
        .frame(width: 240)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: Stats

    private func statsTable(analytics: PortfolioAnalytics, range: ClosedRange<Date>) -> some View {
        Card("Over this range") {
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                GridRow {
                    Text("Series"); Text("Start").gridColumnAlignment(.trailing); Text("End").gridColumnAlignment(.trailing)
                    Text("Change").gridColumnAlignment(.trailing); Text("CAGR").gridColumnAlignment(.trailing)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(selection) { s in
                    let raw = analytics.values(for: s, in: range)
                    if let first = raw.first, let last = raw.last, first.value > 0 {
                        let years = Double(IndianCalendar.days(from: first.date, to: last.date)) / 365
                        let change = last.value / first.value - 1
                        GridRow {
                            HStack { Circle().fill(color(for: s)).frame(width: 8, height: 8); Text(analytics.label(for: s)).lineLimit(1) }
                            Text(isIndexSeries(s) ? first.value.formatted(.number.precision(.fractionLength(0))) : INRFormat.compact(first.value)).monospacedDigit()
                            Text(isIndexSeries(s) ? last.value.formatted(.number.precision(.fractionLength(0))) : INRFormat.compact(last.value)).monospacedDigit()
                            Text(INRFormat.percent(change, signed: true)).monospacedDigit().foregroundStyle(Theme.changeColor(change))
                            Text(years >= 0.5 ? INRFormat.percent(pow(1 + change, 1 / years) - 1) : "—").monospacedDigit()
                        }
                    }
                }
            }
            Text("Portfolio lines include new money added during the period; use XIRR on the dashboard for money-weighted returns.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Helpers

    private func dateRange(_ analytics: PortfolioAnalytics) -> ClosedRange<Date> {
        let end = max(analytics.latest?.date ?? Date(), model.portfolio.indices.values.compactMap { $0.range?.upperBound }.max() ?? .distantPast)
        let earliest = min(analytics.checkIns.first?.date ?? end, model.portfolio.indices.values.compactMap { $0.range?.lowerBound }.min() ?? end)
        func back(_ months: Int) -> Date { IndianCalendar.calendar.date(byAdding: .month, value: -months, to: end) ?? end }
        switch preset {
        case .sixMonths: return back(6)...end
        case .oneYear: return back(12)...end
        case .threeYears: return back(36)...end
        case .fiveYears: return back(60)...end
        case .all: return min(earliest, analytics.checkIns.first?.date ?? earliest)...end
        case .custom: return min(customStart, customEnd)...max(customStart, customEnd)
        }
    }

    private func color(for s: PlaygroundSeries) -> Color {
        switch s {
        case .total: return Theme.palette[0]
        case .assetClass(let c): return Theme.color(for: c)
        case .profile(let id): return Theme.color((model.portfolio.profile(id: id)?.colorIndex ?? 0) + 3)
        case .holding(let k): return Theme.color(k.identifier.unicodeScalars.reduce(0) { $0 + Int($1.value) })
        case .index(let i): return Theme.color(for: i)
        }
    }

    private func color(forLabel label: String) -> Color {
        let analytics = model.analytics
        return selection.first { analytics.label(for: $0) == label }.map(color(for:)) ?? .secondary
    }

    private func isIndex(_ label: String) -> Bool { BenchmarkIndex.allCases.contains { $0.displayName == label } }
    private func isIndexSeries(_ s: PlaygroundSeries) -> Bool { if case .index = s { return true } else { return false } }

    private func format(_ v: Double) -> String {
        switch mode {
        case .absolute: return INRFormat.compact(v)
        case .percentChange: return String(format: "%+.1f%%", v)
        case .normalised: return String(format: "%.0f", v)
        }
    }
}
