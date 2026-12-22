import XCTest
@testable import LifeHub

final class CSVImporterTests: XCTestCase {
    func testCommBankStyle() {
        let csv = """
        19/12/2026,-84.50,"WOOLWORTHS 1234 NORTHGATE",1200.00
        18/12/2026,+612.40,"Salary WOOLWORTHS GROUP",1284.50
        17/12/2026,-250.00,"SCAPE RENT",672.10
        """
        let rows = CSVImporter.parse(csv)
        XCTAssertEqual(rows.count, 3)
        let mapping = CSVImporter.guessMapping(rows)
        XCTAssertFalse(mapping.hasHeader)
        let result = CSVImporter.read(rows, mapping: mapping, existingFingerprints: [])
        XCTAssertEqual(result.rows.count, 3)
        XCTAssertEqual(result.rows[0].amount, Decimal(string: "-84.50"))
        XCTAssertEqual(result.rows[0].category, .groceries)
        XCTAssertEqual(result.rows[1].category, .woolworthsPay)
        XCTAssertEqual(result.rows[2].category, .rent)
    }

    func testHeaderWithDebitCredit() {
        let csv = "Date,Details,Debit,Credit,Balance\n2026-12-01,\"Netflix, Inc\",17.99,,100\n2026-12-02,Refund ACME,,20.00,120\n"
        let rows = CSVImporter.parse(csv)
        let mapping = CSVImporter.guessMapping(rows)
        XCTAssertTrue(mapping.hasHeader)
        XCTAssertEqual(mapping.dateFormat, "yyyy-MM-dd")
        let result = CSVImporter.read(rows, mapping: mapping, existingFingerprints: [])
        XCTAssertEqual(result.rows.map(\.amount), [Decimal(string: "-17.99")!, 20])
        XCTAssertEqual(result.rows[0].description, "Netflix, Inc")
        XCTAssertEqual(result.rows[0].category, .subscriptions)
        XCTAssertEqual(result.rows[1].category, .refund)
    }

    func testDuplicatesFlagged() {
        let csv = "19/12/2026,-10.00,COFFEE\n19/12/2026,-10.00,COFFEE\n"
        let rows = CSVImporter.parse(csv)
        let result = CSVImporter.read(rows, mapping: CSVImporter.guessMapping(rows), existingFingerprints: [])
        XCTAssertEqual(result.rows.filter(\.isDuplicate).count, 1)
    }
}

final class ConflictDetectorTests: XCTestCase {
    func occ(_ title: String, _ start: Date, _ minutes: Int, kind: EventKind, travel: Int = 0) -> Occurrence {
        Occurrence(id: UUID().uuidString, eventID: UUID(), title: title, start: start,
                   end: start.addingTimeInterval(Double(minutes) * 60), isAllDay: false,
                   category: kind.defaultCategory, kind: kind, location: "", travelMinutes: travel,
                   reminderOffsets: [], shiftID: kind == .shift ? UUID() : nil)
    }

    func testShiftOverlappingExamIsHigh() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let c = ConflictDetector.conflicts(in: [occ("Exam", t, 120, kind: .exam), occ("Shift", t.addingTimeInterval(3600), 240, kind: .shift)])
        XCTAssertEqual(c.count, 1)
        XCTAssertEqual(c.first?.severity, .high)
        XCTAssertEqual(c.first?.minutes, 60)
    }

    func testTravelWarning() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let c = ConflictDetector.conflicts(in: [occ("Lecture", t, 60, kind: .universityClass),
                                                occ("Shift", t.addingTimeInterval(70 * 60), 240, kind: .shift, travel: 30)])
        XCTAssertEqual(c.first?.kind, .travel)
        XCTAssertEqual(c.first?.minutes, 10)
    }

    func testNoConflict() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let c = ConflictDetector.conflicts(in: [occ("A", t, 60, kind: .other), occ("B", t.addingTimeInterval(7200), 60, kind: .other)])
        XCTAssertTrue(c.isEmpty)
    }
}

final class EnteredEarningsTests: XCTestCase {
    func testUberStyleWeek() {
        let cal = Calendar.adelaide()
        let d = { (day: Int, h: Int) in cal.date(from: DateComponents(year: 2027, month: 1, day: day, hour: h))! }
        let items = [
            PayService.ManualShift(id: UUID(), start: d(6, 18), end: d(6, 21), breakMinutes: 0, earnings: Decimal(string: "86.50")!),
            PayService.ManualShift(id: UUID(), start: d(9, 11), end: d(9, 15), breakMinutes: 0, earnings: 110),
        ]
        let b = PayService.manualBreakdown(items, scale: .noWithholding, calendar: cal)
        XCTAssertEqual(b.gross, Decimal(string: "196.50"))
        XCTAssertEqual(b.paidMinutes, 7 * 60)
        XCTAssertEqual(b.saturdayMinutes, 4 * 60) // 9 Jan 2027 is a Saturday
        XCTAssertEqual(b.ordinaryTimeEarnings, 0)  // no super on contractor income
        XCTAssertEqual(TaxEstimator.weekly(gross: b.gross, scale: .noWithholding), 0)
    }
}

final class AssistantDataTests: XCTestCase {
    let cal = Calendar.adelaide()

    func sample() -> AssistantData {
        let now = cal.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 12))! // Wednesday
        var d = AssistantData(now: now, calendar: cal)
        let day = { (n: Int) in self.cal.date(byAdding: .day, value: n, to: now)! }
        d.transactions = [
            .init(date: day(-1), amount: 60, direction: "expense", category: "Groceries", payee: "Woolworths"),
            .init(date: day(-2), amount: Decimal(string: "18.50")!, direction: "expense", category: "Eating out", payee: "Guzman y Gomez"),
            .init(date: day(-9), amount: 300, direction: "expense", category: "Rent", payee: "Scape"),
            .init(date: day(-1), amount: 612, direction: "income", category: "Woolworths pay", payee: "Woolworths"),
        ]
        d.shifts = [.init(employer: "Woolworths", start: day(1), end: day(1).addingTimeInterval(6 * 3600), paidMinutes: 330,
                          gross: Decimal(string: "194.29")!, tax: 20, status: "Scheduled", department: "")]
        d.deadlines = [.init(course: "COMP SCI 7099", title: "Assignment 2", type: "Assignment", due: day(2), weight: 20, done: false),
                       .init(course: "COMP SCI 7099", title: "Quiz 1", type: "Quiz", due: day(1), weight: 5, done: true)]
        return d
    }

    func testSpendingThisWeekExcludesOlderAndIncome() {
        let text = sample().spending(.thisWeek)
        XCTAssertTrue(text.contains("$78.50"), text)
        XCTAssertTrue(text.contains("2 expenses"), text)
        XCTAssertFalse(text.contains("Rent"), text)
    }

    func testSpendingByCategory() {
        XCTAssertTrue(sample().spending(.thisMonth, category: "rent").contains("$300.00"))
    }

    func testIncomeIncludesReceivedAndEstimated() {
        let text = sample().income(.thisWeek)
        XCTAssertTrue(text.contains("$612.00"), text)
        XCTAssertTrue(text.contains("$194.29"), text)
    }

    func testDeadlinesSkipDone() {
        let text = sample().upcomingDeadlines(days: 30)
        XCTAssertTrue(text.contains("Assignment 2"))
        XCTAssertFalse(text.contains("Quiz 1"))
    }

    func testQuickAnswerRouting() {
        let d = sample()
        XCTAssertEqual(QuickAnswer.period(in: "what did I spend last week"), .lastWeek)
        XCTAssertTrue(QuickAnswer.answer("How much did I spend this week?", data: d)?.contains("$78.50") == true)
        XCTAssertTrue(QuickAnswer.answer("when is my next deadline", data: d)?.contains("Assignment 2") == true)
        XCTAssertNil(QuickAnswer.answer("tell me a joke", data: d))
    }
}
