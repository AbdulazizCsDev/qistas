import Foundation

/// An amount of Saudi riyals stored as whole halalas (1 riyal = 100 halalas),
/// so sums never pick up floating-point errors.
public struct Money: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public var halalas: Int

    public init(halalas: Int) {
        self.halalas = halalas
    }

    public init(riyals: Int) {
        self.halalas = riyals * 100
    }

    public static let zero = Money(halalas: 0)

    /// Parses bank-style amounts: "250", "249.85", "0.75", "6,450.30", "172.5-", "-172.5".
    public init?(parsing text: String) {
        var s = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        var negative = false
        if s.hasSuffix("-") { negative = true; s.removeLast() }
        if s.hasPrefix("-") { negative = true; s.removeFirst() }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2,
              !parts[0].isEmpty,
              parts[0].allSatisfy({ $0.isASCII && $0.isNumber }),
              let whole = Int(parts[0]) else { return nil }
        var fraction = 0
        if parts.count == 2 {
            let f = parts[1]
            guard !f.isEmpty, f.count <= 2, f.allSatisfy({ $0.isASCII && $0.isNumber }), let v = Int(f) else { return nil }
            fraction = f.count == 1 ? v * 10 : v
        }
        let total = whole * 100 + fraction
        self.halalas = negative ? -total : total
    }

    /// Parses what a person types: accepts Arabic-Indic digits and the Arabic decimal separator.
    public init?(userInput: String) {
        let normalized = TextNormalizer.normalize(userInput)
            .replacingOccurrences(of: "\u{066B}", with: ".")
            .replacingOccurrences(of: "\u{066C}", with: ",")
            .trimmingCharacters(in: .whitespaces)
        self.init(parsing: normalized)
    }

    public var isNegative: Bool { halalas < 0 }
    public var magnitude: Money { Money(halalas: Swift.abs(halalas)) }

    /// "1,234.5" style text without currency, e.g. 123450 → "1,234.50", 2400 → "24".
    public var formatted: String {
        let sign = halalas < 0 ? "-" : ""
        let absolute = Swift.abs(halalas)
        let whole = Money.grouped(absolute / 100)
        let fraction = absolute % 100
        if fraction == 0 { return sign + whole }
        return sign + whole + "." + (fraction < 10 ? "0" : "") + String(fraction)
    }

    /// Rounded to the nearest whole riyal (half away from zero), for summary screens
    /// where halalas are only noise.
    public var roundedToRiyal: Money {
        let absolute = Swift.abs(halalas)
        let riyals = (absolute + 50) / 100
        return Money(halalas: (halalas < 0 ? -riyals : riyals) * 100)
    }

    /// Whole riyals with thousands grouping, e.g. 123450 → "1,235", -650049 → "-6,500".
    public var wholeFormatted: String { roundedToRiyal.formatted }

    public var description: String { formatted + " SAR" }

    static func grouped(_ value: Int) -> String {
        let digits = Array(String(value))
        var out = ""
        for (index, ch) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return out
    }

    public static func < (lhs: Money, rhs: Money) -> Bool { lhs.halalas < rhs.halalas }
    public static func + (lhs: Money, rhs: Money) -> Money { Money(halalas: lhs.halalas + rhs.halalas) }
    public static func - (lhs: Money, rhs: Money) -> Money { Money(halalas: lhs.halalas - rhs.halalas) }
    public static func += (lhs: inout Money, rhs: Money) { lhs.halalas += rhs.halalas }
    public static func -= (lhs: inout Money, rhs: Money) { lhs.halalas -= rhs.halalas }
    public static func * (lhs: Money, rhs: Int) -> Money { Money(halalas: lhs.halalas * rhs) }

    /// Integer division rounded down.
    public static func / (lhs: Money, rhs: Int) -> Money {
        precondition(rhs != 0, "division by zero")
        return Money(halalas: lhs.halalas / rhs)
    }

    /// Division rounded up, for things like installment amounts.
    public func dividedRoundingUp(by parts: Int) -> Money {
        precondition(parts > 0, "parts must be positive")
        return Money(halalas: (halalas + parts - 1) / parts)
    }
}

extension Sequence where Element == Money {
    public func sum() -> Money { reduce(.zero, +) }
}
