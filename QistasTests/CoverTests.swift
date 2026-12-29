import XCTest
import SwiftData
import QistasCore
@testable import Qistas

/// What carries a payment, on the month of the design. Every name and number is made up.
@MainActor
final class CoverTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var settings: PlanSettings!
    private var obligation: ObligationItem!

    override func setUp() async throws {
        container = try ModelContainer(
            for: SharedStore.schema,
            configurations: [ModelConfiguration(schema: SharedStore.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        settings = Ledger.settings(in: context)
        settings.salaryHalalas = 800_000
        settings.savingsTargetHalalas = 100_000
        obligation = ObligationItem(name: "كلها", category: "كلها", amount: sar(2800), schedule: .monthly)
        context.insert(obligation)
        add(day(12, 25), 8000, .income, AnswerOption.salaryCategory, .salary)
        add(day(12, 30), 1340)
        for hour in 9...12 { add(day(1, 4, hour), 85) }
    }

    private func sar(_ riyals: Int) -> Money { Money(riyals: riyals) }
    private func day(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        Calendar.riyadh.date(from: DateComponents(year: month >= 11 ? 2026 : 2027, month: month, day: day, hour: hour))!
    }

    @discardableResult
    private func add(_ date: Date, _ riyals: Int, _ bucket: Bucket = .daily, _ category: String = "بقالة", _ kind: TransactionKind = .purchase) -> TransactionItem {
        let item = TransactionItem(date: date, amount: sar(riyals), kind: kind, bucket: bucket, category: category, counterparty: "DEMO")
        context.insert(item)
        return item
    }

    private var all: [TransactionItem] { try! context.fetch(FetchDescriptor<TransactionItem>(sortBy: [SortDescriptor(\.date, order: .reverse)])) }
    private var now: Date { day(1, 6, 13) }
    private func month(_ now: Date? = nil) -> Ledger.Month {
        Ledger.month(transactions: all, settings: settings, obligations: [obligation], decisions: [], now: now ?? self.now)
    }
    private func options(_ item: TransactionItem, _ now: Date? = nil) -> CoverOptions {
        CoverOptions(item: item, transactions: all, settings: settings, obligations: [obligation], decisions: [], now: now ?? self.now)
    }
    /// Set in the month before, so this month has it.
    private func startFund(_ riyals: Int) { settings.fundSettings = [.init(monthStart: day(11, 25, 0), amount: sar(riyals))] }

    func testEachPlaceShowsWhatItWillReallyDo() throws {
        let dentist = add(day(1, 6), 300, .daily, "أسنان")
        XCTAssertEqual(month().picture?.week.left, sar(270))
        XCTAssertEqual(Ledger.toCover(all, in: month()), [dentist])

        let choices = options(dentist)
        XCTAssertEqual(choices.base.picture?.week.left, sar(570))
        XCTAssertEqual(choices.first.rest, .laterWeeks)
        for (source, left, later, savings) in [(CoverSource.week, 270, [910, 1040], 1000), (.laterWeeks, 570, [770, 880], 1000), (.savings, 570, [910, 1040], 700)] {
            XCTAssertTrue(choices.canCarry(source, usingFund: false))
            let shown = choices.month(with: choices.choice(source, usingFund: false))
            let answered = Ledger.cover(dentist, with: choices.choice(source, usingFund: false))
            let real = month()
            XCTAssertEqual(real.weeks, shown.weeks, "what was shown is what happens")
            XCTAssertEqual(real.picture, shown.picture)
            XCTAssertEqual(real.picture?.week.left, sar(left))
            XCTAssertEqual(real.laterWeeks.map(\.allowance), later.map(sar))
            XCTAssertEqual(real.picture?.savings, sar(savings))
            XCTAssertEqual(Ledger.toCover(all, in: real), [], "asked once")
            answered.undo()
            XCTAssertEqual(month().picture?.week.left, sar(270))
            XCTAssertEqual(Ledger.toCover(all, in: month()), [dentist])
        }
    }

    func testTheWeekListAddsUpToTheHomeScreen() throws {
        let dentist = add(day(1, 6), 300)
        Ledger.cover(dentist, with: CoverChoice(rest: .laterWeeks))
        let week = try XCTUnwrap(month().weeks.current)
        let items = Ledger.spending(all, from: week.start, to: week.end)
        XCTAssertEqual(items.map(\.spent).sum(), week.spent)
        XCTAssertEqual(items.map(\.offWeek).sum(), sar(300))

        let changes = WeekChanges(month())
        XCTAssertEqual(changes.weeks.map(\.was), [910, 1040].map(sar))
        XCTAssertEqual(changes.weeks.map(\.now), [770, 880].map(sar))
    }

    func testSpendingOverShowsWhatTheLaterWeeksLost() {
        add(day(1, 6), 700)
        let changes = WeekChanges(month())
        XCTAssertEqual(changes.weeks.map(\.was), [910, 1040].map(sar))
        XCTAssertEqual(changes.weeks.map(\.now).sum(), sar(1820))
        XCTAssertEqual(changes.savings.was, changes.savings.now)
    }

    func testTheFundPaysAllOfItOrWhatItHas() {
        startFund(550)
        let dentist = add(day(1, 6), 300)
        XCTAssertEqual(month().picture?.week.allowance, sar(735))
        var choices = options(dentist)
        XCTAssertTrue(choices.fundIsEnough)
        XCTAssertTrue(choices.first.usesFund)
        Ledger.cover(dentist, with: choices.choice(.laterWeeks, usingFund: true))
        XCTAssertEqual(dentist.cover, CoverChoice(fund: sar(300), rest: .week))
        XCTAssertEqual(month().picture?.week.left, sar(395))
        XCTAssertEqual(month().laterWeeks.map(\.allowance), [735, 840].map(sar))
        XCTAssertEqual(month().fund.balance, sar(250))

        let tire = add(day(1, 6, 13), 400)
        choices = options(tire)
        XCTAssertEqual(choices.fundPart, sar(250))
        Ledger.cover(tire, with: choices.choice(.week, usingFund: true))
        XCTAssertEqual(month().fund.balance, .zero)
        XCTAssertEqual(month().picture?.week.left, sar(245))
        XCTAssertEqual(tire.coverText, "250 من المفاجآت و150 من أسبوعها")

        // Changing the first one gives its part back before it is asked again.
        XCTAssertEqual(options(dentist).fundPart, sar(300))
        // Filed as something that is not spending, a payment takes nothing from the fund.
        dentist.bucket = .ignored
        XCTAssertEqual(month().fund.balance, sar(300))
    }

    func testAPlaceWithoutEnoughIsNotOffered() {
        let huge = add(day(1, 6), 2100)
        XCTAssertFalse(options(huge).canCarry(.laterWeeks, usingFund: false))
        XCTAssertFalse(options(huge).canCarry(.savings, usingFund: false))
        XCTAssertEqual(options(huge).first.rest, .week)
        // The last week has none after it, and a finished week already gave its difference.
        let last = add(day(1, 20), 100)
        XCTAssertFalse(options(last, day(1, 20, 13)).canCarry(.laterWeeks, usingFund: false))
        let old = add(day(12, 28), 100)
        XCTAssertFalse(options(old).canCarry(.laterWeeks, usingFund: false))
        XCTAssertTrue(options(old).canCarry(.savings, usingFund: false))
        XCTAssertFalse(Ledger.canCover(add(day(12, 20), 100), in: month()), "last month is over")
    }

    func testStartingTheFundLeavesThisMonthAlone() {
        let before = month()
        Ledger.setFund(sar(450), in: before, settings: settings)
        XCTAssertEqual(month().weeks, before.weeks)
        XCTAssertEqual(month().picture, before.picture)
        XCTAssertEqual(month().fund.next, sar(450))
        XCTAssertEqual(month().comingPlan.plannedSpending, sar(8000 - 2800 - 1000 - 450))

        // A second thought in the same month replaces the first.
        Ledger.setFund(sar(300), in: month(), settings: settings)
        XCTAssertEqual(settings.fundSettings.count, 1)
        let next = month(day(1, 26))
        XCTAssertEqual(next.fund.balance, sar(300))
        XCTAssertEqual(next.picture?.surprises, sar(300))
        Ledger.setFund(.zero, in: next, settings: settings)
        XCTAssertEqual(month(day(1, 26)).fund.balance, sar(300), "stopping keeps what is in it")
        XCTAssertEqual(month(day(2, 26)).fund.balance, sar(300))
        XCTAssertEqual(month(day(2, 26)).fund.fromThisSalary, .zero)

        settings.fundSettings = []
        Ledger.setFund(.zero, in: month(), settings: settings)
        XCTAssertEqual(settings.fundRaw, "")
    }
}
