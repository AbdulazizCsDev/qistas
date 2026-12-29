import Foundation
import SwiftData
import QistasCore

enum SharedStore {
    static let schema = Schema([
        PlanSettings.self,
        ObligationItem.self,
        GoalItem.self,
        TransactionItem.self,
        MerchantRuleItem.self,
        WeekDecisionItem.self,
    ])

    static let container: ModelContainer = {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: DemoData.isOn, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Could not open the Qistas store: \(error)")
        }
    }()
}

/// The time the app goes by. Only the made-up month for pictures sets another one.
enum AppClock {
    static var now: Date { DemoData.fixedNow ?? Date() }
}

/// Everything that turns stored records into budget numbers, and SMS text into records.
@MainActor
enum Ledger {
    static func settings(in context: ModelContext) -> PlanSettings {
        if let existing = try? context.fetch(FetchDescriptor<PlanSettings>()).first {
            return existing
        }
        let created = PlanSettings()
        context.insert(created)
        return created
    }

    /// - Parameter surprises: What this salary sets aside for them.
    static func plan(settings: PlanSettings, obligations: [ObligationItem], surprises: Money = .zero) -> BudgetPlan {
        BudgetPlan(
            salary: Money(halalas: settings.salaryHalalas),
            savingsTarget: Money(halalas: settings.savingsTargetHalalas),
            surprises: surprises,
            obligations: obligations.map {
                PlannedObligation(id: $0.stableID, name: $0.name, category: $0.category, monthlyAmount: $0.monthlyShare, onePayment: $0.amount, mark: $0.mark)
            }
        )
    }

    static func salaries(_ transactions: [TransactionItem], settings: PlanSettings?) -> SalaryCalendar {
        SalaryCalendar(payday: settings?.payday ?? 25, payments: transactions.compactMap(\.salaryPayment))
    }

    /// Sorts one salary month's records into payments, spending and extra income.
    /// A payment's `id` is its place in `transactions`.
    /// - Parameters:
    ///   - ignoring: A payment to leave out, to say what the numbers would be without it.
    ///   - trying: What would carry a payment, to show it before it is chosen.
    static func input(
        transactions: [TransactionItem], cycle: PayCycle, plan: BudgetPlan, salaries: SalaryCalendar, ignoring: TransactionItem? = nil, trying: Trial? = nil
    ) -> MonthInput {
        var payments: [ObligationPayment] = []
        var spending: [DatedMoney] = []
        var extraIncome: [DatedMoney] = []
        var covers: [Cover] = []
        for (index, transaction) in transactions.enumerated() where transaction !== ignoring {
            let total = transaction.total
            // Fixed payments of earlier months tell what this month's are for.
            guard cycle.contains(transaction.date) || (transaction.bucket == .obligation && transaction.date < cycle.start) else { continue }
            switch transaction.bucket {
            case .obligation:
                payments.append(ObligationPayment(
                    id: index, date: transaction.date, amount: total, category: transaction.category,
                    name: transaction.counterparty, obligationID: transaction.obligationID
                ))
            case .daily, .wish:
                let cover = trying?.item === transaction ? trying!.choice : transaction.cover
                let rest = total - cover.fund
                if cover.rest == .week {
                    spending.append(DatedMoney(date: transaction.date, amount: rest))
                } else {
                    covers.append(Cover(date: transaction.date, amount: rest, source: cover.rest))
                }
            case .reimbursement:
                spending.append(DatedMoney(date: transaction.date, amount: Money.zero - total))
            case .income:
                // The salary itself is in the plan. A bonus worded as one is extra.
                if let payment = transaction.salaryPayment, salaries.isSalary(payment) { continue }
                extraIncome.append(DatedMoney(date: transaction.date, amount: transaction.amount))
            case .savings, .transfer, .review, .ignored:
                break
            }
        }
        return MonthInput(cycle: cycle, plan: plan, payments: payments, spending: spending, extraIncome: extraIncome, covers: covers)
    }

    /// A payment and what might carry it.
    struct Trial {
        var item: TransactionItem
        var choice: CoverChoice
    }

    /// Everything the home screen shows about the current salary month.
    struct Month {
        var input: MonthInput
        var board: ObligationBoard
        var weeks: WeekPlan
        /// The same month as if nothing was spent this week, to say what this week changed.
        var atWeekStart: WeekPlan
        /// Finished weeks with money left and no answer yet, oldest first. The last week of the
        /// month before can be one of them.
        var waiting: [BudgetWeek]
        /// Money from finished weeks that was sent to savings this month.
        var savedFromWeeks: Money
        var daysUntilSalary: Int
        var fund: SurpriseFund
        /// The same numbers in whole riyals that add up, for the screens that explain them.
        var picture: MonthPicture?

        /// The plan as the next salaries will follow it.
        var comingPlan: BudgetPlan {
            var plan = input.plan
            plan.surprises = fund.next
            return plan
        }
        /// The weeks after this one, until the salary.
        var laterWeeks: [BudgetWeek] { weeks.weeks.filter { $0.state == .upcoming } }
    }

    static func month(
        transactions: [TransactionItem], settings: PlanSettings, obligations: [ObligationItem], decisions: [WeekDecisionItem],
        ignoring: TransactionItem? = nil, trying: Trial? = nil, now: Date = AppClock.now
    ) -> Month {
        let salaries = salaries(transactions, settings: settings)
        let cycle = salaries.cycle(containing: now)
        let used = transactions.compactMap { item -> DatedMoney? in
            guard item !== ignoring else { return nil }
            let amount = (trying?.item === item ? trying!.choice : item.cover).fund
            return amount > .zero ? DatedMoney(date: item.date, amount: amount) : nil
        }
        func surpriseFund(of cycle: PayCycle) -> SurpriseFund {
            SurpriseFund(settings: settings.fundSettings, used: used, salaries: salaries, cycle: cycle)
        }
        let fund = surpriseFund(of: cycle)
        let plan = plan(settings: settings, obligations: obligations, surprises: fund.fromThisSalary)
        let answers = decisions.map(\.decision)
        let moved = WeekPlan.moved(answers, salaries: salaries)
        // Until weekly amounts begin, nothing is asked.
        let since = settings.weeksSince ?? .distantFuture

        let input = input(transactions: transactions, cycle: cycle, plan: plan, salaries: salaries, ignoring: ignoring, trying: trying)
        let weeks = WeekPlan(input, decisions: answers, moved: moved, askingSince: since, now: now)
        let atWeekStart = WeekPlan(
            input.without(spendingSince: weeks.current?.start ?? cycle.start), decisions: answers, moved: moved, askingSince: since, now: now
        )

        var waiting = weeks.waiting
        if since < cycle.start {
            let before = salaries.cycle(before: cycle)
            var oldPlan = plan
            oldPlan.surprises = surpriseFund(of: before).fromThisSalary
            if let salary = salaries.salary(of: before) { oldPlan.salary = salary.amount }
            let old = Self.input(transactions: transactions, cycle: before, plan: oldPlan, salaries: salaries)
            waiting = WeekPlan(old, decisions: answers, moved: moved, askingSince: since, now: now).waiting + waiting
        }
        return Month(
            input: input,
            board: input.board,
            weeks: weeks,
            atWeekStart: atWeekStart,
            waiting: waiting,
            savedFromWeeks: answers.filter { $0.choice == .savings && cycle.contains($0.decidedAt) }.map(\.amount).sum(),
            daysUntilSalary: cycle.daysRemaining(from: now),
            fund: fund,
            picture: MonthPicture(weeks, month: input, now: now)
        )
    }

    /// Weekly amounts begin the first time the app opens with a salary in it.
    static func startWeeks(context: ModelContext, now: Date = AppClock.now) {
        guard let settings = try? context.fetch(FetchDescriptor<PlanSettings>()).first,
              settings.salaryHalalas > 0, settings.weeksSince == nil else { return }
        settings.weeksSince = now
    }

    /// Records where a finished week's money goes. The app only counts it: moving it to a
    /// savings account is done in the bank's own app.
    @discardableResult
    static func decide(_ week: BudgetWeek, _ choice: LeftoverChoice, now: Date = AppClock.now, context: ModelContext) -> WeekDecisionItem? {
        guard case .waiting(let amount) = week.state else { return nil }
        let item = WeekDecisionItem(LeftoverDecision(weekStart: week.start, weekEnd: week.end, amount: amount, choice: choice, decidedAt: now))
        context.insert(item)
        return item
    }

    // MARK: - Spending

    /// What counts as spending between two moments, newest first.
    static func spending(_ transactions: [TransactionItem], from start: Date, to end: Date) -> [TransactionItem] {
        transactions.filter { $0.isSpending && $0.date >= start && $0.date < end }.sorted { $0.date > $1.date }
    }

    /// The payment that says most about a day: where the most money went.
    static func biggest(_ items: [TransactionItem]) -> TransactionItem? {
        let groups = Dictionary(grouping: items.filter { $0.bucket != .reimbursement }) { $0.needsReview ? "" : $0.category }
        let group = groups.max { ($0.value.map(\.total).sum(), $1.key) < ($1.value.map(\.total).sum(), $0.key) }
        return group?.value.max { $0.total < $1.total }
    }

    /// Says that a payment is not the person's own spending. It stays recorded, and counts nowhere.
    static func leaveOut(_ item: TransactionItem, context: ModelContext) -> Answered {
        answer(item, with: AnswerOption("مو من صرفي", category: "ما تنحسب", .ignored), reach: .justThis, context: context)
    }

    // MARK: - Obligations

    /// A recorded payment of exactly what this unpaid obligation costs, filed as something else.
    static func likelyPayment(for line: ObligationLine, in month: Month, transactions: [TransactionItem]) -> TransactionItem? {
        // Small round prices repeat too often to mean anything.
        guard line.mark == nil, line.parts.isEmpty, line.onePayment >= Money(riyals: 50) else { return nil }
        return payable(in: month, transactions: transactions).first {
            ($0.total - line.onePayment).magnitude <= Money(riyals: 1) && $0.obligationID != ObligationPayment.belongsToNone
        }
    }

    /// Payments of this month that no obligation in the plan has.
    static func payable(in month: Month, transactions: [TransactionItem]) -> [TransactionItem] {
        let taken = Set(month.board.lines.flatMap(\.parts).map(\.payment))
        return transactions.enumerated().filter { index, item in
            month.input.cycle.contains(item.date) && !taken.contains(index) && item.total > .zero
                && (item.kind.direction == .outflow || item.direction == .outflow)
        }.map(\.element)
    }

    /// Counts a payment toward one obligation, whatever it was filed as.
    static func link(_ item: TransactionItem, to obligation: ObligationItem, reach: AnswerReach, context: ModelContext) -> Answered {
        if obligation.uid.isEmpty { obligation.uid = UUID().uuidString }
        return choose(obligation.uid, for: item, title: obligation.name, category: linkCategory(item, obligation), reach: reach, context: context)
    }

    /// Takes a payment off every obligation. It still counts, on its own.
    static func setApart(_ item: TransactionItem, context: ModelContext) -> Answered {
        choose(ObligationPayment.belongsToNone, for: item, title: "مو لأي التزام", category: item.category, reach: .justThis, context: context)
    }

    private static func choose(
        _ id: String, for item: TransactionItem, title: String, category: String, reach: AnswerReach, context: ModelContext
    ) -> Answered {
        // One instalment says nothing about the next one from the same provider.
        let reach = item.isInstalment ? .justThis : reach
        let answered = answer(item, with: AnswerOption(title, category: category, .obligation), reach: reach, context: context)
        item.obligationID = id
        return answered
    }

    /// The word a linked payment is filed and learned under. Shops must not learn "أقساط"
    /// from an obligation that was only saved under it, and an instalment keeps its own word.
    private static func linkCategory(_ item: TransactionItem, _ obligation: ObligationItem) -> String {
        if item.isInstalment { return Categorizer.installments }
        return obligation.category == Categorizer.installments ? obligation.name : obligation.category
    }

    static func mark(_ obligation: ObligationItem, _ kind: ObligationMark.Kind?, now: Date = AppClock.now) {
        obligation.markRaw = kind?.rawValue ?? ""
        obligation.markedAt = kind == nil ? nil : now
    }

    /// Money moved from the savings account back to the main one during the cycle.
    static func savingsWithdrawn(transactions: [TransactionItem], cycle: PayCycle, settings: PlanSettings) -> Money {
        guard !settings.savingsAccount.isEmpty else { return .zero }
        return transactions
            .filter { cycle.contains($0.date) && $0.kind == .ownAccountsTransfer && $0.fromAccount.hasSuffix(settings.savingsAccount) }
            .map(\.amount)
            .sum()
    }

    // MARK: - Messages in

    enum Intake {
        case recorded(TransactionItem)
        case repeated
        /// Codes, notices, chats, and wordings the person said are not about their money.
        /// Nothing of these is stored.
        case notMoney
    }

    struct BatchSummary: Equatable {
        var added = 0
        var repeated = 0
        var notMoney = 0
        /// Set when one of them began the current month.
        var salaryDate: Date?
    }

    /// Makes the plan follow the newest salary, when it is one of these messages. An older
    /// salary, a bonus, or an amount typed since then changes nothing.
    /// - Returns: The salary that the plan now follows, if it changed.
    @discardableResult
    static func followSalary(in added: [TransactionItem], context: ModelContext) -> SalaryPayment? {
        let new = added.compactMap(\.salaryPayment)
        guard !new.isEmpty else { return nil }
        let settings = settings(in: context)
        let all = (try? context.fetch(FetchDescriptor<TransactionItem>())) ?? []
        guard let latest = salaries(all, settings: settings).latest, new.contains(latest) else { return nil }
        settings.salaryHalalas = latest.amount.halalas
        return latest
    }

    /// Records a message that has just arrived.
    @discardableResult
    static func ingest(sms: String, receivedAt: Date = Date(), context: ModelContext) -> Intake {
        let recorded = ((try? context.fetch(FetchDescriptor<TransactionItem>())) ?? []).map { (text: $0.rawText, at: $0.createdAt) }
        if DuplicateFilter.isRepeat(sms, at: receivedAt, recorded: recorded) { return .repeated }
        guard let item = record(sms, receivedAt: receivedAt, isOld: false, categorizer: categorizer(in: context), context: context) else {
            return .notMoney
        }
        followSalary(in: [item], context: context)
        return .recorded(item)
    }

    /// Records many older messages, given as one long text or one by one.
    static func ingestOld(_ texts: [String], context: ModelContext) -> BatchSummary {
        let existing = (try? context.fetch(FetchDescriptor<TransactionItem>())) ?? []
        var filter = DuplicateFilter(existing: existing.map(\.rawText))
        let categorizer = categorizer(in: context)
        let now = Date()
        var summary = BatchSummary()
        var added: [TransactionItem] = []
        for message in texts.flatMap(MessageSplitter.split) {
            if !filter.isNew(message) {
                summary.repeated += 1
            } else if let item = record(message, receivedAt: now, isOld: true, categorizer: categorizer, context: context) {
                added.append(item)
                summary.added += 1
            } else {
                summary.notMoney += 1
            }
        }
        summary.salaryDate = followSalary(in: added, context: context)?.date
        return summary
    }

    private static func categorizer(in context: ModelContext) -> Categorizer {
        Categorizer(userRules: ((try? context.fetch(FetchDescriptor<MerchantRuleItem>())) ?? []).map(\.rule))
    }

    private static func record(
        _ sms: String, receivedAt: Date, isOld: Bool, categorizer: Categorizer, context: ModelContext
    ) -> TransactionItem? {
        let text = sms.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !MessageText.isSecurityCode(text) else { return nil }

        let parser = RajhiSMSParser()
        let parsed = isOld ? parser.parse(text, enteredAt: receivedAt) : parser.parse(text, receivedAt: receivedAt)
        guard let message = parsed else {
            return recordUnreadable(text, receivedAt: receivedAt, categorizer: categorizer, context: context)
        }

        let filed = categorizer.categorize(message)
        let item = TransactionItem(
            date: message.date ?? receivedAt,
            amount: message.amount,
            kind: message.kind,
            bucket: filed.bucket,
            category: filed.category,
            counterparty: message.counterparty ?? ""
        )
        item.feeHalalas = message.fee.halalas
        item.card = message.card ?? ""
        item.fromAccount = message.fromAccount ?? ""
        item.toAccount = message.toAccount ?? ""
        item.rawText = text
        item.needsReview = filed.needsAnswer

        if message.kind == .ownAccountsTransfer {
            let savings = settings(in: context).savingsAccount
            if !savings.isEmpty {
                if item.fromAccount.hasSuffix(savings) { item.category = "سحب من الادخار" }
                if item.toAccount.hasSuffix(savings) { item.category = "إيداع في الادخار" }
            }
        }
        context.insert(item)
        return item
    }

    /// A money message in a layout the parser does not know. It waits for an answer, unless
    /// the same wording was answered before.
    private static func recordUnreadable(
        _ text: String, receivedAt: Date, categorizer: Categorizer, context: ModelContext
    ) -> TransactionItem? {
        guard MessageText.looksLikeMoney(text) else { return nil }
        let amount = MessageText.amount(in: text) ?? .zero
        let rule = LearningKey(kind: .unknown, counterparty: nil, rawText: text).flatMap(categorizer.learned)
        if rule?.category == AnswerOption.notMoneyCategory { return nil }

        let item = TransactionItem(date: receivedAt, amount: amount, kind: .unknown, bucket: .ignored, category: "رسالة غير مقروءة", counterparty: "")
        item.rawText = text
        item.needsReview = true
        if let rule, amount > .zero {
            item.bucket = rule.bucket
            item.category = rule.category
            item.needsReview = false
        }
        context.insert(item)
        return item
    }

    // MARK: - Questions and answers

    static func inboxItem(_ item: TransactionItem) -> InboxItem<PersistentIdentifier> {
        InboxItem(
            id: item.persistentModelID,
            key: item.learningKey,
            category: item.category,
            bucket: item.bucket,
            needsAnswer: item.needsReview,
            hasAmount: item.kind != .unknown || item.amountHalalas > 0,
            isSetApart: !item.obligationID.isEmpty
        )
    }

    /// Messages waiting for an answer, one group per question, in the order given.
    static func questions(_ transactions: [TransactionItem]) -> [[TransactionItem]] {
        let waiting = transactions.filter(\.needsReview)
        let byID = Dictionary(uniqueKeysWithValues: waiting.map { ($0.persistentModelID, $0) })
        return InboxLearner.questions(waiting.map(inboxItem)).map { $0.compactMap { byID[$0] } }
    }

    /// What one tap did, and how to take it back.
    struct Answered: Identifiable {
        let id = UUID()
        var name: String
        var answer: String
        var count: Int
        /// Said instead of the usual words.
        var note: String?
        var undo: @MainActor () -> Void
    }

    /// Files a message as the person said, remembers it when asked to, and files the
    /// others it speaks for.
    @discardableResult
    static func answer(_ item: TransactionItem, with option: AnswerOption, reach: AnswerReach, context: ModelContext) -> Answered {
        let name = item.counterparty.isEmpty ? "الرسالة" : item.counterparty
        let all = (try? context.fetch(FetchDescriptor<TransactionItem>())) ?? []
        let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.persistentModelID, $0) })
        let outcome = InboxLearner.answer(
            item.persistentModelID, category: option.category, bucket: option.bucket, reach: reach, items: all.map(inboxItem)
        )
        var touched = outcome.changed.compactMap { byID[$0] }
        if touched.isEmpty { touched = [item] }

        let isTrust = option.bucket == .ignored && option.category == AnswerOption.trustCategory
        if isTrust, item.direction != .outflow, let payment = payment(for: item, in: all), !touched.contains(payment) {
            touched.append(payment)
        }

        let before = touched.map { ($0, $0.category, $0.bucketRaw, $0.needsReview, $0.obligationID) }
        for changed in touched {
            changed.category = option.category
            changed.bucket = option.bucket
            changed.needsReview = false
            changed.obligationID = ""
        }
        let settings = settings(in: context)
        let salaryBefore = settings.salaryHalalas
        followSalary(in: touched, context: context)

        var forgotten: [MerchantRule] = []
        var saved: MerchantRuleItem?
        if let rule = outcome.learned, let key = item.learningKey {
            forgotten = forget(key, context: context)
            let new = MerchantRuleItem(rule)
            context.insert(new)
            saved = new
        }

        return Answered(name: name, answer: option.title, count: outcome.changed.count) {
            for (changed, category, bucket, needsReview, obligationID) in before where !changed.isDeleted {
                changed.category = category
                changed.bucketRaw = bucket
                changed.needsReview = needsReview
                changed.obligationID = obligationID
            }
            settings.salaryHalalas = salaryBefore
            if let saved { context.delete(saved) }
            forgotten.forEach { context.insert(MerchantRuleItem($0)) }
        }
    }

    /// For a message that is not about the person's money: drops it, and drops the next
    /// ones with the same wording without asking.
    static func dropAsNotMoney(_ item: TransactionItem, context: ModelContext) -> Answered {
        let copy = (text: item.rawText, date: item.date, amount: item.amountHalalas, category: item.category)
        var saved: MerchantRuleItem?
        if let key = item.learningKey, key.scope == .text {
            forget(key, context: context)
            let new = MerchantRuleItem(MerchantRule(keyword: key.name, category: AnswerOption.notMoneyCategory, bucket: .ignored, scope: .text))
            context.insert(new)
            saved = new
        }
        context.delete(item)
        return Answered(name: "الرسالة", answer: AnswerOption.notMoneyCategory, count: 1) {
            if let saved { context.delete(saved) }
            let restored = TransactionItem(date: copy.date, amount: Money(halalas: copy.amount), kind: .unknown, bucket: .ignored, category: copy.category, counterparty: "")
            restored.rawText = copy.text
            restored.needsReview = true
            context.insert(restored)
        }
    }

    /// Deletes every saved answer that speaks for this shop or person, and returns them.
    @discardableResult
    private static func forget(_ key: LearningKey, context: ModelContext) -> [MerchantRule] {
        let old = ((try? context.fetch(FetchDescriptor<MerchantRuleItem>())) ?? []).filter { $0.rule.matches(key) }
        let rules = old.map(\.rule)
        old.forEach { context.delete($0) }
        return rules
    }

    /// Money received for someone else (e.g. they send it and you pay their installment):
    /// the payment that went out close to it, for about the same amount.
    private static func payment(for item: TransactionItem, in all: [TransactionItem]) -> TransactionItem? {
        let window: TimeInterval = 24 * 3600
        return all
            .filter { $0.persistentModelID != item.persistentModelID && $0.kind.direction == .outflow }
            .filter { abs($0.date.timeIntervalSince(item.date)) <= window && abs($0.amountHalalas - item.amountHalalas) <= 100 }
            .min { abs($0.date.timeIntervalSince(item.date)) < abs($1.date.timeIntervalSince(item.date)) }
    }

    /// What this person's last answered transfer was, to offer it first.
    static func lastAnswer(for item: TransactionItem, in transactions: [TransactionItem]) -> AnswerOption? {
        guard let key = item.learningKey, key.isPerson else { return nil }
        guard let last = transactions.first(where: {
            !$0.needsReview && $0.persistentModelID != item.persistentModelID && $0.learningKey == key
        }) else { return nil }
        let title = AnswerOption.title(category: last.category, bucket: last.bucket, kind: last.kind)
        return AnswerOption(title, category: last.category, last.bucket)
    }

    /// Earlier versions filed purchases from unknown shops as "أخرى" without asking.
    /// Puts those in the inbox once, so the person can say what they were.
    static func askAboutOldGuesses(context: ModelContext, defaults: UserDefaults = .standard) {
        let flag = "askedAboutOldGuesses"
        guard !defaults.bool(forKey: flag) else { return }
        let categorizer = categorizer(in: context)
        for item in (try? context.fetch(FetchDescriptor<TransactionItem>())) ?? []
        where (item.kind == .purchase || item.kind == .onlinePurchase) && item.bucket == .daily && item.category == "أخرى" {
            if let key = item.learningKey, categorizer.learned(key) == nil { item.needsReview = true }
        }
        defaults.set(true, forKey: flag)
    }
}
