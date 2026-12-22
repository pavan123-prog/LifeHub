import Foundation

/// Parses bank CSV exports (CommBank, NAB, ANZ, Westpac, ING, Up and similar).
enum CSVImporter {
    struct Mapping: Equatable {
        var dateColumn: Int = 0
        var descriptionColumn: Int = 2
        /// Single signed amount column (negative = money out).
        var amountColumn: Int? = 1
        /// Or separate debit / credit columns.
        var debitColumn: Int?
        var creditColumn: Int?
        var dateFormat: String = "dd/MM/yyyy"
        var hasHeader: Bool = false
    }

    struct Row: Identifiable, Hashable {
        var id: Int
        var date: Date
        var description: String
        var amount: Decimal // signed: negative = expense
        var category: MoneyCategory
        var fingerprint: String
        var isDuplicate = false
    }

    struct Result {
        var rows: [Row]
        var skipped: [String] // lines that couldn't be read, with reason
    }

    /// RFC 4180-style parser: commas, quoted fields, doubled quotes, CRLF.
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var field = ""
        var row: [String] = []
        var inQuotes = false
        var chars = Array(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { inQuotes = false }
                } else { field.append(c) }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\n":
                    row.append(field); field = ""
                    if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                    row = []
                default: field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.map { $0.map { $0.trimmingCharacters(in: .whitespaces) } }
    }

    /// Guesses a mapping from the first rows.
    static func guessMapping(_ rows: [[String]]) -> Mapping {
        var m = Mapping()
        guard let first = rows.first else { return m }
        let lower = first.map { $0.lowercased() }
        let keywords = ["date", "description", "amount", "debit", "credit", "narrative", "details"]
        let looksLikeHeader = lower.contains { cell in keywords.contains { cell.contains($0) } }
        m.hasHeader = looksLikeHeader
        if looksLikeHeader {
            if let d = lower.firstIndex(where: { $0.contains("date") }) { m.dateColumn = d }
            if let d = lower.firstIndex(where: { $0.contains("description") || $0.contains("narrative") || $0.contains("details") || $0.contains("payee") }) { m.descriptionColumn = d }
            let debit = lower.firstIndex(where: { $0.contains("debit") })
            let credit = lower.firstIndex(where: { $0.contains("credit") })
            if let debit, let credit {
                m.amountColumn = nil; m.debitColumn = debit; m.creditColumn = credit
            } else if let a = lower.firstIndex(where: { $0.contains("amount") }) {
                m.amountColumn = a
            }
        } else {
            // CommBank style: date, amount, description, balance
            let sample = first
            if sample.count >= 3, amount(sample[1]) != nil { m.dateColumn = 0; m.amountColumn = 1; m.descriptionColumn = 2 }
            else if sample.count >= 3, amount(sample[2]) != nil { m.dateColumn = 0; m.descriptionColumn = 1; m.amountColumn = 2 }
        }
        if let sampleRow = rows.dropFirst(m.hasHeader ? 1 : 0).first, sampleRow.indices.contains(m.dateColumn) {
            let s = sampleRow[m.dateColumn]
            for f in ["dd/MM/yyyy", "d/M/yyyy", "yyyy-MM-dd", "dd-MM-yyyy", "dd MMM yyyy", "d MMM yyyy", "dd/MM/yy"] where date(s, format: f) != nil {
                m.dateFormat = f
                break
            }
        }
        return m
    }

    static func amount(_ s: String) -> Decimal? {
        var t = s.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "+", with: "")
        guard !t.isEmpty else { return nil }
        var negative = false
        if t.hasPrefix("(") && t.hasSuffix(")") { negative = true; t = String(t.dropFirst().dropLast()) }
        if t.hasSuffix("DR") { negative = true; t = String(t.dropLast(2)) }
        if t.hasSuffix("CR") { t = String(t.dropLast(2)) }
        guard let d = Decimal(string: t, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return negative ? -abs(d) : d
    }

    static func date(_ s: String, format: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_AU_POSIX")
        f.timeZone = .current
        f.dateFormat = format
        f.isLenient = false
        return f.date(from: s.trimmingCharacters(in: .whitespaces))
    }

    static func read(_ rows: [[String]], mapping m: Mapping, existingFingerprints: Set<String>) -> Result {
        var out: [Row] = []
        var skipped: [String] = []
        var seen = existingFingerprints
        for (index, r) in rows.enumerated() {
            if m.hasHeader && index == 0 { continue }
            let line = index + 1
            guard r.indices.contains(m.dateColumn), let d = date(r[m.dateColumn], format: m.dateFormat) else {
                skipped.append("Line \(line): date not recognised"); continue
            }
            let desc = r.indices.contains(m.descriptionColumn) ? r[m.descriptionColumn] : ""
            var value: Decimal?
            if let a = m.amountColumn, r.indices.contains(a) {
                value = amount(r[a])
            } else {
                let debit = m.debitColumn.flatMap { r.indices.contains($0) ? amount(r[$0]) : nil }
                let credit = m.creditColumn.flatMap { r.indices.contains($0) ? amount(r[$0]) : nil }
                if let debit, debit != 0 { value = -abs(debit) } else if let credit { value = abs(credit) }
            }
            guard let v = value, v != 0 else { skipped.append("Line \(line): no amount"); continue }
            let fp = fingerprint(date: d, amount: v, description: desc)
            var row = Row(id: index, date: d, description: desc, amount: v,
                          category: categorise(desc, isIncome: v > 0), fingerprint: fp)
            row.isDuplicate = seen.contains(fp)
            seen.insert(fp)
            out.append(row)
        }
        return Result(rows: out, skipped: skipped)
    }

    static func fingerprint(date: Date, amount: Decimal, description: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        f.locale = Locale(identifier: "en_US_POSIX")
        let desc = description.lowercased().filter { $0.isLetter || $0.isNumber }
        return "\(f.string(from: date))|\(amount)|\(desc)"
    }

    /// Keyword rules for Australian merchants. Income from Woolworths is pay, spending at Woolworths is groceries.
    static func categorise(_ description: String, isIncome: Bool) -> MoneyCategory {
        let d = description.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { d.contains($0) } }
        if isIncome {
            if has(["woolworths", "woolies"]) { return .woolworthsPay }
            if has(["pinnacle", "uber", "salary", "payroll", "wages"]) { return .otherWorkPay }
            if has(["refund", "reversal", "cashback"]) { return .refund }
            if has(["transfer", "trf", "osko", "payid"]) { return .transferIn }
            return .additionalIncome
        }
        if has(["rent", "scape", "real estate", "property"]) { return .rent }
        if has(["woolworths", "coles", "aldi", "iga", "foodland", "drakes", "costco"]) { return .groceries }
        if has(["adelaide metro", "metrocard", "uber trip", "didi", "ola", "shell", "bp ", "ampol", "7-eleven", "caltex", "parking"]) { return .transport }
        if has(["university of adelaide", "adelaide uni", "unisa", "coop bookshop", "studiosity"]) { return .university }
        if has(["netflix", "spotify", "disney", "stan", "youtube", "apple.com/bill", "icloud", "chatgpt", "claude", "amazon prime", "binge"]) { return .subscriptions }
        if has(["telstra", "optus", "vodafone", "boost", "amaysim", "belong", "aussie broadband", "tpg", "felix"]) { return .phoneInternet }
        if has(["mcdonald", "kfc", "hungry jack", "subway", "domino", "guzman", "nando", "uber eats", "menulog", "doordash", "cafe", "coffee", "restaurant", "sushi", "pizza"]) { return .eatingOut }
        if has(["loan", "afterpay", "zip pay", "humm", "repayment"]) { return .loanRepayments }
        if has(["steam", "playstation", "xbox", "nintendo", "hoyts", "event cinemas", "palace", "ticketek", "ticketmaster"]) { return .entertainment }
        if has(["chemist", "pharmacy", "priceline", "medicare", "bupa", "allianz", "doctor", "medical", "dental"]) { return .health }
        if has(["kmart", "big w", "target", "jb hi-fi", "amazon", "ebay", "officeworks", "bunnings", "myer", "david jones", "uniqlo"]) { return .shopping }
        return .other
    }
}
