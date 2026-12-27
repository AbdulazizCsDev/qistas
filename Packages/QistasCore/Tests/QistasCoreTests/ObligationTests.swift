import XCTest
@testable import QistasCore

/// Sample figures only.
final class ObligationTests: XCTestCase {
    private func sar(_ riyals: Int) -> Money { Money(riyals: riyals) }
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    private func pay(_ id: Int, _ riyals: Int, _ category: String, name: String = "", to chosen: String? = nil) -> ObligationPayment {
        ObligationPayment(id: id, date: day.addingTimeInterval(Double(id)), amount: sar(riyals), category: category, name: name, obligationID: chosen)
    }

    private func due(_ name: String, _ riyals: Int, _ category: String? = nil, mark: ObligationMark.Kind? = nil) -> PlannedObligation {
        PlannedObligation(name: name, category: category ?? name, monthlyAmount: sar(riyals), mark: mark.map { ObligationMark(kind: $0, date: day) })
    }

    private func line(_ name: String, _ board: ObligationBoard) -> ObligationLine { board.lines.first { $0.name == name }! }

    func testPaidAndLeftByName() {
        let board = ObligationBoard(
            obligations: [due("إيجار", 900), due("بنزين", 300), due("جوال", 120)],
            payments: [pay(1, 900, "إيجار"), pay(2, 80, "بنزين"), pay(3, 70, "بنزين")]
        )
        XCTAssertTrue(line("إيجار", board).isDone)
        XCTAssertEqual(line("بنزين", board).remaining, sar(150))
        XCTAssertEqual(line("جوال", board).remaining, sar(120))
        XCTAssertEqual(board.paid, sar(1050))
        XCTAssertEqual(board.remaining, sar(270))
        XCTAssertEqual(board.committed, sar(1320), "paid and left always add up to the total")
    }

    /// Filed under another word, the same rent counts on top of the planned one until it is matched.
    func testPaymentUnderAnotherWordIsShownAndMatchedOnce() {
        let rent = due("السكن", 900)
        let stray = pay(1, 900, "إيجار")
        let before = ObligationBoard(obligations: [rent, due("جوال", 120)], payments: [stray])
        XCTAssertEqual(before.unmatched, [stray])
        XCTAssertEqual(before.committed, sar(1920))
        XCTAssertEqual(before.suggestion(for: stray)?.name, "السكن")

        let after = ObligationBoard(obligations: [rent, due("جوال", 120)], payments: [pay(1, 900, "إيجار", to: "السكن")])
        XCTAssertEqual(after.unmatched, [])
        XCTAssertEqual(after.committed, sar(1020))
    }

    func testNoSuggestionWhenTwoCostTheSame() {
        let stray = pay(1, 100, "شي")
        XCTAssertNil(ObligationBoard(obligations: [due("أ", 100), due("ب", 100)], payments: [stray]).suggestion(for: stray))
    }

    func testCategorySpellingAndNameStillMatch() {
        XCTAssertEqual(ObligationBoard(obligations: [due("ايجار", 900)], payments: [pay(1, 900, "إيجار")]).unmatched, [])
        XCTAssertEqual(ObligationBoard(obligations: [due("نادي", 200, "رياضة")], payments: [pay(1, 200, "نادي")]).unmatched, [])
    }

    func testTwoInstallmentsOfOneKind() {
        let both = [due("تابي", 250, "أقساط"), due("TAMARA", 400, "أقساط")]
        let byName = ObligationBoard(obligations: both, payments: [pay(1, 390, "أقساط", name: "TAMARA CO")])
        XCTAssertEqual(line("تابي", byName).remaining, sar(250))
        XCTAssertEqual(line("TAMARA", byName).recorded, sar(390))

        let byAmount = ObligationBoard(obligations: both, payments: [pay(1, 400, "أقساط", name: "SHOP")])
        XCTAssertTrue(line("TAMARA", byAmount).isDone)
        XCTAssertFalse(line("تابي", byAmount).isDone)

        let together = ObligationBoard(obligations: both, payments: [pay(1, 700, "أقساط", name: "SHOP")])
        XCTAssertEqual(together.remaining, .zero)
        XCTAssertEqual(together.committed, sar(700))
    }

    func testMarks() {
        let cash = ObligationBoard(obligations: [due("إيجار", 900, mark: .paid)], payments: [])
        XCTAssertEqual(cash.paid, sar(900))
        XCTAssertEqual(cash.remaining, .zero)
        // The message turns up later: still one payment, not two.
        XCTAssertEqual(ObligationBoard(obligations: [due("إيجار", 900, mark: .paid)], payments: [pay(1, 900, "إيجار")]).committed, sar(900))
        // The bill was lower than planned.
        let lower = ObligationBoard(obligations: [due("جوال", 120, mark: .settled)], payments: [pay(1, 80, "جوال")])
        XCTAssertEqual(lower.committed, sar(80))
        XCTAssertEqual(lower.remaining, .zero)
    }

    func testHalalasUnderThePlanIsPaid() {
        let payment = ObligationPayment(id: 1, date: day, amount: Money(halalas: 11_950), category: "جوال")
        let board = ObligationBoard(obligations: [due("جوال", 120)], payments: [payment])
        XCTAssertTrue(line("جوال", board).isDone)
        XCTAssertEqual(board.committed, Money(halalas: 11_950))
    }

    func testAMarkFromLastMonthIsForgotten() {
        let cycle = PayCycle(start: day.addingTimeInterval(1000), end: day.addingTimeInterval(9_000_000))
        let plan = BudgetPlan(salary: sar(5000), savingsTarget: .zero, obligations: [due("إيجار", 900, mark: .paid)])
        XCTAssertEqual(MonthInput(cycle: cycle, plan: plan).board.remaining, sar(900))
    }

    /// A monthly meal plan and a restaurant share a word, and must not share an answer.
    func testObligationNamedLikeAnEverydayAnswerCanBeChosen() {
        let own = [AnswerOption("مطعم", .obligation), AnswerOption("مطعم", .obligation), AnswerOption("بنزين", .obligation), AnswerOption("نادي", .obligation)]
        let options = AnswerOption.options(for: .purchase, own: own)
        XCTAssertEqual(options.filter { $0.category == "مطعم" }.map(\.title), ["مطعم (التزام)"])
        XCTAssertEqual(options.filter { $0.category == "بنزين" }.count, 1)
        XCTAssertEqual(options.filter { $0.category == "نادي" }.map(\.title), ["نادي"])
        XCTAssertEqual(Set(options.map(\.id)).count, options.count)
    }
}
