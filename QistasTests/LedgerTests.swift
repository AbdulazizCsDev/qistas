import XCTest
import SwiftData
import QistasCore
@testable import Qistas

/// Every message, name and number here is made up.
@MainActor
final class LedgerTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        container = try ModelContainer(
            for: SharedStore.schema,
            configurations: [ModelConfiguration(schema: SharedStore.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
    }

    private func shop(_ name: String, _ amount: String = "35", _ stamp: String = "20/12/26 18:40") -> String {
        "شراء PoS\nعبر:1234;مدى-ابل باي\nبـSAR \(amount)\nلـ\(name)\n\(stamp)"
    }

    private func all() -> [TransactionItem] {
        (try? context.fetch(FetchDescriptor<TransactionItem>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
    }

    private func option(_ title: String, _ kind: TransactionKind = .purchase) -> AnswerOption {
        AnswerOption.options(for: kind).first { $0.title == title }!
    }

    func testAnsweredShopIsNotAskedAgainAndUndoWorks() throws {
        Ledger.ingest(sms: shop("NOOR STORE", "10"), context: context)
        Ledger.ingest(sms: shop("NOOR STORE", "20"), context: context)
        XCTAssertEqual(Ledger.questions(all()).count, 1)

        let answered = Ledger.answer(all()[0], with: option("بقالة"), reach: .everyTime, context: context)
        XCTAssertEqual(answered.count, 2)
        try context.save()
        Ledger.ingest(sms: shop("NOOR STORE", "30"), context: context)
        XCTAssertEqual(Ledger.questions(all()).count, 0)
        XCTAssertEqual(Set(all().map(\.category)), ["بقالة"])

        answered.undo()
        XCTAssertEqual(Ledger.questions(all()).count, 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<MerchantRuleItem>()), 0)
    }

    func testCorrectionKeepsOneRule() throws {
        Ledger.ingest(sms: shop("NOOR STORE"), context: context)
        Ledger.answer(all()[0], with: option("بقالة"), reach: .everyTime, context: context)
        Ledger.answer(all()[0], with: option("ملابس"), reach: .everyTime, context: context)
        let rules = try context.fetch(FetchDescriptor<MerchantRuleItem>())
        XCTAssertEqual(rules.map(\.category), ["ملابس"])
    }

    func testOldMessagesGoInOnce() {
        let text = [shop("NOOR STORE"), shop("OTHER SHOP", "12"), "رمز التحقق: 4821 لعملية شراء بـSAR 120"].joined(separator: "\n\n")
        XCTAssertEqual(Ledger.ingestOld([text], context: context), .init(added: 2, repeated: 0, notMoney: 1))
        XCTAssertEqual(Ledger.ingestOld([text], context: context), .init(added: 0, repeated: 2, notMoney: 1))
        XCTAssertEqual(all().count, 2)
    }

    func testCodeAndRepeatStoreNothing() {
        Ledger.ingest(sms: "رمز التحقق: 4821 لعملية شراء بـSAR 120", context: context)
        XCTAssertEqual(all().count, 0)
        Ledger.ingest(sms: shop("NOOR STORE"), context: context)
        Ledger.ingest(sms: shop("NOOR STORE"), context: context)
        XCTAssertEqual(all().count, 1)
    }

    func testUnreadableMessageCountsAsAnswered() {
        let sms = { (amount: String) in "تمت عملية دفع\nالمبلغ \(amount) ريال\nالمتجر متجر تجريبي" }
        Ledger.ingest(sms: sms("65"), context: context)
        Ledger.answer(all()[0], with: option("ملابس"), reach: .everyTime, context: context)
        Ledger.ingest(sms: sms("70"), context: context)
        let cycle = PayCycle.containing(Date(), payday: 25)
        let activity = Ledger.activity(transactions: all(), cycle: cycle)
        XCTAssertEqual(activity.wishSpent, Money(riyals: 135))
        XCTAssertEqual(Ledger.questions(all()).count, 0)
    }

    func testNotMoneyIsDroppedAndNotAskedAgain() {
        let sms = "عرض خاص، اشتر بمبلغ 100 ريال"
        Ledger.ingest(sms: sms, context: context)
        XCTAssertEqual(all().count, 1)
        let dropped = Ledger.dropAsNotMoney(all()[0], context: context)
        XCTAssertEqual(all().count, 0)
        Ledger.ingest(sms: sms, receivedAt: Date().addingTimeInterval(86400), context: context)
        XCTAssertEqual(all().count, 0)
        dropped.undo()
        XCTAssertEqual(all().first?.rawText, sms)
    }

    func testTrustMoneyAlsoMarksThePayment() {
        Ledger.ingest(sms: "حوالة محلية واردة بـSR 72\nلـ1111\nمن6666;فلان\n26/12/20 10:00", context: context)
        Ledger.ingest(sms: shop("NOOR STORE", "72", "20/12/26 12:00"), context: context)
        let transfer = all().first { $0.kind == .incomingTransfer }!
        Ledger.answer(transfer, with: option("أمانة أسدد عنها", .incomingTransfer), reach: .justThis, context: context)
        XCTAssertEqual(Set(all().map(\.bucket)), [.ignored])
    }
}
