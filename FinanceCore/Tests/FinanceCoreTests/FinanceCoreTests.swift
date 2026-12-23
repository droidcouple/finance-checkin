import XCTest
@testable import FinanceCore

final class FormattingTests: XCTestCase {
    func testIndianGrouping() {
        XCTAssertEqual(INRFormat.full(1_234_567), "₹12,34,567")
        XCTAssertEqual(INRFormat.full(999), "₹999")
        XCTAssertEqual(INRFormat.full(100_000), "₹1,00,000")
        XCTAssertEqual(INRFormat.full(-45_000.5, fractionDigits: 2), "−₹45,000.50")
        XCTAssertEqual(INRFormat.compact(12_345_678), "₹1.23 Cr")
        XCTAssertEqual(INRFormat.compact(1_235_000), "₹12.35 L")
        XCTAssertEqual(INRFormat.compact(45_200), "₹45.2K")
        XCTAssertEqual(INRFormat.signedCompact(-150_000), "−₹1.5 L")
    }

    func testNumbersAndDates() {
        XCTAssertEqual(TextScanner.numbers(in: "INE002A01018 RELIANCE 50 2,945.60 1,47,280.00"), [50, 2945.60, 147_280])
        XCTAssertEqual(TextScanner.numbers(in: "Redemption (2,000.00) (36.364)"), [-2000, -36.364])
        XCTAssertEqual(TextScanner.numbers(in: "05-Apr-2026 SIP 5,000.00"), [5000])
        XCTAssertEqual(TextScanner.parseDate("05-Apr-2026"), IndianCalendar.date(2026, 4, 5))
        XCTAssertEqual(TextScanner.parseDate("05-APR-2026"), IndianCalendar.date(2026, 4, 5))
        XCTAssertEqual(TextScanner.parseDate("15/05/2026"), IndianCalendar.date(2026, 5, 15))
        XCTAssertEqual(TextScanner.parseDate("01-January-2026"), IndianCalendar.date(2026, 1, 1))
        XCTAssertEqual(TextScanner.parseDate("2026-12-21"), IndianCalendar.date(2026, 12, 21))
        XCTAssertEqual(TextScanner.dates(in: "from 01-Nov-2026 to 30-Nov-2026"), [IndianCalendar.date(2026, 11, 1), IndianCalendar.date(2026, 11, 30)])
    }
}

final class XIRRTests: XCTestCase {
    func testOneYearTenPercent() throws {
        let r = try XCTUnwrap(XIRR.rate([
            .init(date: IndianCalendar.date(2021, 1, 1), amount: -10_000),
            .init(date: IndianCalendar.date(2022, 1, 1), amount: 11_000),
        ]))
        XCTAssertEqual(r, 0.10, accuracy: 0.0005)
    }

    func testMatchesSpreadsheetXIRR() throws {
        // Same as Excel/Sheets XIRR for these flows: 0.373362535
        let r = try XCTUnwrap(XIRR.rate([
            .init(date: IndianCalendar.date(2008, 1, 1), amount: -10_000),
            .init(date: IndianCalendar.date(2008, 3, 1), amount: 2_750),
            .init(date: IndianCalendar.date(2008, 10, 30), amount: 4_250),
            .init(date: IndianCalendar.date(2009, 2, 15), amount: 3_250),
            .init(date: IndianCalendar.date(2009, 4, 1), amount: 2_750),
        ]))
        XCTAssertEqual(r, 0.373362535, accuracy: 0.0001)
    }

    func testLossAndDegenerate() throws {
        let r = try XCTUnwrap(XIRR.rate([
            .init(date: IndianCalendar.date(2024, 1, 1), amount: -10_000),
            .init(date: IndianCalendar.date(2025, 1, 1), amount: 6_000),
        ]))
        XCTAssertEqual(r, -0.4, accuracy: 0.002)
        XCTAssertNil(XIRR.rate([.init(date: IndianCalendar.date(2024, 1, 1), amount: -10)]))
    }
}

final class ParserTests: XCTestCase {
    func testNSDLCAS() throws {
        let r = StatementParser.parse([Fixtures.nsdlCAS], as: .cas)
        XCTAssertEqual(r.statementDate, IndianCalendar.date(2026, 11, 30))
        XCTAssertEqual(r.pans, ["ABCPT1234Z"])
        XCTAssertEqual(r.holdings.count, 6, r.holdings.map(\.name).joined(separator: "\n"))

        let reliance = try XCTUnwrap(r.holdings.first { $0.isin == "INE002A01018" })
        XCTAssertEqual(reliance.assetClass, .stocks)
        XCTAssertEqual(reliance.quantity, 50)
        XCTAssertEqual(reliance.price, 2945.60)
        XCTAssertEqual(reliance.value, 147_280)
        XCTAssertTrue(reliance.name.uppercased().contains("RELIANCE"), reliance.name)

        let infy = try XCTUnwrap(r.holdings.first { $0.isin == "INE009A01021" })
        XCTAssertEqual(infy.quantity, 30)
        XCTAssertEqual(infy.value, 56_712)

        let wrapped = try XCTUnwrap(r.holdings.first { $0.isin == "INE123X01011" })
        XCTAssertEqual(wrapped.value, 12_500)

        let flexi = try XCTUnwrap(r.holdings.first { $0.isin == "INF999Z01011" })
        XCTAssertEqual(flexi.assetClass, .mutualFunds)
        XCTAssertEqual(flexi.quantity, 1250.5)
        XCTAssertEqual(flexi.invested, 90_000)
        XCTAssertEqual(flexi.value, 110_608.23, accuracy: 0.01)
        XCTAssertEqual(flexi.account, "1234567/89")
        XCTAssertTrue(flexi.name.contains("Demo Flexi Cap Fund"), flexi.name)

        XCTAssertEqual(r.totalValue, 566_853.63, accuracy: 0.5)
    }

    func testCDSLCASReadsOnlyHoldingTables() throws {
        let r = StatementParser.parse([Fixtures.cdslCAS], as: .cas)
        XCTAssertEqual(r.pans, ["ABCPT5678Q"])
        XCTAssertEqual(r.statementDate, IndianCalendar.date(2026, 11, 30))
        XCTAssertEqual(r.holdings.count, 6, r.holdings.map { "\($0.isin ?? "") \($0.value)" }.joined(separator: "\n"))

        let reliance = try XCTUnwrap(r.holdings.first { $0.isin == "INE002A01018" })
        XCTAssertEqual(reliance.quantity, 40)
        XCTAssertEqual(reliance.price, 2945.60)
        XCTAssertEqual(reliance.value, 117_824)
        XCTAssertEqual(reliance.name, "RELIANCE INDUSTRIES LTD")
        XCTAssertEqual(reliance.pan, "ABCPT5678Q")

        let rights = try XCTUnwrap(r.holdings.first { $0.isin == "INE0DEMO1011" })
        XCTAssertEqual(rights.quantity, 0)
        XCTAssertEqual(rights.value, 0)

        let penny = try XCTUnwrap(r.holdings.first { $0.isin == "INE777Z01015" })
        XCTAssertEqual(penny.price ?? 0, 0.196, accuracy: 0.0001)
        XCTAssertEqual(penny.value, 0.196, accuracy: 0.0001)

        let largeCap = try XCTUnwrap(r.holdings.first { $0.isin == "INF999Z01029" })
        XCTAssertEqual(largeCap.assetClass, .mutualFunds)
        XCTAssertEqual(largeCap.quantity, 321.456)
        XCTAssertEqual(largeCap.price, 85.12)
        XCTAssertEqual(largeCap.invested, 25_000)
        XCTAssertEqual(largeCap.value, 27_362.33)
        XCTAssertEqual(largeCap.account, "91234567890")
        XCTAssertEqual(largeCap.name, "DEMO LARGE CAP FUND - DIRECT GROWTH")

        let liquid = try XCTUnwrap(r.holdings.first { $0.isin == "INF999Z01037" })
        XCTAssertEqual(liquid.account, "5544332211/0")
        XCTAssertEqual(liquid.quantity, 10.25)
        XCTAssertEqual(liquid.value, 31_780.13)
        XCTAssertNil(liquid.invested)
        XCTAssertTrue(r.cashFlows.isEmpty)
    }

    func testLayoutTextRebuildsColumns() {
        func glyphs(_ text: String, x: Double, y: Double) -> [LayoutText.Glyph] {
            text.enumerated().map { i, c in
                LayoutText.Glyph(character: c, minX: x + Double(i) * 5, minY: y, width: 5, height: 10)
            }
        }
        // Cells given out of order, a duplicated overlay glyph and a non-ASCII overlay.
        var g = glyphs("2,945.60", x: 300, y: 100) + glyphs("INE002A01018", x: 10, y: 100.5)
        g += glyphs("RELIANCE", x: 100, y: 99.8) + [LayoutText.Glyph(character: "R", minX: 100, minY: 100, width: 5, height: 10)]
        g += [LayoutText.Glyph(character: "\u{0915}", minX: 200, minY: 100, width: 5, height: 10)]
        g += glyphs("HOLDING", x: 10, y: 130)
        let lines = LayoutText.lines(from: g)
        XCTAssertEqual(lines.count, 2, lines.joined(separator: "|"))
        let row = lines.first { $0.contains("INE002A01018") } ?? ""
        XCTAssertEqual(CASParser.cells(row), ["INE002A01018", "RELIANCE", "2,945.60"])
    }

    func testCAMSCASWithTransactions() throws {
        let r = StatementParser.parse([Fixtures.camsCAS], as: .cas)
        XCTAssertEqual(r.statementDate, IndianCalendar.date(2026, 11, 30))
        XCTAssertEqual(r.holdings.count, 1)
        let h = try XCTUnwrap(r.holdings.first)
        XCTAssertEqual(h.isin, "INF999Z01037")
        XCTAssertEqual(h.value, 66_181.86, accuracy: 0.01)
        XCTAssertEqual(h.quantity, 1156.015)
        XCTAssertEqual(h.invested, 60_000)
        XCTAssertEqual(h.account, "556677 / 0")

        XCTAssertEqual(r.cashFlows.count, 3, r.cashFlows.map { "\($0.date) \($0.amount)" }.joined(separator: ", "))
        XCTAssertEqual(r.cashFlows.filter { $0.kind == .investment }.map(\.amount), [5000, 5000])
        XCTAssertEqual(r.cashFlows.last?.kind, .withdrawal)
        XCTAssertEqual(r.cashFlows.last?.amount, 2000)
    }

    func testEPF() throws {
        let r = StatementParser.parse([Fixtures.epfPassbook], as: .epf)
        let h = try XCTUnwrap(r.holdings.first)
        XCTAssertEqual(h.assetClass, .epf)
        XCTAssertEqual(h.value, 400_000 + 200_000 + 3 * (6_000 + 4_750), accuracy: 0.5)
        XCTAssertEqual(h.account, "DLCPM00000010000000123")
        XCTAssertEqual(r.cashFlows.count, 3)
        XCTAssertEqual(r.cashFlows.first?.amount, 10_750)
        XCTAssertEqual(r.statementDate, IndianCalendar.date(2026, 7, 15))
    }

    func testPPF() throws {
        let r = StatementParser.parse([Fixtures.ppfStatement], as: .ppf)
        let h = try XCTUnwrap(r.holdings.first)
        XCTAssertEqual(h.value, 796_150)
        XCTAssertEqual(h.account, "30000000001")
        XCTAssertEqual(r.cashFlows.map(\.amount), [150_000, 100_000])
        XCTAssertTrue(r.cashFlows.allSatisfy { $0.kind == .investment })
        XCTAssertEqual(h.maturityDate, IndianCalendar.date(2032, 4, 1))
        XCTAssertEqual(r.statementDate, IndianCalendar.date(2026, 4, 3))
    }

    func testFD() throws {
        let asOf = IndianCalendar.date(2027, 1, 1)
        let r = StatementParser.parse([Fixtures.fdReceipt], as: .fixedDeposit, asOf: asOf)
        let h = try XCTUnwrap(r.holdings.first)
        XCTAssertEqual(h.invested, 200_000)
        XCTAssertEqual(h.account, "9001002003")
        XCTAssertEqual(h.interestRate ?? 0, 0.075, accuracy: 1e-9)
        XCTAssertEqual(h.maturityDate, IndianCalendar.date(2028, 1, 1))
        XCTAssertEqual(h.value, 200_000 * pow(1 + 0.075 / 4, 4), accuracy: 5)
        XCTAssertEqual(r.cashFlows.count, 1)
    }

    func testPMS() throws {
        let r = StatementParser.parse([Fixtures.pmsStatement], as: .pms)
        let h = try XCTUnwrap(r.holdings.first)
        XCTAssertEqual(h.value, 6_845_210.55, accuracy: 0.01)
        XCTAssertEqual(h.invested, 6_000_000)
        XCTAssertEqual(h.account, "DEMO0042")
        XCTAssertEqual(r.cashFlows.map(\.amount), [5_000_000, 1_000_000])
        XCTAssertEqual(r.statementDate, IndianCalendar.date(2026, 11, 30))
    }

    func testDetectKind() {
        XCTAssertEqual(StatementParser.detectKind([Fixtures.nsdlCAS]), .cas)
        XCTAssertEqual(StatementParser.detectKind([Fixtures.epfPassbook]), .epf)
        XCTAssertEqual(StatementParser.detectKind([Fixtures.ppfStatement]), .ppf)
        XCTAssertEqual(StatementParser.detectKind([Fixtures.fdReceipt]), .fixedDeposit)
        XCTAssertEqual(StatementParser.detectKind([Fixtures.pmsStatement]), .pms)
    }

    func testIndexCSV() throws {
        let nifty = try IndexCSVParser.parse(Fixtures.niftyCSV)
        XCTAssertEqual(nifty.count, 3)
        XCTAssertEqual(nifty.last?.close, 24180.10)
        XCTAssertEqual(nifty.first?.date, IndianCalendar.date(2026, 1, 1))
        let sensex = try IndexCSVParser.parse(Fixtures.sensexCSV)
        XCTAssertEqual(sensex.map(\.close), [79210.12, 79650])
        XCTAssertEqual(IndexCSVParser.guessIndex(fileName: "SENSEX_hist.csv", text: ""), .sensex)
        XCTAssertThrowsError(try IndexCSVParser.parse("hello,world\n1,2"))
    }
}

final class PortfolioTests: XCTestCase {
    func makeHolding(_ p: UUID, _ cls: AssetClass, _ id: String, _ value: Double, qty: Double? = nil, price: Double? = nil) -> Holding {
        Holding(profileID: p, assetClass: cls, name: id, isin: cls == .stocks || cls == .mutualFunds ? id : nil,
                account: cls == .stocks || cls == .mutualFunds ? nil : id, quantity: qty, price: price, value: value)
    }

    func testCheckInsCarryForwardAndReplace() {
        var p = Portfolio()
        let a = p.addProfile(name: "A", pan: "AAAPA1111A")
        let d1 = IndianCalendar.date(2026, 1, 31), d2 = IndianCalendar.date(2026, 2, 28)

        p.apply(ImportBatch(statementDate: d1, scope: .keys, holdings: [makeHolding(a.id, .ppf, "PPF1", 100)], cashFlows: [], records: []))
        p.apply(ImportBatch(statementDate: d1, scope: .classes([.stocks, .mutualFunds], profileIDs: [a.id]),
                            holdings: [makeHolding(a.id, .stocks, "INE000000001", 50), makeHolding(a.id, .stocks, "INE000000002", 30)], cashFlows: [], records: []))
        XCTAssertEqual(p.checkIns.count, 1, "same-day imports merge into one check-in")
        XCTAssertEqual(p.checkIns[0].total(), 180)

        // Next month's CAS no longer has stock 2: it should disappear, PPF should carry forward.
        p.apply(ImportBatch(statementDate: d2, scope: .classes([.stocks, .mutualFunds], profileIDs: [a.id]),
                            holdings: [makeHolding(a.id, .stocks, "INE000000001", 60)], cashFlows: [], records: []))
        XCTAssertEqual(p.checkIns.count, 2)
        XCTAssertEqual(p.checkIns[1].total(), 160)
        XCTAssertEqual(p.checkIns[0].total(), 180, "older check-in untouched")
    }

    func testDuplicateSecuritiesMerge() {
        let id = UUID()
        let merged = Portfolio.mergeDuplicates([
            Holding(profileID: id, assetClass: .stocks, name: "X", isin: "INE000000001", account: "Groww", quantity: 10, price: 5, value: 50),
            Holding(profileID: id, assetClass: .stocks, name: "X", isin: "INE000000001", account: "Zerodha", quantity: 4, price: 5, value: 20),
        ])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].quantity, 14)
        XCTAssertEqual(merged[0].value, 70)
    }

    func testComparison() throws {
        var p = Portfolio()
        let a = p.addProfile(name: "A", pan: "AAAPA1111A")
        let b = p.addProfile(name: "B", pan: "BBBPB2222B")
        let d1 = IndianCalendar.date(2026, 1, 31), d2 = IndianCalendar.date(2026, 4, 30)
        p.apply(ImportBatch(statementDate: d1, scope: .keys, holdings: [
            makeHolding(a.id, .stocks, "INE000000001", 1000, qty: 10, price: 100),
            makeHolding(a.id, .stocks, "INE000000002", 500, qty: 5, price: 100),
            makeHolding(b.id, .ppf, "PPF-B", 2000),
        ], cashFlows: [], records: []))
        p.apply(ImportBatch(statementDate: d2, scope: .classes([.stocks], profileIDs: [a.id]), holdings: [
            makeHolding(a.id, .stocks, "INE000000001", 1320, qty: 12, price: 110),
            makeHolding(a.id, .stocks, "INE000000003", 300, qty: 3, price: 100),
        ], cashFlows: [], records: []))
        let c1 = p.checkIns[0], c2 = p.checkIns[1]

        let onlyA = CheckInComparison(portfolio: p, from: c1, to: c2, profiles: [a.id])
        XCTAssertEqual(onlyA.fromTotal, 1500)
        XCTAssertEqual(onlyA.toTotal, 1620)
        XCTAssertEqual(onlyA.holdings(with: .new).map(\.name), ["INE000000003"])
        XCTAssertEqual(onlyA.holdings(with: .exited).map(\.name), ["INE000000002"])
        XCTAssertEqual(onlyA.holdings(with: .increased).count, 1)
        // New money: +300 new, −500 exited, +2 units × 110 = 220 → 20.
        XCTAssertEqual(onlyA.netNewMoney, 20, accuracy: 0.001)
        XCTAssertEqual(onlyA.growth, 100, accuracy: 0.001)
        let priceEffect = try XCTUnwrap(onlyA.holdings.first { $0.status == .increased }?.priceEffect)
        XCTAssertEqual(priceEffect, 100, accuracy: 0.001)

        let all = CheckInComparison(portfolio: p, from: c1, to: c2, profiles: nil)
        XCTAssertEqual(all.fromTotal, 3500)
        XCTAssertEqual(all.classes.first { $0.assetClass == .ppf }?.change, 0)
    }

    func testStockSplitIsNotNewMoney() {
        var p = Portfolio()
        let a = p.addProfile(name: "A", pan: "AAAPA1111A")
        p.apply(ImportBatch(statementDate: IndianCalendar.date(2026, 1, 1), scope: .keys, holdings: [makeHolding(a.id, .stocks, "INE000000001", 1000, qty: 10, price: 100)], cashFlows: [], records: []))
        p.apply(ImportBatch(statementDate: IndianCalendar.date(2026, 2, 1), scope: .keys, holdings: [makeHolding(a.id, .stocks, "INE000000001", 1040, qty: 20, price: 52)], cashFlows: [], records: []))
        let c = CheckInComparison(portfolio: p, from: p.checkIns[0], to: p.checkIns[1], profiles: nil)
        XCTAssertEqual(c.netNewMoney, 0)
        XCTAssertEqual(c.growth, 40, accuracy: 0.001)
    }

    func testCashChangesAreNewMoneyNotGrowth() throws {
        var p = Portfolio()
        let a = p.addProfile(name: "A", pan: "AAAPA1111A")
        p.apply(ImportBatch(statementDate: IndianCalendar.date(2026, 1, 1), scope: .keys, holdings: [makeHolding(a.id, .cash, "SB1", 1000)], cashFlows: [], records: []))
        p.apply(ImportBatch(statementDate: IndianCalendar.date(2026, 6, 1), scope: .keys, holdings: [makeHolding(a.id, .cash, "SB1", 5000)], cashFlows: [], records: []))
        let c = CheckInComparison(portfolio: p, from: p.checkIns[0], to: p.checkIns[1], profiles: nil)
        XCTAssertEqual(c.netNewMoney, 4000)
        XCTAssertEqual(c.growth, 0)
        let r = ReturnsCalculator(portfolio: p).summary(for: p.checkIns[1].holdings, at: p.checkIns[1])
        XCTAssertEqual(r.xirr ?? 1, 0, accuracy: 1e-6)
    }

    func testReturnsAndBenchmark() throws {
        var p = Portfolio()
        let a = p.addProfile(name: "A", pan: "AAAPA1111A")
        let key = HoldingKey(profileID: a.id, assetClass: .mutualFunds, identifier: "INF000000001")
        let d0 = IndianCalendar.date(2025, 1, 1), d1 = IndianCalendar.date(2026, 1, 1)
        // The index rises 12%; the fund rises 20%.
        p.importIndex(.nifty50, points: [IndexPoint(date: d0, close: 100), IndexPoint(date: d1, close: 112)])
        p.apply(ImportBatch(statementDate: d1, scope: .keys, holdings: [makeHolding(a.id, .mutualFunds, "INF000000001", 12_000)],
                            cashFlows: [CashFlow(key: key, date: d0, amount: 10_000, kind: .investment)], records: []))
        let checkIn = try XCTUnwrap(p.latestCheckIn)
        let s = ReturnsCalculator(portfolio: p).summary(for: checkIn.holdings, at: checkIn)
        XCTAssertEqual(s.basis, .sinceInvestment)
        XCTAssertEqual(s.netInvested, 10_000)
        XCTAssertEqual(s.xirr ?? 0, 0.20, accuracy: 0.001)
        XCTAssertEqual(s.benchmarkValue[.nifty50] ?? 0, 11_200, accuracy: 0.01)
        XCTAssertEqual(s.benchmarkXIRR[.nifty50] ?? 0, 0.12, accuracy: 0.001)
        XCTAssertEqual(s.alpha(vs: .nifty50) ?? 0, 0.08, accuracy: 0.001)
    }

    func testReturnsSinceFirstCheckInWithoutFlows() throws {
        var p = Portfolio()
        let a = p.addProfile(name: "A", pan: "AAAPA1111A")
        p.apply(ImportBatch(statementDate: IndianCalendar.date(2025, 1, 1), scope: .keys, holdings: [makeHolding(a.id, .stocks, "INE000000001", 1000)], cashFlows: [], records: []))
        p.apply(ImportBatch(statementDate: IndianCalendar.date(2026, 1, 1), scope: .keys, holdings: [makeHolding(a.id, .stocks, "INE000000001", 1150)], cashFlows: [], records: []))
        let s = ReturnsCalculator(portfolio: p).summary(for: p.latestCheckIn!.holdings, at: p.latestCheckIn!)
        XCTAssertEqual(s.basis, .sinceFirstCheckIn(IndianCalendar.date(2025, 1, 1)))
        XCTAssertEqual(s.xirr ?? 0, 0.15, accuracy: 0.001)
    }

    func testCashFlowDedup() {
        var p = Portfolio()
        let key = HoldingKey(profileID: UUID(), assetClass: .ppf, identifier: "X")
        let f = CashFlow(key: key, date: IndianCalendar.date(2026, 1, 1), amount: 500, kind: .investment)
        p.addCashFlows([f])
        p.addCashFlows([CashFlow(key: key, date: IndianCalendar.date(2026, 1, 1), amount: 500, kind: .investment)])
        XCTAssertEqual(p.cashFlows.count, 1)
    }

    func testIndexLookupUsesPreviousClose() {
        let s = IndexSeries(index: .nifty50, points: [IndexPoint(date: IndianCalendar.date(2026, 1, 2), close: 10), IndexPoint(date: IndianCalendar.date(2026, 1, 5), close: 11)])
        XCTAssertEqual(s.close(on: IndianCalendar.date(2026, 1, 4)), 10) // Sunday → Friday's close
        XCTAssertEqual(s.close(on: IndianCalendar.date(2026, 1, 5)), 11)
        XCTAssertNil(s.close(on: IndianCalendar.date(2026, 3, 1)))
    }

    func testRemindersAndDemo() throws {
        let today = IndianCalendar.date(2026, 12, 21)
        let p = DemoData.portfolio(today: today)
        XCTAssertGreaterThanOrEqual(p.checkIns.count, 6)
        let items = ReminderPlanner.reminders(for: p, today: today)
        XCTAssertTrue(items.contains { $0.kind == .fdMaturity }, items.map(\.title).joined(separator: "; "))
        XCTAssertTrue(items.contains { $0.kind == .ppfDeposit })

        let analytics = PortfolioAnalytics(portfolio: p, scope: .all)
        let latest = try XCTUnwrap(analytics.latest)
        let first = try XCTUnwrap(analytics.checkIns.first)
        XCTAssertNotNil(analytics.previous(to: latest))
        let cmp = analytics.comparison(from: first, to: latest)
        XCTAssertTrue(cmp.holdings(with: .new).contains { $0.name.contains("Tata Consultancy") })
        XCTAssertTrue(cmp.holdings(with: .exited).contains { $0.name.contains("ITC") })
        XCTAssertTrue(cmp.holdings(with: .new).contains { $0.assetClass == .pms })
        let r = analytics.returns(at: latest)
        XCTAssertNotNil(r.xirr)
        XCTAssertNotNil(r.benchmarkXIRR[.nifty50])
        XCTAssertFalse(analytics.allocation(at: latest, by: .marketCap).isEmpty)
        let range = p.checkIns.first!.date...latest.date
        let normalised = analytics.playground([.total, .index(.nifty50)], range: range, mode: .normalised)
        XCTAssertEqual(normalised.first?.value ?? 0, 100, accuracy: 1e-9)

        let group = PortfolioAnalytics(portfolio: p, scope: .profile(p.profiles[1].id))
        XCTAssertLessThan(group.total(at: latest), analytics.total(at: latest))
    }

    func testCodableRoundTrip() throws {
        let p = DemoData.portfolio(today: IndianCalendar.date(2026, 12, 21))
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        let back = try d.decode(Portfolio.self, from: e.encode(p))
        XCTAssertEqual(back.checkIns.map(\.id), p.checkIns.map(\.id))
        XCTAssertEqual(back.checkIns.map(\.date), p.checkIns.map(\.date))
        XCTAssertEqual(back.checkIns.flatMap(\.holdings), p.checkIns.flatMap(\.holdings))
        XCTAssertEqual(back.cashFlows, p.cashFlows)
        XCTAssertEqual(back.meta, p.meta)
        XCTAssertEqual(back.indices[.nifty50]?.points.count, p.indices[.nifty50]?.points.count)
    }
}
