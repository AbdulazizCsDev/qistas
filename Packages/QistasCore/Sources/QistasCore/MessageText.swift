import Foundation

/// Reads what it can from any bank or wallet message, whatever its layout, so a message
/// the main parser does not know still reaches the inbox with its amount filled in.
public enum MessageText {
    /// Sign-in and payment codes. They often name a shop and an amount, so without this
    /// they would be recorded as spending, and codes should never be stored anyway.
    public static func isSecurityCode(_ raw: String) -> Bool {
        let text = TextNormalizer.normalize(raw).lowercased()
        let signs = [
            "otp", "رمز التحقق", "رمز تحقق", "رمز التأكيد", "رمز التاكيد", "رمز الدخول", "رمز التفعيل",
            "رمز مؤقت", "الرمز المؤقت", "الرمز السري", "الرقم السري", "كلمة المرور", "كلمة مرور",
            "verification code", "one-time", "one time pass", "passcode", "security code",
        ]
        if signs.contains(where: { text.contains($0) }) { return true }
        // Any other wording that puts a short number next to "رمز", "كود" or "code".
        // A reference number for a finished payment is not one.
        let withoutReferences = text
            .replacingOccurrences(of: #"(?:رمز|كود)\s+(?:العملية|العمليه|المعاملة|التاجر|المرجع)|(?:الرمز|الكود)\s+المرجعي|(?:reference|transaction|merchant)\s+code"#,
                                  with: " ", options: .regularExpression)
        let word = #"(?:رمز|كود|\bcode\b)"#
        return RX.firstMatch(word + #"[^0-9\n]{0,25}\n?\s*(?<![0-9])[0-9]{4,8}(?![0-9.,/:])"#, in: withoutReferences) != nil
            || RX.firstMatch(#"(?<![0-9])[0-9]{4,8} [^0-9\n]{0,15}"# + word, in: withoutReferences) != nil
    }

    /// The first amount that is not a balance.
    public static func amount(in raw: String) -> Money? {
        let lines = TextNormalizer.normalize(raw).components(separatedBy: "\n")
        for line in lines {
            // Drop "رصيدك 500 ريال" but keep an amount written earlier on the same line.
            var part = line
            for word in ["رصيد", "الرصيد", "المتبقي", "Balance", "balance"] {
                if let range = part.range(of: word) { part = String(part[..<range.lowerBound]) }
            }
            if RajhiSMSParser.isFeeLine(part.trimmingCharacters(in: .whitespaces)) { continue }
            if let money = RajhiSMSParser.amount(in: part) { return money.magnitude }
            let number = #"([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#
            if let m = RX.firstMatch(number + #"\s*(?:ريال|﷼|\x{20C1})"#, in: part)
                ?? RX.firstMatch(#"(?:ريال|﷼|\x{20C1}|(?:ال)?مبلغ\s*[:：]?)\s*"# + number, in: part) {
                if let money = Money(parsing: m[1]) { return money }
            }
        }
        return nil
    }

    /// Whether the wording says money came in or went out. nil when it does not say.
    public static func direction(of raw: String) -> MoneyDirection? {
        let text = TextNormalizer.normalize(raw)
        let inWords = ["وارد", "ايداع", "إيداع", "استلمت", "وصلك", "استرداد", "مسترد", "استرجاع", "received", "refund"]
        let outWords = ["شراء", "صادر", "خصم", "دفع", "سداد", "سحب", "حولت", "حوّلت", "purchase", "paid", "sent"]
        let lower = text.lowercased()
        if inWords.contains(where: { lower.contains($0) }) { return .inflow }
        if outWords.contains(where: { lower.contains($0) }) { return .outflow }
        return nil
    }

    public static func looksLikeMoney(_ raw: String) -> Bool {
        if amount(in: raw) != nil { return true }
        let text = TextNormalizer.normalize(raw)
        return ["SAR", "SR", "مبلغ", "ريال"].contains { text.contains($0) }
            && text.contains { $0.isASCII && $0.isNumber }
    }

    /// A short stand-in for the wording, so remembering it does not keep a copy of the message.
    static func wordingKey(of raw: String) -> String {
        let text = wording(of: raw)
        guard !text.isEmpty else { return "" }
        // FNV-1a: unlike Swift's Hasher, it gives the same result on every launch.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        return "#" + String(hash, radix: 16)
    }

    /// The message with its numbers blanked out. Two messages from the same shop usually
    /// differ only in amount, date and balance, so the same wording means the same shop.
    static func wording(of raw: String) -> String {
        let text = TextNormalizer.normalize(raw).uppercased()
        let pattern = #"[*xX]*[0-9][0-9,.:/\-*]*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        let ns = text as NSString
        let blanked = regex.stringByReplacingMatches(
            in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "#"
        )
        return blanked.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The same text for the same message, however it was copied.
    public static func fingerprint(_ raw: String) -> String {
        TextNormalizer.normalize(raw).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// A message that carries its own date and time can only be one event, so seeing it
    /// twice means it was entered twice. Without them, two equal messages may be two events.
    public static func hasTimestamp(_ raw: String) -> Bool {
        let text = TextNormalizer.normalize(raw)
        let day = #"(?<![0-9])[0-9]{1,4}[/-][0-9]{1,2}[/-][0-9]{1,4}(?![0-9])"#
        let time = #"(?<![0-9])[0-9]{1,2}:[0-9]{2}"#
        return RX.firstMatch(day, in: text) != nil && RX.firstMatch(time, in: text) != nil
    }
}

/// Cuts one long paste into separate messages.
public enum MessageSplitter {
    /// How bank messages open. Labels inside a message (عبر، من، لـ) never match.
    static let opening = #"^(?:شراء|حوالة|حواله|خصم|تم رفض|رفض|سحب|سداد|ايداع|إيداع|استرداد|تم |عزيز|اشعار|إشعار|OTP|رمز)"#
    /// Lines that can only be the middle of a message.
    static let middle = #"^(?:عبر|بـ|لـ|من\s*[:：]?\s*[0-9]|(?:الى|إلى)\s*[:：]?\s*[0-9]|(?:ال)?مبلغ|رسوم|(?:ال)?بطاقة|الحساب|التاريخ|رصيد|في\s*[:：]|[0-9]{1,2}[:/][0-9]{2})"#
    static let day = #"(?<![0-9])[0-9]{2}/[0-9]{2}/[0-9]{2}(?![0-9])"#

    public static func split(_ raw: String) -> [String] {
        var messages: [[String]] = []
        var afterBlank = true
        for line in TextNormalizer.normalize(raw).components(separatedBy: "\n") {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.isEmpty {
                afterBlank = true
                continue
            }
            let opens = RX.firstMatch(opening, in: text) != nil
            // A blank line in the middle of a message: the one before it is a known kind,
            // has no date yet, and this line is a label.
            let continues = afterBlank && !opens && RX.firstMatch(middle, in: text) != nil
                && messages.last.map { RX.firstMatch(opening, in: $0[0]) != nil && RX.firstMatch(day, in: $0.joined(separator: "\n")) == nil } == true
            if messages.isEmpty || opens || (afterBlank && !continues) {
                messages.append([text])
            } else {
                messages[messages.count - 1].append(text)
            }
            afterBlank = false
        }
        return messages.map { $0.joined(separator: "\n") }
    }
}

/// Decides which messages of a batch are new.
public struct DuplicateFilter {
    private var stored: [String: Int] = [:]

    /// - Parameter existing: The text of every message already recorded.
    public init(existing: [String]) {
        for text in existing where !text.isEmpty { stored[MessageText.fingerprint(text), default: 0] += 1 }
    }

    /// Returns true once for every message that is not recorded yet.
    ///
    /// Equal messages with no time in them are matched one for one: pasting the same three
    /// again adds nothing, but a fourth is a new purchase.
    ///
    /// This is for messages entered in bulk. For one arriving now, see `isRepeat`.
    public mutating func isNew(_ raw: String) -> Bool {
        let key = MessageText.fingerprint(raw)
        let left = stored[key, default: 0]
        if MessageText.hasTimestamp(raw) {
            stored[key] = 1
            return left == 0
        }
        if left > 0 {
            stored[key] = left - 1
            return false
        }
        return true
    }

    /// Whether a message arriving now was already recorded. Two automations can fire for one
    /// message, so one without a time in it is a repeat only when the same text came minutes ago.
    public static func isRepeat(_ raw: String, at now: Date, recorded: [(text: String, at: Date)]) -> Bool {
        let key = MessageText.fingerprint(raw)
        let timed = MessageText.hasTimestamp(raw)
        return recorded.contains {
            !$0.text.isEmpty && (timed || abs(now.timeIntervalSince($0.at)) < 10 * 60) && MessageText.fingerprint($0.text) == key
        }
    }
}
