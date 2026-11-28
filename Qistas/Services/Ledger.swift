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
    ])

    static let container: ModelContainer = {
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Could not open the Qistas store: \(error)")
        }
    }()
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

    static func plan(settings: PlanSettings, obligations: [ObligationItem]) -> BudgetPlan {
        BudgetPlan(
            salary: Money(halalas: settings.salaryHalalas),
            dailyBudget: Money(halalas: settings.dailyBudgetHalalas),
            savingsTarget: Money(halalas: settings.savingsTargetHalalas),
            obligations: obligations.map {
                PlannedObligation(name: $0.name, category: $0.category, monthlyAmount: $0.monthlyShare)
            }
        )
    }

    static func activity(transactions: [TransactionItem], cycle: PayCycle) -> CycleActivity {
        var activity = CycleActivity()
        for transaction in transactions where cycle.contains(transaction.date) {
            let total = transaction.total
            switch transaction.bucket {
            case .obligation:
                activity.obligationPaidByCategory[transaction.category, default: .zero] += total
            case .daily:
                activity.dailySpent += total
            case .wish:
                activity.wishSpent += total
            case .reimbursement:
                activity.dailySpent -= total
            case .income:
                if transaction.kind != .salary { activity.extraIncome += transaction.amount }
            case .savings, .transfer, .review, .ignored:
                break
            }
        }
        return activity
    }

    /// Money moved from the savings account back to the main one during the cycle.
    static func savingsWithdrawn(transactions: [TransactionItem], cycle: PayCycle, settings: PlanSettings) -> Money {
        guard !settings.savingsAccount.isEmpty else { return .zero }
        return transactions
            .filter { cycle.contains($0.date) && $0.kind == .ownAccountsTransfer && $0.fromAccount.hasSuffix(settings.savingsAccount) }
            .map(\.amount)
            .sum()
    }

    /// Parses one bank SMS and stores it. Messages that are not about money (security
    /// notices) are dropped; money messages the parser cannot read are kept for review.
    @discardableResult
    static func ingest(sms: String, receivedAt: Date = Date(), context: ModelContext) -> TransactionItem? {
        let trimmed = sms.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        guard let message = RajhiSMSParser().parse(trimmed, receivedAt: receivedAt) else {
            let looksLikeMoney = ["SAR", "SR", "مبلغ", "بـ"].contains { trimmed.contains($0) }
            guard looksLikeMoney else { return nil }
            let item = TransactionItem(date: receivedAt, amount: .zero, kind: .unknown, bucket: .ignored, category: "رسالة غير مقروءة", counterparty: "")
            item.rawText = trimmed
            item.needsReview = true
            context.insert(item)
            return item
        }

        let rules = (try? context.fetch(FetchDescriptor<MerchantRuleItem>()))?.map(\.rule) ?? []
        let categorization = Categorizer(userRules: rules).categorize(message)

        let item = TransactionItem(
            date: message.date ?? receivedAt,
            amount: message.amount,
            kind: message.kind,
            bucket: categorization.bucket,
            category: categorization.category,
            counterparty: message.counterparty ?? ""
        )
        item.feeHalalas = message.fee.halalas
        item.card = message.card ?? ""
        item.fromAccount = message.fromAccount ?? ""
        item.toAccount = message.toAccount ?? ""
        item.rawText = trimmed
        item.needsReview = categorization.bucket == .review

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

    /// Money received for someone else (e.g. they send it and you pay their installment).
    /// Marks it, and any matching payment close to it, as not counting.
    static func markAsTrust(_ item: TransactionItem, context: ModelContext) {
        item.bucket = .ignored
        item.category = "أمانة"
        item.needsReview = false

        let window: TimeInterval = 24 * 3600
        let low = item.date.addingTimeInterval(-window)
        let high = item.date.addingTimeInterval(window)
        let candidates = (try? context.fetch(FetchDescriptor<TransactionItem>())) ?? []
        let match = candidates
            .filter { $0.persistentModelID != item.persistentModelID }
            .filter { $0.kind.direction == .outflow && $0.date >= low && $0.date <= high }
            .filter { abs($0.amountHalalas - item.amountHalalas) <= 100 }
            .min { abs($0.date.timeIntervalSince(item.date)) < abs($1.date.timeIntervalSince(item.date)) }
        if let match {
            match.bucket = .ignored
            match.category = "أمانة"
            match.needsReview = false
        }
    }

    /// Remembers how to categorize this merchant or person from now on.
    static func remember(_ item: TransactionItem, context: ModelContext) {
        let keyword = item.counterparty.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return }
        let existing = (try? context.fetch(FetchDescriptor<MerchantRuleItem>())) ?? []
        if let rule = existing.first(where: { $0.keyword.caseInsensitiveCompare(keyword) == .orderedSame }) {
            rule.category = item.category
            rule.bucketRaw = item.bucketRaw
        } else {
            context.insert(MerchantRuleItem(keyword: keyword, category: item.category, bucket: item.bucket))
        }
    }
}
