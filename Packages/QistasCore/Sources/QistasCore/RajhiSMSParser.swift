import Foundation

/// Reads Al Rajhi Bank SMS notifications.
///
/// Labels (عبر، من، لـ، الى) always come before their value, but the bank is not
/// consistent about spaces, colons, or date order, so every rule here is lenient.
public struct RajhiSMSParser: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .riyadh) {
        self.calendar = calendar
    }

    /// - Parameters:
    ///   - raw: The SMS body.
    ///   - receivedAt: When the phone received it. Used to settle ambiguous dates
    ///     and as the date when the message has none.
    ///   - enteredAt: For an old message entered later: when that happened. It only rules out
    ///     dates in the future, since being close to it says nothing about an old message.
    /// - Returns: nil when the text is not a money message (security notices, OTPs…).
    public func parse(_ raw: String, receivedAt: Date? = nil, enteredAt: Date? = nil) -> BankMessage? {
        guard !MessageText.isSecurityCode(raw) else { return nil }
        let text = TextNormalizer.normalize(raw)
        let lines = text
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty, let kind = Self.detectKind(text) else { return nil }
        guard let amount = Self.mainAmount(lines) else { return nil }

        var message = BankMessage(kind: kind, amount: amount.magnitude)
        message.date = date(in: text, kind: kind, receivedAt: receivedAt, enteredAt: enteredAt)

        let (card, cardLabel) = Self.card(lines)
        message.card = card
        message.cardLabel = cardLabel

        switch kind {
        case .purchase, .onlinePurchase:
            for line in lines {
                if let rest = Self.strip(line, Self.toPrefixes) {
                    let party = Self.party(rest)
                    message.counterparty = party.name ?? message.counterparty
                } else if let rest = Self.strip(line, Self.fromPrefixes) {
                    message.fromAccount = Self.party(rest).account
                }
            }

        case .incomingTransfer, .outgoingTransfer, .ownAccountsTransfer, .salary:
            message.scope = text.contains("محلية") || text.contains("محليه") ? .local
                : (kind == .incomingTransfer || kind == .outgoingTransfer ? .sameBank : nil)
            message.fee = Self.feeAmount(lines)
            for line in lines.dropFirst() {
                let isTo = Self.strip(line, Self.toPrefixes)
                let isFrom = isTo == nil ? Self.strip(line, Self.fromPrefixes) : nil
                guard let rest = isTo ?? isFrom else { continue }
                let party = Self.party(rest)
                if let name = party.name {
                    message.counterparty = name
                    message.counterpartyAccount = party.account
                } else if isTo != nil {
                    message.toAccount = party.account
                } else {
                    message.fromAccount = party.account
                }
            }

        case .fee:
            break

        case .declined:
            if let reason = RX.firstMatch(#"رفض العملية\s*[:：]?\s*(.+)"#, in: lines[0])?[1] {
                message.declineReason = reason.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
            }
            for line in lines {
                if let rest = Self.strip(line, ["الحساب", "لدى", "التاجر"]) {
                    message.counterparty = rest
                }
            }

        case .manual, .unknown:
            break
        }
        return message
    }

    // MARK: - Kind

    static func detectKind(_ text: String) -> TransactionKind? {
        if text.contains("رفض") { return .declined }
        if text.contains("بين حساباتك") { return .ownAccountsTransfer }
        // "راتب" alone is not enough: it can be in a chat, or be someone else's salary that you sent.
        if text.contains("راتب"), !text.contains("صادر"),
           ["حوالة", "حواله", "وارد", "ايداع", "إيداع"].contains(where: text.contains) { return .salary }
        if text.contains("حوالة") || text.contains("حواله") {
            if text.contains("واردة") || text.contains("وارده") { return .incomingTransfer }
            if text.contains("صادرة") || text.contains("صادره") { return .outgoingTransfer }
        }
        if text.contains("شراء") {
            if text.contains("انترنت") || text.contains("إنترنت") { return .onlinePurchase }
            return .purchase
        }
        if text.contains("رسوم") && (text.contains("خصم") || text.contains("سنوية") || text.contains("سنويه")) {
            return .fee
        }
        return nil
    }

    // MARK: - Amounts

    static func amount(in line: String) -> Money? {
        let number = #"(-?[0-9][0-9,]*(?:\.[0-9]{1,2})?-?)"#
        if let m = RX.firstMatch(#"(?:SAR|SR|ر\.س)\s*"# + number, in: line) { return Money(parsing: m[1]) }
        if let m = RX.firstMatch(number + #"\s*(?:SAR|SR|ر\.س)"#, in: line) { return Money(parsing: m[1]) }
        return nil
    }

    static func isFeeLine(_ line: String) -> Bool {
        line.hasPrefix("رسوم") || line.contains("رسوم الرسالة")
    }

    static func mainAmount(_ lines: [String]) -> Money? {
        for line in lines where !isFeeLine(line) && !line.contains("رصيد") {
            if let money = amount(in: line) { return money }
        }
        return nil
    }

    static func feeAmount(_ lines: [String]) -> Money {
        for line in lines where isFeeLine(line) {
            if let money = amount(in: line) { return money.magnitude }
        }
        return .zero
    }

    // MARK: - Labels

    static let toPrefixes = ["لـ", "الى:", "الى", "إلى:", "إلى"]
    static let fromPrefixes = ["من:", "من"]

    /// Returns the rest of the line when it starts with one of the labels.
    static func strip(_ line: String, _ prefixes: [String]) -> String? {
        for prefix in prefixes where line.hasPrefix(prefix) {
            let rest = String(line.dropFirst(prefix.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: ":：").union(.whitespaces))
            return rest.isEmpty ? nil : rest
        }
        return nil
    }

    /// Splits "9058;اسم" (or "اسم;9058", or a bare merchant) into account digits and a name.
    static func party(_ rest: String) -> (account: String?, name: String?) {
        let parts = rest
            .split(whereSeparator: { $0 == ";" || $0 == "؛" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var account: String?
        var names: [String] = []
        for part in parts {
            if part.allSatisfy({ $0.isASCII && $0.isNumber }) {
                account = part
            } else {
                names.append(part)
            }
        }
        return (account, names.isEmpty ? nil : names.joined(separator: " "))
    }

    static func card(_ lines: [String]) -> (String?, String?) {
        for line in lines {
            guard let rest = strip(line, ["عبر", "البطاقة", "بطاقة"]) else { continue }
            let digits = RX.firstMatch(#"([0-9]{4})"#, in: rest)?[1]
            var label = rest
            if let digits { label = label.replacingOccurrences(of: digits, with: "") }
            label = label.trimmingCharacters(in: CharacterSet(charactersIn: ":;؛：").union(.whitespaces))
            return (digits, label.isEmpty ? nil : label)
        }
        return (nil, nil)
    }

    // MARK: - Dates

    func date(in text: String, kind: TransactionKind, receivedAt: Date?, enteredAt: Date? = nil) -> Date? {
        guard let d = RX.firstMatch(#"(?<![0-9])([0-9]{2})/([0-9]{2})/([0-9]{2})(?![0-9])"#, in: text),
              let a = Int(d[1]), let b = Int(d[2]), let c = Int(d[3]) else {
            return receivedAt
        }
        var hour = 0, minute = 0
        if let t = RX.firstMatch(#"(?<![0-9])([0-9]{1,2}):([0-9]{2})(?![0-9])"#, in: text),
           let h = Int(t[1]), let m = Int(t[2]) {
            hour = h
            minute = m
        }
        let dayFirst = makeDate(year: 2000 + c, month: b, day: a, hour: hour, minute: minute)
        let yearFirst = makeDate(year: 2000 + a, month: b, day: c, hour: hour, minute: minute)
        let candidates = (kind.usesYearFirstDates ? [yearFirst, dayFirst] : [dayFirst, yearFirst]).compactMap { $0 }
        guard let preferred = candidates.first else { return receivedAt }
        if receivedAt == nil, let enteredAt {
            return candidates.first { $0 <= enteredAt.addingTimeInterval(24 * 3600) } ?? preferred
        }
        guard let reference = receivedAt, candidates.count > 1 else { return preferred }
        // When both readings are valid dates, trust the one closest to when the SMS arrived.
        return candidates.min { abs($0.timeIntervalSince(reference)) < abs($1.timeIntervalSince(reference)) } ?? preferred
    }

    func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day), (0...23).contains(hour), (0...59).contains(minute) else {
            return nil
        }
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        guard let date = calendar.date(from: components) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        return date
    }
}

extension Calendar {
    /// Gregorian calendar in Saudi time (UTC+3, no daylight saving).
    public static var riyadh: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 3 * 3600)!
        return calendar
    }
}
