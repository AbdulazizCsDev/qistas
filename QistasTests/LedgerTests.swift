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
        let salaries = Ledger.salaries(all(), settings: nil)
        let activity = Ledger.activity(transactions: all(), cycle: salaries.cycle(containing: Date()), salaries: salaries)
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

    // MARK: - The month follows the salary message

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        Calendar.riyadh.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func salary(_ amount: String, _ stamp: String) -> String { "حوالة واردة راتب\nمبلغ:SAR \(amount)\nالى:1111\n\(stamp)" }

    private func month(on date: Date) -> (cycle: PayCycle, activity: CycleActivity) {
        let salaries = Ledger.salaries(all(), settings: Ledger.settings(in: context))
        let cycle = salaries.cycle(containing: date)
        return (cycle, Ledger.activity(transactions: all(), cycle: cycle, salaries: salaries))
    }

    /// His case: the salary came a day early, and spending from that day is pasted first.
    func testSalaryPastedAfterTheSpendingMovesTheMonth() {
        for payday in [24, 25] {
            for item in all() { context.delete(item) }
            Ledger.settings(in: context).payday = payday
            Ledger.settings(in: context).salaryHalalas = 0

            let spending = Ledger.ingestOld([shop("NOOR STORE", "40", "24/12/26 20:00") + "\n" + shop("OTHER SHOP", "60", "25/12/26 09:00")], context: context)
            XCTAssertNil(spending.salaryDate)
            let paid = Ledger.ingestOld([salary("5000.50", "24/12/26 01:05")], context: context)
            XCTAssertNotNil(paid.salaryDate)

            let month = month(on: date(2026, 12, 25))
            XCTAssertEqual(month.cycle.start, date(2026, 12, 24, 0))
            XCTAssertEqual(month.activity.dailySpent, Money(riyals: 100))
            XCTAssertEqual(month.activity.extraIncome, .zero, "the salary is not counted on top of the plan")
            XCTAssertEqual(Ledger.settings(in: context).salaryHalalas, 500_050)
        }
    }

    func testOlderSalaryAndBonusLeaveThePlanAlone() {
        Ledger.ingest(sms: salary("5000", "24/12/26 01:05"), receivedAt: date(2026, 12, 24), context: context)
        XCTAssertNil(Ledger.ingestOld([salary("4000", "25/11/26 01:05")], context: context).salaryDate)
        Ledger.ingest(sms: salary("2000", "28/12/26 01:05"), receivedAt: date(2026, 12, 28), context: context)
        XCTAssertEqual(Ledger.settings(in: context).salaryHalalas, 500_000)
        let month = month(on: date(2026, 12, 29))
        XCTAssertEqual(month.cycle.start, date(2026, 12, 24, 0))
        XCTAssertEqual(month.activity.extraIncome, Money(riyals: 2000))
    }

    func testTransferAnsweredAsSalaryAndUndone() {
        Ledger.settings(in: context).salaryHalalas = 100
        Ledger.ingest(sms: "حوالة محلية واردة بـSR 5000\nلـ1111\nمن6666;شركة تجريبية\n26/12/24 10:00", receivedAt: date(2026, 12, 24), context: context)
        let answered = Ledger.answer(all()[0], with: option("راتبي", .incomingTransfer), reach: .everyTime, context: context)
        XCTAssertEqual(Ledger.settings(in: context).salaryHalalas, 500_000)
        XCTAssertEqual(month(on: date(2026, 12, 24)).activity.extraIncome, .zero)
        answered.undo()
        XCTAssertEqual(Ledger.settings(in: context).salaryHalalas, 100)
    }
}
