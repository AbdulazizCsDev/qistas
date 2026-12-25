import Foundation

/// What kind of message an answer is allowed to speak for.
///
/// The same person can receive money from you and send you some, and the two mean
/// different things, so an answer never crosses from one direction to the other.
public enum RuleScope: String, Codable, Sendable {
    case any = ""     // rules saved before scopes existed
    case purchase     // a shop
    case incoming     // money from this person
    case outgoing     // money to this person
    case text         // a message the parser could not read, recognised by its wording
}

/// Who (or what) a message is about, in a form two messages can be compared by.
public struct LearningKey: Hashable, Sendable {
    public var scope: RuleScope
    public var name: String

    /// nil when there is nothing to learn from: no name, or a kind that never asks.
    public init?(kind: TransactionKind, counterparty: String?, rawText: String = "") {
        switch kind {
        case .purchase, .onlinePurchase, .manual: scope = .purchase
        case .incomingTransfer: scope = .incoming
        case .outgoingTransfer: scope = .outgoing
        case .unknown: scope = .text
        case .salary, .ownAccountsTransfer, .fee, .declined: return nil
        }
        name = scope == .text ? MessageText.wordingKey(of: rawText) : Self.normalize(counterparty ?? "")
        if name.isEmpty { return nil }
    }

    init(scope: RuleScope, name: String) {
        self.scope = scope
        self.name = name
    }

    /// One answer is enough for a shop. A person can send money for a different reason
    /// every time, so their answers only repeat when asked to.
    public var isPerson: Bool { scope == .incoming || scope == .outgoing }

    /// The bank cuts shop names at 9 or 10 characters, so from this length on, one name
    /// being the start of the other is taken as the same shop. Shorter names must be equal:
    /// "MAX" must never catch "MAXIM CAFE".
    static let shortestCutName = 9

    /// Whether a saved name speaks for this one.
    func matches(savedName: String) -> Bool {
        if savedName == name { return true }
        guard scope == .purchase, min(savedName.count, name.count) >= Self.shortestCutName else { return false }
        return savedName.hasPrefix(name) || name.hasPrefix(savedName)
    }

    /// Upper case, one spelling for Arabic letters people mix up, no punctuation, and no
    /// branch number at the end ("PANDA 1021" and "PANDA 88" are one shop).
    public static func normalize(_ raw: String) -> String {
        var cleaned = ""
        for scalar in TextNormalizer.normalize(raw).uppercased().unicodeScalars {
            switch scalar {
            case "أ", "إ", "آ", "ٱ": cleaned.append("ا")
            case "ة": cleaned.append("ه")
            case "ى": cleaned.append("ي")
            case "\u{0640}", "\u{064B}"..."\u{0652}": continue // tatweel and vowel marks
            default:
                cleaned.unicodeScalars.append(CharacterSet.alphanumerics.contains(scalar) ? scalar : " ")
            }
        }
        var words = cleaned.split(separator: " ")
        while words.count > 1, let last = words.last, last.allSatisfy({ $0.isASCII && $0.isNumber }) {
            words.removeLast()
        }
        return words.joined(separator: " ")
    }
}
