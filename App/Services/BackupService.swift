import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Full JSON backup of every record. Restore replaces what's on the phone.
struct BackupFile: Codable {
    static let currentVersion = 1

    struct EmployerDTO: Codable {
        var id: UUID, name: String, isWoolworths: Bool, employmentType: String, classification: String
        var baseRate: Decimal, ruleSet: PayRuleSet, taxScale: String, payCycle: String, payWeekday: Int
        var superRate: Decimal, defaultDepartment: String, category: String
        var payKind: String?
    }
    struct ShiftDTO: Codable {
        var id: UUID, employerID: UUID?, start: Date, end: Date, unpaidBreakMinutes: Int, breakStart: Date?
        var department: String, shiftType: String, notes: String, status: String
        var actualStart: Date?, actualEnd: Date?, missedClockIn: Bool, missedClockOut: Bool, eventID: UUID?
        var manualEarnings: Decimal?
    }
    struct EventDTO: Codable {
        var id: UUID, title: String, notes: String, location: String, start: Date, end: Date, isAllDay: Bool
        var category: String, kind: String, recurrence: String, recurrenceEnd: Date?, excludedDates: [Date]
        var reminderOffsets: [Int], travelMinutes: Int, externalIdentifier: String?, imported: Bool, shiftID: UUID?
        var courseID: UUID?, linkedItemID: UUID?
    }
    struct ClassDTO: Codable { var id: UUID, type: String, weekday: Int, startMinute: Int, endMinute: Int, location: String }
    struct AssessmentDTO: Codable { var id: UUID, type: String, title: String, due: Date, durationMinutes: Int, weight: Decimal, done: Bool }
    struct CourseDTO: Codable { var id: UUID, code: String, name: String, startDate: Date, endDate: Date, classes: [ClassDTO], assessments: [AssessmentDTO] }
    struct HolidayDTO: Codable { var date: Date, name: String, fromMinute: Int, state: String }
    struct PayslipDTO: Codable {
        var id: UUID, employerID: UUID?, periodStart: Date, periodEnd: Date, payDate: Date
        var gross: Decimal, tax: Decimal, net: Decimal, superAmount: Decimal, hours: Decimal
        var attachment: Data?, attachmentType: String, notes: String, transactionID: UUID?
    }
    struct AccountDTO: Codable { var id: UUID, name: String, type: String, openingBalance: Decimal, openingDate: Date }
    struct TransactionDTO: Codable {
        var id: UUID, date: Date, amount: Decimal, direction: String, category: String, payee: String, notes: String
        var accountID: UUID?, transferToAccountID: UUID?, recurringID: UUID?, payslipID: UUID?, importFingerprint: String?
        var isTransferIn: Bool?
    }
    struct RecurringDTO: Codable {
        var id: UUID, name: String, amount: Decimal, direction: String, category: String, frequency: String
        var nextDate: Date, isBill: Bool, autoCreate: Bool, remindDaysBefore: Int, accountID: UUID?, active: Bool
    }
    struct BudgetDTO: Codable { var id: UUID, category: String, period: String, limit: Decimal, alertPercent: Int }
    struct GoalDTO: Codable { var id: UUID, name: String, target: Decimal, saved: Decimal, deadline: Date?, isEmergencyFund: Bool }

    var version: Int
    var createdAt: Date
    var employers: [EmployerDTO]
    var shifts: [ShiftDTO]
    var events: [EventDTO]
    var holidays: [HolidayDTO]
    var payslips: [PayslipDTO]
    var accounts: [AccountDTO]
    var transactions: [TransactionDTO]
    var recurring: [RecurringDTO]
    var budgets: [BudgetDTO]
    var goals: [GoalDTO]
    var courses: [CourseDTO]?
}

@MainActor
enum BackupService {
    static func makeBackup(_ c: ModelContext) -> BackupFile {
        BackupFile(
            version: BackupFile.currentVersion, createdAt: .now,
            employers: c.all(Employer.self).map {
                .init(id: $0.id, name: $0.name, isWoolworths: $0.isWoolworths, employmentType: $0.employmentTypeRaw,
                      classification: $0.classification, baseRate: $0.baseRate, ruleSet: $0.ruleSet,
                      taxScale: $0.taxScaleRaw, payCycle: $0.payCycleRaw, payWeekday: $0.payWeekday,
                      superRate: $0.superRate, defaultDepartment: $0.defaultDepartment, category: $0.colorCategoryRaw,
                      payKind: $0.payKindRaw)
            },
            shifts: c.all(Shift.self).map {
                .init(id: $0.id, employerID: $0.employer?.id, start: $0.start, end: $0.end,
                      unpaidBreakMinutes: $0.unpaidBreakMinutes, breakStart: $0.breakStart, department: $0.department,
                      shiftType: $0.shiftTypeRaw, notes: $0.notes, status: $0.statusRaw, actualStart: $0.actualStart,
                      actualEnd: $0.actualEnd, missedClockIn: $0.missedClockIn, missedClockOut: $0.missedClockOut,
                      eventID: $0.eventID, manualEarnings: $0.manualEarnings)
            },
            events: c.all(CalendarEvent.self).map {
                .init(id: $0.id, title: $0.title, notes: $0.notes, location: $0.location, start: $0.start, end: $0.end,
                      isAllDay: $0.isAllDay, category: $0.categoryRaw, kind: $0.kindRaw, recurrence: $0.recurrenceRaw,
                      recurrenceEnd: $0.recurrenceEnd, excludedDates: $0.excludedDates, reminderOffsets: $0.reminderOffsets,
                      travelMinutes: $0.travelMinutes, externalIdentifier: $0.externalIdentifier,
                      imported: $0.importedFromAppleCalendar, shiftID: $0.shiftID, courseID: $0.courseID, linkedItemID: $0.linkedItemID)
            },
            holidays: c.all(PublicHoliday.self).map { .init(date: $0.date, name: $0.name, fromMinute: $0.fromMinute, state: $0.state) },
            payslips: c.all(Payslip.self).map {
                .init(id: $0.id, employerID: $0.employer?.id, periodStart: $0.periodStart, periodEnd: $0.periodEnd,
                      payDate: $0.payDate, gross: $0.gross, tax: $0.tax, net: $0.net, superAmount: $0.superAmount,
                      hours: $0.hours, attachment: $0.attachment, attachmentType: $0.attachmentType, notes: $0.notes,
                      transactionID: $0.transactionID)
            },
            accounts: c.all(Account.self).map {
                .init(id: $0.id, name: $0.name, type: $0.typeRaw, openingBalance: $0.openingBalance, openingDate: $0.openingDate)
            },
            transactions: c.all(MoneyTransaction.self).map {
                .init(id: $0.id, date: $0.date, amount: $0.amount, direction: $0.directionRaw, category: $0.categoryRaw,
                      payee: $0.payee, notes: $0.notes, accountID: $0.account?.id, transferToAccountID: $0.transferToAccountID,
                      recurringID: $0.recurringID, payslipID: $0.payslipID, importFingerprint: $0.importFingerprint,
                      isTransferIn: $0.isTransferIn)
            },
            recurring: c.all(RecurringItem.self).map {
                .init(id: $0.id, name: $0.name, amount: $0.amount, direction: $0.directionRaw, category: $0.categoryRaw,
                      frequency: $0.frequencyRaw, nextDate: $0.nextDate, isBill: $0.isBill, autoCreate: $0.autoCreate,
                      remindDaysBefore: $0.remindDaysBefore, accountID: $0.accountID, active: $0.active)
            },
            budgets: c.all(Budget.self).map {
                .init(id: $0.id, category: $0.categoryRaw, period: $0.periodRaw, limit: $0.limit, alertPercent: $0.alertPercent)
            },
            goals: c.all(SavingsGoal.self).map {
                .init(id: $0.id, name: $0.name, target: $0.target, saved: $0.saved, deadline: $0.deadline, isEmergencyFund: $0.isEmergencyFund)
            },
            courses: c.all(Course.self).map { course in
                .init(id: course.id, code: course.code, name: course.name, startDate: course.startDate, endDate: course.endDate,
                      classes: (course.classes ?? []).map { .init(id: $0.id, type: $0.type, weekday: $0.weekday, startMinute: $0.startMinute, endMinute: $0.endMinute, location: $0.location) },
                      assessments: (course.assessments ?? []).map { .init(id: $0.id, type: $0.type, title: $0.title, due: $0.due, durationMinutes: $0.durationMinutes, weight: $0.weight, done: $0.done) })
            }
        )
    }

    static func encode(_ backup: BackupFile) throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(backup)
    }

    static func decode(_ data: Data) throws -> BackupFile {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let file = try d.decode(BackupFile.self, from: data)
        guard file.version <= BackupFile.currentVersion else {
            throw NSError(domain: "LifeHub", code: 1, userInfo: [NSLocalizedDescriptionKey: "This backup was made by a newer version of LifeHub."])
        }
        return file
    }

    /// Wipes the store and loads the backup. Validates the whole file before deleting anything.
    static func restore(_ b: BackupFile, into c: ModelContext) throws {
        try c.delete(model: MoneyTransaction.self)
        try c.delete(model: Payslip.self)
        try c.delete(model: Shift.self)
        try c.delete(model: Employer.self)
        try c.delete(model: CalendarEvent.self)
        try c.delete(model: PublicHoliday.self)
        try c.delete(model: Account.self)
        try c.delete(model: RecurringItem.self)
        try c.delete(model: Budget.self)
        try c.delete(model: SavingsGoal.self)
        try c.delete(model: Assessment.self)
        try c.delete(model: CourseClass.self)
        try c.delete(model: Course.self)

        var employers: [UUID: Employer] = [:]
        for d in b.employers {
            let e = Employer(name: d.name, isWoolworths: d.isWoolworths, type: EmploymentType(rawValue: d.employmentType) ?? .casual,
                             classification: d.classification, baseRate: d.baseRate, ruleSet: d.ruleSet,
                             taxScale: TaxScale(rawValue: d.taxScale) ?? .taxFreeThreshold,
                             payCycle: PayCycle(rawValue: d.payCycle) ?? .weekly,
                             category: EventCategory(rawValue: d.category) ?? .otherWork)
            e.id = d.id
            e.payWeekday = d.payWeekday
            e.superRate = d.superRate
            e.defaultDepartment = d.defaultDepartment
            e.payKindRaw = d.payKind ?? "hourly"
            c.insert(e)
            employers[d.id] = e
        }
        for d in b.shifts {
            let s = Shift(employer: d.employerID.flatMap { employers[$0] }, start: d.start, end: d.end,
                          unpaidBreakMinutes: d.unpaidBreakMinutes, department: d.department,
                          type: ShiftType(rawValue: d.shiftType) ?? .regular, notes: d.notes)
            s.id = d.id
            s.breakStart = d.breakStart
            s.statusRaw = d.status
            s.actualStart = d.actualStart
            s.actualEnd = d.actualEnd
            s.missedClockIn = d.missedClockIn
            s.missedClockOut = d.missedClockOut
            s.eventID = d.eventID
            s.manualEarnings = d.manualEarnings ?? 0
            c.insert(s)
        }
        for d in b.events {
            let e = CalendarEvent(title: d.title, start: d.start, end: d.end,
                                  category: EventCategory(rawValue: d.category) ?? .personal,
                                  kind: EventKind(rawValue: d.kind) ?? .other)
            e.id = d.id
            e.notes = d.notes
            e.location = d.location
            e.isAllDay = d.isAllDay
            e.recurrenceRaw = d.recurrence
            e.recurrenceEnd = d.recurrenceEnd
            e.excludedDates = d.excludedDates
            e.reminderOffsets = d.reminderOffsets
            e.travelMinutes = d.travelMinutes
            e.externalIdentifier = d.externalIdentifier
            e.importedFromAppleCalendar = d.imported
            e.shiftID = d.shiftID
            e.courseID = d.courseID
            e.linkedItemID = d.linkedItemID
            c.insert(e)
        }
        for d in b.holidays { c.insert(PublicHoliday(date: d.date, name: d.name, fromMinute: d.fromMinute, state: d.state)) }
        for d in b.payslips {
            let p = Payslip(employer: d.employerID.flatMap { employers[$0] }, periodStart: d.periodStart,
                            periodEnd: d.periodEnd, payDate: d.payDate)
            p.id = d.id
            p.gross = d.gross; p.tax = d.tax; p.net = d.net; p.superAmount = d.superAmount; p.hours = d.hours
            p.attachment = d.attachment; p.attachmentType = d.attachmentType; p.notes = d.notes
            p.transactionID = d.transactionID
            c.insert(p)
        }
        var accounts: [UUID: Account] = [:]
        for d in b.accounts {
            let a = Account(name: d.name, type: AccountType(rawValue: d.type) ?? .everyday, openingBalance: d.openingBalance)
            a.id = d.id
            a.openingDate = d.openingDate
            c.insert(a)
            accounts[d.id] = a
        }
        for d in b.transactions {
            let t = MoneyTransaction(date: d.date, amount: d.amount, direction: Direction(rawValue: d.direction) ?? .expense,
                                     category: MoneyCategory(rawValue: d.category) ?? .other, payee: d.payee,
                                     account: d.accountID.flatMap { accounts[$0] })
            t.id = d.id
            t.notes = d.notes
            t.transferToAccountID = d.transferToAccountID
            t.recurringID = d.recurringID
            t.payslipID = d.payslipID
            t.importFingerprint = d.importFingerprint
            t.isTransferIn = d.isTransferIn ?? false
            c.insert(t)
        }
        for d in b.recurring {
            let r = RecurringItem(name: d.name, amount: d.amount, direction: Direction(rawValue: d.direction) ?? .expense,
                                  category: MoneyCategory(rawValue: d.category) ?? .other,
                                  frequency: Frequency(rawValue: d.frequency) ?? .monthly, nextDate: d.nextDate)
            r.id = d.id
            r.isBill = d.isBill; r.autoCreate = d.autoCreate; r.remindDaysBefore = d.remindDaysBefore
            r.accountID = d.accountID; r.active = d.active
            c.insert(r)
        }
        for d in b.budgets {
            let bu = Budget(category: MoneyCategory(rawValue: d.category) ?? .other,
                            period: BudgetPeriod(rawValue: d.period) ?? .monthly, limit: d.limit)
            bu.id = d.id
            bu.alertPercent = d.alertPercent
            c.insert(bu)
        }
        for d in b.courses ?? [] {
            let course = Course(code: d.code, name: d.name, startDate: d.startDate, endDate: d.endDate)
            course.id = d.id
            c.insert(course)
            for k in d.classes {
                let cls = CourseClass(course: course, type: k.type, weekday: k.weekday, startMinute: k.startMinute, endMinute: k.endMinute, location: k.location)
                cls.id = k.id
                c.insert(cls)
            }
            for a in d.assessments {
                let item = Assessment(course: course, type: a.type, title: a.title, due: a.due, durationMinutes: a.durationMinutes, weight: a.weight)
                item.id = a.id
                item.done = a.done
                c.insert(item)
            }
        }
        for d in b.goals {
            let g = SavingsGoal(name: d.name, target: d.target, saved: d.saved, deadline: d.deadline, isEmergencyFund: d.isEmergencyFund)
            g.id = d.id
            c.insert(g)
        }
        try c.save()
        AppCoordinator.afterChange(c)
    }
}

/// Lets SwiftUI's fileExporter write a backup.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
