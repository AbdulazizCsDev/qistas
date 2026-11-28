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

    public init(keyword: String, category: String, bucket: Bucket) {
        self.keyword = keyword
        self.category = category
        self.bucket = bucket
    }
}

public struct Categorization: Equatable, Sendable {
    public var category: String
    public var bucket: Bucket
}

/// Picks a category for a transaction. Rules the person saved win over built-in ones.
/// Bank merchant names are cut at ~10 characters, so matching is "contains", case-insensitive.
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

    public func categorize(_ message: BankMessage) -> Categorization {
        switch message.kind {
        case .salary:
            return Categorization(category: "راتب", bucket: .income)
        case .ownAccountsTransfer:
            return Categorization(category: "تحويل بين حساباتك", bucket: .transfer)
        case .declined:
            return Categorization(category: "عملية مرفوضة", bucket: .ignored)
        case .unknown:
            return Categorization(category: "رسالة غير مقروءة", bucket: .ignored)
        case .incomingTransfer:
            if let rule = match(message.counterparty) { return Categorization(category: rule.category, bucket: rule.bucket) }
            return Categorization(category: "حوالة واردة", bucket: .review)
        case .outgoingTransfer:
            if let rule = match(message.counterparty) { return Categorization(category: rule.category, bucket: rule.bucket) }
            return Categorization(category: "حوالة صادرة", bucket: .review)
        case .fee:
            return Categorization(category: "رسوم بنكية", bucket: .obligation)
        case .purchase, .onlinePurchase, .manual:
            if let rule = match(message.counterparty) { return Categorization(category: rule.category, bucket: rule.bucket) }
            return Categorization(category: "أخرى", bucket: .daily)
        }
    }

    public func match(_ name: String?) -> MerchantRule? {
        guard let name, !name.isEmpty else { return nil }
        let upper = name.uppercased()
        let contains: (MerchantRule) -> Bool = { rule in
            let key = rule.keyword.uppercased().trimmingCharacters(in: .whitespaces)
            return !key.isEmpty && upper.contains(key)
        }
        return userRules.first(where: contains) ?? Self.builtInRules.first(where: contains)
    }
}
