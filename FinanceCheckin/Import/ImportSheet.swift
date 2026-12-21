import SwiftUI
import UniformTypeIdentifiers
import FinanceCore

/// Import flow: pick PDF → (password) → review & edit → save as a check-in.
/// The PDF is read in memory and never copied into the app; the password is never stored.
@MainActor
@Observable
final class ImportSession {
    enum Step { case pick, password, review }

    var step: Step = .pick
    var fileURL: URL?
    var fileName = ""
    var kind: StatementKind = .cas
    var kindWasDetected = false
    var password = ""
    var result: StatementParseResult?
    var statementDate = Date()
    var profileID: UUID?
    var newProfileName = ""
    var newProfilePAN = ""
    var error: String?
    var duplicateWarning: String?
    var isWorking = false

    private var fileData: Data?
    private var digest: String?

    func load(url: URL, portfolio: Portfolio) {
        error = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            fileURL = url
            fileName = url.lastPathComponent
            fileData = data
            digest = Vault.digest(of: data)
            if let digest, let previous = portfolio.checkIns.flatMap(\.imports).first(where: { $0.fileDigest == digest }) {
                duplicateWarning = "This exact file was already imported on \(previous.importedAt.shortIndian)."
            } else {
                duplicateWarning = nil
            }
            if PDFText.isLocked(data) {
                step = .password
            } else {
                parse(portfolio: portfolio)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func parse(portfolio: Portfolio) {
        guard let fileData else { return }
        error = nil
        isWorking = true
        defer { isWorking = false }
        do {
            let pages = try PDFText.pages(from: fileData, password: password.isEmpty ? nil : password)
            password = "" // never kept
            if !kindWasDetected, let detected = StatementParser.detectKind(pages) {
                kind = detected
                kindWasDetected = true
            }
            var r = StatementParser.parse(pages, as: kind, asOf: Date())
            // Mutual fund ISINs held in a demat account are still mutual funds; equity ISINs are stocks.
            r.holdings.sort { ($0.assetClass, -$0.value) < ($1.assetClass, -$1.value) }
            result = r
            statementDate = r.statementDate ?? Date()
            matchProfile(r, portfolio: portfolio)
            step = .review
        } catch let e as PDFText.Failure where e == .needsPassword || e == .wrongPassword {
            error = e.localizedDescription
            step = .password
        } catch {
            self.error = error.localizedDescription
        }
    }

    func reparse(as kind: StatementKind, portfolio: Portfolio) {
        self.kind = kind
        kindWasDetected = true
        if fileData != nil { parse(portfolio: portfolio) }
    }

    private func matchProfile(_ r: StatementParseResult, portfolio: Portfolio) {
        if let match = r.pans.lazy.compactMap(portfolio.profile(pan:)).first {
            profileID = match.id
        } else if portfolio.profiles.count == 1 && r.pans.isEmpty {
            profileID = portfolio.profiles.first?.id
        } else {
            profileID = nil
            newProfilePAN = r.pans.first ?? ""
            newProfileName = r.investorName ?? ""
        }
    }

    /// PANs on the statement that don't belong to any profile yet.
    func unknownPANs(in portfolio: Portfolio) -> [String] {
        (result?.pans ?? []).filter { portfolio.profile(pan: $0) == nil }
    }

    func commit(to model: AppModel) -> Bool {
        guard var result else { return false }
        var targetProfile = profileID
        model.update { portfolio in
            if targetProfile == nil {
                let created = portfolio.addProfile(name: newProfileName.isEmpty ? "Me" : newProfileName, pan: newProfilePAN)
                targetProfile = created.id
            }
        }
        guard let targetProfile else { return false }
        result.holdings = result.holdings.filter { $0.include && $0.value > 0 }
        let batch = result.makeBatch(statementDate: IndianCalendar.startOfDay(statementDate), defaultProfile: targetProfile,
                                     profileForPAN: { model.portfolio.profile(pan: $0)?.id },
                                     fileName: fileName, fileDigest: digest)
        model.update { $0.apply(batch) }
        ReminderScheduler.reschedule(for: model.portfolio)
        wipe()
        return true
    }

    func wipe() {
        fileData = nil
        password = ""
        result = nil
    }
}

struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var session = ImportSession()
    @State private var showPicker = false
    @State private var offerTrash: URL?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Group {
                switch session.step {
                case .pick: pickStep
                case .password: passwordStep
                case .review: reviewStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .frame(width: 940, height: 640)
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { session.load(url: url, portfolio: model.portfolio) }
        }
        .onDisappear { session.wipe() }
        .confirmationDialog("Move the statement to the Trash?", isPresented: Binding(get: { offerTrash != nil }, set: { if !$0 { offerTrash = nil; dismiss() } })) {
            Button("Move to Trash") {
                if let url = offerTrash {
                    let scoped = url.startAccessingSecurityScopedResource()
                    try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
                    if scoped { url.stopAccessingSecurityScopedResource() }
                }
                offerTrash = nil
                dismiss()
            }
            Button("Keep it", role: .cancel) { offerTrash = nil; dismiss() }
        } message: {
            Text("The data is saved in your encrypted vault. The original PDF isn't needed any more.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Import statement").font(.title2.weight(.bold))
                Text(session.fileName.isEmpty ? "Read on this Mac only. Nothing is uploaded." : session.fileName)
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Statement type", selection: Binding(get: { session.kind }, set: { session.reparse(as: $0, portfolio: model.portfolio) })) {
                ForEach(StatementKind.allCases.filter { $0 != .manual }) { Text($0.displayName).tag($0) }
            }
            .frame(width: 330)
        }
        .padding(20)
    }

    private var pickStep: some View {
        VStack(spacing: 18) {
            Image(systemName: "doc.badge.plus").font(.system(size: 52)).foregroundStyle(.tint)
            Text("Choose a statement PDF").font(.title3.weight(.semibold))
            Text("CAS from NSDL or CDSL (stocks from any broker plus mutual funds), CAMS/KFintech CAS, EPF passbook, PPF statement, FD advice or PMS statement.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 520)
            Button("Choose PDF…") { showPicker = true }
                .buttonStyle(.borderedProminent).controlSize(.large)
            if let error = session.error { Text(error).foregroundStyle(Theme.loss) }
        }
        .padding(30)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.pathExtension.lowercased() == "pdf" else { return false }
            session.load(url: url, portfolio: model.portfolio)
            return true
        }
    }

    private var passwordStep: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.doc.fill").font(.system(size: 44)).foregroundStyle(.tint)
            Text("This PDF is password-protected").font(.title3.weight(.semibold))
            Text("NSDL/CDSL CAS passwords are usually your PAN (and sometimes date of birth); CAMS uses the password you chose. The password is used once to open the file and is never saved.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 520)
            SecureField("PDF password", text: $session.password)
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)
                .onSubmit { session.parse(portfolio: model.portfolio) }
            Button("Open") { session.parse(portfolio: model.portfolio) }
                .buttonStyle(.borderedProminent)
                .disabled(session.password.isEmpty)
            if let error = session.error { Text(error).foregroundStyle(Theme.loss) }
        }
        .padding(30)
    }

    @ViewBuilder
    private var reviewStep: some View {
        if let result = session.result {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        DatePicker("Statement date", selection: $session.statementDate, displayedComponents: .date)
                            .frame(width: 260)
                        ownerPicker
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(INRFormat.full(session.result?.totalValue ?? 0)).font(.title2.weight(.bold).monospacedDigit())
                        Text("\(result.holdings.filter(\.include).count) holdings · \(result.cashFlows.count) transactions").foregroundStyle(.secondary)
                        if !result.replacesWholeClasses.isEmpty {
                            Text("Replaces all stocks & mutual funds for this PAN in the check-in").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(result.warnings + [session.duplicateWarning].compactMap { $0 }, id: \.self) { w in
                    Label(w, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }
                ReviewTable(holdings: Binding(get: { session.result?.holdings ?? [] }, set: { session.result?.holdings = $0 }))
                Text("Check the figures against your statement. Untick anything that shouldn't be included; double-click a value to edit it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    @ViewBuilder
    private var ownerPicker: some View {
        let unknown = session.unknownPANs(in: model.portfolio)
        Picker("Belongs to", selection: $session.profileID) {
            Text("New profile…").tag(UUID?.none)
            ForEach(model.portfolio.profiles) { p in Text("\(p.name) · \(p.maskedPAN)").tag(Optional(p.id)) }
        }
        .frame(width: 320)
        if session.profileID == nil {
            HStack {
                TextField("Name", text: $session.newProfileName).frame(width: 150)
                TextField("PAN", text: $session.newProfilePAN).frame(width: 140).font(.body.monospaced())
            }
        }
        if unknown.count > 1 {
            Text("This statement mentions several PANs (\(unknown.joined(separator: ", "))). Rows for PANs without a profile go to the owner selected above.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 420, alignment: .leading)
        }
    }

    private var footer: some View {
        HStack {
            Label("Processed locally", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Cancel", role: .cancel) { session.wipe(); dismiss() }
                .keyboardShortcut(.cancelAction)
            if session.step == .review {
                Button("Save check-in") {
                    let url = session.fileURL
                    if session.commit(to: model) {
                        if model.portfolio.settings.offerToDeleteImportedFiles, let url { offerTrash = url } else { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(16)
    }

    private var canSave: Bool {
        guard let r = session.result, r.holdings.contains(where: \.include) else { return false }
        if session.profileID == nil {
            return !session.newProfileName.trimmingCharacters(in: .whitespaces).isEmpty && Profile.isValidPAN(session.newProfilePAN.uppercased())
                && model.portfolio.profile(pan: session.newProfilePAN) == nil
        }
        return true
    }
}

/// Editable table of parsed holdings.
private struct ReviewTable: View {
    @Binding var holdings: [ParsedHolding]

    var body: some View {
        Table(holdings) {
            TableColumn("") { h in Toggle("", isOn: binding(h.id).include).labelsHidden() }.width(24)
            TableColumn("Holding") { h in TextField("Name", text: binding(h.id).name).textFieldStyle(.plain) }.width(min: 220, ideal: 300)
            TableColumn("Class") { h in
                Picker("", selection: binding(h.id).assetClass) { ForEach(AssetClass.allCases) { Text($0.displayName).tag($0) } }.labelsHidden()
            }
            .width(130)
            TableColumn("ISIN / Account") { h in Text(h.isin ?? h.account ?? "").font(.caption.monospaced()).foregroundStyle(.secondary) }.width(min: 100, ideal: 120)
            TableColumn("PAN") { h in Text(h.pan.map { String($0.prefix(5)) + "••••" + String($0.suffix(1)) } ?? "").font(.caption.monospaced()) }.width(90)
            TableColumn("Qty") { h in Text(h.quantity.map { $0.formatted(.number.precision(.fractionLength(0...3))) } ?? "").monospacedDigit() }.width(70)
            TableColumn("Invested") { h in
                TextField("", value: binding(h.id).invested, format: .number.precision(.fractionLength(0...2))).multilineTextAlignment(.trailing).monospacedDigit()
            }
            .width(100)
            TableColumn("Value") { h in
                TextField("", value: binding(h.id).value, format: .number.precision(.fractionLength(0...2))).multilineTextAlignment(.trailing).monospacedDigit()
            }
            .width(110)
        }
    }

    private func binding(_ id: UUID) -> Binding<ParsedHolding> {
        Binding(
            get: { holdings.first { $0.id == id } ?? ParsedHolding(assetClass: .cash, name: "", value: 0) },
            set: { new in if let i = holdings.firstIndex(where: { $0.id == id }) { holdings[i] = new } }
        )
    }
}
