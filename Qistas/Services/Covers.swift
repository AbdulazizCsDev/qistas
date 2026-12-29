import Foundation
import SwiftData
import QistasCore

/// What could carry one payment, and what every number becomes with each.
/// All of it is measured from the month as it would be without the payment.
@MainActor
struct CoverOptions {
    let item: TransactionItem
    /// The month without this payment.
    let base: Ledger.Month
    private let trial: (CoverChoice) -> Ledger.Month

    init(
        item: TransactionItem, transactions: [TransactionItem], settings: PlanSettings, obligations: [ObligationItem],
        decisions: [WeekDecisionItem], now: Date = AppClock.now
    ) {
        self.item = item
        base = Ledger.month(
            transactions: transactions, settings: settings, obligations: obligations, decisions: decisions, ignoring: item, now: now
        )
        trial = { choice in
            Ledger.month(
                transactions: transactions, settings: settings, obligations: obligations, decisions: decisions,
                trying: .init(item: item, choice: choice), now: now
            )
        }
    }

    /// What the fund can pay of it: all of it, or everything the fund has.
    var fundPart: Money { min(base.fund.balance, item.total) }
    var fundIsEnough: Bool { fundPart == item.total }

    /// Whether a source has enough for what the fund does not pay.
    func canCarry(_ source: CoverSource, usingFund: Bool) -> Bool {
        let rest = item.total - (usingFund ? fundPart : .zero)
        switch source {
        case .week:
            return true
        case .laterWeeks:
            // A finished week already gave its difference to the ones after it.
            guard let week = base.weeks.current, item.date >= week.start, !base.laterWeeks.isEmpty else { return false }
            return base.weeks.leftUntilSalary - max(week.left, .zero) >= rest
        case .savings:
            return base.input.plan.savingsTarget - base.input.covered(by: .savings) >= rest
        }
    }

    func choice(_ rest: CoverSource, usingFund: Bool) -> CoverChoice {
        let fund = usingFund ? fundPart : .zero
        return CoverChoice(fund: fund, rest: fund == item.total ? .week : rest)
    }

    func month(with choice: CoverChoice) -> Ledger.Month { trial(choice) }

    /// What is offered first: what he chose before, then the fund, then the later weeks.
    var first: (rest: CoverSource, usesFund: Bool) {
        if item.isCoverAnswered { return (item.cover.rest, item.cover.fund > .zero) }
        let usesFund = fundPart > .zero
        let rest = [CoverSource.laterWeeks, .savings].first { canCarry($0, usingFund: usesFund) } ?? .week
        return (rest, usesFund)
    }
}

extension Ledger {
    /// Spending of this salary month can be carried by something else. Older months are over.
    static func canCover(_ item: TransactionItem, in month: Month) -> Bool {
        (item.bucket == .daily || item.bucket == .wish) && item.total > .zero && month.input.cycle.contains(item.date)
    }

    /// Big payments of this week that nobody said anything about yet, newest first.
    static func toCover(_ transactions: [TransactionItem], in month: Month) -> [TransactionItem] {
        guard let week = month.weeks.current, let picture = month.picture?.week else { return [] }
        return transactions.filter {
            $0.date >= week.start && $0.date < week.end && !$0.isCoverAnswered && canCover($0, in: month) && picture.isBig($0.total)
        }.sorted { $0.date > $1.date }
    }

    /// Records what carries a payment. Nothing moves in the bank.
    @discardableResult
    static func cover(_ item: TransactionItem, with choice: CoverChoice) -> Answered {
        let before = (item.coverRaw, item.fundHalalas)
        item.cover = choice
        var note = item.offWeek > .zero ? "تمام، تغطّت \(item.coverText)." : "تمام، بقت على أسبوعها."
        // The app only counts. Money already sent to savings has to be brought back by hand.
        if choice.rest == .savings { note += " إذا سبق وحوّلت ادخارك، رجّع منه \((item.total - choice.fund).wholeText)." }
        return Answered(name: item.title, answer: "", count: 1, note: note) {
            guard !item.isDeleted else { return }
            (item.coverRaw, item.fundHalalas) = before
        }
    }

    /// Sets what every salary after this month puts aside for surprises. Zero stops it, and
    /// what is already in it stays.
    static func setFund(_ amount: Money, in month: Month, settings: PlanSettings) {
        var all = settings.fundSettings.filter { !$0.isSet(in: month.input.cycle) }
        if amount > .zero || !all.isEmpty { all.append(.init(monthStart: month.input.cycle.start, amount: amount)) }
        settings.fundSettings = all
    }
}

extension TransactionItem {
    /// "من المفاجآت", "من الأسابيع الجاية", or both with their amounts.
    var coverText: String {
        let choice = cover
        let rest = total - choice.fund
        let place: String
        switch choice.rest {
        case .week: place = "من أسبوعها"
        case .laterWeeks: place = "من الأسابيع الجاية"
        case .savings: place = "من ادخارك"
        }
        guard choice.fund > .zero else { return place }
        guard rest > .zero else { return "من المفاجآت" }
        return "\(choice.fund.wholeFormatted) من المفاجآت و\(rest.wholeFormatted) \(place)"
    }
}
