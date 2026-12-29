import XCTest
import SwiftData
import QistasCore
@testable import Qistas

/// The models exactly as the version before the inbox stored them (commit 34398d0).
enum BeforeInbox {
    @Model final class PlanSettings {
        var salaryHalalas: Int = 0
        var payday: Int = 25
        var dailyBudgetHalalas: Int = 0
        var savingsTargetHalalas: Int = 0
        var mainAccount: String = ""
        var savingsAccount: String = ""
        init() {}
    }

    @Model final class ObligationItem {
        var name: String = ""
        var category: String = ""
        var amountHalalas: Int = 0
        var scheduleRaw: String = "monthly"
        var installmentsLeft: Int = 0
        var coversMonths: Int = 1
        var createdAt: Date = Date()
        init() {}
    }

    @Model final class GoalItem {
        var name: String = ""
        var targetHalalas: Int = 0
        var savedHalalas: Int = 0
        var priority: Int = 1
        var createdAt: Date = Date()
        init() {}
    }

    @Model final class TransactionItem {
        var date: Date = Date()
        var amountHalalas: Int = 0
        var feeHalalas: Int = 0
        var kindRaw: String = "manual"
        var bucketRaw: String = "daily"
        var category: String = ""
        var counterparty: String = ""
        var card: String = ""
        var fromAccount: String = ""
        var toAccount: String = ""
        var rawText: String = ""
        var needsReview: Bool = false
        var createdAt: Date = Date()
        init() {}
    }

    @Model final class MerchantRuleItem {
        var keyword: String = ""
        var category: String = ""
        var bucketRaw: String = "daily"
        init() {}
    }

    static let schema = Schema([
        PlanSettings.self, ObligationItem.self, GoalItem.self, TransactionItem.self, MerchantRuleItem.self,
    ])
}

/// The models exactly as version 0.1.0 (8) stored them (commit 5d926a6), before weekly amounts.
enum BeforeWeeks {
    @Model final class PlanSettings {
        var salaryHalalas: Int = 0
        var payday: Int = 25
        var dailyBudgetHalalas: Int = 0
        var savingsTargetHalalas: Int = 0
        var mainAccount: String = ""
        var savingsAccount: String = ""
        init() {}
    }

    @Model final class ObligationItem {
        var name: String = ""
        var category: String = ""
        var amountHalalas: Int = 0
        var scheduleRaw: String = "monthly"
        var installmentsLeft: Int = 0
        var coversMonths: Int = 1
        var createdAt: Date = Date()
        init() {}
    }

    @Model final class GoalItem {
        var name: String = ""
        var targetHalalas: Int = 0
        var savedHalalas: Int = 0
        var priority: Int = 1
        var createdAt: Date = Date()
        init() {}
    }

    @Model final class TransactionItem {
        var date: Date = Date()
        var amountHalalas: Int = 0
        var feeHalalas: Int = 0
        var kindRaw: String = "manual"
        var bucketRaw: String = "daily"
        var category: String = ""
        var counterparty: String = ""
        var card: String = ""
        var fromAccount: String = ""
        var toAccount: String = ""
        var rawText: String = ""
        var needsReview: Bool = false
        var createdAt: Date = Date()
        init() {}
    }

    @Model final class MerchantRuleItem {
        var keyword: String = ""
        var category: String = ""
        var bucketRaw: String = "daily"
        var scopeRaw: String = ""
        init() {}
    }

    static let schema = Schema([
        PlanSettings.self, ObligationItem.self, GoalItem.self, TransactionItem.self, MerchantRuleItem.self,
    ])
}

/// The models exactly as version 0.1.0 (10) stored them (commit 97f91e6), before payments
/// could be carried by something else.
enum BeforeCovers {
    @Model final class PlanSettings {
        var salaryHalalas: Int = 0
        var payday: Int = 25
        var dailyBudgetHalalas: Int = 0
        var savingsTargetHalalas: Int = 0
        var mainAccount: String = ""
        var savingsAccount: String = ""
        var weeksSince: Date?
        init() {}
    }

    @Model final class ObligationItem {
        var name: String = ""
        var category: String = ""
        var amountHalalas: Int = 0
        var scheduleRaw: String = "monthly"
        var installmentsLeft: Int = 0
        var coversMonths: Int = 1
        var createdAt: Date = Date()
        var uid: String = ""
        var markRaw: String = ""
        var markedAt: Date?
        init() {}
    }

    @Model final class GoalItem {
        var name: String = ""
        var targetHalalas: Int = 0
        var savedHalalas: Int = 0
        var priority: Int = 1
        var createdAt: Date = Date()
        init() {}
    }

    @Model final class TransactionItem {
        var date: Date = Date()
        var amountHalalas: Int = 0
        var feeHalalas: Int = 0
        var kindRaw: String = "manual"
        var bucketRaw: String = "daily"
        var category: String = ""
        var counterparty: String = ""
        var card: String = ""
        var fromAccount: String = ""
        var toAccount: String = ""
        var rawText: String = ""
        var needsReview: Bool = false
        var createdAt: Date = Date()
        var obligationID: String = ""
        init() {}
    }

    @Model final class MerchantRuleItem {
        var keyword: String = ""
        var category: String = ""
        var bucketRaw: String = "daily"
        var scopeRaw: String = ""
        init() {}
    }

    @Model final class WeekDecisionItem {
        var weekStart: Date = Date()
        var weekEnd: Date = Date()
        var amountHalalas: Int = 0
        var choiceRaw: String = "savings"
        var decidedAt: Date = Date()
        init() {}
    }

    static let schema = Schema([
        PlanSettings.self, ObligationItem.self, GoalItem.self, TransactionItem.self, MerchantRuleItem.self, WeekDecisionItem.self,
    ])
}

/// What is on the phone now must still open after the update.
@MainActor
final class UpgradeTests: XCTestCase {
    func testStoreFromThePreviousVersionOpens() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("default.store")

        try writeOldStore(at: url)

        let container = try ModelContainer(
            for: SharedStore.schema,
            configurations: [ModelConfiguration(schema: SharedStore.schema, url: url, cloudKitDatabase: .none)]
        )
        let context = container.mainContext
        XCTAssertEqual(try context.fetch(FetchDescriptor<PlanSettings>()).first?.salaryHalalas, 500_000)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ObligationItem>()).first?.name, "إيجار")
        XCTAssertEqual(try context.fetch(FetchDescriptor<GoalItem>()).first?.savedHalalas, 1_000)

        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        Ledger.askAboutOldGuesses(context: context, defaults: defaults)
        let items = try context.fetch(FetchDescriptor<TransactionItem>(sortBy: [SortDescriptor(\.counterparty)]))
        XCTAssertEqual(items.map(\.counterparty), ["NOOR STORE", "OLD ANSWER"])
        XCTAssertEqual(items.map(\.needsReview), [true, false], "a silent guess is asked about, an old answer is not")

        // The answer saved by the old version still works.
        Ledger.ingest(sms: "شراء PoS\nعبر:1234;مدى-ابل باي\nبـSAR 9\nلـOLD ANSWER\n21/12/26 18:40", context: context)
        try context.save()
        let new = try context.fetch(FetchDescriptor<TransactionItem>()).first { $0.amountHalalas == 900 }
        XCTAssertEqual(new?.category, "قهوة")
        XCTAssertEqual(new?.needsReview, false)
    }

    private func writeOldStore(at url: URL) throws {
        let container = try ModelContainer(
            for: BeforeInbox.schema,
            configurations: [ModelConfiguration(schema: BeforeInbox.schema, url: url, cloudKitDatabase: .none)]
        )
        let context = ModelContext(container)
        let settings = BeforeInbox.PlanSettings()
        settings.salaryHalalas = 500_000
        context.insert(settings)
        let rent = BeforeInbox.ObligationItem()
        rent.name = "إيجار"
        context.insert(rent)
        let goal = BeforeInbox.GoalItem()
        goal.savedHalalas = 1_000
        context.insert(goal)
        for (name, category) in [("NOOR STORE", "أخرى"), ("OLD ANSWER", "قهوة")] {
            let item = BeforeInbox.TransactionItem()
            item.kindRaw = TransactionKind.purchase.rawValue
            item.amountHalalas = 1_500
            item.counterparty = name
            item.category = category
            item.rawText = "نص تجريبي \(name)"
            context.insert(item)
        }
        let rule = BeforeInbox.MerchantRuleItem()
        rule.keyword = "OLD ANSWER"
        rule.category = "قهوة"
        context.insert(rule)
        try context.save()
    }

    /// Everything recorded in version 0.1.0 (8) opens with the same amounts, and the new
    /// parts work on it.
    func testStoreFromBeforeWeeksOpensWithEverything() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("default.store")
        let calendar = Calendar.riyadh
        func date(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: month == 12 ? 2026 : 2027, month: month, day: day, hour: 12))! }

        try {
            let old = try ModelContainer(
                for: BeforeWeeks.schema,
                configurations: [ModelConfiguration(schema: BeforeWeeks.schema, url: url, cloudKitDatabase: .none)]
            )
            let context = ModelContext(old)
            let settings = BeforeWeeks.PlanSettings()
            settings.salaryHalalas = 500_000
            settings.payday = 24
            settings.savingsTargetHalalas = 60_000
            settings.savingsAccount = "2222"
            context.insert(settings)
            for (name, category, amount) in [("السكن", "سكن", 90_000), ("بنزين", "بنزين", 30_000)] {
                let item = BeforeWeeks.ObligationItem()
                item.name = name
                item.category = category
                item.amountHalalas = amount
                context.insert(item)
            }
            for (kind, bucket, category, name, amount) in [
                ("salary", "income", "راتب", "", 500_000),
                ("outgoingTransfer", "obligation", "إيجار", "فلان", 90_000),
                ("purchase", "daily", "بقالة", "NOOR STORE", 12_345),
                ("purchase", "wish", "ملابس", "OTHER SHOP", 20_000),
            ] {
                let item = BeforeWeeks.TransactionItem()
                item.date = date(12, 24)
                item.kindRaw = kind
                item.bucketRaw = bucket
                item.category = category
                item.counterparty = name
                item.amountHalalas = amount
                context.insert(item)
            }
            let rule = BeforeWeeks.MerchantRuleItem()
            rule.keyword = "NOOR STORE"
            rule.category = "بقالة"
            rule.scopeRaw = "purchase"
            context.insert(rule)
            try context.save()
        }()

        let container = try ModelContainer(
            for: SharedStore.schema,
            configurations: [ModelConfiguration(schema: SharedStore.schema, url: url, cloudKitDatabase: .none)]
        )
        let context = container.mainContext
        let settings = try XCTUnwrap(try context.fetch(FetchDescriptor<PlanSettings>()).first)
        XCTAssertEqual(settings.payday, 24)
        XCTAssertEqual(settings.savingsAccount, "2222")
        XCTAssertNil(settings.weeksSince)
        XCTAssertEqual(try context.fetch(FetchDescriptor<MerchantRuleItem>()).first?.rule.scope, .purchase)
        let items = try context.fetch(FetchDescriptor<TransactionItem>())
        XCTAssertEqual(items.map(\.amountHalalas).sorted(), [12_345, 20_000, 90_000, 500_000])
        let obligations = try context.fetch(FetchDescriptor<ObligationItem>())
        XCTAssertEqual(obligations.map(\.amountHalalas).sorted(), [30_000, 90_000])

        Ledger.startWeeks(context: context, now: date(12, 28))
        func month(_ now: Date) throws -> Ledger.Month {
            Ledger.month(transactions: items, settings: settings, obligations: obligations, decisions: try context.fetch(FetchDescriptor<WeekDecisionItem>()), now: now)
        }
        var now = try month(date(12, 28))
        // 5000 - 600 saved - (900 + 300 planned + 900 under another word) - 323.45 spent
        XCTAssertEqual(now.weeks.leftUntilSalary, Money(halalas: 197_655))
        XCTAssertEqual(now.waiting.count, 0, "the week before the update is not asked about")

        let rent = try XCTUnwrap(obligations.first { $0.name == "السكن" })
        let payment = try XCTUnwrap(items.first { $0.category == "إيجار" })
        _ = Ledger.link(payment, to: rent, reach: .justThis, context: context)
        now = try month(date(12, 28))
        XCTAssertEqual(now.weeks.leftUntilSalary, Money(halalas: 287_655))
        XCTAssertEqual(now.board.lines.filter(\.isDone).map(\.name), ["السكن"])

        let sunday = try month(date(1, 3))
        XCTAssertEqual(sunday.waiting.count, 1)
        Ledger.decide(sunday.waiting[0], .nextWeek, now: date(1, 3), context: context)
        try context.save()
        XCTAssertEqual(try month(date(1, 3)).waiting.count, 0)
    }

    /// The version on the phone now: the same data gives the same numbers, until something
    /// new is chosen.
    func testStoreFromBeforeCoversKeepsItsNumbers() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("default.store")
        func date(_ month: Int, _ day: Int) -> Date { Calendar.riyadh.date(from: DateComponents(year: month == 12 ? 2026 : 2027, month: month, day: day, hour: 12))! }

        try {
            let old = try ModelContainer(
                for: BeforeCovers.schema,
                configurations: [ModelConfiguration(schema: BeforeCovers.schema, url: url, cloudKitDatabase: .none)]
            )
            let context = ModelContext(old)
            let settings = BeforeCovers.PlanSettings()
            settings.salaryHalalas = 500_000
            settings.payday = 24
            settings.savingsTargetHalalas = 60_000
            settings.weeksSince = date(12, 27)
            context.insert(settings)
            for (name, amount) in [("السكن", 90_000), ("بنزين", 30_000)] {
                let item = BeforeCovers.ObligationItem()
                item.name = name
                item.category = name
                item.amountHalalas = amount
                item.uid = "id-\(name)"
                context.insert(item)
            }
            for (day, kind, bucket, category, amount, obligation) in [
                (24, "salary", "income", "راتب", 500_000, ""),
                (24, "outgoingTransfer", "obligation", "إيجار", 90_000, "id-السكن"),
                (24, "purchase", "daily", "بقالة", 12_345, ""),
                (28, "purchase", "wish", "ملابس", 150_000, ""),
            ] {
                let item = BeforeCovers.TransactionItem()
                item.date = date(12, day)
                item.kindRaw = kind
                item.bucketRaw = bucket
                item.category = category
                item.amountHalalas = amount
                item.obligationID = obligation
                context.insert(item)
            }
            let decision = BeforeCovers.WeekDecisionItem()
            decision.weekStart = date(11, 1)
            decision.weekEnd = date(11, 8)
            decision.amountHalalas = 5_000
            context.insert(decision)
            try context.save()
        }()

        let container = try ModelContainer(
            for: SharedStore.schema,
            configurations: [ModelConfiguration(schema: SharedStore.schema, url: url, cloudKitDatabase: .none)]
        )
        let context = container.mainContext
        let settings = try XCTUnwrap(try context.fetch(FetchDescriptor<PlanSettings>()).first)
        let items = try context.fetch(FetchDescriptor<TransactionItem>())
        let obligations = try context.fetch(FetchDescriptor<ObligationItem>())
        let decisions = try context.fetch(FetchDescriptor<WeekDecisionItem>())
        XCTAssertEqual(items.count, 4)
        XCTAssertEqual(decisions.map(\.amountHalalas), [5_000])
        XCTAssertEqual(settings.weeksSince, date(12, 27))
        XCTAssertTrue(items.allSatisfy { !$0.isCoverAnswered && $0.offWeek == .zero && $0.spent == $0.total })

        func month() -> Ledger.Month {
            Ledger.month(transactions: items, settings: settings, obligations: obligations, decisions: decisions, now: date(12, 28))
        }
        let before = month()
        // 5000 - 600 saved - 1200 obligations - 123.45 - 1500
        XCTAssertEqual(before.weeks.leftUntilSalary, Money(halalas: 157_655))
        XCTAssertEqual(before.board.remaining, Money(riyals: 300))
        XCTAssertEqual(before.fund.balance, .zero)
        XCTAssertEqual(before.picture?.surprises, .zero)
        XCTAssertEqual(before.picture?.covered, .zero)
        XCTAssertTrue(try XCTUnwrap(before.weeks.current).left.isNegative)

        // The big one is asked about, and asking alone changes nothing.
        let big = Ledger.toCover(items, in: before)
        XCTAssertEqual(big.map(\.amountHalalas), [150_000])
        let answered = Ledger.cover(big[0], with: CoverChoice(rest: .savings))
        XCTAssertNotEqual(month().weeks, before.weeks)
        answered.undo()
        XCTAssertEqual(month().weeks, before.weeks)
        XCTAssertEqual(Ledger.toCover(items, in: month()).count, 1)
        try context.save()
    }
}
