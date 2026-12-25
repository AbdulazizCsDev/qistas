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
}
