import Foundation

public enum MoneyDirection: String, Codable, Sendable {
    case inflow, outflow, neutral
}

public enum TransactionKind: String, Codable, CaseIterable, Sendable {
    case purchase            // شراء PoS
    case onlinePurchase      // شراء انترنت
    case salary              // حوالة واردة راتب
    case incomingTransfer    // حوالة داخلية/محلية واردة
    case outgoingTransfer    // حوالة داخلية/محلية صادرة
    case ownAccountsTransfer // حوالة بين حساباتك
    case fee                 // خصم رسوم
    case declined            // تم رفض العملية
    case manual              // entered by hand in the app
    case unknown             // a bank SMS the parser could not read

    public var direction: MoneyDirection {
        switch self {
        case .purchase, .onlinePurchase, .outgoingTransfer, .fee, .manual: return .outflow
        case .salary, .incomingTransfer: return .inflow
        case .ownAccountsTransfer, .declined, .unknown: return .neutral
        }
    }

    public var arabicName: String {
        switch self {
        case .purchase: return "شراء"
        case .onlinePurchase: return "شراء أونلاين"
        case .salary: return "راتب"
        case .incomingTransfer: return "حوالة واردة"
        case .outgoingTransfer: return "حوالة صادرة"
        case .ownAccountsTransfer: return "تحويل بين حساباتك"
        case .fee: return "رسوم"
        case .declined: return "عملية مرفوضة"
        case .manual: return "إدخال يدوي"
        case .unknown: return "رسالة غير مقروءة"
        }
    }

    /// Al Rajhi writes transfer dates as yy/MM/dd and everything else as dd/MM/yy.
    var usesYearFirstDates: Bool {
        switch self {
        case .incomingTransfer, .outgoingTransfer, .ownAccountsTransfer: return true
        default: return false
        }
    }
}

public enum TransferScope: String, Codable, Sendable {
    case sameBank // داخلية
    case local    // محلية (بنك آخر)
}

/// What one bank SMS says, after parsing.
public struct BankMessage: Equatable, Sendable {
    public var kind: TransactionKind
    public var amount: Money
    public var fee: Money = .zero
    /// Merchant for purchases, the other person for transfers.
    public var counterparty: String?
    public var counterpartyAccount: String?
    public var card: String?
    public var cardLabel: String?
    public var fromAccount: String?
    public var toAccount: String?
    public var scope: TransferScope?
    public var date: Date?
    public var declineReason: String?

    public init(kind: TransactionKind, amount: Money) {
        self.kind = kind
        self.amount = amount
    }

    /// Amount plus any fee, for money leaving the account.
    public var total: Money { amount + fee }
}
