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
        let cycle = salaries.cycle(containing: Date())
        let input = Ledger.input(transactions: all(), cycle: cycle, plan: BudgetPlan(salary: .zero, savingsTarget: .zero, obligations: []), salaries: salaries)
        XCTAssertEqual(input.spending.map(\.amount).sum(), Money(riyals: 135))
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

    private func month(on date: Date) -> Ledger.Month {
        Ledger.month(
            transactions: all(),
            settings: Ledger.settings(in: context),
            obligations: (try? context.fetch(FetchDescriptor<ObligationItem>(sortBy: [SortDescriptor(\.createdAt)]))) ?? [],
            decisions: (try? context.fetch(FetchDescriptor<WeekDecisionItem>())) ?? [],
            now: date
        )
    }

    private func extra(_ month: Ledger.Month) -> Money { month.input.extraIncome.map(\.amount).sum() }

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
            XCTAssertEqual(month.input.cycle.start, date(2026, 12, 24, 0))
            XCTAssertEqual(month.input.spending.map(\.amount).sum(), Money(riyals: 100))
            XCTAssertEqual(extra(month), .zero, "the salary is not counted on top of the plan")
            XCTAssertEqual(Ledger.settings(in: context).salaryHalalas, 500_050)
        }
    }

    func testOlderSalaryAndBonusLeaveThePlanAlone() {
        Ledger.ingest(sms: salary("5000", "24/12/26 01:05"), receivedAt: date(2026, 12, 24), context: context)
        XCTAssertNil(Ledger.ingestOld([salary("4000", "25/11/26 01:05")], context: context).salaryDate)
        Ledger.ingest(sms: salary("2000", "28/12/26 01:05"), receivedAt: date(2026, 12, 28), context: context)
        XCTAssertEqual(Ledger.settings(in: context).salaryHalalas, 500_000)
        let month = month(on: date(2026, 12, 29))
        XCTAssertEqual(month.input.cycle.start, date(2026, 12, 24, 0))
        XCTAssertEqual(extra(month), Money(riyals: 2000))
    }

    func testTransferAnsweredAsSalaryAndUndone() {
        Ledger.settings(in: context).salaryHalalas = 100
        Ledger.ingest(sms: "حوالة محلية واردة بـSR 5000\nلـ1111\nمن6666;شركة تجريبية\n26/12/24 10:00", receivedAt: date(2026, 12, 24), context: context)
        let answered = Ledger.answer(all()[0], with: option("راتبي", .incomingTransfer), reach: .everyTime, context: context)
        XCTAssertEqual(Ledger.settings(in: context).salaryHalalas, 500_000)
        XCTAssertEqual(extra(month(on: date(2026, 12, 24))), .zero)
        answered.undo()
        XCTAssertEqual(Ledger.settings(in: context).salaryHalalas, 100)
    }

    // MARK: - Weeks and obligations

    private func startDecember() {
        let settings = Ledger.settings(in: context)
        settings.savingsTargetHalalas = 100_000
        Ledger.ingest(sms: salary("5200", "24/12/26 01:05"), receivedAt: date(2026, 12, 24), context: context)
        context.insert(ObligationItem(name: "السكن", category: "سكن", amount: Money(riyals: 1000), schedule: .monthly))
        Ledger.startWeeks(context: context, now: date(2026, 12, 24, 9))
    }

    /// 3200 for 32 days: 300 for the first three.
    func testFinishedWeekIsAskedOnceAndEitherAnswerMovesExactlyThatMuch() throws {
        startDecember()
        Ledger.ingest(sms: shop("NOOR STORE", "215", "25/12/26 18:40"), receivedAt: date(2026, 12, 25), context: context)
        XCTAssertEqual(month(on: date(2026, 12, 26)).waiting.count, 0)
        XCTAssertEqual(month(on: date(2026, 12, 26)).weeks.current?.left, Money(riyals: 85))

        let sunday = date(2026, 12, 27, 9)
        let asked = month(on: sunday)
        XCTAssertEqual(asked.waiting.count, 1)

        let saved = Ledger.decide(asked.waiting[0], .savings, now: sunday, context: context)!
        try context.save()
        var after = month(on: sunday)
        XCTAssertEqual(after.waiting.count, 0)
        XCTAssertEqual(after.savedFromWeeks, Money(riyals: 85))
        XCTAssertEqual(after.weeks.current?.allowance, asked.weeks.current?.allowance)

        saved.choiceRaw = LeftoverChoice.nextWeek.rawValue
        after = month(on: sunday)
        XCTAssertEqual(after.savedFromWeeks, .zero)
        XCTAssertEqual(after.weeks.current?.allowance, asked.weeks.current!.allowance + Money(riyals: 85))
    }

    func testWeeksDoNotAskAboutTimeBeforeTheUpdate() {
        startDecember()
        Ledger.settings(in: context).weeksSince = date(2026, 12, 28)
        XCTAssertEqual(month(on: date(2026, 12, 28)).waiting.count, 0)
        XCTAssertEqual(month(on: date(2027, 1, 3)).waiting.count, 1)
    }

    /// The rent was answered "إيجار" and the plan calls it "السكن".
    func testPaymentFiledUnderAnotherWordCanBeLinkedAndUndone() {
        startDecember()
        Ledger.ingest(sms: shop("HOME CO", "1000", "25/12/26 18:40"), receivedAt: date(2026, 12, 25), context: context)
        let payment = all().last!
        Ledger.answer(payment, with: AnswerOption("إيجار", .obligation), reach: .justThis, context: context)
        let before = month(on: date(2026, 12, 25, 20))
        XCTAssertEqual(before.board.committed, Money(riyals: 2000), "counted twice until it is linked")
        XCTAssertEqual(Ledger.likelyPayment(for: before.board.lines[0], in: before, transactions: all()), payment)

        let rent = try! context.fetch(FetchDescriptor<ObligationItem>())[0]
        let linked = Ledger.link(payment, to: rent, reach: .justThis, context: context)
        let after = month(on: date(2026, 12, 25, 20))
        XCTAssertEqual(after.board.committed, Money(riyals: 1000))
        XCTAssertTrue(after.board.lines[0].isDone)
        XCTAssertEqual(after.weeks.leftUntilSalary, before.weeks.leftUntilSalary + Money(riyals: 1000))

        linked.undo()
        XCTAssertEqual(month(on: date(2026, 12, 25, 20)).board.committed, Money(riyals: 2000))
    }

    func testMarkedByHandThenTheMessageArrives() {
        startDecember()
        let rent = try! context.fetch(FetchDescriptor<ObligationItem>())[0]
        Ledger.mark(rent, .paid, now: date(2026, 12, 25))
        XCTAssertEqual(month(on: date(2026, 12, 25)).board.remaining, .zero)
        Ledger.ingest(sms: shop("HOME CO", "1000", "25/12/26 18:40"), receivedAt: date(2026, 12, 25), context: context)
        _ = Ledger.link(all().last!, to: rent, reach: .everyTime, context: context)
        XCTAssertEqual(month(on: date(2026, 12, 26)).board.committed, Money(riyals: 1000))
        XCTAssertEqual(month(on: date(2027, 1, 26)).board.remaining, Money(riyals: 1000), "a new month starts unpaid")
    }

    // MARK: - Correcting which obligation a payment is for

    private func instalment(_ name: String, _ riyals: Int, on day: Date) -> TransactionItem {
        let item = TransactionItem(date: day, amount: Money(riyals: riyals), kind: .onlinePurchase, bucket: .obligation, category: Categorizer.installments, counterparty: name)
        context.insert(item)
        return item
    }

    /// One provider for two obligations: moving one payment leaves the other where he put it.
    func testMovingOneInstalmentLeavesTheOthersAlone() throws {
        startDecember()
        let internet = ObligationItem(name: "نت", category: Categorizer.installments, amount: Money(riyals: 100), schedule: .monthly)
        let phone = ObligationItem(name: "جوال", category: Categorizer.installments, amount: Money(riyals: 500), schedule: .monthly)
        context.insert(internet)
        context.insert(phone)
        let day = date(2026, 12, 25)
        let small = instalment("TABBY", 130, on: day), big = instalment("TABBY", 480, on: day)
        func left(_ obligation: ObligationItem) -> Money { month(on: day).board.lines.first { $0.id == obligation.stableID }!.remaining }

        _ = Ledger.link(small, to: phone, reach: .everyTime, context: context)
        _ = Ledger.link(big, to: internet, reach: .everyTime, context: context)
        XCTAssertEqual(small.obligationID, phone.uid)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<MerchantRuleItem>()), 0, "an instalment teaches nothing about the provider")
        XCTAssertTrue(month(on: day).board.lines.contains { $0.isOver })

        let weekBefore = month(on: day).weeks.leftUntilSalary
        let none = Ledger.setApart(big, context: context)
        XCTAssertEqual(left(internet), Money(riyals: 100), "the bill is unpaid again")
        XCTAssertEqual(left(phone), Money(riyals: 370))
        XCTAssertEqual(month(on: day).weeks.leftUntilSalary, weekBefore - Money(riyals: 100))
        none.undo()
        XCTAssertEqual(big.obligationID, internet.uid)

        // Filing it as ordinary spending moves it alone too.
        Ledger.answer(big, with: option("ملابس"), reach: .everyTime, context: context)
        XCTAssertEqual(small.obligationID, phone.uid)
        XCTAssertEqual(small.bucket, .obligation)
        XCTAssertEqual(left(internet), Money(riyals: 100))
    }

    /// A shop that is not a provider is still learned, under a word that fits it.
    func testLinkingAShopTeachesTheObligationAndNotInstalments() {
        startDecember()
        let internet = ObligationItem(name: "نت", category: Categorizer.installments, amount: Money(riyals: 100), schedule: .monthly)
        context.insert(internet)
        Ledger.ingest(sms: shop("NET CO", "100", "25/12/26 18:40"), receivedAt: date(2026, 12, 25), context: context)
        _ = Ledger.link(all().last!, to: internet, reach: .everyTime, context: context)
        Ledger.ingest(sms: shop("NET CO", "105", "26/01/27 18:40"), receivedAt: date(2027, 1, 26), context: context)
        XCTAssertEqual(Ledger.questions(all()).count, 0)
        XCTAssertTrue(month(on: date(2027, 1, 27)).board.lines.first { $0.id == internet.stableID }!.isDone)
    }
}

/// The screens that explain the numbers. Every name and number here is made up.
@MainActor
final class ExplainTests: XCTestCase {
    func testLeavingAPaymentOutDoesWhatWasShownFirst() throws {
        let container = try ModelContainer(
            for: SharedStore.schema,
            configurations: [ModelConfiguration(schema: SharedStore.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        let context = container.mainContext
        let calendar = Calendar.riyadh
        let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 6, hour: 13))!
        let settings = Ledger.settings(in: context)
        settings.salaryHalalas = 300_000
        for (day, riyals, category) in [(3, 90, "بقالة"), (3, 20, "قهوة"), (5, 40, "قهوة"), (5, 50, "بقالة"), (5, 45, "قهوة")] {
            let date = calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: 12))!
            context.insert(TransactionItem(date: date, amount: Money(riyals: riyals), kind: .purchase, bucket: .daily, category: category, counterparty: "NOOR"))
        }
        let all = try context.fetch(FetchDescriptor<TransactionItem>(sortBy: [SortDescriptor(\.date)]))
        func left(_ ignoring: TransactionItem? = nil) -> Money? {
            Ledger.month(transactions: all, settings: settings, obligations: [], decisions: [], ignoring: ignoring, now: now).picture?.week.left
        }
        let wrong = try XCTUnwrap(all.first { $0.amountHalalas == 9_000 })
        let before = try XCTUnwrap(left()), shown = try XCTUnwrap(left(wrong))
        XCTAssertEqual(shown, before + Money(riyals: 90))

        let result = Ledger.leaveOut(wrong, context: context)
        XCTAssertEqual(left(), shown)
        XCTAssertEqual(all.filter(\.isSpending).count, 4, "only that one")
        result.undo()
        XCTAssertEqual(left(), before)

        // Two coffees were more than one grocery that day.
        let tuesday = calendar.date(from: DateComponents(year: 2027, month: 1, day: 5))!
        XCTAssertEqual(Ledger.biggest(Ledger.spending(all, from: tuesday, to: Day.after(tuesday)))?.category, "قهوة")
    }
}
