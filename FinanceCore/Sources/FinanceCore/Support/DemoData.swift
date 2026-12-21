import Foundation

/// A fictional family portfolio for trying the app out and for previews.
/// Every name, PAN and number here is made up.
public enum DemoData {
    public static func portfolio(today: Date = Date()) -> Portfolio {
        var p = Portfolio()
        let asha = p.addProfile(name: "Asha (demo)", pan: "AAAPZ1234A")
        let ravi = p.addProfile(name: "Ravi (demo)", pan: "BBBPZ5678B")
        p.groups = [ProfileGroup(name: "Family", profileIDs: [asha.id, ravi.id])]

        let end = IndianCalendar.startOfDay(today)
        let months = 18
        var rng = SeededGenerator(seed: 42)

        // Index history: a gentle random walk with drift.
        var nifty: [IndexPoint] = [], sensex: [IndexPoint] = []
        var n = 21_800.0, s = 72_000.0
        let startDate = IndianCalendar.calendar.date(byAdding: .month, value: -months, to: end)!
        var d = startDate
        while d <= end {
            let wd = IndianCalendar.calendar.component(.weekday, from: d)
            if wd != 1 && wd != 7 {
                let shock = Double.random(in: -0.011...0.0125, using: &rng)
                n *= 1 + shock + 0.00012
                s *= 1 + shock * 0.97 + 0.00011
                nifty.append(IndexPoint(date: d, close: (n * 100).rounded() / 100))
                sensex.append(IndexPoint(date: d, close: (s * 100).rounded() / 100))
            }
            d = IndianCalendar.calendar.date(byAdding: .day, value: 1, to: d)!
        }
        p.importIndex(.nifty50, points: nifty)
        p.importIndex(.sensex, points: sensex)
        let niftySeries = p.indices[.nifty50]!

        struct Stock { let isin: String; let name: String; var qty: Double; let beta: Double; let basePrice: Double }
        var stocks = [
            Stock(isin: "INE002A01018", name: "Reliance Industries Ltd", qty: 40, beta: 1.0, basePrice: 2_450),
            Stock(isin: "INE040A01034", name: "HDFC Bank Ltd", qty: 60, beta: 0.8, basePrice: 1_520),
            Stock(isin: "INE009A01021", name: "Infosys Ltd", qty: 45, beta: 1.1, basePrice: 1_480),
            Stock(isin: "INE154A01025", name: "ITC Ltd", qty: 200, beta: 0.6, basePrice: 430),
            Stock(isin: "INE000DEMO01", name: "Demo Small Cap Industries", qty: 300, beta: 1.6, basePrice: 210),
        ]
        struct Fund { let isin: String; let name: String; var units: Double; let beta: Double; let baseNAV: Double; let sip: Double; let folio: String }
        var funds = [
            Fund(isin: "INF000DEMO11", name: "Demo Flexi Cap Fund - Direct Growth", units: 1_800, beta: 0.95, baseNAV: 62, sip: 10_000, folio: "1029384/11"),
            Fund(isin: "INF000DEMO12", name: "Demo Nifty 50 Index Fund - Direct Growth", units: 2_400, beta: 1.0, baseNAV: 24, sip: 5_000, folio: "5647382/22"),
            Fund(isin: "INF000DEMO13", name: "Demo Small Cap Fund - Direct Growth", units: 900, beta: 1.5, baseNAV: 140, sip: 5_000, folio: "8899001/33"),
            Fund(isin: "INF000DEMO14", name: "Demo Liquid Fund - Direct Growth", units: 30, beta: 0.0, baseNAV: 3_400, sip: 0, folio: "1122334/44"),
        ]
        let n0 = niftySeries.close(on: startDate) ?? 21_800
        func level(_ date: Date, beta: Double, base: Double, alpha: Double = 0) -> Double {
            let idx = (niftySeries.close(on: date) ?? n0) / n0
            let years = Double(IndianCalendar.days(from: startDate, to: date)) / 365
            return base * pow(idx, beta) * (1 + alpha * years) * (beta == 0 ? pow(1.068, years) : 1)
        }

        var ppfBalance = 4_10_000.0, epfBalance = 6_80_000.0, pmsInvested = 50_00_000.0
        let fdStart = IndianCalendar.calendar.date(byAdding: .month, value: -14, to: end)!
        let fdMaturity = IndianCalendar.calendar.date(byAdding: .day, value: 20, to: end)!

        for m in stride(from: months, through: 0, by: -3) {
            let date = IndianCalendar.calendar.date(byAdding: .month, value: -m, to: end)!
            let checkDate = IndianCalendar.startOfDay(date)
            var holdings: [Holding] = []
            var flows: [CashFlow] = []

            if m == 9 { stocks[3].qty = 0 }       // exited ITC
            if m == 6 { stocks[0].qty += 10 }     // bought more Reliance
            if m == 3 { stocks.append(Stock(isin: "INE467B01029", name: "Tata Consultancy Services Ltd", qty: 15, beta: 0.9, basePrice: 3_900)) }

            for st in stocks where st.qty > 0 {
                let price = (level(checkDate, beta: st.beta, base: st.basePrice, alpha: st.beta > 1.2 ? 0.05 : 0.01) * 100).rounded() / 100
                holdings.append(Holding(profileID: asha.id, assetClass: .stocks, name: st.name, isin: st.isin, institution: "Demo Broker",
                                        quantity: st.qty, price: price, value: st.qty * price))
            }
            for i in funds.indices {
                let nav = (level(checkDate, beta: funds[i].beta, base: funds[i].baseNAV, alpha: 0.02) * 10_000).rounded() / 10_000
                if funds[i].sip > 0 && m < months {
                    for k in 0..<3 {
                        let sipDate = IndianCalendar.calendar.date(byAdding: .month, value: -k, to: checkDate)!
                        let units = funds[i].sip / nav
                        funds[i].units += units
                        let owner = i == 2 ? ravi.id : asha.id
                        flows.append(CashFlow(key: HoldingKey(profileID: owner, assetClass: .mutualFunds, identifier: funds[i].isin),
                                              date: sipDate, amount: funds[i].sip, kind: .investment, units: units, note: "SIP"))
                    }
                }
                let owner = i == 2 ? ravi.id : asha.id
                holdings.append(Holding(profileID: owner, assetClass: .mutualFunds, name: funds[i].name, isin: funds[i].isin,
                                        account: funds[i].folio, institution: "Demo AMC", quantity: (funds[i].units * 1000).rounded() / 1000,
                                        price: nav, value: funds[i].units * nav, invested: nil))
            }
            if m < months { ppfBalance *= 1.0178 }
            if m == 6 {
                ppfBalance += 1_00_000
                flows.append(CashFlow(key: HoldingKey(profileID: ravi.id, assetClass: .ppf, identifier: "DEMO-PPF-001"), date: checkDate, amount: 1_00_000, kind: .investment, note: "Deposit"))
            }
            holdings.append(Holding(profileID: ravi.id, assetClass: .ppf, name: "PPF · Demo Bank", account: "DEMO-PPF-001", institution: "Demo Bank", value: ppfBalance,
                                    startDate: IndianCalendar.date(2016, 6, 1), maturityDate: IndianCalendar.date(2032, 4, 1)))
            if m < months {
                epfBalance = epfBalance * 1.0204 + 3 * 21_600
                for k in 0..<3 {
                    flows.append(CashFlow(key: HoldingKey(profileID: asha.id, assetClass: .epf, identifier: "DEMOEPF0012345"),
                                          date: IndianCalendar.calendar.date(byAdding: .month, value: -k, to: checkDate)!, amount: 21_600, kind: .investment, note: "Contribution"))
                }
            }
            holdings.append(Holding(profileID: asha.id, assetClass: .epf, name: "EPF · Demo Employer Pvt Ltd", account: "DEMOEPF0012345", institution: "EPFO", value: epfBalance))
            if checkDate >= fdStart {
                let v = FDParser.currentValue(principal: 5_00_000, ratePercent: 7.25, start: fdStart, maturity: fdMaturity, maturityAmount: nil, asOf: checkDate)
                holdings.append(Holding(profileID: ravi.id, assetClass: .fixedDeposit, name: "FD · Demo Bank · 7781", account: "DEMOFD7781", institution: "Demo Bank",
                                        value: v, invested: 5_00_000, interestRate: 0.0725, startDate: fdStart, maturityDate: fdMaturity))
                flows.append(CashFlow(key: HoldingKey(profileID: ravi.id, assetClass: .fixedDeposit, identifier: "DEMOFD7781"), date: fdStart, amount: 5_00_000, kind: .investment, note: "Deposit"))
            }
            if m <= 12 {
                if m == 12 { flows.append(CashFlow(key: HoldingKey(profileID: asha.id, assetClass: .pms, identifier: "DEMOPMS01"), date: checkDate, amount: pmsInvested, kind: .investment, note: "Capital inflow")) }
                let v = level(checkDate, beta: 1.15, base: pmsInvested * (niftySeries.close(on: startDate) ?? 1) / (niftySeries.close(on: IndianCalendar.calendar.date(byAdding: .month, value: -12, to: end)!) ?? 1), alpha: 0.03)
                holdings.append(Holding(profileID: asha.id, assetClass: .pms, name: "PMS · Demo Capital · Growth Strategy", account: "DEMOPMS01", institution: "Demo Capital", value: v, invested: pmsInvested))
            }
            holdings.append(Holding(profileID: asha.id, assetClass: .cash, name: "Savings · Demo Bank", account: "DEMO-SB-01", value: 2_00_000 + Double(months - m) * 9_000))
            holdings.append(Holding(profileID: ravi.id, assetClass: .cash, name: "Savings · Demo Bank", account: "DEMO-SB-02", value: 1_20_000 + Double(months - m) * 4_000))
            pmsInvested += 0

            let record = ImportRecord(kind: .cas, fileName: "demo-cas-\(m).pdf", profileID: nil, statementDate: checkDate)
            let batch = ImportBatch(statementDate: checkDate, scope: .keys, holdings: holdings, cashFlows: flows, records: [record])
            p.apply(batch)
        }
        // Exits: a `.keys` import doesn't remove holdings that disappeared; drop them explicitly for the demo.
        for c in p.checkIns {
            var updated = c
            updated.holdings.removeAll { h in h.assetClass == .stocks && h.isin == "INE154A01025" && c.date >= IndianCalendar.calendar.date(byAdding: .month, value: -9, to: end)! }
            p.updateCheckIn(updated)
        }
        p.setMeta(HoldingMeta(sector: "Industrials", marketCap: .small), for: Holding(profileID: asha.id, assetClass: .stocks, name: "", isin: "INE000DEMO01", value: 0))
        return p
    }
}

/// Deterministic random numbers so the demo looks the same every time.
public struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    public init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    public mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
