import Foundation

/// Which PAYG withholding scale an employer uses for you (from your TFN declaration).
public enum TaxScale: String, Codable, CaseIterable, Identifiable, Sendable {
    case taxFreeThreshold   // Scale 2
    case noTaxFreeThreshold // Scale 1 (usually your second job)
    case foreignResident    // Scale 3
    case noTFN              // Scale 4
    case noWithholding      // contractor / ABN income (e.g. Uber): nothing withheld

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .taxFreeThreshold: return "Claiming tax-free threshold (Scale 2)"
        case .noTaxFreeThreshold: return "Not claiming tax-free threshold (Scale 1)"
        case .foreignResident: return "Foreign resident (Scale 3)"
        case .noTFN: return "No TFN provided (Scale 4)"
        case .noWithholding: return "No tax withheld (contractor / ABN)"
        }
    }
    public var shortLabel: String {
        switch self {
        case .taxFreeThreshold: return "Scale 2"
        case .noTaxFreeThreshold: return "Scale 1"
        case .foreignResident: return "Scale 3"
        case .noTFN: return "Scale 4"
        case .noWithholding: return "No withholding"
        }
    }
}

public enum PayCycle: String, Codable, CaseIterable, Identifiable, Sendable {
    case weekly, fortnightly
    public var id: String { rawValue }
    public var label: String { self == .weekly ? "Weekly" : "Fortnightly" }
    public var weeks: Int { self == .weekly ? 1 : 2 }
}

/// Estimates tax withheld using the ATO Schedule 1 weekly formulas (y = a·x − b), 2026–27.
/// This is an estimate of withholding, not tax owed. Your return decides what you actually owe.
public enum TaxEstimator {
    public static let financialYear = "2026–27"

    struct Bracket { let below: Decimal?; let a: Decimal; let b: Decimal }
    static func d(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! }

    // Source: ATO, "Coefficients to use in formulas for withholding from weekly payments", published 17 June 2026.
    static let scale1: [Bracket] = [
        .init(below: 188, a: d("0.1500"), b: d("0.1500")),
        .init(below: 371, a: d("0.2084"), b: d("11.0185")),
        .init(below: 515, a: d("0.1790"), b: d("0.1066")),
        .init(below: 932, a: d("0.3227"), b: d("74.1674")),
        .init(below: 2246, a: d("0.3200"), b: d("71.6508")),
        .init(below: 3303, a: d("0.3900"), b: d("228.8816")),
        .init(below: nil, a: d("0.4700"), b: d("493.1893")),
    ]

    static let scale2: [Bracket] = [
        .init(below: 362, a: d("0"), b: d("0")),
        .init(below: 538, a: d("0.1500"), b: d("54.3462")),
        .init(below: 673, a: d("0.2500"), b: d("108.2135")),
        .init(below: 721, a: d("0.1700"), b: d("54.3473")),
        .init(below: 865, a: d("0.1790"), b: d("60.8377")),
        .init(below: 1282, a: d("0.3227"), b: d("185.1935")),
        .init(below: 2596, a: d("0.3200"), b: d("181.7319")),
        .init(below: 3653, a: d("0.3900"), b: d("363.4627")),
        .init(below: nil, a: d("0.4700"), b: d("655.7704")),
    ]

    static let scale3: [Bracket] = [
        .init(below: 2596, a: d("0.3000"), b: d("0.3000")),
        .init(below: 3653, a: d("0.3700"), b: d("181.7308")),
        .init(below: nil, a: d("0.4500"), b: d("474.0385")),
    ]

    /// Tax withheld from one week's gross pay.
    public static func weekly(gross: Decimal, scale: TaxScale) -> Decimal {
        guard gross > 0, scale != .noWithholding else { return 0 }
        if scale == .noTFN {
            return (gross.wholeDollars * Decimal(string: "0.47")!).wholeDollars
        }
        let x = gross.wholeDollars + Decimal(string: "0.99")!
        let table: [Bracket]
        switch scale {
        case .noTaxFreeThreshold: table = scale1
        case .taxFreeThreshold: table = scale2
        case .foreignResident: table = scale3
        case .noTFN, .noWithholding: table = []
        }
        guard let bracket = table.first(where: { $0.below == nil || x < $0.below! }) else { return 0 }
        let y = bracket.a * x - bracket.b
        return max(0, y.roundedTo(0, .plain))
    }

    /// Tax withheld for one pay of the given cycle. Fortnightly = weekly on half, times two (ATO method).
    public static func perPay(gross: Decimal, scale: TaxScale, cycle: PayCycle) -> Decimal {
        switch cycle {
        case .weekly:
            return weekly(gross: gross, scale: scale)
        case .fortnightly:
            return weekly(gross: (gross / 2).wholeDollars, scale: scale) * 2
        }
    }

    /// Super guarantee: 12% of qualifying (ordinary-time) earnings from 1 July 2025.
    public static let superGuaranteeRate: Decimal = 12

    public static func superGuarantee(ordinaryTimeEarnings: Decimal, rate: Decimal = superGuaranteeRate) -> Decimal {
        (ordinaryTimeEarnings * rate / 100).roundedTo(2)
    }
}
