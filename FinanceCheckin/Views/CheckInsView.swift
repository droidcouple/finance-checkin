import SwiftUI
import Charts
import FinanceCore

/// Timeline of every check-in, newest first, with details for the selected one.
struct CheckInsView: View {
    @Environment(AppModel.self) private var model
    @State private var selectedID: UUID?
    @State private var confirmDelete: CheckIn?

    var body: some View {
        let analytics = model.analytics
        let checkIns = Array(analytics.checkIns.reversed())
        HSplitView {
            List(selection: $selectedID) {
                ForEach(Array(checkIns.enumerated()), id: \.element.id) { index, c in
                    let previous = index + 1 < checkIns.count ? checkIns[index + 1] : nil
                    TimelineRow(checkIn: c, total: analytics.total(at: c), previousTotal: previous.map(analytics.total(at:)),
                                isFirst: index == 0, isLast: index == checkIns.count - 1)
                        .tag(c.id)
                        .contextMenu {
                            if let previous { Button("Compare with previous") { model.openComparison(from: previous, to: c) } }
                            Button("Delete check-in…", role: .destructive) { confirmDelete = c }
                        }
                }
            }
            .listStyle(.inset)
            .frame(minWidth: 280, idealWidth: 320, maxWidth: 380)

            Group {
                if let id = selectedID ?? checkIns.first?.id, let c = model.portfolio.checkIn(id: id) {
                    CheckInDetail(checkIn: c, previous: analytics.previous(to: c), onDelete: { confirmDelete = c })
                } else {
                    EmptyStateView(symbol: "calendar", title: "No check-ins", message: "Import a statement to create one.")
                }
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Check-ins")
        .confirmationDialog("Delete this check-in?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), presenting: confirmDelete) { c in
            Button("Delete check-in of \(c.date.shortIndian)", role: .destructive) {
                model.update { $0.deleteCheckIn(id: c.id) }
                selectedID = nil
            }
        } message: { _ in
            Text("Its holdings snapshot is removed. Recorded transactions are kept.")
        }
    }
}

private struct TimelineRow: View {
    let checkIn: CheckIn
    let total: Double
    let previousTotal: Double?
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Rectangle().fill(isFirst ? .clear : Color.secondary.opacity(0.3)).frame(width: 2, height: 10)
                Circle().fill(isFirst ? AnyShapeStyle(Theme.heroGradient) : AnyShapeStyle(Color.accentColor.opacity(0.7))).frame(width: 12, height: 12)
                Rectangle().fill(isLast ? .clear : Color.secondary.opacity(0.3)).frame(width: 2).frame(maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(checkIn.date.shortIndian).font(.headline)
                    if isFirst { Text("Latest").font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2).background(.tint.opacity(0.15), in: Capsule()) }
                }
                Text(INRFormat.full(total)).font(.callout.monospacedDigit())
                if let previousTotal {
                    ChangeBadge(amount: total - previousTotal, percent: previousTotal > 0 ? (total - previousTotal) / previousTotal : nil)
                }
                Text(checkIn.imports.map(\.kind.shortName).uniqued().joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
    }
}

private struct CheckInDetail: View {
    @Environment(AppModel.self) private var model
    let checkIn: CheckIn
    let previous: CheckIn?
    var onDelete: () -> Void
    @State private var note = ""

    var body: some View {
        let holdings = model.analytics.holdings(at: checkIn)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Check-in · \(checkIn.date.shortIndian)").font(.title2.weight(.bold))
                        Text(INRFormat.full(holdings.reduce(0) { $0 + $1.value })).font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                    }
                    Spacer()
                    if let previous {
                        Button { model.openComparison(from: previous, to: checkIn) } label: {
                            Label("Compare with previous", systemImage: "arrow.left.arrow.right")
                        }
                    }
                    Menu {
                        ForEach(model.analytics.checkIns.filter { $0.id != checkIn.id }.reversed()) { other in
                            Button(other.date.shortIndian) {
                                if other.date < checkIn.date { model.openComparison(from: other, to: checkIn) } else { model.openComparison(from: checkIn, to: other) }
                            }
                        }
                    } label: { Label("Compare with…", systemImage: "calendar") }
                    .fixedSize()
                    Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }.help("Delete check-in")
                }

                Card("Sources") {
                    ForEach(checkIn.imports) { r in
                        HStack {
                            Image(systemName: "doc.text").foregroundStyle(.secondary)
                            Text(r.kind.shortName).font(.callout.weight(.semibold))
                            Text(r.fileName).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            if let p = r.profileID.flatMap(model.portfolio.profile(id:)) { Text(p.name).font(.caption).foregroundStyle(.secondary) }
                            Text("Imported \(r.importedAt.shortIndian)").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    TextField("Note for this check-in (e.g. bonus received, rebalanced)", text: $note, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(saveNote)
                        .onChange(of: checkIn.id) { note = checkIn.note }
                }

                ForEach(AssetClass.allCases) { cls in
                    let rows = holdings.filter { $0.assetClass == cls }
                    if !rows.isEmpty {
                        Card(cls.displayName, subtitle: "\(rows.count) · \(INRFormat.compact(rows.reduce(0) { $0 + $1.value }))") {
                            ForEach(rows) { h in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(h.name).lineLimit(1)
                                        Text([model.portfolio.profile(id: h.profileID)?.name, h.isin, h.account].compactMap { $0 }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    if let q = h.quantity { Text(q.formatted(.number.precision(.fractionLength(0...3)))).font(.callout.monospacedDigit()).foregroundStyle(.secondary) }
                                    Text(INRFormat.full(h.value)).font(.callout.monospacedDigit()).frame(width: 130, alignment: .trailing)
                                }
                                Divider().opacity(0.4)
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .onAppear { note = checkIn.note }
        .onDisappear(perform: saveNote)
    }

    private func saveNote() {
        guard note != checkIn.note else { return }
        var updated = checkIn
        updated.note = note
        model.update { $0.updateCheckIn(updated) }
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
