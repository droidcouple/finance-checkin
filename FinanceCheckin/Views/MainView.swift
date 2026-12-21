import SwiftUI
import FinanceCore

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.selection) {
                Section {
                    ForEach(SidebarItem.allCases) { item in
                        Label(item.title, systemImage: item.symbol)
                            .badge(item == .reminders ? reminderCount : 0)
                            .tag(item)
                    }
                }
                if let latest = model.analytics.latest {
                    Section("Latest check-in") {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(INRFormat.compact(model.analytics.total(at: latest)))
                                .font(.title3.weight(.semibold).monospacedDigit())
                            Text(latest.date.shortIndian).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            Group {
                if model.portfolio.checkIns.isEmpty && model.selection != .profiles {
                    WelcomeView()
                } else {
                    switch model.selection ?? .dashboard {
                    case .dashboard: DashboardView()
                    case .checkIns: CheckInsView()
                    case .compare: CompareView()
                    case .holdings: HoldingsView()
                    case .playground: PlaygroundView()
                    case .reminders: RemindersView()
                    case .profiles: ProfilesView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                ScopePicker()
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.showImport = true } label: { Label("Import Statement", systemImage: "square.and.arrow.down.on.square") }
                    .help("Import a statement PDF and create a check-in (⌘I)")
                Menu {
                    Button("Add Holding Manually…") { model.showManualEntry = true }
                    Button("Import Nifty 50 / Sensex History…") { model.showIndexImport = true }
                } label: { Label("More", systemImage: "plus") }
                Button { model.lock() } label: { Label("Lock", systemImage: "lock.fill") }
                    .help("Lock now (⌃⌘L)")
            }
        }
        .sheet(isPresented: $model.showImport) { ImportSheet() }
        .sheet(isPresented: $model.showIndexImport) { IndexImportSheet() }
        .sheet(isPresented: $model.showManualEntry) { ManualEntrySheet() }
    }

    private var reminderCount: Int {
        ReminderPlanner.reminders(for: model.portfolio, fdLeadDays: model.portfolio.settings.fdReminderLeadDays).count
    }
}

/// Picks which PAN, group or the combined portfolio every screen shows.
struct ScopePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Picker("Portfolio", selection: $model.scope) {
            Label("All portfolios", systemImage: "person.3.fill").tag(PortfolioScope.all)
            if !model.portfolio.groups.isEmpty {
                Divider()
                ForEach(model.portfolio.groups) { g in
                    Label(g.name, systemImage: "person.2.fill").tag(PortfolioScope.group(g.id))
                }
            }
            if !model.portfolio.profiles.isEmpty {
                Divider()
                ForEach(model.portfolio.profiles) { p in
                    Label("\(p.name) · \(p.maskedPAN)", systemImage: "person.fill").tag(PortfolioScope.profile(p.id))
                }
            }
        }
        .pickerStyle(.menu)
        .frame(minWidth: 220)
        .help("Choose a PAN, a group, or everything combined")
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 10) {
                    Image(systemName: "chart.pie.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(Theme.heroGradient)
                    Text("Welcome to Finance Checkin").font(.largeTitle.weight(.bold))
                    Text("Import a statement to create your first check-in. Each import is a dated snapshot you can compare with any other.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 520)
                }
                HStack(spacing: 14) {
                    Button { model.showImport = true } label: {
                        Label("Import a statement", systemImage: "square.and.arrow.down").padding(.horizontal, 8).padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    Button { model.loadDemo() } label: {
                        Label("Explore with demo data", systemImage: "sparkles").padding(.horizontal, 8).padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    tip("doc.text.magnifyingglass", "CAS from NSDL / CDSL", "Covers stocks from Groww, Zerodha and every other broker, plus mutual funds. Download it from the NSDL or CDSL website.")
                    tip("building.columns", "EPF, PPF, FD, PMS", "Import the EPF passbook, PPF statement, FD advice or PMS statement PDF. Add cash by hand.")
                    tip("chart.line.uptrend.xyaxis", "Benchmarks", "Download Nifty 50 / Sensex history as CSV from NSE or BSE and import it to compare returns.")
                    tip("lock.shield", "Private by design", "Statements are read on this Mac. The app has no network access, and data is encrypted with a key in your Keychain.")
                }
                .frame(maxWidth: 980)
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
    }

    private func tip(_ symbol: String, _ title: String, _ text: String) -> some View {
        Card {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint)
            Text(title).font(.headline)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
