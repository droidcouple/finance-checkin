// Synthetic statement text used by the parser tests.
// Every name, PAN, ISIN-like code, folio and figure is invented. Real ISINs appear only
// for well-known listed companies, with made-up quantities.
enum Fixtures {
    static let nsdlCAS = """
    NSDL Consolidated Account Statement
    Statement for the period from 01-Nov-2026 to 30-Nov-2026
    ZEST TESTER  PAN : ABCPT1234Z
    Summary of value of holdings
    NSDL Demat Account  DP ID: IN300000 Client ID: 10000001
    ISIN  Security  Current Bal.  Market Price  Value (₹)
    INE002A01018  RELIANCE INDUSTRIES LIMITED  50  2,945.60  1,47,280.00
    INE040A01034  HDFC BANK LIMITED  120  1,705.25  2,04,630.00
    CDSL Demat Account  BO ID: 1208000000000001
    INE009A01021 INFOSYS LIMITED 30.000 -- -- -- 30.000 1890.40 56712.00
    INE123X01011 FICTIONAL
    MICROCAP LIMITED 1000 12.50 12,500.00
    Mutual Fund Folios (F)
    Scheme Name  ISIN  Folio No.  Closing Bal (Units)  NAV (₹)  Cumulative Amount Invested (₹)  Valuation (₹)  Unrealised Profit/(Loss) (₹)
    Demo Flexi Cap Fund - Direct Plan - Growth  INF999Z01011  Folio No: 1234567/89  1,250.500  88.4512  90,000.00  1,10,608.23  20,608.23
    Demo Liquid Fund - Direct Growth  INF999Z01029  Folio No: 7654321  10.000  3,512.3400  35,000.00  35,123.40  123.40
    Grand Total  5,66,853.63
    """

    static let camsCAS = """
    Consolidated Account Statement
    01-Apr-2026 To 30-Nov-2026
    Email Id: someone@example.invalid
    PAN: ABCPT1234Z  KYC: OK
    DEMO Mutual Fund
    Folio No: 556677 / 0  PAN: ABCPT1234Z
    D123-Demo Bluechip Fund - Direct Growth - ISIN: INF999Z01037 (Advisor: DIRECT) Registrar : CAMS
    Opening Unit Balance: 1,000.000
    05-Apr-2026  Systematic Investment Purchase-BSE - Instalment No 12  5,000.00  98.039  51.00  1,098.039
    05-Apr-2026  *** Stamp Duty ***  0.25
    05-May-2026  Systematic Investment Purchase-BSE - Instalment No 13  5,000.00  94.340  53.00  1,192.379
    10-Jun-2026  Redemption - ELECTRONIC PAYMENT  (2,000.00)  (36.364)  55.00  1,156.015
    Closing Unit Balance: 1,156.015  NAV on 28-Nov-2026: INR 57.25  Total Cost Value: 60,000.00  Market Value on 28-Nov-2026: INR 66,181.86
    """

    static let epfPassbook = """
    Employees' Provident Fund Organisation
    Member Passbook
    Establishment ID/Name  DLCPM0000001000 / DEMO SOFTWARE PRIVATE LIMITED
    Member ID/Name  DLCPM00000010000000123 / ZEST TESTER
    UAN  100000000001
    Wage Month  Transaction Date  Particulars  EPF Wages  EPS Wages  Employee Share  Employer Share  Pension Contribution
    OB Int. Updated upto 31/03/2026  4,00,000  2,00,000  90,000
    Apr-2026  15-05-2026  CR Cont. For Due-Month 052026  50,000  15,000  6,000  4,750  1,250
    May-2026  15-06-2026  CR Cont. For Due-Month 062026  50,000  15,000  6,000  4,750  1,250
    Jun-2026  15-07-2026  CR Cont. For Due-Month 072026  50,000  15,000  6,000  4,750  1,250
    """

    static let ppfStatement = """
    Demo Bank of India
    Public Provident Fund Account Statement
    Account No: 30000000001  Date of Opening: 12/06/2016
    Date  Particulars  Deposit  Withdrawal  Balance
    01/04/2025  Opening Balance  5,00,000.00
    04/04/2025  By Transfer - Deposit  1,50,000.00  6,50,000.00
    31/03/2026  Int. Credited  46,150.00  6,96,150.00
    03/04/2026  By Transfer - Deposit  1,00,000.00  7,96,150.00
    """

    static let fdReceipt = """
    Demo Small Finance Bank Ltd
    Fixed Deposit Advice
    Deposit Number: 9001002003
    Principal Amount: ₹ 2,00,000.00
    Rate of Interest: 7.50% p.a.
    Value Date: 01-Jan-2026
    Maturity Date: 01-Jan-2028
    Maturity Amount: ₹ 2,32,197.00
    """

    static let pmsStatement = """
    Demo Capital Portfolio Management Services
    Client Code: DEMO0042
    Strategy: Demo Quality Growth
    Statement for the period 01-Oct-2026 to 30-Nov-2026
    Capital Inflow / Outflow
    15-Jan-2026  Capital Inflow  50,00,000.00
    20-Jul-2026  Capital Addition  10,00,000.00
    Net Capital Contribution  60,00,000.00
    Closing Portfolio Value  68,45,210.55
    """

    static let niftyCSV = """
    "Date","Open","High","Low","Close","Shares Traded","Turnover (₹ Cr)"
    "01-JAN-2026","24000.00","24100.00","23900.00","24050.00","100","10"
    "02-JAN-2026","24050.00","24300.00","24000.00","24210.55","100","10"
    "05-JAN-2026","24210.00","24250.00","24100.00","24180.10","100","10"
    """

    static let sensexCSV = """
    Date,Open,High,Low,Close
    01-January-2026,79000,79500,78800,79210.12
    02-January-2026,79210,79800,79100,79650.00
    """
}
