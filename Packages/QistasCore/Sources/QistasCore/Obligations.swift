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
    public var mark: ObligationMark?

    public init(id: String? = nil, name: String, category: String, monthlyAmount: Money, mark: ObligationMark? = nil) {
        self.id = id ?? name
        self.name = name
        self.category = category
        self.monthlyAmount = monthlyAmount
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
    /// A payment, or the part of it that went here.
    public struct Part: Equatable, Sendable {
        public var payment: Int
        public var amount: Money
    }

    public var id: String
    public var name: String
    public var planned: Money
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
        lines = obligations.map { ObligationLine(id: $0.id, name: $0.name, planned: $0.monthlyAmount, mark: $0.mark?.kind) }
        unmatched = []

        var shared: [(payment: ObligationPayment, candidates: [Int])] = []
        for payment in payments.sorted(by: { ($0.date, $0.id) < ($1.date, $1.id) }) {
            if let chosen = obligations.firstIndex(where: { $0.id == payment.obligationID }) {
                give(payment, to: chosen)
                continue
            }
            let candidates = Self.candidates(for: payment, in: obligations)
            switch candidates.count {
            case 0: unmatched.append(payment)
            case 1: give(payment, to: candidates[0])
            default: shared.append((payment, candidates))
            }
        }

        // Several obligations of one kind, like two installments: tell them apart by the
        // shop's name, then by the amount, and only then fill them in order.
        shared.removeAll { payment, candidates in
            let name = LearningKey.normalize(payment.name)
            guard let named = candidates.first(where: { Self.sameName(name, LearningKey.normalize(obligations[$0].name)) }) else { return false }
            give(payment, to: named)
            return true
        }
        shared.removeAll { payment, candidates in
            guard let equal = candidates.first(where: { lines[$0].parts.isEmpty && Self.sameAmount(payment.amount, lines[$0].planned) }) else { return false }
            give(payment, to: equal)
            return true
        }
        for (payment, candidates) in shared {
            var rest = payment.amount
            for index in candidates where rest > .zero {
                let part = min(rest, max(.zero, lines[index].planned - lines[index].recorded))
                guard part > .zero else { continue }
                lines[index].parts.append(.init(payment: payment.id, amount: part))
                rest -= part
            }
            guard rest > .zero else { continue }
            let last = candidates.last { lines[$0].parts.last?.payment == payment.id } ?? candidates[0]
            if lines[last].parts.last?.payment == payment.id {
                lines[last].parts[lines[last].parts.count - 1].amount += rest
            } else {
                lines[last].parts.append(.init(payment: payment.id, amount: rest))
            }
        }
    }

    /// The one unpaid obligation that costs exactly this much. Worth asking about, because a
    /// payment filed under another word ("إيجار" for "السكن") would be counted twice.
    public func suggestion(for payment: ObligationPayment) -> ObligationLine? {
        let same = lines.filter { !$0.isDone && $0.parts.isEmpty && Self.sameAmount($0.planned, payment.amount) }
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

    private static func sameAmount(_ a: Money, _ b: Money) -> Bool { (a - b).magnitude <= ObligationLine.closeEnough }

    private static func sameName(_ a: String, _ b: String) -> Bool {
        guard min(a.count, b.count) >= 3 else { return false }
        return a.contains(b) || b.contains(a)
    }
}
