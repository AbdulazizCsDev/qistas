import Foundation

/// An amount as it is typed on a number pad, one key at a time. It can only ever hold
/// something that is an amount.
public struct AmountTyping: Equatable, Sendable {
    public private(set) var text = ""

    public init() {}

    public mutating func type(_ digit: Int) {
        guard (0...9).contains(digit) else { return }
        if let point = text.firstIndex(of: ".") {
            guard text.distance(from: point, to: text.endIndex) <= 2 else { return }
        } else {
            guard text.count < 7 else { return }
            if text == "0" { text = "" }
        }
        text += String(digit)
    }

    public mutating func point() {
        guard !text.contains(".") else { return }
        text += text.isEmpty ? "0." : "."
    }

    public mutating func delete() {
        guard !text.isEmpty else { return }
        text.removeLast()
        if text == "0" { text = "" }
    }

    public var amount: Money { Money(parsing: text.hasSuffix(".") ? String(text.dropLast()) : text) ?? .zero }

    /// What was typed with the thousands grouped: "1250.5" → "1,250.5".
    public var shown: String {
        guard !text.isEmpty else { return "0" }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let whole = Money.grouped(Int(parts[0]) ?? 0)
        return parts.count == 2 ? whole + "." + parts[1] : whole
    }
}
