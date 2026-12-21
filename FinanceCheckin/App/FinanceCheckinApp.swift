import SwiftUI
import FinanceCore

@main
struct FinanceCheckinApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("Finance Checkin", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 1080, minHeight: 700)
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Statement…") { model.presentImport() }
                    .keyboardShortcut("i", modifiers: [.command])
                    .disabled(!model.isUnlocked)
                Button("Import Index History…") { model.showIndexImport = true }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(!model.isUnlocked)
                Button("Add Holding Manually…") { model.showManualEntry = true }
                    .keyboardShortcut("n", modifiers: [.command])
                    .disabled(!model.isUnlocked)
            }
            CommandGroup(after: .appSettings) {
                Button("Lock Finance Checkin") { model.lock() }
                    .keyboardShortcut("l", modifiers: [.command, .control])
                    .disabled(!model.isUnlocked)
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
