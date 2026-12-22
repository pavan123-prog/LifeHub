import Foundation
import SwiftData
import SwiftUI

// MARK: - Enums stored as raw strings

enum EventCategory: String, Codable, CaseIterable, Identifiable {
    case university, woolworths, otherWork, personal, deadline
    var id: String { rawValue }
    var label: String {
        switch self {
        case .university: return "University"
        case .woolworths: return "Woolworths"
        case .otherWork: return "Other work"
        case .personal: return "Personal"
        case .deadline: return "Deadline"
        }
    }
    var color: Color {
        switch self {
        case .university: return .blue
        case .woolworths: return .green
        case .otherWork: return .orange
        case .personal: return .purple
        case .deadline: return .red
        }
    }
    var symbol: String {
        switch self {
        case .university: return "graduationcap.fill"
        case .woolworths: return "cart.fill"
        case .otherWork: return "briefcase.fill"
        case .personal: return "person.fill"
        case .deadline: return "exclamationmark.circle.fill"
        }
    }
}

enum EventKind: String, Codable, CaseIterable, Identifiable {
    case universityClass, assignment, exam, shift, appointment, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .universityClass: return "Class"
        case .assignment: return "Assignment due"
        case .exam: return "Exam"
        case .shift: return "Work shift"
        case .appointment: return "Appointment"
        case .other: return "Event"
        }
    }
    var defaultCategory: EventCategory {
        switch self {
        case .universityClass: return .university
        case .assignment, .exam: return .deadline
        case .shift: return .woolworths
        case .appointment, .other: return .personal
        }
    }
}

enum Recurrence: String, Codable, CaseIterable, Identifiable {
    case none, daily, weekly, fortnightly, monthly
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Never"
        case .daily: return "Every day"
        case .weekly: return "Every week"
        case .fortnightly: return "Every 2 weeks"
        case .monthly: return "Every month"
        }
    }
}

enum ShiftStatus: String, Codable, CaseIterable, Identifiable {
    case scheduled, worked, cancelled
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum ShiftType: String, Codable, CaseIterable, Identifiable {
    case regular, overtime, training, onCall, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .regular: return "Regular"
        case .overtime: return "Overtime"
        case .training: return "Training"
        case .onCall: return "Called in"
        case .other: return "Other"
        }
    }
}

enum Direction: String, Codable, CaseIterable, Identifiable {
    case income, expense, transfer
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum MoneyCategory: String, Codable, CaseIterable, Identifiable {
    // Income
    case woolworthsPay, otherWorkPay, additionalIncome, refund, transferIn
    // Expenses
    case rent, groceries, transport, university, shopping, eatingOut, subscriptions,
         phoneInternet, loanRepayments, entertainment, health, other

    var id: String { rawValue }

    static var incomeCases: [MoneyCategory] { [.woolworthsPay, .otherWorkPay, .additionalIncome, .refund, .transferIn] }
    static var expenseCases: [MoneyCategory] {
        [.rent, .groceries, .transport, .university, .shopping, .eatingOut, .subscriptions,
         .phoneInternet, .loanRepayments, .entertainment, .health, .other]
    }
    var isIncome: Bool { Self.incomeCases.contains(self) }

    var label: String {
        switch self {
        case .woolworthsPay: return "Woolworths pay"
        case .otherWorkPay: return "Other work pay"
        case .additionalIncome: return "Additional income"
        case .refund: return "Refund"
        case .transferIn: return "Transfer in"
        case .rent: return "Rent"
        case .groceries: return "Groceries"
        case .transport: return "Transport"
        case .university: return "University"
        case .shopping: return "Shopping"
        case .eatingOut: return "Eating out"
        case .subscriptions: return "Subscriptions"
        case .phoneInternet: return "Phone & internet"
        case .loanRepayments: return "Loan repayments"
        case .entertainment: return "Entertainment"
        case .health: return "Health"
        case .other: return "Other"
        }
    }

    var symbol: String {
        switch self {
        case .woolworthsPay: return "cart.fill"
        case .otherWorkPay: return "briefcase.fill"
        case .additionalIncome: return "plus.circle.fill"
        case .refund: return "arrow.uturn.backward.circle.fill"
        case .transferIn: return "arrow.left.arrow.right.circle.fill"
        case .rent: return "house.fill"
        case .groceries: return "basket.fill"
        case .transport: return "bus.fill"
        case .university: return "graduationcap.fill"
        case .shopping: return "bag.fill"
        case .eatingOut: return "fork.knife"
        case .subscriptions: return "repeat.circle.fill"
        case .phoneInternet: return "wifi"
        case .loanRepayments: return "creditcard.fill"
        case .entertainment: return "gamecontroller.fill"
        case .health: return "cross.case.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .rent: return .indigo
        case .groceries: return .green
        case .transport: return .teal
        case .university: return .blue
        case .shopping: return .pink
        case .eatingOut: return .orange
        case .subscriptions: return .purple
        case .phoneInternet: return .cyan
        case .loanRepayments: return .red
        case .entertainment: return .yellow
        case .health: return .mint
        case .other: return .gray
        default: return .green
        }
    }

    /// Essentials count toward the emergency fund target.
    var isEssential: Bool { [.rent, .groceries, .transport, .phoneInternet, .loanRepayments, .health].contains(self) }
}

enum Frequency: String, Codable, CaseIterable, Identifiable {
    case weekly, fortnightly, monthly, quarterly, yearly
    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    func next(after date: Date, calendar: Calendar = .app) -> Date {
        switch self {
        case .weekly: return calendar.date(byAdding: .day, value: 7, to: date)!
        case .fortnightly: return calendar.date(byAdding: .day, value: 14, to: date)!
        case .monthly: return calendar.date(byAdding: .month, value: 1, to: date)!
        case .quarterly: return calendar.date(byAdding: .month, value: 3, to: date)!
        case .yearly: return calendar.date(byAdding: .year, value: 1, to: date)!
        }
    }

    /// Average amount per month for this frequency.
    var perMonthFactor: Decimal {
        switch self {
        case .weekly: return Decimal(52) / 12
        case .fortnightly: return Decimal(26) / 12
        case .monthly: return 1
        case .quarterly: return Decimal(1) / 3
        case .yearly: return Decimal(1) / 12
        }
    }
}

enum AccountType: String, Codable, CaseIterable, Identifiable {
    case everyday, savings, emergency, credit
    var id: String { rawValue }
    var label: String {
        switch self {
        case .everyday: return "Everyday"
        case .savings: return "Savings"
        case .emergency: return "Emergency fund"
        case .credit: return "Credit card"
        }
    }
}

enum BudgetPeriod: String, Codable, CaseIterable, Identifiable {
    case weekly, monthly
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

// MARK: - Models

@Model
final class Employer {
    var id: UUID = UUID()
    var name: String = ""
    var isWoolworths: Bool = false
    var employmentTypeRaw: String = EmploymentType.casual.rawValue
    var classification: String = ""
    var baseRate: Decimal = 0
    var ruleSetData: Data = Data()
    var taxScaleRaw: String = TaxScale.taxFreeThreshold.rawValue
    var payCycleRaw: String = PayCycle.weekly.rawValue
    var payWeekday: Int = 4 // 1 = Sunday ... 7 = Saturday
    var superRate: Decimal = 12
    var defaultDepartment: String = ""
    /// "hourly" = priced by the pay rules; "entered" = you type what you earned (Uber, gig, cash work).
    var payKindRaw: String = "hourly"
    var colorCategoryRaw: String = EventCategory.woolworths.rawValue
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \Shift.employer) var shifts: [Shift]? = []
    @Relationship(deleteRule: .nullify, inverse: \Payslip.employer) var payslips: [Payslip]? = []

    init(name: String, isWoolworths: Bool, type: EmploymentType, classification: String, baseRate: Decimal,
         ruleSet: PayRuleSet, taxScale: TaxScale, payCycle: PayCycle, category: EventCategory) {
        self.name = name
        self.isWoolworths = isWoolworths
        self.employmentTypeRaw = type.rawValue
        self.classification = classification
        self.baseRate = baseRate
        self.ruleSetData = (try? JSONEncoder().encode(ruleSet)) ?? Data()
        self.taxScaleRaw = taxScale.rawValue
        self.payCycleRaw = payCycle.rawValue
        self.colorCategoryRaw = category.rawValue
    }

    var employmentType: EmploymentType {
        get { EmploymentType(rawValue: employmentTypeRaw) ?? .casual }
        set { employmentTypeRaw = newValue.rawValue }
    }
    var taxScale: TaxScale {
        get { TaxScale(rawValue: taxScaleRaw) ?? .taxFreeThreshold }
        set { taxScaleRaw = newValue.rawValue }
    }
    var payCycle: PayCycle {
        get { PayCycle(rawValue: payCycleRaw) ?? .weekly }
        set { payCycleRaw = newValue.rawValue }
    }
    var category: EventCategory {
        get { EventCategory(rawValue: colorCategoryRaw) ?? .otherWork }
        set { colorCategoryRaw = newValue.rawValue }
    }
    var entersEarnings: Bool {
        get { payKindRaw == "entered" }
        set { payKindRaw = newValue ? "entered" : "hourly" }
    }
    var ruleSet: PayRuleSet {
        get { (try? JSONDecoder().decode(PayRuleSet.self, from: ruleSetData)) ?? PayRulePresets.woolworthsEA2024 }
        set { ruleSetData = (try? JSONEncoder().encode(newValue)) ?? ruleSetData }
    }
}

@Model
final class Shift {
    var id: UUID = UUID()
    var employer: Employer?
    var start: Date = Date()
    var end: Date = Date()
    var unpaidBreakMinutes: Int = 0
    var breakStart: Date?
    var department: String = ""
    var shiftTypeRaw: String = ShiftType.regular.rawValue
    var notes: String = ""
    var statusRaw: String = ShiftStatus.scheduled.rawValue
    var actualStart: Date?
    var actualEnd: Date?
    var missedClockIn: Bool = false
    var missedClockOut: Bool = false
    /// Used when the employer's pay is entered by hand (Uber etc.). For a scheduled shift it's what you expect to earn.
    var manualEarnings: Decimal = 0
    var eventID: UUID?
    var createdAt: Date = Date()

    init(employer: Employer?, start: Date, end: Date, unpaidBreakMinutes: Int = 0, department: String = "",
         type: ShiftType = .regular, notes: String = "") {
        self.employer = employer
        self.start = start
        self.end = end
        self.unpaidBreakMinutes = unpaidBreakMinutes
        self.department = department
        self.shiftTypeRaw = type.rawValue
        self.notes = notes
    }

    var status: ShiftStatus {
        get { ShiftStatus(rawValue: statusRaw) ?? .scheduled }
        set { statusRaw = newValue.rawValue }
    }
    var shiftType: ShiftType {
        get { ShiftType(rawValue: shiftTypeRaw) ?? .regular }
        set { shiftTypeRaw = newValue.rawValue }
    }
    /// Times used for pay: actual times once worked and entered, otherwise rostered times.
    var payStart: Date { (status == .worked ? actualStart : nil) ?? start }
    var payEnd: Date { (status == .worked ? actualEnd : nil) ?? end }

    var input: ShiftInput {
        ShiftInput(id: id, start: payStart, end: payEnd, unpaidBreakMinutes: unpaidBreakMinutes, breakStart: breakStart)
    }
    var rosteredMinutes: Int { max(0, Int(end.timeIntervalSince(start) / 60) - unpaidBreakMinutes) }
    var actualMinutes: Int? {
        guard let a = actualStart, let b = actualEnd else { return nil }
        return max(0, Int(b.timeIntervalSince(a) / 60) - unpaidBreakMinutes)
    }
}

@Model
final class CalendarEvent {
    var id: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var location: String = ""
    var start: Date = Date()
    var end: Date = Date()
    var isAllDay: Bool = false
    var categoryRaw: String = EventCategory.personal.rawValue
    var kindRaw: String = EventKind.other.rawValue
    var recurrenceRaw: String = Recurrence.none.rawValue
    var recurrenceEnd: Date?
    var excludedDates: [Date] = []
    var reminderOffsets: [Int] = [15] // minutes before start
    var travelMinutes: Int = 0
    var externalIdentifier: String? // Apple Calendar event identifier
    var importedFromAppleCalendar: Bool = false
    var shiftID: UUID?
    /// Set for classes and assessments created from a course.
    var courseID: UUID?
    var linkedItemID: UUID?
    var createdAt: Date = Date()

    init(title: String, start: Date, end: Date, category: EventCategory, kind: EventKind) {
        self.title = title
        self.start = start
        self.end = end
        self.categoryRaw = category.rawValue
        self.kindRaw = kind.rawValue
    }

    var category: EventCategory {
        get { EventCategory(rawValue: categoryRaw) ?? .personal }
        set { categoryRaw = newValue.rawValue }
    }
    var kind: EventKind {
        get { EventKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }
    var recurrence: Recurrence {
        get { Recurrence(rawValue: recurrenceRaw) ?? .none }
        set { recurrenceRaw = newValue.rawValue }
    }
}

@Model
final class PublicHoliday {
    var id: UUID = UUID()
    var date: Date = Date()
    var name: String = ""
    var fromMinute: Int = 0
    var state: String = "SA"

    init(date: Date, name: String, fromMinute: Int, state: String = "SA") {
        self.date = date
        self.name = name
        self.fromMinute = fromMinute
        self.state = state
    }

    var input: HolidayInput { HolidayInput(date: date, name: name, fromMinute: fromMinute) }
}

@Model
final class Payslip {
    var id: UUID = UUID()
    var employer: Employer?
    var periodStart: Date = Date()
    var periodEnd: Date = Date()
    var payDate: Date = Date()
    var gross: Decimal = 0
    var tax: Decimal = 0
    var net: Decimal = 0
    var superAmount: Decimal = 0
    var hours: Decimal = 0
    @Attribute(.externalStorage) var attachment: Data?
    var attachmentType: String = ""
    var notes: String = ""
    var transactionID: UUID?

    init(employer: Employer?, periodStart: Date, periodEnd: Date, payDate: Date) {
        self.employer = employer
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.payDate = payDate
    }
}

@Model
final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var typeRaw: String = AccountType.everyday.rawValue
    var openingBalance: Decimal = 0
    var openingDate: Date = Date()
    @Relationship(deleteRule: .nullify, inverse: \MoneyTransaction.account) var transactions: [MoneyTransaction]? = []

    init(name: String, type: AccountType, openingBalance: Decimal) {
        self.name = name
        self.typeRaw = type.rawValue
        self.openingBalance = openingBalance
    }

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .everyday }
        set { typeRaw = newValue.rawValue }
    }

    var balance: Decimal {
        (transactions ?? []).reduce(openingBalance) { $0 + $1.signedAmount(for: self) }
    }
}

@Model
final class MoneyTransaction {
    var id: UUID = UUID()
    var date: Date = Date()
    var amount: Decimal = 0 // always positive
    var directionRaw: String = Direction.expense.rawValue
    var categoryRaw: String = MoneyCategory.other.rawValue
    var payee: String = ""
    var notes: String = ""
    var account: Account?
    var transferToAccountID: UUID?
    /// For transfers: true on the receiving side.
    var isTransferIn: Bool = false
    var recurringID: UUID?
    var payslipID: UUID?
    var importFingerprint: String?
    var createdAt: Date = Date()

    init(date: Date, amount: Decimal, direction: Direction, category: MoneyCategory, payee: String, account: Account?) {
        self.date = date
        self.amount = abs(amount)
        self.directionRaw = direction.rawValue
        self.categoryRaw = category.rawValue
        self.payee = payee
        self.account = account
    }

    var direction: Direction {
        get { Direction(rawValue: directionRaw) ?? .expense }
        set { directionRaw = newValue.rawValue }
    }
    var category: MoneyCategory {
        get { MoneyCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    /// Effect on the given account's balance.
    func signedAmount(for account: Account) -> Decimal {
        switch direction {
        case .income: return amount
        case .expense: return -amount
        case .transfer: return isTransferIn ? amount : -amount
        }
    }
}

@Model
final class RecurringItem {
    var id: UUID = UUID()
    var name: String = ""
    var amount: Decimal = 0
    var directionRaw: String = Direction.expense.rawValue
    var categoryRaw: String = MoneyCategory.other.rawValue
    var frequencyRaw: String = Frequency.monthly.rawValue
    var nextDate: Date = Date()
    var isBill: Bool = true
    var autoCreate: Bool = true
    var remindDaysBefore: Int = 2
    var accountID: UUID?
    var active: Bool = true

    init(name: String, amount: Decimal, direction: Direction, category: MoneyCategory, frequency: Frequency, nextDate: Date) {
        self.name = name
        self.amount = amount
        self.directionRaw = direction.rawValue
        self.categoryRaw = category.rawValue
        self.frequencyRaw = frequency.rawValue
        self.nextDate = nextDate
    }

    var direction: Direction {
        get { Direction(rawValue: directionRaw) ?? .expense }
        set { directionRaw = newValue.rawValue }
    }
    var category: MoneyCategory {
        get { MoneyCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
    var frequency: Frequency {
        get { Frequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    /// Due dates from `from` (inclusive) up to `to` (exclusive).
    func occurrences(from: Date, to: Date, calendar: Calendar = .app) -> [Date] {
        guard active else { return [] }
        var dates: [Date] = []
        var d = nextDate
        var guardCount = 0
        while d < to, guardCount < 500 {
            if d >= from { dates.append(d) }
            d = frequency.next(after: d, calendar: calendar)
            guardCount += 1
        }
        return dates
    }
}

@Model
final class Budget {
    var id: UUID = UUID()
    var categoryRaw: String = MoneyCategory.groceries.rawValue
    var periodRaw: String = BudgetPeriod.monthly.rawValue
    var limit: Decimal = 0
    var alertPercent: Int = 80
    var lastAlertKey: String = ""

    init(category: MoneyCategory, period: BudgetPeriod, limit: Decimal) {
        self.categoryRaw = category.rawValue
        self.periodRaw = period.rawValue
        self.limit = limit
    }

    var category: MoneyCategory {
        get { MoneyCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
    var period: BudgetPeriod {
        get { BudgetPeriod(rawValue: periodRaw) ?? .monthly }
        set { periodRaw = newValue.rawValue }
    }
}

@Model
final class SavingsGoal {
    var id: UUID = UUID()
    var name: String = ""
    var target: Decimal = 0
    var saved: Decimal = 0
    var deadline: Date?
    var isEmergencyFund: Bool = false
    var createdAt: Date = Date()

    init(name: String, target: Decimal, saved: Decimal = 0, deadline: Date? = nil, isEmergencyFund: Bool = false) {
        self.name = name
        self.target = target
        self.saved = saved
        self.deadline = deadline
        self.isEmergencyFund = isEmergencyFund
    }

    var progress: Double {
        guard target > 0 else { return 0 }
        return min(1, (saved / target).asDouble)
    }
}

// MARK: - Uni

@Model
final class Course {
    var id: UUID = UUID()
    var code: String = ""
    var name: String = ""
    var startDate: Date = Date()
    var endDate: Date = Date()
    var createdAt: Date = Date()
    @Relationship(deleteRule: .cascade, inverse: \CourseClass.course) var classes: [CourseClass]? = []
    @Relationship(deleteRule: .cascade, inverse: \Assessment.course) var assessments: [Assessment]? = []

    init(code: String, name: String, startDate: Date, endDate: Date) {
        self.code = code
        self.name = name
        self.startDate = startDate
        self.endDate = endDate
    }

    var sortedClasses: [CourseClass] { (classes ?? []).sorted { ($0.weekdayOrder, $0.startMinute) < ($1.weekdayOrder, $1.startMinute) } }
    var sortedAssessments: [Assessment] { (assessments ?? []).sorted { $0.due < $1.due } }
    var totalWeight: Decimal { (assessments ?? []).reduce(0) { $0 + $1.weight } }
}

@Model
final class CourseClass {
    var id: UUID = UUID()
    var course: Course?
    var type: String = "Lecture"
    var weekday: Int = 2 // 1 = Sunday ... 7 = Saturday
    var startMinute: Int = 9 * 60
    var endMinute: Int = 10 * 60
    var location: String = ""

    init(course: Course?, type: String, weekday: Int, startMinute: Int, endMinute: Int, location: String) {
        self.course = course
        self.type = type
        self.weekday = weekday
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.location = location
    }

    /// Monday first, for sorting.
    var weekdayOrder: Int { (weekday + 5) % 7 }
    var timeText: String {
        func t(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }
        return "\(Calendar.app.weekdaySymbols[weekday - 1]) \(t(startMinute))–\(t(endMinute))"
    }
}

@Model
final class Assessment {
    var id: UUID = UUID()
    var course: Course?
    var type: String = "Assignment" // Assignment, Quiz, Exam, Presentation, Report
    var title: String = ""
    var due: Date = Date()
    var durationMinutes: Int = 0 // exams only
    var weight: Decimal = 0
    var done: Bool = false

    init(course: Course?, type: String, title: String, due: Date, durationMinutes: Int, weight: Decimal) {
        self.course = course
        self.type = type
        self.title = title
        self.due = due
        self.durationMinutes = durationMinutes
        self.weight = weight
    }

    var isExam: Bool { type == "Exam" }
}

enum AppSchema {
    static let models: [any PersistentModel.Type] = [
        Employer.self, Shift.self, CalendarEvent.self, PublicHoliday.self, Payslip.self,
        Account.self, MoneyTransaction.self, RecurringItem.self, Budget.self, SavingsGoal.self,
        Course.self, CourseClass.self, Assessment.self,
    ]
}
