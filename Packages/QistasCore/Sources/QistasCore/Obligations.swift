import Foundation

/// What the person said about an obligation this month, when the messages can't tell.
public struct ObligationMark: Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// Paid some way the app never saw, like cash.
        case paid
        /// Nothing more to pay this month, even though it cost less than planned.
        case settled
    }

    public var kind: Kind
    public var date: Date

    public init(kind: Kind, date: Date) {
        self.kind = kind
        self.date = date
    }
}

public struct PlannedObligation: Equatable, Sendable {
    public var id: String
    public var name: String
    /// A payment filed under this category counts toward this obligation (e.g. "بنزين").
    public var category: String
    /// What this obligation costs per month (a lump sum is spread over the months it covers).
    public var monthlyAmount: Money
    /// What one payment of it should be. Only a lump sum pays more than its monthly share.
    public var onePayment: Money
    public var mark: ObligationMark?

    public init(id: String? = nil, name: String, category: String, monthlyAmount: Money, onePayment: Money? = nil, mark: ObligationMark? = nil) {
        self.id = id ?? name
        self.name = name
        self.category = category
        self.monthlyAmount = monthlyAmount
        self.onePayment = max(onePayment ?? monthlyAmount, monthlyAmount)
        self.mark = mark
    }
}

/// Money that went out for something fixed.
public struct ObligationPayment: Equatable, Sendable {
    public var id: Int
    public var date: Date
    public var amount: Money
    public var category: String
    /// The shop or person it went to.
    public var name: String
    /// The obligation the person chose for it, which wins over any matching.
    public var obligationID: String?

    /// Stands for "none of my obligations" in `obligationID`.
    public static let belongsToNone = "none"

    /// The person said it is for none of them, so there is nothing left to ask.
    public var isSetApart: Bool { obligationID == Self.belongsToNone }

    /// Tabby and the like pay for many different things, so neither the category nor the
    /// shop's name says which obligation a payment is. Only its amount does.
    public var isInstalment: Bool {
        LearningKey.normalize(category) == LearningKey.normalize(Categorizer.installments) || Categorizer.isInstalmentProvider(name)
    }

    public init(id: Int, date: Date, amount: Money, category: String, name: String = "", obligationID: String? = nil) {
        self.id = id
        self.date = date
        self.amount = amount
        self.category = category
        self.name = name
        self.obligationID = obligationID
    }
}

/// One obligation this month: what it should cost, what was paid, and what is left.
public struct ObligationLine: Equatable, Identifiable, Sendable {
    /// A payment that went here.
    public struct Part: Equatable, Sendable {
        public var payment: Int
        public var amount: Money
    }

    public var id: String
    public var name: String
    public var planned: Money
    public var onePayment: Money
    public var mark: ObligationMark.Kind?
    public var parts: [Part] = []

    /// What the messages show.
    public var recorded: Money { parts.map(\.amount).sum() }

    /// A bill a few halalas under the plan is paid, not "1 riyal left".
    static let closeEnough = Money(riyals: 1)

    public var remaining: Money {
        guard mark == nil else { return .zero }
        let left = planned - recorded
        return left > Self.closeEnough || (left > .zero && recorded == .zero) ? left : .zero
    }

    public var paid: Money { mark == .paid ? max(planned, recorded) : recorded }
    public var isDone: Bool { remaining == .zero }

    /// Paid far more than it costs, which usually means that a payment here is not its own.
    public var isOver: Bool { planned > .zero && Self.isTooBig(recorded, for: onePayment) }

    /// Prices move a little. Half as much again is something else.
    public static func isTooBig(_ amount: Money, for expected: Money) -> Bool { amount * 2 > expected * 3 }

    /// What this month sets aside for it: paid already, or still to pay.
    public var reserved: Money { paid + remaining }
}

/// All obligations of one salary month against the payments that were recorded.
public struct ObligationBoard: Equatable, Sendable {
    public var lines: [ObligationLine]
    /// Fixed payments that belong to nothing in the plan. They count on top of it.
    public var unmatched: [ObligationPayment]

    public var paid: Money { lines.map(\.paid).sum() + unmatched.map(\.amount).sum() }
    public var remaining: Money { lines.map(\.remaining).sum() }
    /// Everything obligations take from this month.
    public var committed: Money { lines.map(\.reserved).sum() + unmatched.map(\.amount).sum() }

    public init(obligations: [PlannedObligation], payments: [ObligationPayment]) {
        lines = obligations.map { ObligationLine(id: $0.id, name: $0.name, planned: $0.monthlyAmount, onePayment: $0.onePayment, mark: $0.mark?.kind) }
        unmatched = []

        var guesses: [ObligationPayment] = []
        for payment in payments.sorted(by: { ($0.date, $0.id) < ($1.date, $1.id) }) {
            if payment.isSetApart {
                unmatched.append(payment)
            } else if let chosen = obligations.firstIndex(where: { $0.id == payment.obligationID }) {
                give(payment, to: chosen)
            } else {
                guesses.append(payment)
            }
        }

        // A guess has to be sure. A wrong one hides a bill that is still unpaid, while a
        // payment left out is only one question. The exact amount goes first, so that a
        // likely payment never takes the place of the right one.
        guesses.removeAll { payment in
            let equal = Self.candidates(for: payment, in: obligations).filter {
                lines[$0].parts.isEmpty && Self.sameAmount(payment.amount, obligations[$0].onePayment)
            }
            guard let first = equal.first else { return false }
            let name = LearningKey.normalize(payment.name)
            give(payment, to: equal.first { Self.sameName(name, LearningKey.normalize(obligations[$0].name)) } ?? first)
            return true
        }
        for payment in guesses {
            var candidates = Self.candidates(for: payment, in: obligations)
            if candidates.count > 1 {
                let name = LearningKey.normalize(payment.name)
                candidates = candidates.filter { Self.sameName(name, LearningKey.normalize(obligations[$0].name)) }
            }
            if !payment.isInstalment, candidates.count == 1, !ObligationLine.isTooBig(payment.amount, for: obligations[candidates[0]].onePayment) {
                give(payment, to: candidates[0])
            } else {
                unmatched.append(payment)
            }
        }
        unmatched.sort { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    /// Unmatched payments nobody has decided about.
    public var unanswered: [ObligationPayment] { unmatched.filter { !$0.isSetApart } }

    /// The one unpaid obligation that costs exactly this much. Worth asking about, because a
    /// payment filed under another word ("إيجار" for "السكن") would be counted twice.
    public func suggestion(for payment: ObligationPayment) -> ObligationLine? {
        guard !payment.isSetApart else { return nil }
        let same = lines.filter { !$0.isDone && $0.parts.isEmpty && Self.sameAmount($0.onePayment, payment.amount) }
        return same.count == 1 ? same[0] : nil
    }

    private mutating func give(_ payment: ObligationPayment, to index: Int) {
        lines[index].parts.append(.init(payment: payment.id, amount: payment.amount))
    }

    private static func candidates(for payment: ObligationPayment, in obligations: [PlannedObligation]) -> [Int] {
        let category = LearningKey.normalize(payment.category)
        guard !category.isEmpty else { return [] }
        let sameCategory = obligations.indices.filter { LearningKey.normalize(obligations[$0].category) == category }
        guard sameCategory.isEmpty else { return sameCategory }
        return obligations.indices.filter { LearningKey.normalize(obligations[$0].name) == category }
    }

    /// What the person chose last month for the same payment: the same shop and the same
    /// amount. That is how an instalment is known after one answer.
    static func remembered(_ payment: ObligationPayment, from earlier: [ObligationPayment]) -> String? {
        let name = LearningKey.normalize(payment.name)
        guard !name.isEmpty else { return nil }
        return earlier.filter {
            !($0.obligationID ?? "").isEmpty && $0.date < payment.date
                && LearningKey.normalize($0.name) == name && sameAmount($0.amount, payment.amount)
        }.max { $0.date < $1.date }?.obligationID
    }

    private static func sameAmount(_ a: Money, _ b: Money) -> Bool { (a - b).magnitude <= ObligationLine.closeEnough }

    private static func sameName(_ a: String, _ b: String) -> Bool {
        guard min(a.count, b.count) >= 3 else { return false }
        return a.contains(b) || b.contains(a)
    }
}
