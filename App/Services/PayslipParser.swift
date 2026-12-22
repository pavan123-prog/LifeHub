import Foundation
import PDFKit
import Vision
import UIKit

/// Pulls figures out of a payslip PDF or photo. Always shown to you to confirm before saving.
enum PayslipParser {
    struct Extracted {
        var gross: Decimal?
        var tax: Decimal?
        var net: Decimal?
        var superAmount: Decimal?
        var hours: Decimal?
        var periodStart: Date?
        var periodEnd: Date?
        var payDate: Date?
        var rawText: String
    }

    static func text(fromPDF data: Data) -> String {
        guard let doc = PDFDocument(data: data) else { return "" }
        var out = ""
        for i in 0..<doc.pageCount { out += (doc.page(at: i)?.string ?? "") + "\n" }
        if out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let page = doc.page(at: 0) {
            // Scanned PDF: render the first page and OCR it.
            let image = page.thumbnail(of: CGSize(width: 1700, height: 2200), for: .mediaBox)
            return (try? ocr(image)) ?? ""
        }
        return out
    }

    static func ocr(_ image: UIImage) throws -> String {
        guard let cg = image.cgImage else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    static func extract(from text: String) -> Extracted {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        func amount(after labels: [String], excluding: [String] = []) -> Decimal? {
            for (i, line) in lines.enumerated() {
                let l = line.lowercased()
                guard labels.contains(where: { l.contains($0) }), !excluding.contains(where: { l.contains($0) }) else { continue }
                if let v = lastMoney(in: line) { return v }
                if i + 1 < lines.count, let v = lastMoney(in: lines[i + 1]) { return v }
            }
            return nil
        }
        var e = Extracted(rawText: text)
        e.gross = amount(after: ["gross pay", "total gross", "gross earnings", "gross"], excluding: ["ytd", "year to date"])
        e.tax = amount(after: ["payg", "tax withheld", "income tax", "tax"], excluding: ["ytd", "year to date", "taxable"])
        e.net = amount(after: ["net pay", "net amount", "take home", "net"], excluding: ["ytd", "year to date"])
        e.superAmount = amount(after: ["superannuation", "super guarantee", "employer super", "super"], excluding: ["ytd", "year to date"])
        e.hours = amount(after: ["total hours", "hours worked", "ordinary hours"])
        let dates = allDates(in: text)
        if dates.count >= 2 { e.periodStart = dates[0]; e.periodEnd = dates[1] }
        if let payLine = lines.first(where: { $0.lowercased().contains("pay date") || $0.lowercased().contains("payment date") }) {
            e.payDate = allDates(in: payLine).first
        }
        return e
    }

    /// The last dollar amount on a line, e.g. "Gross Pay   $1,234.56" → 1234.56.
    static func lastMoney(in line: String) -> Decimal? {
        let pattern = #"-?\$?\s?\d{1,3}(?:,\d{3})*(?:\.\d{2})|-?\$?\s?\d+\.\d{2}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last else { return nil }
        let raw = ns.substring(with: last.range).replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
        return Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func allDates(in text: String) -> [Date] {
        let pattern = #"\b\d{1,2}[/\-.]\d{1,2}[/\-.]\d{2,4}\b|\b\d{1,2} [A-Za-z]{3,9} \d{4}\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        let formats = ["dd/MM/yyyy", "d/M/yyyy", "dd/MM/yy", "dd-MM-yyyy", "dd.MM.yyyy", "d MMMM yyyy", "d MMM yyyy"]
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let s = ns.substring(with: m.range)
            for f in formats { if let d = CSVImporter.date(s, format: f) { return d } }
            return nil
        }
    }
}
