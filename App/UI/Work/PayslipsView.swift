import SwiftUI
import SwiftData
import PhotosUI
import UIKit
import UniformTypeIdentifiers

struct PayslipsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Payslip.payDate, order: .reverse) private var payslips: [Payslip]
    @Query private var shifts: [Shift]
    @Query private var holidays: [PublicHoliday]
    @State private var editing: Payslip?
    @State private var adding = false

    var body: some View {
        List {
            if payslips.isEmpty {
                EmptyStateView(symbol: "doc.text", title: "No payslips yet",
                               message: "Add a payslip to check it against your shifts. You can pull the numbers from a PDF or a photo.",
                               actionTitle: "Add payslip") { adding = true }
            }
            ForEach(payslips) { p in
                Button { editing = p } label: { PayslipRow(payslip: p, comparison: compare(p)) }.buttonStyle(.plain)
            }
            .onDelete { idx in
                for i in idx { context.delete(payslips[i]) }
                AppCoordinator.afterChange(context)
            }
        }
        .navigationTitle("Payslips")
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add payslip") }
        .sheet(isPresented: $adding) { PayslipFormView(payslip: nil) }
        .sheet(item: $editing) { PayslipFormView(payslip: $0) }
    }

    private func compare(_ p: Payslip) -> PayslipComparison? {
        guard let e = p.employer else { return nil }
        let end = Calendar.app.date(byAdding: .day, value: 1, to: Calendar.app.startOfDay(for: p.periodEnd))!
        let est = PayService.estimate(employer: e, shifts: shifts, from: Calendar.app.startOfDay(for: p.periodStart), to: end, holidays: holidays.map(\.input))
        return PayslipComparison(estimatedGross: est.gross, estimatedTax: est.tax, estimatedMinutes: est.minutes,
                                 actualGross: p.gross, actualHours: p.hours)
    }
}

struct PayslipComparison {
    var estimatedGross: Decimal
    var estimatedTax: Decimal
    var estimatedMinutes: Int
    var actualGross: Decimal
    var actualHours: Decimal
    var grossDifference: Decimal { actualGross - estimatedGross }
    var hoursDifference: Decimal { actualHours - Decimal(minutes: estimatedMinutes) }
    /// Differences under $1 are treated as rounding.
    var hasDiscrepancy: Bool { abs(grossDifference) >= 1 }
}

struct PayslipRow: View {
    var payslip: Payslip
    var comparison: PayslipComparison?
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(payslip.employer?.name ?? "Payslip").font(.subheadline.weight(.semibold))
                Text("\(payslip.periodStart.formatted(.dateTime.day().month(.abbreviated))) – \(payslip.periodEnd.formatted(.dateTime.day().month(.abbreviated))) · paid \(payslip.payDate.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.caption).foregroundStyle(.secondary)
                if let c = comparison {
                    if c.hasDiscrepancy {
                        Label("\(c.grossDifference > 0 ? "+" : "")\(c.grossDifference.aud) vs estimate", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(c.grossDifference < 0 ? .red : .orange)
                    } else {
                        Label("Matches estimate", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(payslip.net.aud).font(.subheadline.weight(.semibold).monospacedDigit())
                Text("gross \(payslip.gross.aud)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct PayslipFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Employer.createdAt) private var employers: [Employer]
    @Query private var shifts: [Shift]
    @Query private var holidays: [PublicHoliday]
    @Query private var accounts: [Account]

    let payslip: Payslip?

    @State private var employerID: UUID?
    @State private var periodStart = Calendar.app.startOfWeek(for: .now.addingTimeInterval(-7 * 86400))
    @State private var periodEnd = Calendar.app.date(byAdding: .day, value: 6, to: Calendar.app.startOfWeek(for: .now.addingTimeInterval(-7 * 86400)))!
    @State private var payDate = Date()
    @State private var gross: Decimal = 0
    @State private var tax: Decimal = 0
    @State private var net: Decimal = 0
    @State private var superAmount: Decimal = 0
    @State private var hours: Decimal = 0
    @State private var notes = ""
    @State private var attachment: Data?
    @State private var attachmentType = ""
    @State private var addIncome = true
    @State private var showPDFPicker = false
    @State private var photo: PhotosPickerItem?
    @State private var scanMessage: String?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { showPDFPicker = true } label: { Label("Read from PDF", systemImage: "doc.viewfinder") }
                    PhotosPicker(selection: $photo, matching: .images) { Label("Read from photo", systemImage: "camera.viewfinder") }
                    if let scanMessage { Text(scanMessage).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    Text("LifeHub fills in what it can find. Check every number before saving.")
                }

                Section("Pay period") {
                    Picker("Employer", selection: $employerID) {
                        ForEach(employers) { Text($0.name).tag(Optional($0.id)) }
                    }
                    DatePicker("From", selection: $periodStart, displayedComponents: .date)
                    DatePicker("To", selection: $periodEnd, in: periodStart..., displayedComponents: .date)
                    DatePicker("Paid on", selection: $payDate, displayedComponents: .date)
                }

                Section("Amounts") {
                    MoneyField(title: "Gross", value: $gross)
                    MoneyField(title: "Tax withheld", value: $tax)
                    MoneyField(title: "Net (to bank)", value: $net)
                    MoneyField(title: "Super", value: $superAmount)
                    HStack {
                        Text("Hours paid")
                        Spacer()
                        TextField("0", value: $hours, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 100)
                    }
                    if gross > 0, net == 0 || abs(gross - tax - net) > 50 {
                        Button("Set net to gross − tax (\((gross - tax).aud))") { net = gross - tax }.font(.footnote)
                    }
                }

                if let c = comparison {
                    Section("Compared with your shifts") {
                        compareRow("Gross", estimate: c.estimatedGross, actual: gross)
                        compareRow("Tax", estimate: c.estimatedTax, actual: tax)
                        HStack {
                            Text("Hours")
                            Spacer()
                            Text("est. \(HoursFormat.decimal(Decimal(minutes: c.estimatedMinutes).roundedTo(2))) · payslip \(HoursFormat.decimal(hours))")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if c.hasDiscrepancy {
                            Text(c.grossDifference < 0
                                 ? "You were paid \(abs(c.grossDifference).aud) less than estimated. Check for missed clock-ins, a wrong rate or a public holiday not paid at penalty rates."
                                 : "You were paid \(c.grossDifference.aud) more than estimated. It may include back pay, allowances or a shift not in LifeHub.")
                                .font(.footnote).foregroundStyle(c.grossDifference < 0 ? .red : .orange)
                        }
                    }
                }

                if payslip == nil {
                    Section {
                        Toggle("Add net pay to Money as income", isOn: $addIncome)
                    }
                }
                Section("Notes") { TextField("Notes", text: $notes, axis: .vertical) }
            }
            .navigationTitle(payslip == nil ? "Add payslip" : "Payslip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(gross <= 0 || employerID == nil) }
            }
            .fileImporter(isPresented: $showPDFPicker, allowedContentTypes: [.pdf]) { result in
                if case .success(let url) = result { readPDF(url) }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        attachment = image.jpegData(compressionQuality: 0.7)
                        attachmentType = "jpg"
                        let text = (try? PayslipParser.ocr(image)) ?? ""
                        apply(PayslipParser.extract(from: text))
                    }
                }
            }
            .onAppear(perform: load)
        }
    }

    private var comparison: PayslipComparison? {
        guard let e = employers.first(where: { $0.id == employerID }) else { return nil }
        let cal = Calendar.app
        let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: periodEnd))!
        let est = PayService.estimate(employer: e, shifts: shifts, from: cal.startOfDay(for: periodStart), to: end, holidays: holidays.map(\.input))
        return PayslipComparison(estimatedGross: est.gross, estimatedTax: est.tax, estimatedMinutes: est.minutes,
                                 actualGross: gross, actualHours: hours)
    }

    private func compareRow(_ title: String, estimate: Decimal, actual: Decimal) -> some View {
        let diff = actual - estimate
        return HStack {
            Text(title)
            Spacer()
            VStack(alignment: .trailing) {
                Text("est. \(estimate.aud) · payslip \(actual.aud)").font(.subheadline.monospacedDigit())
                if abs(diff) >= 1 {
                    Text("\(diff > 0 ? "+" : "")\(diff.aud)").font(.caption.weight(.semibold)).foregroundStyle(diff < 0 ? .red : .orange)
                }
            }
        }
    }

    private func readPDF(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { scanMessage = "Couldn't open that file."; return }
        attachment = data
        attachmentType = "pdf"
        apply(PayslipParser.extract(from: PayslipParser.text(fromPDF: data)))
    }

    private func apply(_ e: PayslipParser.Extracted) {
        var found: [String] = []
        if let v = e.gross { gross = v; found.append("gross") }
        if let v = e.tax { tax = v; found.append("tax") }
        if let v = e.net { net = v; found.append("net") }
        if let v = e.superAmount { superAmount = v; found.append("super") }
        if let v = e.hours { hours = v; found.append("hours") }
        if let s = e.periodStart, let f = e.periodEnd, s <= f { periodStart = s; periodEnd = f; found.append("period") }
        if let d = e.payDate { payDate = d }
        scanMessage = found.isEmpty ? "No figures found. Enter them by hand." : "Found: " + found.joined(separator: ", ") + "."
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let p = payslip {
            employerID = p.employer?.id; periodStart = p.periodStart; periodEnd = p.periodEnd; payDate = p.payDate
            gross = p.gross; tax = p.tax; net = p.net; superAmount = p.superAmount; hours = p.hours; notes = p.notes
            attachment = p.attachment; attachmentType = p.attachmentType
        } else {
            employerID = (employers.first { $0.isWoolworths } ?? employers.first)?.id
        }
    }

    private func save() {
        let employer = employers.first { $0.id == employerID }
        let p = payslip ?? Payslip(employer: employer, periodStart: periodStart, periodEnd: periodEnd, payDate: payDate)
        p.employer = employer
        p.periodStart = periodStart; p.periodEnd = periodEnd; p.payDate = payDate
        p.gross = gross; p.tax = tax; p.net = net == 0 ? gross - tax : net; p.superAmount = superAmount; p.hours = hours
        p.notes = notes; p.attachment = attachment; p.attachmentType = attachmentType
        if payslip == nil {
            context.insert(p)
            if addIncome {
                let account = accounts.first { $0.type == .everyday } ?? accounts.first
                let t = MoneyTransaction(date: payDate, amount: p.net, direction: .income,
                                         category: employer?.isWoolworths == true ? .woolworthsPay : .otherWorkPay,
                                         payee: employer?.name ?? "Pay", account: account)
                t.payslipID = p.id
                context.insert(t)
                p.transactionID = t.id
            }
        } else if let tid = p.transactionID, let t = context.all(MoneyTransaction.self).first(where: { $0.id == tid }) {
            t.amount = p.net
            t.date = payDate
        }
        // Mark the period's past shifts as worked.
        if let employer {
            let end = Calendar.app.date(byAdding: .day, value: 1, to: Calendar.app.startOfDay(for: periodEnd))!
            for s in shifts where s.employer?.id == employer.id && s.status == .scheduled && s.start >= Calendar.app.startOfDay(for: periodStart) && s.start < end && s.end < .now {
                s.status = .worked
            }
        }
        AppCoordinator.afterChange(context)
        dismiss()
    }
}
