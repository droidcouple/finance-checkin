import SwiftUI
import Charts
import FinanceCore

struct HoldingsView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var classFilter: AssetClass?
    @State private var selection: Holding.ID?
    @State private var sortOrder = [KeyPathComparator(\HoldingRow.value, order: .reverse)]

    struct HoldingRow: Identifiable {
        var id: UUID { holding.id }
        let holding: Holding
        let owner: String
        let value: Double
        let xirr: Double?
        let gain: Double?
        let sector: String
        let cap: String
        var name: String { holding.name }
        var className: String { holding.assetClass.displayName }
    }

    var body: some View {
        let analytics = model.analytics
        if let latest = analytics.latest {
            let rows = makeRows(analytics: analytics, latest: latest).sorted(using: sortOrder)
            VStack(spacing: 0) {
                HStack {
                    Picker("Class", selection: $classFilter) {
                        Text("All classes").tag(AssetClass?.none)
                        ForEach(AssetClass.allCases) { Text($0.displayName).tag(Optional($0)) }
                    }
                    .frame(width: 200)
                    Spacer()
                    Text("\(rows.count) holdings · \(INRFormat.compact(rows.reduce(0) { $0 + $1.value })) · as of \(latest.date.shortIndian)")
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                Table(rows, selection: $selection, sortOrder: $sortOrder) {
                    TableColumn("Holding", value: \.name) { r in
                        HStack(spacing: 8) {
                            Image(systemName: r.holding.assetClass.symbolName).foregroundStyle(Theme.color(for: r.holding.assetClass))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.name).lineLimit(1)
                                Text([r.holding.isin, r.holding.account].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    .width(min: 240, ideal: 320)
                    TableColumn("Owner", value: \.owner).width(min: 70, ideal: 100)
                    TableColumn("Class", value: \.className).width(min: 80, ideal: 100)
                    TableColumn("Qty") { r in Text(r.holding.quantity.map { $0.formatted(.number.precision(.fractionLength(0...3))) } ?? "").monospacedDigit() }.width(70)
                    TableColumn("Price") { r in Text(r.holding.price.map { INRFormat.full($0, fractionDigits: 2) } ?? "").monospacedDigit() }.width(90)
                    TableColumn("Value", value: \.value) { r in Text(INRFormat.full(r.value)).monospacedDigit() }.width(min: 100, ideal: 110)
                    TableColumn("Gain") { r in
                        if let g = r.gain { Text(INRFormat.signedCompact(g)).monospacedDigit().foregroundStyle(Theme.changeColor(g)) } else { Text("") }
                    }
                    .width(80)
                    TableColumn("XIRR") { r in Text(INRFormat.percent(r.xirr)).monospacedDigit() }.width(60)
                    TableColumn("Sector", value: \.sector).width(min: 90, ideal: 130)
                    TableColumn("Market cap", value: \.cap).width(min: 80, ideal: 110)
                }
            }
            .searchable(text: $search, prompt: "Search holdings, ISIN, folio")
            .navigationTitle("Holdings")
            .inspector(isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } })) {
                if let id = selection, let h = latest.holdings.first(where: { $0.id == id }) {
                    HoldingInspector(holding: h, latest: latest)
                        .inspectorColumnWidth(min: 320, ideal: 360)
                }
            }
        } else {
            EmptyStateView(symbol: "list.bullet", title: "No holdings", message: "Import a statement to see holdings here.")
        }
    }

    private func makeRows(analytics: PortfolioAnalytics, latest: CheckIn) -> [HoldingRow] {
        let calc = ReturnsCalculator(portfolio: model.portfolio)
        let q = search.lowercased()
        return analytics.holdings(at: latest)
            .filter { classFilter == nil || $0.assetClass == classFilter }
            .filter { q.isEmpty || $0.name.lowercased().contains(q) || ($0.isin ?? "").lowercased().contains(q) || ($0.account ?? "").lowercased().contains(q) }
            .map { h in
                let meta = model.portfolio.meta(for: h)
                let r = calc.summary(for: [h], at: latest)
                return HoldingRow(holding: h, owner: model.portfolio.profile(id: h.profileID)?.name ?? "",
                                  value: h.value, xirr: r.xirr, gain: h.gain ?? (r.netInvested > 0 ? r.gain : nil),
                                  sector: Classifier.sector(for: h, meta: meta), cap: Classifier.marketCap(for: h, meta: meta).displayName)
            }
    }
}

/// Details and editable metadata for one holding.
private struct HoldingInspector: View {
    @Environment(AppModel.self) private var model
    let holding: Holding
    let latest: CheckIn
    @State private var meta = HoldingMeta()
    @State private var hasOpening = false
    @State private var openingAmount = 0.0
    @State private var openingDate = Date()
    @State private var confirmRemove = false

    var body: some View {
        let history = model.portfolio.checkIns.compactMap { c in c.holdings.first { $0.key == holding.key }.map { (c.date, $0.value) } }
        let flows = model.portfolio.cashFlows(for: holding.key)
        let r = ReturnsCalculator(portfolio: model.portfolio).summary(for: [holding], at: latest)
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(holding.name).font(.headline)
                    Text(INRFormat.full(holding.value)).font(.title2.weight(.semibold).monospacedDigit())
                    HStack {
                        Text("XIRR \(INRFormat.percent(r.xirr))")
                        if let a = r.alpha(vs: model.portfolio.settings.defaultBenchmark) {
                            Text("· \(INRFormat.percent(a, signed: true)) vs \(model.portfolio.settings.defaultBenchmark.displayName)").foregroundStyle(Theme.changeColor(a))
                        }
                    }
                    .font(.callout.monospacedDigit())
                }
                if history.count > 1 {
                    Chart(history, id: \.0) { item in
                        LineMark(x: .value("Date", item.0), y: .value("Value", item.1))
                            .foregroundStyle(Theme.color(for: holding.assetClass))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Date", item.0), y: .value("Value", item.1))
                            .foregroundStyle(Theme.color(for: holding.assetClass))
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartYAxis { AxisMarks { v in AxisValueLabel { if let d = v.as(Double.self) { Text(INRFormat.compact(d)) } } } }
                    .frame(height: 120)
                }
            }

            Section("Classification") {
                TextField("Sector", text: Binding(get: { meta.sector ?? "" }, set: { meta.sector = $0.isEmpty ? nil : $0 }),
                          prompt: Text(Classifier.sector(for: holding, meta: HoldingMeta())))
                Picker("Market cap", selection: $meta.marketCap) {
                    Text("Automatic (\(Classifier.marketCap(for: holding, meta: HoldingMeta()).displayName))").tag(MarketCapBucket?.none)
                    ForEach(MarketCapBucket.allCases) { Text($0.displayName).tag(Optional($0)) }
                }
            }

            Section {
                Toggle("I know what I invested", isOn: $hasOpening)
                if hasOpening {
                    TextField("Amount invested (₹)", value: $openingAmount, format: .number)
                    DatePicker("Invested on (approx.)", selection: $openingDate, displayedComponents: .date)
                }
            } header: {
                Text("Returns starting point")
            } footer: {
                Text(basisFooter(r.basis)).font(.caption).foregroundStyle(.secondary)
            }

            Section("Note") {
                TextField("Note", text: Binding(get: { meta.note ?? "" }, set: { meta.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
            }

            Section("Transactions (\(flows.count))") {
                if flows.isEmpty { Text("None recorded").foregroundStyle(.secondary) }
                ForEach(flows.reversed().prefix(30)) { f in
                    HStack {
                        Text(f.date.shortIndian).monospacedDigit()
                        Text(f.note ?? f.kind.rawValue).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Text((f.kind == .investment ? "+" : "−") + INRFormat.compact(f.amount)).monospacedDigit()
                            .foregroundStyle(f.kind == .investment ? Theme.gain : Theme.loss)
                    }
                    .font(.callout)
                    .contextMenu {
                        Button("Delete transaction", role: .destructive) { model.update { $0.removeCashFlow(id: f.id) } }
                    }
                }
            }

            Section {
                Button("Save changes", action: save).keyboardShortcut(.defaultAction)
                Button("Remove from latest check-in…", role: .destructive) { confirmRemove = true }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: load)
        .onChange(of: holding.id) { load() }
        .confirmationDialog("Remove \(holding.name) from the latest check-in?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) {
                var updated = latest
                updated.holdings.removeAll { $0.id == holding.id }
                model.update { $0.updateCheckIn(updated) }
            }
        } message: {
            Text("Use this for a matured FD or a closed account. Older check-ins keep it.")
        }
    }

    private func basisFooter(_ basis: ReturnsSummary.Basis) -> String {
        switch basis {
        case .sinceInvestment: return "Returns are measured from the recorded investments."
        case .sinceFirstCheckIn(let d): return "No purchase history was found, so returns are measured from the first check-in (\(d.shortIndian)). Enter what you invested to measure from the start."
        case .mixed: return "Returns combine recorded history with values at first check-in."
        }
    }

    private func load() {
        meta = model.portfolio.meta(for: holding)
        hasOpening = meta.openingInvestment != nil
        openingAmount = meta.openingInvestment ?? holding.invested ?? 0
        openingDate = meta.openingDate ?? Calendar.current.date(byAdding: .year, value: -1, to: latest.date) ?? Date()
    }

    private func save() {
        var m = meta
        m.openingInvestment = hasOpening && openingAmount > 0 ? openingAmount : nil
        m.openingDate = hasOpening ? IndianCalendar.startOfDay(openingDate) : nil
        model.update { $0.setMeta(m, for: holding) }
    }
}
