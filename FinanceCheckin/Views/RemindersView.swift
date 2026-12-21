import SwiftUI
import FinanceCore

struct RemindersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = ReminderPlanner.reminders(for: model.portfolio, fdLeadDays: model.portfolio.settings.fdReminderLeadDays)
        let fds = (model.portfolio.latestCheckIn?.holdings ?? []).filter { $0.assetClass == .fixedDeposit }.sorted { ($0.maturityDate ?? .distantFuture) < ($1.maturityDate ?? .distantFuture) }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Card("Reminders", subtitle: model.portfolio.settings.remindersEnabled ? "You'll also get a Mac notification (no amounts shown)" : "Notifications are off in Settings") {
                    if items.isEmpty {
                        Text("Nothing due. FD maturities and PPF yearly deposits will show up here.").foregroundStyle(.secondary)
                    }
                    ForEach(items) { item in
                        ReminderRow(item: item)
                        Divider().opacity(0.4)
                    }
                }
                if !fds.isEmpty {
                    Card("Fixed deposit ladder") {
                        ForEach(fds) { fd in
                            FDLadderRow(fd: fd, owner: model.portfolio.profile(id: fd.profileID)?.name ?? "")
                        }
                    }
                }
                Card("PPF rules of thumb") {
                    Label("Deposit at least ₹500 every financial year (April–March) to keep the account active.", systemImage: "checkmark.circle")
                    Label("Up to ₹1,50,000 a year counts for Section 80C (old tax regime).", systemImage: "checkmark.circle")
                    Label("Interest is calculated on the lowest balance between the 5th and the end of each month, so deposit before the 5th.", systemImage: "checkmark.circle")
                }
                .font(.callout)
            }
            .padding(24)
        }
        .navigationTitle("Reminders")
    }
}

private struct FDLadderRow: View {
    let fd: Holding
    let owner: String

    var body: some View {
        let progress: Double = {
            guard let s = fd.startDate, let m = fd.maturityDate, m > s else { return 0 }
            return min(1, max(0, Date().timeIntervalSince(s) / m.timeIntervalSince(s)))
        }()
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(fd.name).font(.callout.weight(.semibold))
                Text(owner).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let r = fd.interestRate { Text(INRFormat.percent(r, digits: 2)).font(.callout.monospacedDigit()) }
                Text(INRFormat.compact(fd.value)).font(.callout.monospacedDigit()).frame(width: 90, alignment: .trailing)
            }
            ProgressView(value: progress).tint(progress >= 1 ? Theme.loss : Theme.palette[5])
            HStack {
                Text(fd.startDate?.shortIndian ?? "Start unknown")
                Spacer()
                Text(fd.maturityDate.map { "Matures \($0.shortIndian)" } ?? "Maturity unknown")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
