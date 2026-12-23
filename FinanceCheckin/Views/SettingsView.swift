import SwiftUI
import FinanceCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings = AppSettings()
    @State private var confirmErase = false

    var body: some View {
        Group {
            if model.isUnlocked {
                Form {
                    Section("Security") {
                        Picker("Lock after inactivity", selection: $settings.autoLockMinutes) {
                            Text("1 minute").tag(1)
                            Text("5 minutes").tag(5)
                            Text("15 minutes").tag(15)
                            Text("30 minutes").tag(30)
                            Text("Never (still locks on sleep)").tag(0)
                        }
                        Toggle("Hide window from screenshots and screen sharing", isOn: $settings.hideFromScreenCapture)
                        Toggle("Offer to move imported PDFs to the Trash", isOn: $settings.offerToDeleteImportedFiles)
                    }
                    Section("Reminders") {
                        Toggle("Mac notifications for FD maturity and PPF deposits", isOn: $settings.remindersEnabled)
                        Stepper("Remind \(settings.fdReminderLeadDays) days before an FD matures", value: $settings.fdReminderLeadDays, in: 1...90)
                    }
                    Section("Benchmarks") {
                        Picker("Default benchmark", selection: $settings.defaultBenchmark) {
                            ForEach(BenchmarkIndex.allCases) { Text($0.displayName).tag($0) }
                        }
                        ForEach(BenchmarkIndex.allCases) { i in
                            LabeledContent(i.displayName) {
                                if let s = model.portfolio.indices[i], let r = s.range {
                                    Text("\(s.points.count) days · \(r.lowerBound.shortIndian) – \(r.upperBound.shortIndian)")
                                } else {
                                    Text("Not imported").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    Section("Data") {
                        LabeledContent("Stored at", value: AppModel.vaultURL.path(percentEncoded: false))
                            .textSelection(.enabled)
                        LabeledContent("Encryption", value: "AES-256-GCM, key in Keychain (this Mac only)")
                        LabeledContent("Network access", value: "None (app sandbox without network entitlement)")
                        Button("Erase all data…", role: .destructive) { confirmErase = true }
                    }
                }
                .formStyle(.grouped)
                .onAppear { settings = model.portfolio.settings }
                .onChange(of: settings) { model.applySettings(settings) }
                .confirmationDialog("Erase everything?", isPresented: $confirmErase) {
                    Button("Erase all data and the encryption key", role: .destructive) { model.eraseEverything() }
                } message: {
                    Text("All check-ins, profiles and settings are deleted from this Mac. This can't be undone.")
                }
            } else {
                ContentUnavailableView("Locked", systemImage: "lock.fill", description: Text("Unlock Finance Checkin to change settings."))
            }
        }
        .frame(width: 560, height: 560)
    }
}
