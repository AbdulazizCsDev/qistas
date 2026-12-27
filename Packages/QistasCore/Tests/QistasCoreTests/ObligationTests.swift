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

    /// Instalments go by amount only: one provider pays for many things.
    func testInstalmentsMatchByAmountOrNotAtAll() {
        let both = [due("لابتوب", 250, "أقساط"), due("كنبة", 400, "أقساط")]
        let equal = ObligationBoard(obligations: both, payments: [pay(1, 400, "أقساط", name: "TABBY"), pay(2, 90, "أقساط", name: "TABBY")])
        XCTAssertTrue(line("كنبة", equal).isDone)
        XCTAssertEqual(line("لابتوب", equal).remaining, sar(250))
        XCTAssertEqual(equal.unanswered.map(\.id), [2])

        // The only instalment in the plan does not take every instalment there is.
        let one = ObligationBoard(obligations: [due("لابتوب", 250, "أقساط")], payments: [pay(1, 600, "أقساط", name: "TAMARA"), pay(2, 90, "أقساط", name: "TAMARA")])
        XCTAssertEqual(one.remaining, sar(250))
        XCTAssertEqual(one.unmatched.count, 2)
        // Also when an earlier answer filed the provider under the obligation's own word.
        let filed = ObligationBoard(obligations: [due("جوال", 500)], payments: [pay(1, 90, "جوال", name: "TABBY")])
        XCTAssertEqual(filed.remaining, sar(500))
    }

    /// The shape he saw: two obligations saved under "أقساط", one small and one big.
    func testABigPaymentDoesNotHideAnUnpaidBill() {
        let plan = [due("نت", 100, "أقساط"), due("جوال", 500, "أقساط")]
        let board = ObligationBoard(obligations: plan, payments: [pay(1, 300, "أقساط", name: "TAMARA"), pay(2, 130, "أقساط", name: "TABBY"), pay(3, 480, "أقساط", name: "TABBY")])
        XCTAssertEqual(board.remaining, sar(600), "nothing is called paid on a guess")
        XCTAssertEqual(board.unanswered.count, 3)

        // Linked wrongly by hand: it counts, and it is pointed out.
        let wrong = ObligationBoard(obligations: plan, payments: [pay(3, 480, "أقساط", name: "TABBY", to: "نت")])
        XCTAssertTrue(line("نت", wrong).isOver)
        XCTAssertFalse(line("جوال", wrong).isOver)

        // Said to be for none: every bill is unpaid again, and it is not asked about.
        let none = ObligationBoard(obligations: plan, payments: [pay(3, 480, "أقساط", name: "TABBY", to: ObligationPayment.belongsToNone)])
        XCTAssertEqual(none.remaining, sar(600))
        XCTAssertEqual(none.committed, sar(1080))
        XCTAssertEqual(none.unanswered, [])
    }

    func testAPaymentFarAboveTheOnlyObligationOfItsKindIsAskedAbout() {
        XCTAssertEqual(ObligationBoard(obligations: [due("نت", 100)], payments: [pay(1, 480, "نت")]).remaining, sar(100))
        XCTAssertTrue(ObligationBoard(obligations: [due("نت", 100)], payments: [pay(1, 115, "نت")]).lines[0].isDone, "a small rise is fine")
        // A yearly payment is not too big for its monthly share.
        let yearly = PlannedObligation(name: "تأمين", category: "تأمين", monthlyAmount: sar(100), onePayment: sar(1200))
        let paid = ObligationBoard(obligations: [yearly], payments: [pay(1, 1200, "تأمين")])
        XCTAssertTrue(paid.lines[0].isDone)
        XCTAssertFalse(paid.lines[0].isOver)
    }

    func testSubscriptionsOfOneKindGoByAmountThenName() {
        let both = [due("NETFLIX", 60, "اشتراكات"), due("نادي", 200, "اشتراكات")]
        let board = ObligationBoard(obligations: both, payments: [pay(1, 65, "اشتراكات", name: "NETFLIX COM"), pay(2, 200, "اشتراكات", name: "GYM"), pay(3, 30, "اشتراكات", name: "OTHER")])
        XCTAssertEqual(line("NETFLIX", board).recorded, sar(65))
        XCTAssertEqual(line("نادي", board).recorded, sar(200))
        XCTAssertEqual(board.unanswered.map(\.id), [3])
    }

    /// Answered once, the same instalment is known next month, and another amount is not.
    func testTheSameInstalmentIsKnownNextMonth() {
        let start = day.addingTimeInterval(86_400)
        let cycle = PayCycle(start: start, end: start.addingTimeInterval(30 * 86_400))
        let plan = BudgetPlan(salary: sar(5000), savingsTarget: .zero, obligations: [due("جوال", 500)])
        func now(_ id: Int, _ riyals: Int, _ name: String) -> ObligationPayment {
            ObligationPayment(id: id, date: start.addingTimeInterval(3600), amount: sar(riyals), category: "أقساط", name: name, obligationID: "")
        }
        let earlier = [pay(1, 130, "أقساط", name: "TABBY", to: "جوال"), pay(2, 480, "أقساط", name: "TABBY", to: ObligationPayment.belongsToNone)]
        let board = MonthInput(cycle: cycle, plan: plan, payments: earlier + [now(3, 130, "TABBY"), now(4, 480, "TABBY"), now(5, 130, "TAMARA")]).board
        XCTAssertEqual(board.lines[0].parts.map(\.payment), [3])
        XCTAssertEqual(board.unmatched.map(\.id), [4, 5])
        XCTAssertEqual(board.unanswered.map(\.id), [5])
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
