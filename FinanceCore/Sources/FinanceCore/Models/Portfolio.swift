import Foundation

public struct AppSettings: Codable, Hashable, Sendable {
    /// Lock after this many minutes without keyboard/mouse activity. 0 = never.
    public var autoLockMinutes: Int = 5
    /// Hide window contents from screenshots, screen recording and screen sharing.
    public var hideFromScreenCapture: Bool = true
    /// Offer to move the source PDF to the Trash after a successful import.
    public var offerToDeleteImportedFiles: Bool = true
    public var remindersEnabled: Bool = true
    public var fdReminderLeadDays: Int = 14
    public var defaultBenchmark: BenchmarkIndex = .nifty50

    public init() {}
}

/// Everything the app stores. Serialised to JSON and encrypted as a whole (see `Vault`).
public struct Portfolio: Codable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int = Portfolio.currentSchemaVersion
    public var profiles: [Profile] = []
    public var groups: [ProfileGroup] = []
    /// Sorted by date, oldest first.
    public private(set) var checkIns: [CheckIn] = []
    public private(set) var cashFlows: [CashFlow] = []
    public var indices: [BenchmarkIndex: IndexSeries] = [:]
    /// Metadata keyed by ISIN (for securities) or by `HoldingKey.description`.
    public var meta: [String: HoldingMeta] = [:]
    public var settings = AppSettings()

    public init() {}

    // MARK: Profiles & scope

    public func profile(id: UUID) -> Profile? { profiles.first { $0.id == id } }

    public func profile(pan: String) -> Profile? {
        let p = pan.uppercased()
        return profiles.first { $0.pan == p }
    }

    /// nil means "every profile".
    public func profileIDs(for scope: PortfolioScope) -> Set<UUID>? {
        switch scope {
        case .all: return nil
        case .profile(let id): return [id]
        case .group(let id): return Set(groups.first { $0.id == id }?.profileIDs ?? [])
        }
    }

    public func scopeName(_ scope: PortfolioScope) -> String {
        switch scope {
        case .all: return "All portfolios"
        case .profile(let id): return profile(id: id)?.name ?? "Unknown"
        case .group(let id): return groups.first { $0.id == id }?.name ?? "Group"
        }
    }

    @discardableResult
    public mutating func addProfile(name: String, pan: String) -> Profile {
        let profile = Profile(name: name, pan: pan, colorIndex: profiles.count)
        profiles.append(profile)
        return profile
    }

    /// Removes a profile and every holding and cash flow that belongs to it.
    public mutating func deleteProfile(id: UUID) {
        profiles.removeAll { $0.id == id }
        for i in groups.indices { groups[i].profileIDs.removeAll { $0 == id } }
        for i in checkIns.indices { checkIns[i].holdings.removeAll { $0.profileID == id } }
        checkIns.removeAll { $0.holdings.isEmpty }
        cashFlows.removeAll { $0.key.profileID == id }
    }

    // MARK: Check-ins

    public var latestCheckIn: CheckIn? { checkIns.last }

    public func checkIn(id: UUID) -> CheckIn? { checkIns.first { $0.id == id } }

    public func checkIn(before checkIn: CheckIn) -> CheckIn? {
        guard let i = checkIns.firstIndex(where: { $0.id == checkIn.id }), i > 0 else { return nil }
        return checkIns[i - 1]
    }

    /// Latest check-in on or before `date`.
    public func checkIn(asOf date: Date) -> CheckIn? {
        checkIns.last { $0.date <= date }
    }

    public mutating func deleteCheckIn(id: UUID) {
        checkIns.removeAll { $0.id == id }
    }

    public mutating func updateCheckIn(_ checkIn: CheckIn) {
        guard let i = checkIns.firstIndex(where: { $0.id == checkIn.id }) else { return }
        checkIns[i] = checkIn
        checkIns.sort { $0.date < $1.date }
    }

    /// Applies an import and returns the check-in it went into.
    ///
    /// - The new check-in starts from the latest check-in on or before the statement date,
    ///   so holdings the statement doesn't cover (e.g. PPF when importing a CAS) carry forward.
    /// - Holdings covered by the statement replace the old ones (see `ImportScope`).
    /// - If a check-in already exists on that exact day the import is merged into it.
    @discardableResult
    public mutating func apply(_ batch: ImportBatch) -> CheckIn {
        let day = IndianCalendar.startOfDay(batch.statementDate)
        let existingIndex = checkIns.firstIndex { IndianCalendar.startOfDay($0.date) == day }
        let base = existingIndex.map { checkIns[$0] } ?? checkIn(asOf: day)
        var holdings = base?.holdings ?? []

        // Remove what this import supersedes.
        switch batch.scope {
        case .classes(let classes, let profileIDs):
            holdings.removeAll { profileIDs.contains($0.profileID) && classes.contains($0.assetClass) }
        case .keys:
            let keys = Set(batch.holdings.map(\.key))
            holdings.removeAll { keys.contains($0.key) }
        }
        holdings.removeAll { h in batch.removedKeys.contains(h.key) }
        holdings.append(contentsOf: Self.mergeDuplicates(batch.holdings))
        holdings.sort { ($0.assetClass, -$0.value) < ($1.assetClass, -$1.value) }

        var result: CheckIn
        if let existingIndex {
            result = checkIns[existingIndex]
            result.holdings = holdings
            result.imports.append(contentsOf: batch.records)
            checkIns[existingIndex] = result
        } else {
            result = CheckIn(date: day, holdings: holdings, imports: batch.records)
            checkIns.append(result)
            checkIns.sort { $0.date < $1.date }
        }
        addCashFlows(batch.cashFlows)
        return result
    }

    /// Same security reported twice (e.g. two demat accounts or two folios) becomes one position.
    static func mergeDuplicates(_ holdings: [Holding]) -> [Holding] {
        var order: [HoldingKey] = []
        var merged: [HoldingKey: Holding] = [:]
        for h in holdings {
            if var existing = merged[h.key] {
                existing.value += h.value
                if let q = h.quantity { existing.quantity = (existing.quantity ?? 0) + q }
                if let inv = h.invested { existing.invested = (existing.invested ?? 0) + inv }
                if existing.price == nil { existing.price = h.price }
                if let a = h.account, existing.account != a {
                    existing.account = [existing.account, a].compactMap { $0 }.joined(separator: ", ")
                }
                merged[h.key] = existing
            } else {
                order.append(h.key)
                merged[h.key] = h
            }
        }
        return order.compactMap { merged[$0] }
    }

    // MARK: Cash flows

    /// Adds flows, skipping ones already recorded (same position, day, amount, units).
    public mutating func addCashFlows(_ flows: [CashFlow]) {
        var seen = Set(cashFlows.map(\.fingerprint))
        for f in flows where !seen.contains(f.fingerprint) {
            cashFlows.append(f)
            seen.insert(f.fingerprint)
        }
        cashFlows.sort { $0.date < $1.date }
    }

    public mutating func removeCashFlow(id: UUID) {
        cashFlows.removeAll { $0.id == id }
    }

    public func cashFlows(for key: HoldingKey) -> [CashFlow] {
        cashFlows.filter { $0.key == key }
    }

    // MARK: Metadata

    public func metaKey(for holding: Holding) -> String {
        if let isin = holding.isin, !isin.isEmpty { return isin.uppercased() }
        return holding.key.description
    }

    public func meta(for holding: Holding) -> HoldingMeta {
        meta[metaKey(for: holding)] ?? HoldingMeta()
    }

    public mutating func setMeta(_ value: HoldingMeta, for holding: Holding) {
        let k = metaKey(for: holding)
        meta[k] = value.isEmpty ? nil : value
    }

    // MARK: Indices

    public mutating func importIndex(_ index: BenchmarkIndex, points: [IndexPoint]) {
        if var existing = indices[index] {
            existing.merge(points)
            indices[index] = existing
        } else {
            indices[index] = IndexSeries(index: index, points: points)
        }
    }
}
