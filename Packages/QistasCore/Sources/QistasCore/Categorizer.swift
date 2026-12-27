import Foundation

/// Which part of the budget a transaction belongs to.
public enum Bucket: String, Codable, CaseIterable, Sendable {
    case income         // دخل غير الراتب
    case obligation     // التزامات: إيجار، أقساط، بنزين…
    case daily          // المصروف اليومي
    case wish           // الرغبات
    case savings        // ادخار
    case transfer       // بين حساباتك: لا تحسب
    case reimbursement  // فلوس رجعت لك من قسمة فاتورة: تنقص من المصروف
    case review         // تحتاج قرارك
    case ignored        // أمانة أو عملية مرفوضة: لا تحسب

    public var arabicName: String {
        switch self {
        case .income: return "دخل"
        case .obligation: return "التزام"
        case .daily: return "مصروف يومي"
        case .wish: return "رغبة"
        case .savings: return "ادخار"
        case .transfer: return "بين حساباتك"
        case .reimbursement: return "قسمة فاتورة"
        case .review: return "تحتاج مراجعة"
        case .ignored: return "أمانة / لا تحسب"
        }
    }
}

public struct MerchantRule: Equatable, Codable, Sendable {
    public var keyword: String
    public var category: String
    public var bucket: Bucket
    public var scope: RuleScope

    public init(keyword: String, category: String, bucket: Bucket, scope: RuleScope = .any) {
        self.keyword = keyword
        self.category = category
        self.bucket = bucket
        self.scope = scope
    }

    /// Whether this saved answer speaks for a message.
    public func matches(_ key: LearningKey) -> Bool {
        if scope == .any {
            // Saved before answers knew their direction, so at least never file
            // incoming money as spending or the other way around.
            guard key.scope != .text, bucket.fits(key.scope == .incoming ? .inflow : .outflow) else { return false }
        } else if scope != key.scope {
            return false
        }
        return key.matches(savedName: savedName)
    }

    func isExact(for key: LearningKey) -> Bool { matches(key) && savedName == key.name }

    private var savedName: String { scope == .text ? keyword : LearningKey.normalize(keyword) }
}

public struct Categorization: Equatable, Sendable {
    public enum Source: Sendable {
        case learned   // the person said so
        case builtIn   // a well-known name
        case fixed     // the message itself says what it is (salary, fee…)
        case unknown   // nobody knows yet: ask
    }

    public var category: String
    public var bucket: Bucket
    public var source: Source

    public init(category: String, bucket: Bucket, source: Source) {
        self.category = category
        self.bucket = bucket
        self.source = source
    }

    public var needsAnswer: Bool { source == .unknown }
}

/// Picks a category for a transaction. What the person said wins over built-in names.
///
/// Built-in keywords are matched with "contains", since they were picked by hand to be safe.
/// Names the person answered about are matched whole (see `LearningKey`), so a short one
/// never catches an unrelated shop.
public struct Categorizer: Sendable {
    public var userRules: [MerchantRule]

    public init(userRules: [MerchantRule] = []) {
        self.userRules = userRules
    }

    public static let installments = "أقساط"
    public static let fuel = "بنزين"

    public static let builtInRules: [MerchantRule] = [
        MerchantRule(keyword: "TABBY", category: installments, bucket: .obligation),
        MerchantRule(keyword: "TAMARA", category: installments, bucket: .obligation),
        MerchantRule(keyword: "PETRO", category: fuel, bucket: .obligation),
        MerchantRule(keyword: "FUEL", category: fuel, bucket: .obligation),
        MerchantRule(keyword: "TAQAT", category: fuel, bucket: .obligation),
        MerchantRule(keyword: "SASCO", category: fuel, bucket: .obligation),
        MerchantRule(keyword: "ALDREES", category: fuel, bucket: .obligation),
        MerchantRule(keyword: "NAFT", category: fuel, bucket: .obligation),
        MerchantRule(keyword: "MUGHASIL", category: "غسيل سيارة", bucket: .obligation),
        MerchantRule(keyword: "CAR WASH", category: "غسيل سيارة", bucket: .obligation),
        MerchantRule(keyword: "SALLON", category: "حلاقة", bucket: .obligation),
        MerchantRule(keyword: "SALON", category: "حلاقة", bucket: .obligation),
        MerchantRule(keyword: "BARBER", category: "حلاقة", bucket: .obligation),
        MerchantRule(keyword: "ANTHROPIC", category: "اشتراكات", bucket: .obligation),
        MerchantRule(keyword: "CLAUDE", category: "اشتراكات", bucket: .obligation),
        MerchantRule(keyword: "APPLE.COM", category: "اشتراكات", bucket: .obligation),
        MerchantRule(keyword: "COFFE", category: "قهوة", bucket: .daily),
        MerchantRule(keyword: "CAFE", category: "قهوة", bucket: .daily),
        MerchantRule(keyword: "DUNKIN", category: "قهوة", bucket: .daily),
        MerchantRule(keyword: "STARBUCKS", category: "قهوة", bucket: .daily),
        MerchantRule(keyword: "BARQ", category: "شحن برق", bucket: .daily),
        MerchantRule(keyword: "HUNGER", category: "توصيل أكل", bucket: .daily),
        MerchantRule(keyword: "JAHEZ", category: "توصيل أكل", bucket: .daily),
        MerchantRule(keyword: "KEETA", category: "توصيل أكل", bucket: .daily),
        MerchantRule(keyword: "NAHDI", category: "صيدلية", bucket: .daily),
        MerchantRule(keyword: "DAWAA", category: "صيدلية", bucket: .daily),
        MerchantRule(keyword: "PHARM", category: "صيدلية", bucket: .daily),
        MerchantRule(keyword: "PANDA", category: "بقالة", bucket: .daily),
        MerchantRule(keyword: "TAMIMI", category: "بقالة", bucket: .daily),
        MerchantRule(keyword: "DANUBE", category: "بقالة", bucket: .daily),
        MerchantRule(keyword: "OTHAIM", category: "بقالة", bucket: .daily),
    ]

    /// Whether a shop's name is one that splits other shops' prices, like Tabby.
    public static func isInstalmentProvider(_ name: String) -> Bool {
        let name = name.uppercased()
        return builtInRules.contains { $0.category == installments && name.contains($0.keyword) }
    }

    public func categorize(_ message: BankMessage) -> Categorization {
        switch message.kind {
        case .salary:
            return Categorization(category: AnswerOption.salaryCategory, bucket: .income, source: .fixed)
        case .ownAccountsTransfer:
            return Categorization(category: "تحويل بين حساباتك", bucket: .transfer, source: .fixed)
        case .declined:
            return Categorization(category: "عملية مرفوضة", bucket: .ignored, source: .fixed)
        case .fee:
            return Categorization(category: "رسوم بنكية", bucket: .obligation, source: .fixed)
        case .unknown:
            return Categorization(category: "رسالة غير مقروءة", bucket: .ignored, source: .unknown)
        case .incomingTransfer:
            return known(message) ?? Categorization(category: "حوالة واردة", bucket: .review, source: .unknown)
        case .outgoingTransfer:
            return known(message) ?? Categorization(category: "حوالة صادرة", bucket: .review, source: .unknown)
        case .purchase, .onlinePurchase, .manual:
            // Counted as daily spending while it waits for an answer, so "how much can I
            // spend" is never too high because of an unanswered message.
            return known(message) ?? Categorization(category: "أخرى", bucket: .daily, source: .unknown)
        }
    }

    /// What the person said about this shop, person or wording.
    public func learned(_ key: LearningKey) -> MerchantRule? {
        userRules.first { $0.isExact(for: key) } ?? userRules.first { $0.matches(key) }
    }

    private func known(_ message: BankMessage) -> Categorization? {
        if let key = LearningKey(kind: message.kind, counterparty: message.counterparty), let rule = learned(key) {
            return Categorization(category: rule.category, bucket: rule.bucket, source: .learned)
        }
        guard message.kind != .incomingTransfer, let name = message.counterparty?.uppercased(),
              let rule = Self.builtInRules.first(where: { name.contains($0.keyword) }) else { return nil }
        return Categorization(category: rule.category, bucket: rule.bucket, source: .builtIn)
    }
}
