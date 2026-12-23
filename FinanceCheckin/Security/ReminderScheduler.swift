import Foundation
import UserNotifications
import FinanceCore

/// Schedules local notifications for FD maturities and PPF deposits.
/// Notifications are generated on this Mac and contain no amounts or account numbers,
/// so nothing sensitive appears on the lock screen.
enum ReminderScheduler {
    static let prefix = "financecheckin."

    static func reschedule(for portfolio: Portfolio) {
        let center = UNUserNotificationCenter.current()
        clear()
        guard portfolio.settings.remindersEnabled else { return }
        let items = ReminderPlanner.reminders(for: portfolio, fdLeadDays: portfolio.settings.fdReminderLeadDays)
        guard !items.isEmpty else { return }
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            for item in items {
                let fireDate: Date
                switch item.kind {
                case .fdMaturity:
                    fireDate = IndianCalendar.calendar.date(byAdding: .day, value: -portfolio.settings.fdReminderLeadDays, to: item.dueDate) ?? item.dueDate
                case .fdMatured:
                    continue
                case .ppfDeposit:
                    fireDate = IndianCalendar.date(IndianCalendar.calendar.component(.year, from: item.dueDate), 3, 1)
                }
                guard fireDate > Date() else { continue }
                let content = UNMutableNotificationContent()
                content.title = item.kind == .ppfDeposit ? "PPF deposit reminder" : "FD maturing soon"
                content.body = item.kind == .ppfDeposit ? "Check your PPF deposits for this financial year before 31 March." : "One of your fixed deposits matures soon. Open Finance Checkin to review."
                var comps = IndianCalendar.calendar.dateComponents([.year, .month, .day], from: fireDate)
                comps.hour = 10
                comps.timeZone = IndianCalendar.timeZone
                let request = UNNotificationRequest(identifier: prefix + item.id, content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
                center.add(request)
            }
        }
    }

    static func clear() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier).filter { $0.hasPrefix(prefix) })
        }
    }
}
