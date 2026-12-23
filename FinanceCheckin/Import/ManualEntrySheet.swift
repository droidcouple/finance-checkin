import SwiftUI
import FinanceCore

/// Adds or updates a holding by hand (cash, or anything a statement doesn't cover).
/// Saving creates/updates a check-in on the chosen date, carrying other holdings forward.
struct ManualEntrySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var assetClass: AssetClass = .cash
    @State private var name = "Savings account"
    @State private var account = ""
    @State private var institution = ""
    @State private var value = 0.0
    @State private var invested: Double?
    @State private var date = Date()
    @State private var profileID: UUID?
    @State private var rate: Double?
    @State private var startDate = Date()
    @State private var maturityDate = Date()
    @State private var recordInvestment = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Belongs to", selection: $profileID) {
                        Text("Choose…").tag(UUID?.none)
                        ForEach(model.portfolio.profiles) { Text("\($0.name) · \($0.maskedPAN)").tag(Optional($0.id)) }
                    }
                    Picker("Type", selection: $assetClass) {
                        ForEach(AssetClass.allCases) { Label($0.displayName, systemImage: $0.symbolName).tag($0) }
                    }
                    TextField("Name", text: $name)
                    TextField("Account / folio / FD number (identifies it across check-ins)", text: $account)
                    TextField("Bank / institution", text: $institution)
                }
                Section {
                    TextField("Current value (₹)", value: $value, format: .number)
                    TextField("Amount invested (₹, optional)", value: $invested, format: .number)
                    DatePicker("Value as of", selection: $date, displayedComponents: .date)
                }
                if assetClass == .fixedDeposit {
                    Section("Fixed deposit") {
                        TextField("Interest rate (% p.a.)", value: $rate, format: .number)
                        DatePicker("Start date", selection: $startDate, displayedComponents: .date)
                        DatePicker("Maturity date", selection: $maturityDate, displayedComponents: .date)
                        Toggle("Record the deposit as an investment on the start date (for XIRR)", isOn: $recordInvestment)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Text("Saved into the check-in for the chosen date; other holdings are carried forward.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(profileID == nil || name.isEmpty || value <= 0)
            }
            .padding(16)
        }
        .frame(width: 560, height: assetClass == .fixedDeposit ? 620 : 480)
        .onAppear {
            if profileID == nil, model.portfolio.profiles.count == 1 { profileID = model.portfolio.profiles.first?.id }
            if case .profile(let id) = model.scope { profileID = id }
        }
        .onChange(of: assetClass) {
            if name == "Savings account" || name.isEmpty { name = assetClass == .cash ? "Savings account" : "" }
        }
    }

    private func save() {
        guard let profileID else { return }
        let isFD = assetClass == .fixedDeposit
        let holding = Holding(profileID: profileID, assetClass: assetClass, name: name,
                              account: account.isEmpty ? nil : account, institution: institution.isEmpty ? nil : institution,
                              value: value, invested: invested,
                              interestRate: isFD ? rate.map { $0 / 100 } : nil,
                              startDate: isFD ? IndianCalendar.startOfDay(startDate) : nil,
                              maturityDate: isFD ? IndianCalendar.startOfDay(maturityDate) : nil)
        var flows: [CashFlow] = []
        if isFD, recordInvestment, let invested, invested > 0 {
            flows.append(CashFlow(key: holding.key, date: IndianCalendar.startOfDay(startDate), amount: invested, kind: .investment, note: "Deposit"))
        }
        let day = IndianCalendar.startOfDay(date)
        let batch = ImportBatch(statementDate: day, scope: .keys, holdings: [holding], cashFlows: flows,
                                records: [ImportRecord(kind: .manual, fileName: "Manual: \(name)", profileID: profileID, statementDate: day)])
        model.update { $0.apply(batch) }
        ReminderScheduler.reschedule(for: model.portfolio)
        dismiss()
    }
}
