import SwiftUI
import Charts
import FinanceCore

struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @State private var allocationDimension: AllocationDimension = .assetClass
    @State private var stacked = true

    var body: some View {
        let analytics = model.analytics
        if let latest = analytics.latest {
            let previous = analytics.previous(to: latest)
            let returns = analytics.returns(at: latest)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HeroCard(analytics: analytics, latest: latest, previous: previous)
                    ReturnsRow(returns: returns, hasIndices: !model.portfolio.indices.isEmpty)
                    HStack(alignment: .top, spacing: 18) {
                        NetWorthChartCard(analytics: analytics, stacked: $stacked)
                            .frame(minWidth: 420)
                        AllocationCard(analytics: analytics, checkIn: latest, dimension: $allocationDimension)
                            .frame(width: 360)
                    }
                    AssetClassTable(analytics: analytics, latest: latest, previous: previous)
                    let reminders = ReminderPlanner.reminders(for: model.portfolio, fdLeadDays: model.portfolio.settings.fdReminderLeadDays)
                    if !reminders.isEmpty {
                        Card("Coming up") {
                            ForEach(reminders.prefix(3)) { ReminderRow(item: $0) }
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle(model.portfolio.scopeName(model.scope))
        } else {
            EmptyStateView(symbol: "tray", title: "Nothing here yet", message: "This portfolio has no holdings. Import a statement for it, or pick another portfolio.")
        }
    }
}

private struct HeroCard: View {
    @Environment(AppModel.self) private var model
    let analytics: PortfolioAnalytics
    let latest: CheckIn
    let previous: CheckIn?

    var body: some View {
        let total = analytics.total(at: latest)
        let series = analytics.netWorthSeries()
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Net worth").font(.headline).foregroundStyle(.white.opacity(0.8))
                Text(INRFormat.full(total))
                    .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                HStack(spacing: 10) {
                    if let previous {
                        let cmp = analytics.comparison(from: previous, to: latest)
                        HStack(spacing: 6) {
                            Image(systemName: cmp.change >= 0 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                            Text("\(INRFormat.signedCompact(cmp.change)) (\(INRFormat.percent(cmp.changePercent, signed: true)))")
                                .monospacedDigit()
                            Text("since \(previous.date.shortIndian)").opacity(0.75)
                        }
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.18), in: Capsule())
                        Button("Compare") { model.openComparison(from: previous, to: latest) }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.white)
                    }
                }
                Text("As of \(latest.date.shortIndian) · \(analytics.holdings(at: latest).count) holdings · \(analytics.checkIns.count) check-ins")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: 0)
            if series.count > 1 {
                Chart(series) { p in
                    AreaMark(x: .value("Date", p.date), y: .value("Value", p.value))
                        .foregroundStyle(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.catmullRom)
                    LineMark(x: .value("Date", p.date), y: .value("Value", p.value))
                        .foregroundStyle(.white)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.catmullRom)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(width: 320, height: 120)
            }
        }
        .padding(26)
        .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 16, y: 8)
    }
}

private struct ReturnsRow: View {
    let returns: ReturnsSummary
    let hasIndices: Bool

    var body: some View {
        HStack(spacing: 14) {
            StatTile(title: "Portfolio XIRR", value: INRFormat.percent(returns.xirr), detail: basisText, symbol: "percent", tint: Theme.palette[0])
            ForEach(BenchmarkIndex.allCases) { index in
                if let b = returns.benchmarkXIRR[index] {
                    let alpha = returns.alpha(vs: index)
                    StatTile(title: "Same money in \(index.displayName)", value: INRFormat.percent(b),
                             detail: alpha.map { "You're \($0 >= 0 ? "ahead" : "behind") by \(INRFormat.percent(abs($0))) a year" },
                             symbol: "chart.line.uptrend.xyaxis", tint: Theme.color(for: index))
                } else {
                    StatTile(title: index.displayName, value: "—",
                             detail: hasIndices ? "Index history doesn't cover these dates" : "Import index history to compare",
                             symbol: "chart.line.uptrend.xyaxis", tint: Theme.color(for: index))
                }
            }
            StatTile(title: "Gain", value: INRFormat.compact(returns.gain),
                     detail: "on \(INRFormat.compact(returns.netInvested)) net invested", symbol: "plus.forwardslash.minus", tint: Theme.changeColor(returns.gain))
        }
    }

    private var basisText: String {
        switch returns.basis {
        case .sinceInvestment: return "Since first investment"
        case .sinceFirstCheckIn(let d): return "Since first check-in (\(d.shortIndian))"
        case .mixed: return "Mix of full history and since first check-in"
        }
    }
}

struct NetWorthChartCard: View {
    let analytics: PortfolioAnalytics
    @Binding var stacked: Bool
    @State private var hovered: Date?

    var body: some View {
        Card("Net worth over time", subtitle: "One point per check-in") {
            let total = analytics.netWorthSeries()
            let classes = analytics.classSeries()
            Picker("", selection: $stacked) {
                Text("By asset class").tag(true)
                Text("Total").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)

            Chart {
                if stacked {
                    ForEach(classes) { p in
                        AreaMark(x: .value("Date", p.date), y: .value("Value", p.value), stacking: .standard)
                            .foregroundStyle(by: .value("Class", p.series))
                            .interpolationMethod(.monotone)
                    }
                } else {
                    ForEach(total) { p in
                        AreaMark(x: .value("Date", p.date), y: .value("Value", p.value))
                            .foregroundStyle(LinearGradient(colors: [Theme.palette[0].opacity(0.35), Theme.palette[0].opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Date", p.date), y: .value("Value", p.value))
                            .foregroundStyle(Theme.palette[0])
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Date", p.date), y: .value("Value", p.value))
                            .foregroundStyle(Theme.palette[0])
                            .symbolSize(30)
                    }
                }
                if let hovered, let point = total.min(by: { abs($0.date.timeIntervalSince(hovered)) < abs($1.date.timeIntervalSince(hovered)) }) {
                    RuleMark(x: .value("Date", point.date))
                        .foregroundStyle(.secondary.opacity(0.4))
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                            VStack(spacing: 2) {
                                Text(point.date.shortIndian).font(.caption2).foregroundStyle(.secondary)
                                Text(INRFormat.compact(point.value)).font(.callout.weight(.semibold).monospacedDigit())
                            }
                            .padding(6)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        }
                }
            }
            .chartForegroundStyleScale(domain: AssetClass.allCases.map(\.displayName), range: AssetClass.allCases.map(Theme.color(for:)))
            .chartYAxis { AxisMarks { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(INRFormat.compact(d)) } }
            } }
            .chartXSelection(value: $hovered)
            .frame(height: 280)
        }
    }
}

struct AllocationCard: View {
    @Environment(AppModel.self) private var model
    let analytics: PortfolioAnalytics
    let checkIn: CheckIn
    @Binding var dimension: AllocationDimension
    @State private var selectedValue: Double?

    var body: some View {
        let slices = analytics.allocation(at: checkIn, by: dimension)
        Card("Allocation") {
            Picker("", selection: $dimension) {
                ForEach(AllocationDimension.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            let selected = selectedSlice(slices)
            Chart(slices) { s in
                SectorMark(angle: .value("Value", s.value), innerRadius: .ratio(0.62), angularInset: 1.5)
                    .cornerRadius(4)
                    .foregroundStyle(color(for: s))
                    .opacity(selected == nil || selected?.id == s.id ? 1 : 0.35)
            }
            .chartAngleSelection(value: $selectedValue)
            .chartBackground { proxy in
                GeometryReader { geo in
                    if let frame = proxy.plotFrame {
                        let rect = geo[frame]
                        VStack(spacing: 2) {
                            Text(selected?.label ?? "Total").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text(INRFormat.compact(selected?.value ?? slices.reduce(0) { $0 + $1.value }))
                                .font(.title3.weight(.bold).monospacedDigit())
                            if let s = selected { Text(INRFormat.percent(s.share)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                        }
                        .frame(width: rect.width * 0.55)
                        .position(x: rect.midX, y: rect.midY)
                    }
                }
            }
            .frame(height: 220)

            VStack(spacing: 6) {
                ForEach(slices.prefix(8)) { s in
                    HStack {
                        Circle().fill(color(for: s)).frame(width: 9, height: 9)
                        Text(s.label).lineLimit(1)
                        Spacer()
                        Text(INRFormat.percent(s.share)).monospacedDigit().foregroundStyle(.secondary)
                        Text(INRFormat.compact(s.value)).monospacedDigit().frame(width: 80, alignment: .trailing)
                    }
                    .font(.callout)
                }
                if slices.count > 8 { Text("+ \(slices.count - 8) more").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func color(for s: AllocationSlice) -> Color {
        if let c = s.assetClass { return Theme.color(for: c) }
        return Theme.color(s.colorIndex)
    }

    private func selectedSlice(_ slices: [AllocationSlice]) -> AllocationSlice? {
        guard let selectedValue else { return nil }
        var running = 0.0
        for s in slices {
            running += s.value
            if selectedValue <= running { return s }
        }
        return nil
    }
}

private struct AssetClassTable: View {
    let analytics: PortfolioAnalytics
    let latest: CheckIn
    let previous: CheckIn?

    var body: some View {
        let holdings = analytics.holdings(at: latest)
        let total = max(1, holdings.reduce(0) { $0 + $1.value })
        let present = AssetClass.allCases.filter { c in holdings.contains { $0.assetClass == c } }
        Card("By asset class") {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                GridRow {
                    Text("Class"); Text("Value").gridColumnAlignment(.trailing); Text("Share")
                    Text("Since last check-in").gridColumnAlignment(.trailing); Text("XIRR").gridColumnAlignment(.trailing)
                    Text("vs Nifty 50").gridColumnAlignment(.trailing)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Divider()
                ForEach(present) { c in
                    let value = holdings.filter { $0.assetClass == c }.reduce(0) { $0 + $1.value }
                    let prevValue = previous.map { analytics.holdings(at: $0).filter { $0.assetClass == c }.reduce(0) { $0 + $1.value } }
                    let r = analytics.returns(at: latest) { $0.assetClass == c }
                    GridRow {
                        Label(c.displayName, systemImage: c.symbolName).foregroundStyle(Theme.color(for: c)).labelStyle(.titleAndIcon)
                        Text(INRFormat.compact(value)).monospacedDigit()
                        ProgressView(value: value / total)
                            .tint(Theme.color(for: c))
                            .frame(width: 120)
                            .overlay(alignment: .trailing) { Text(INRFormat.percent(value / total)).font(.caption2.monospacedDigit()).offset(x: 44) }
                        if let prevValue { ChangeBadge(amount: value - prevValue, percent: prevValue > 0 ? (value - prevValue) / prevValue : nil) } else { Text("—") }
                        Text(INRFormat.percent(r.xirr)).monospacedDigit()
                        if c.isMarketLinked, let a = r.alpha(vs: .nifty50) {
                            Text(INRFormat.percent(a, signed: true)).monospacedDigit().foregroundStyle(Theme.changeColor(a))
                        } else { Text("—").foregroundStyle(.tertiary) }
                    }
                }
            }
        }
    }
}

struct ReminderRow: View {
    let item: ReminderItem
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind == .ppfDeposit ? "leaf.fill" : "lock.square.stack.fill")
                .foregroundStyle(item.kind == .fdMatured ? Theme.loss : Theme.palette[2])
                .font(.title3)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.callout.weight(.semibold))
                Text(item.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(item.dueDate.shortIndian).font(.callout.monospacedDigit())
                if let a = item.amount { Text(INRFormat.compact(a)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 4)
    }
}
