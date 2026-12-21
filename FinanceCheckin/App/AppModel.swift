import SwiftUI
import LocalAuthentication
import FinanceCore

enum SidebarItem: String, Hashable, CaseIterable, Identifiable {
    case dashboard, checkIns, compare, holdings, playground, reminders, profiles
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .checkIns: return "Check-ins"
        case .compare: return "Compare"
        case .holdings: return "Holdings"
        case .playground: return "Chart Playground"
        case .reminders: return "Reminders"
        case .profiles: return "Profiles & PANs"
        }
    }
    var symbol: String {
        switch self {
        case .dashboard: return "square.grid.2x2.fill"
        case .checkIns: return "calendar.badge.checkmark"
        case .compare: return "arrow.left.arrow.right.square.fill"
        case .holdings: return "list.bullet.rectangle.portrait.fill"
        case .playground: return "chart.xyaxis.line"
        case .reminders: return "bell.badge.fill"
        case .profiles: return "person.2.fill"
        }
    }
}

/// App state. Holds the decrypted portfolio only while unlocked.
@MainActor
@Observable
final class AppModel {
    enum LockState: Equatable { case locked, unlocking, unlocked }

    private(set) var lockState: LockState = .locked
    private(set) var portfolio = Portfolio()
    var scope: PortfolioScope = .all
    var selection: SidebarItem? = .dashboard
    var errorMessage: String?
    var didPromptAtLaunch = false

    var showImport = false
    var showIndexImport = false
    var showManualEntry = false
    /// Check-in pair the Compare screen should open with.
    var compareSelection: (from: UUID, to: UUID)?

    private var store: VaultStore?
    private let keyProvider = KeychainKeyProvider()
    let idleMonitor = IdleMonitor()

    var isUnlocked: Bool { lockState == .unlocked }
    var analytics: PortfolioAnalytics { PortfolioAnalytics(portfolio: portfolio, scope: scope) }

    init() {
        idleMonitor.onLockRequired = { [weak self] in self?.lock() }
    }

    static var vaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("FinanceCheckin", isDirectory: true).appendingPathComponent("portfolio.fcvault")
    }

    // MARK: Lock / unlock

    func unlock() async {
        guard lockState == .locked else { return }
        lockState = .unlocking
        errorMessage = nil
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        do {
            _ = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "unlock your portfolio")
            let store = VaultStore(url: Self.vaultURL, keyProvider: keyProvider)
            keyProvider.prepare(context: context, allowCreatingKey: !store.exists)
            let loaded = try store.load()
            self.store = store
            self.portfolio = loaded
            if !store.exists { try store.save(loaded) } // create the vault and key on first run
            lockState = .unlocked
            idleMonitor.start(minutes: loaded.settings.autoLockMinutes)
            ReminderScheduler.reschedule(for: loaded)
        } catch let error as LAError where error.code == .userCancel || error.code == .appCancel || error.code == .systemCancel {
            lockState = .locked
        } catch {
            keyProvider.forget()
            lockState = .locked
            errorMessage = error.localizedDescription
        }
    }

    /// Drops the decrypted data and the key from memory.
    func lock() {
        guard lockState != .locked else { return }
        save()
        portfolio = Portfolio()
        store = nil
        keyProvider.forget()
        idleMonitor.stop()
        showImport = false
        showIndexImport = false
        showManualEntry = false
        lockState = .locked
    }

    // MARK: Changes

    /// Applies a change and immediately writes the encrypted vault.
    func update(_ change: (inout Portfolio) -> Void) {
        guard isUnlocked else { return }
        change(&portfolio)
        save()
    }

    func save() {
        guard let store, isUnlocked else { return }
        do {
            try store.save(portfolio)
        } catch {
            errorMessage = "Couldn't save: \(error.localizedDescription)"
        }
    }

    func applySettings(_ settings: AppSettings) {
        update { $0.settings = settings }
        idleMonitor.start(minutes: settings.autoLockMinutes)
        ReminderScheduler.reschedule(for: portfolio)
    }

    func presentImport() {
        guard isUnlocked else { return }
        showImport = true
    }

    func loadDemo() {
        update { $0 = DemoData.portfolio() }
        scope = .all
        ReminderScheduler.reschedule(for: portfolio)
    }

    /// Erases the vault, its key, and all in-memory data.
    func eraseEverything() {
        do {
            try store?.destroy()
            try keyProvider.deleteKey()
        } catch {
            errorMessage = error.localizedDescription
        }
        ReminderScheduler.clear()
        portfolio = Portfolio()
        store = nil
        keyProvider.forget()
        idleMonitor.stop()
        lockState = .locked
    }

    func openComparison(from: CheckIn, to: CheckIn) {
        compareSelection = (from.id, to.id)
        selection = .compare
    }
}
