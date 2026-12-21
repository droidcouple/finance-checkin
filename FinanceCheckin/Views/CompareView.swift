import SwiftUI
import Charts
import FinanceCore

/// Side-by-side comparison of any two check-ins.
struct CompareView: View {
    @Environment(AppModel.self) private var model
    @State private var fromID: UUID?
    @State private var toID: UUID?
    @State private var statusFilter: CheckInComparison.Status?
    @State private var classFilter: AssetClass?

    var body: some View {
        let analytics = model.analytics
        let checkIns = analytics.checkIns
        if checkIns.count < 2 {
            EmptyStateView(symbol: "arrow.left.arrow.right", title: "Need two check-ins",
                           message: "Import another statement later (or an older one now) and you'll be able to compare them here.")
        } else {
            let to = checkIns.first { $0.id == toID } ?? checkIns.last!
            let from = checkIns.first { $0.id == fromID } ?? analytics.previous(to: to) ?? checkIns.first!
            let cmp = analytics.comparison(from: from, to: to)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    picker(checkIns: checkIns, from: from, to: to)
                    summary(cmp)
                    HStack(alignment: .top, spacing: 18) {
                        bridge(cmp).frame(minWidth: 380)
                        allocationShift(cmp).frame(minWidth: 380)
                    }
                    movers(cmp)
                    holdingsTable(cmp)
                }
                .padding(24)
            }
            .navigationTitle("Compare check-ins")
            .onAppear(perform: consumeRequestedSelection)
            .onChange(of: model.compareSelection?.to) { consumeRequestedSelection() }
        }
    }

    private func consumeRequestedSelection() {
        guard let s = model.compareSelection else { return }
        fromID = s.from
        toID = s.to
        model.compareSelection = nil
    }

    // MARK: Sections

    private func picker(checkIns: [CheckIn], from: CheckIn, to: CheckIn) -> some View {
        HStack(spacing: 12) {
            Picker("From", selection: Binding(get: { from.id }, set: { fromID = $0 })) {
                ForEach(checkIns.reversed()) { Text($0.date.shortIndian).tag($0.id) }
            }
            .frame(width: 200)
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
            Picker("To", selection: Binding(get: { to.id }, set: { toID = $0 })) {
                ForEach(checkIns.reversed()) { Text($0.date.shortIndian).tag($0.id) }
            }
            .frame(width: 200)
            Button {
                fromID = to.id; toID = from.id
            } label: { Image(systemName: "arrow.left.arrow.right") }
                .help("Swap")
            Spacer()
            Text("\(IndianCalendar.days(from: from.date, to: to.date)) days").foregroundStyle(.secondary)
        }
    }

    private func summary(_ cmp: CheckInComparison) -> some View {
        HStack(spacing: 14) {
            StatTile(title: "Then", value: INRFormat.compact(cmp.fromTotal), detail: cmp.from.date.shortIndian, symbol: "clock.arrow.circlepath", tint: .secondary)
            StatTile(title: "Now", value: INRFormat.compact(cmp.toTotal), detail: cmp.to.date.shortIndian, symbol: "clock.fill", tint: Theme.palette[0])
            StatTile(title: "Change", value: INRFormat.signedCompact(cmp.change), detail: INRFormat.percent(cmp.changePercent, signed: true),
                     symbol: "arrow.up.arrow.down", tint: Theme.changeColor(cmp.change))
            StatTile(title: "New money in", value: INRFormat.signedCompact(cmp.netNewMoney), detail: "Investments minus withdrawals", symbol: "tray.and.arrow.down.fill", tint: Theme.palette[5])
            StatTile(title: "Growth", value: INRFormat.signedCompact(cmp.growth),
                     detail: "Return \(INRFormat.percent(cmp.periodReturn, signed: true))" + benchmarkText(cmp),
                     symbol: "leaf.arrow.triangle.circlepath", tint: Theme.changeColor(cmp.growth))
        }
    }

    private func benchmarkText(_ cmp: CheckInComparison) -> String {
        let parts = BenchmarkIndex.allCases.compactMap { i in cmp.benchmarkChange[i].map { "\(i.displayName) \(INRFormat.percent($0, signed: true))" } }
        return parts.isEmpty ? "" : " · " + parts.joined(separator: " · ")
    }

    /// Bridge chart: Then → new money → growth → Now.
    private func bridge(_ cmp: CheckInComparison) -> some View {
        struct Step: Identifiable { let id: String; let start: Double; let end: Double; let color: Color }
        let steps = [
            Step(id: "Then", start: 0, end: cmp.fromTotal, color: .secondary),
            Step(id: "New money", start: cmp.fromTotal, end: cmp.fromTotal + cmp.netNewMoney, color: Theme.palette[5]),
            Step(id: "Growth", start: cmp.fromTotal + cmp.netNewMoney, end: cmp.toTotal, color: Theme.changeColor(cmp.growth)),
            Step(id: "Now", start: 0, end: cmp.toTotal, color: Theme.palette[0]),
        ]
        return Card("What changed", subtitle: "How you got from then to now") {
            Chart(steps) { s in
                BarMark(x: .value("Step", s.id), yStart: .value("From", s.start), yEnd: .value("To", s.end), width: .ratio(0.55))
                    .foregroundStyle(s.color.gradient)
                    .cornerRadius(6)
                    .annotation(position: .top) {
                        Text(s.id == "Then" || s.id == "Now" ? INRFormat.compact(s.end) : INRFormat.signedCompact(s.end - s.start))
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(INRFormat.compact(d)) } } } }
            .frame(height: 260)
        }
    }

    private func allocationShift(_ cmp: CheckInComparison) -> some View {
        struct Bar: Identifiable { var id: String { cls.rawValue + when }; let cls: AssetClass; let when: String; let share: Double }
        let bars = cmp.classes.flatMap { [Bar(cls: $0.assetClass, when: "Then", share: $0.fromShare), Bar(cls: $0.assetClass, when: "Now", share: $0.toShare)] }
        return Card("Allocation shift", subtitle: "Share of portfolio, then vs now") {
            Chart(bars) { b in
                BarMark(x: .value("Share", b.share * 100), y: .value("Class", b.cls.displayName))
                    .foregroundStyle(by: .value("When", b.when))
                    .position(by: .value("When", b.when))
                    .cornerRadius(3)
            }
            .chartForegroundStyleScale(["Then": Color.secondary.opacity(0.45), "Now": Theme.palette[0]])
            .chartXAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))%") } } } }
            .frame(height: 220)
            ForEach(cmp.classes.filter { abs($0.shareChange) >= 0.005 }.sorted { abs($0.shareChange) > abs($1.shareChange) }.prefix(3)) { c in
                HStack {
                    Image(systemName: c.assetClass.symbolName).foregroundStyle(Theme.color(for: c.assetClass))
                    Text(c.assetClass.displayName)
                    Spacer()
                    Text("\(c.shareChange >= 0 ? "+" : "−")\(String(format: "%.1f", abs(c.shareChange * 100))) pts").monospacedDigit()
                        .foregroundStyle(Theme.changeColor(c.shareChange))
                }
                .font(.callout)
            }
        }
    }

    private func movers(_ cmp: CheckInComparison) -> some View {
        let top = (cmp.topGainers.prefix(5) + cmp.topLosers.prefix(5)).sorted { $0.change > $1.change }
        return Card("Biggest movers", subtitle: "Change in value of positions held at both check-ins") {
            if top.isEmpty {
                Text("No positions were held at both check-ins.").foregroundStyle(.secondary)
            } else {
                Chart(top) { h in
                    BarMark(x: .value("Change", h.change), y: .value("Holding", h.name))
                        .foregroundStyle(Theme.changeColor(h.change).gradient)
                        .cornerRadius(4)
                        .annotation(position: h.change >= 0 ? .trailing : .leading) {
                            Text(INRFormat.signedCompact(h.change)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                }
                .chartXAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(INRFormat.compact(d)) } } } }
                .frame(height: CGFloat(max(160, top.count * 30)))
            }
        }
    }

    private func holdingsTable(_ cmp: CheckInComparison) -> some View {
        let rows = cmp.holdings.filter { (statusFilter == nil || $0.status == statusFilter) && (classFilter == nil || $0.assetClass == classFilter) }
        return Card("Every holding") {
            HStack {
                Picker("Status", selection: $statusFilter) {
                    Text("All").tag(CheckInComparison.Status?.none)
                    ForEach(CheckInComparison.Status.allCases, id: \.self) { s in
                        Text("\(s.displayName) (\(cmp.holdings(with: s).count))").tag(Optional(s))
                    }
                }
                .frame(width: 220)
                Picker("Class", selection: $classFilter) {
                    Text("All classes").tag(AssetClass?.none)
                    ForEach(AssetClass.allCases) { Text($0.displayName).tag(Optional($0)) }
                }
                .frame(width: 220)
                Spacer()
            }
            Table(rows) {
                TableColumn("Holding") { h in
                    VStack(alignment: .leading) {
                        Text(h.name).lineLimit(1)
                        Text(h.assetClass.displayName).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .width(min: 220, ideal: 300)
                TableColumn("Status") { h in StatusPill(status: h.status) }.width(90)
                TableColumn("Qty then → now") { h in
                    Text(qty(h.fromQuantity) + " → " + qty(h.toQuantity)).monospacedDigit().foregroundStyle(.secondary)
                }
                .width(min: 110, ideal: 140)
                TableColumn("Then") { h in Text(h.fromValue > 0 ? INRFormat.compact(h.fromValue) : "—").monospacedDigit() }.width(80)
                TableColumn("Now") { h in Text(h.toValue > 0 ? INRFormat.compact(h.toValue) : "—").monospacedDigit() }.width(80)
                TableColumn("Change") { h in
                    Text(INRFormat.signedCompact(h.change)).monospacedDigit().foregroundStyle(Theme.changeColor(h.change))
                }
                .width(90)
                TableColumn("%") { h in Text(INRFormat.percent(h.changePercent, signed: true)).monospacedDigit().foregroundStyle(.secondary) }.width(70)
            }
            .frame(minHeight: 320)
        }
    }

    private func qty(_ q: Double?) -> String {
        q.map { $0.formatted(.number.precision(.fractionLength(0...3))) } ?? "–"
    }
}

struct StatusPill: View {
    let status: CheckInComparison.Status
    var body: some View {
        Text(status.displayName)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }
    private var color: Color {
        switch status {
        case .new: return Theme.palette[5]
        case .exited: return Theme.loss
        case .increased: return Theme.gain
        case .decreased: return Theme.palette[2]
        case .unchanged: return .secondary
        }
    }
}
