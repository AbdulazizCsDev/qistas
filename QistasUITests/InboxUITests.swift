import XCTest

/// Taps through the inbox with made-up messages, and keeps a picture of each step.
final class InboxUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func picture(_ name: String) {
        // Let sheets and rows finish moving.
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testAnsweringTeachesTheApp() {
        let app = launch("-demo")
        let inbox = app.tabBars.buttons["الرسايل"]
        XCTAssertTrue(inbox.waitForExistence(timeout: 20))
        inbox.tap()
        XCTAssertTrue(app.staticTexts["question"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["NOOR STORE"].firstMatch.exists)
        picture("1-question")

        app.buttons["بقالة"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["confirmation"].label.contains("عمليتين"), "the two earlier ones were filed too")
        picture("2-answered")

        // Next question: the transfer, then the unreadable one.
        XCTAssertTrue(app.buttons["رجّع لي حصته"].waitForExistence(timeout: 5))
        picture("3-transfer")
        app.buttons["رجّع لي حصته"].tap()

        XCTAssertTrue(app.buttons["ملابس"].waitForExistence(timeout: 5))
        picture("4-unreadable")
        app.buttons["ملابس"].tap()

        XCTAssertTrue(app.staticTexts["question"].waitForNonExistence(timeout: 5))
        picture("5-sorted")
        app.buttons["وين راحت"].tap()
        picture("6-by-category")
        app.buttons["بالوقت"].tap()

        // Correcting one later.
        app.staticTexts["NOOR STORE"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["غيّر الجواب"].waitForExistence(timeout: 5))
        picture("7-correct")
        app.buttons["إغلاق"].tap()

        // The salary message alone is enough for the month to show.
        app.tabBars.buttons["هالأسبوع"].tap()
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 5))
        picture("8-month")
    }

    func testEmptyInboxShowsHowToStart() {
        let app = launch("-demoEmpty")
        XCTAssertTrue(app.buttons["خلّها تدخل لحالها"].waitForExistence(timeout: 20))
        picture("9-empty")
        app.buttons["خلّها تدخل لحالها"].tap()
        XCTAssertTrue(app.buttons["إغلاق"].waitForExistence(timeout: 5))
        picture("10-setup")
        app.buttons["إغلاق"].tap()
        app.buttons["الصق رسايل عندك"].tap()
        XCTAssertTrue(app.textViews["pasteField"].waitForExistence(timeout: 5))
        picture("11-paste")
    }

    // MARK: - The week and the obligations

    func testWeekLeftoverAndObligations() {
        let app = launch("-demoWeeks")
        let home = app.tabBars.buttons["هالأسبوع"]
        XCTAssertTrue(home.waitForExistence(timeout: 20), "step 1")
        home.tap()

        let question = app.staticTexts["leftoverQuestion"]
        XCTAssertTrue(question.waitForExistence(timeout: 5), "step 2")
        let week = app.staticTexts["weekLeft"]
        let before = number(week.label)
        let leftover = number(question.label)
        XCTAssertGreaterThan(leftover, 0)
        XCTAssertLessThan(app.buttons["أقدر أشتريه؟"].frame.maxY, app.tabBars.firstMatch.frame.minY, "the button is above the tab bar")
        picture("20-week-question")

        // To savings: this week stays the same. Undone, then to this week: exactly that much more.
        app.buttons["للادخار"].tap()
        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5), "step 3")
        XCTAssertFalse(question.exists)
        XCTAssertEqual(number(week.label), before)
        picture("21-to-savings")
        app.buttons["تراجع"].tap()
        XCTAssertTrue(question.waitForExistence(timeout: 5), "step 4")
        app.buttons["زيدها على هالأسبوع"].tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 5), "step 5")
        XCTAssertLessThanOrEqual(abs(number(week.label) - before - leftover), 1)
        XCTAssertTrue(app.staticTexts["confirmation"].waitForNonExistence(timeout: 15), "step 6")
        picture("22-home")

        app.buttons["source"].tap()
        let later = app.buttons["source-later"]
        XCTAssertTrue(later.waitForExistence(timeout: 5), "step 7")
        picture("23-source")
        later.tap()
        XCTAssertTrue(app.navigationBars["أسابيع الشهر"].waitForExistence(timeout: 5), "step 7b")
        picture("23-weeks")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["إغلاق"].waitForExistence(timeout: 5), "step 7c")
        app.buttons["إغلاق"].tap()

        // The gym was paid under another word. One tap stops it from counting twice.
        app.tabBars.buttons["الالتزامات"].tap()
        let gym = app.buttons["obligation-النادي"]
        XCTAssertTrue(gym.waitForExistence(timeout: 5), "step 8")
        XCTAssertTrue(app.buttons["unmatched"].exists, "step 9")
        picture("24-obligations")
        gym.tap()
        let yes = app.buttons["linkLikely"]
        picture("25-obligation")
        XCTAssertTrue(yes.waitForExistence(timeout: 5), "step 10")
        yes.tap()
        XCTAssertTrue(yes.waitForNonExistence(timeout: 5), "step 11")
        picture("26-linked")
        app.buttons["إغلاق"].tap()
        XCTAssertTrue(app.buttons["unmatched"].waitForNonExistence(timeout: 5), "step 12")

        app.buttons["obligation-النت"].tap()
        app.buttons["دفعته، وما له رسالة"].tap()
        XCTAssertTrue(app.buttons["تراجع، ما دفعته كامل للحين"].waitForExistence(timeout: 5), "step 13")
        app.buttons["إغلاق"].tap()
        XCTAssertTrue(app.buttons["obligation-النت"].waitForExistence(timeout: 5), "step 14")
        picture("27-obligations-after")
    }

    func testAffordUsesTheWeek() {
        let app = launch("-demoWeeks")
        let home = app.tabBars.buttons["هالأسبوع"]
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        home.tap()
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 5))
        let left = number(app.staticTexts["weekLeft"].label)
        app.buttons["أقدر أشتريه؟"].tap()
        type(left + 100, in: app)
        XCTAssertEqual(number(app.staticTexts["price"].label), left + 100)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "ياخذ من الأسابيع الجاية")).firstMatch.waitForExistence(timeout: 5))
        picture("28-afford")
    }

    private func type(_ amount: Int, in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["key-5"].waitForExistence(timeout: 5), "keys")
        for digit in String(amount) { app.buttons["key-\(digit)"].tap() }
    }

    // MARK: - The drawn month

    /// The month in the design, on its own fixed day. What the drawing says, the app says.
    func testTheDesignedMonth() {
        let app = launch("-demoHome")
        let left = app.staticTexts["weekLeft"]
        XCTAssertTrue(left.waitForExistence(timeout: 20))
        // The water settles first.
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(number(left.label), 570)
        XCTAssertEqual(number(app.staticTexts["todayLeft"].label), 120)
        XCTAssertTrue(app.buttons["day-ثلاثاء"].label.contains("136"), app.buttons["day-ثلاثاء"].label)
        picture("50-home")

        // Where it came from, and what is behind one branch.
        app.buttons["source"].tap()
        XCTAssertTrue(app.buttons["source-before"].waitForExistence(timeout: 5), "source")
        for (place, amount) in [("obligations", "2,800"), ("savings", "1,000"), ("before", "1,340"), ("later", "1,950")] {
            XCTAssertTrue(app.buttons["source-\(place)"].label.contains(amount), app.buttons["source-\(place)"].label)
        }
        picture("51-source")
        app.buttons["source-before"].tap()
        XCTAssertTrue(app.staticTexts["spanTotal"].waitForExistence(timeout: 5), "branch")
        XCTAssertEqual(number(app.staticTexts["spanTotal"].label), 1340)
        picture("52-before")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["source-obligations"].waitForExistence(timeout: 5), "back")
        app.buttons["source-obligations"].tap()
        XCTAssertTrue(app.buttons["obligation-السكن"].waitForExistence(timeout: 5), "obligations branch")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["إغلاق"].waitForExistence(timeout: 5), "back again")
        app.buttons["إغلاق"].tap()

        // A wrong payment: found by its day, seen before it changes, and taken back.
        XCTAssertTrue(app.buttons["day-أحد"].waitForExistence(timeout: 5), "home")
        app.buttons["day-أحد"].tap()
        let payment = app.buttons["payment-92"]
        XCTAssertTrue(payment.waitForExistence(timeout: 5), "day")
        picture("53-day")
        payment.tap()
        XCTAssertTrue(app.buttons["fix-leave"].waitForExistence(timeout: 5), "fix")
        picture("54-fix")
        app.buttons["fix-leave"].tap()
        XCTAssertTrue(app.staticTexts["fix-effect"].waitForExistence(timeout: 5), "effect")
        XCTAssertEqual(number(app.staticTexts["fix-effect"].label), 662)
        picture("55-fix-effect")
        app.buttons["fix-confirm"].tap()
        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5), "done")
        XCTAssertFalse(payment.exists)
        app.buttons["تراجع"].tap()
        XCTAssertTrue(payment.waitForExistence(timeout: 5), "taken back")
        app.buttons["إغلاق"].tap()
        XCTAssertEqual(number(left.label), 570)

        app.buttons["أقدر أشتريه؟"].tap()
        picture("56-afford-empty")
        type(250, in: app)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "320")).firstMatch.waitForExistence(timeout: 5), "320 left")
        picture("57-afford")
        app.buttons["إغلاق"].tap()

        app.tabBars.buttons["الالتزامات"].tap()
        XCTAssertTrue(app.staticTexts["obligationsLeft"].waitForExistence(timeout: 5), "obligations")
        XCTAssertEqual(number(app.staticTexts["obligationsLeft"].label), 680)
        XCTAssertEqual(number(app.staticTexts["obligationsPaid"].label), 2120)
        picture("58-obligations")
        app.tabBars.buttons["الرسايل"].tap()
        picture("59-inbox")
        app.tabBars.buttons["الخطة"].tap()
        picture("60-plan")
    }

    /// The weeks that are harder to draw: spent over, the last day, large amounts, large text.
    func testHarderWeeks() {
        var app = launch("-demoHome", "-spend", "700")
        XCTAssertTrue(app.staticTexts["weekOver"].waitForExistence(timeout: 20), "over")
        XCTAssertEqual(number(app.staticTexts["weekOver"].label), 130)
        picture("80-over")
        app.buttons["source"].tap()
        XCTAssertTrue(app.buttons["source-later"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["source-later"].label.contains("1,820"), app.buttons["source-later"].label)
        picture("81-over-source")
        app.buttons["إغلاق"].tap()
        app.buttons["أقدر أشتريه؟"].tap()
        type(100, in: app)
        picture("82-over-afford")

        app = launch("-demoHome", "-on", "9")
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 20), "last day")
        XCTAssertEqual(number(app.staticTexts["todayLeft"].label), 570)
        picture("83-last-day")

        app = launch("-demoHome", "-spend", "3400")
        XCTAssertTrue(app.staticTexts["weekOver"].waitForExistence(timeout: 20), "month over")
        picture("84-month-over")
        app.buttons["source"].tap()
        XCTAssertTrue(app.buttons["source-before"].waitForExistence(timeout: 5))
        picture("85-month-over-source")

        app = launch("-demoHome", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 20), "large text")
        picture("86-large-text")
        app.buttons["source"].tap()
        XCTAssertTrue(app.buttons["source-before"].waitForExistence(timeout: 5))
        picture("87-large-text-source")
    }

    // MARK: - A payment nobody planned

    /// A big payment: what it did, where it could come from, the choice, what changed, and undo.
    func testCoveringASurprise() {
        let app = launch("-demoHome", "-dentist", "300")
        let left = app.staticTexts["weekLeft"]
        XCTAssertTrue(left.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(number(left.label), 270)
        XCTAssertEqual(number(app.staticTexts["weekBefore"].label), 570)
        XCTAssertLessThan(app.buttons["cover"].frame.maxY, app.tabBars.firstMatch.frame.minY, "the button is above the tab bar")
        XCTAssertLessThan(app.descendants(matching: .any)["surprise"].firstMatch.frame.maxY, left.frame.minY, "nothing covers what happened")
        picture("90-surprise")

        app.buttons["cover"].tap()
        XCTAssertTrue(app.buttons["cover-laterWeeks"].waitForExistence(timeout: 5), "places")
        XCTAssertTrue(app.buttons["cover-laterWeeks"].label.contains("1,650"), app.buttons["cover-laterWeeks"].label)
        XCTAssertTrue(app.buttons["cover-week"].label.contains("270"), app.buttons["cover-week"].label)
        XCTAssertTrue(app.staticTexts["effect-الجاي"].label.contains("770"), app.staticTexts["effect-الجاي"].label)
        picture("91-cover")
        app.buttons["cover-savings"].tap()
        XCTAssertTrue(app.staticTexts["effect-ادخارك"].label.contains("700"), app.staticTexts["effect-ادخارك"].label)
        picture("92-cover-savings")
        app.buttons["cover-laterWeeks"].tap()
        app.buttons["cover-confirm"].tap()

        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5), "covered")
        XCTAssertEqual(number(left.label), 570)
        XCTAssertFalse(app.buttons["cover"].exists, "asked once")
        picture("93-covered")

        app.buttons["changes"].tap()
        let next = app.staticTexts["changed-الأسبوع الجاي"]
        XCTAssertTrue(next.waitForExistence(timeout: 5), "changes")
        XCTAssertTrue(next.label.contains("910") && next.label.contains("770"), next.label)
        picture("94-changes")

        // Another choice from the same page, and back.
        app.buttons["change-300"].tap()
        XCTAssertTrue(app.buttons["cover-savings"].waitForExistence(timeout: 5), "change")
        app.buttons["cover-savings"].tap()
        app.buttons["cover-confirm"].tap()
        let savings = app.staticTexts["changed-ادخار الشهر"]
        XCTAssertTrue(savings.waitForExistence(timeout: 5), "savings now")
        XCTAssertFalse(next.exists)
        picture("95-changes-savings")
        app.buttons["تراجع"].tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5), "back to the weeks")
        app.buttons["إغلاق"].tap()

        app.buttons["source"].tap()
        XCTAssertTrue(app.buttons["source-covered"].waitForExistence(timeout: 5), "source")
        XCTAssertTrue(app.buttons["source-later"].label.contains("1,650"), app.buttons["source-later"].label)
        picture("96-source-covered")
        app.buttons["إغلاق"].tap()
        app.buttons["day-أربعاء"].tap()
        XCTAssertTrue(app.buttons["payment-300"].waitForExistence(timeout: 5), "day")
        picture("97-day-covered")
        app.buttons["payment-300"].tap()
        XCTAssertTrue(app.buttons["fix-cover"].waitForExistence(timeout: 5), "payment")
        picture("98-payment-covered")
    }

    /// The fund: started for the next salary, and in a month that has it.
    func testTheSurpriseFund() {
        var app = launch("-demoHome")
        let left = app.staticTexts["weekLeft"]
        XCTAssertTrue(left.waitForExistence(timeout: 20))
        app.tabBars.buttons["الخطة"].tap()
        let open = app.buttons["openFund"]
        for _ in 0..<6 where !(open.exists && open.isHittable) { app.swipeUp() }
        open.tap()
        XCTAssertTrue(app.sliders["fundSlider"].waitForExistence(timeout: 5), "fund")
        app.sliders["fundSlider"].adjust(toNormalizedSliderPosition: 0.2)
        let amount = number(app.staticTexts["fundAmount"].label)
        XCTAssertGreaterThan(amount, 0)
        picture("100-fund-start")
        app.buttons["fundSave"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5), "saved")
        XCTAssertEqual(number(open.label), amount)
        picture("101-plan-fund")
        app.tabBars.buttons["هالأسبوع"].tap()
        XCTAssertEqual(number(left.label), 570, "this month stays as it is")

        app = launch("-demoHome", "-fund", "550", "-dentist", "300")
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 20))
        XCTAssertEqual(number(app.staticTexts["weekBefore"].label), 395)
        app.buttons["cover"].tap()
        XCTAssertTrue(app.buttons["cover-fund"].waitForExistence(timeout: 5), "fund is offered")
        picture("102-cover-fund")
        app.buttons["cover-confirm"].tap()
        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5))
        XCTAssertEqual(number(app.staticTexts["weekLeft"].label), 395)
        picture("103-covered-fund")
        app.buttons["source"].tap()
        XCTAssertTrue(app.buttons["source-surprises"].waitForExistence(timeout: 5), "branch")
        app.buttons["source-surprises"].tap()
        XCTAssertTrue(app.staticTexts["fundBalance"].waitForExistence(timeout: 5), "balance")
        XCTAssertEqual(number(app.staticTexts["fundBalance"].label), 250)
        picture("104-fund")

        // It has less than the payment, so the rest is asked about.
        app = launch("-demoHome", "-fund", "220", "-dentist", "300", "-night")
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        picture("105-surprise-night")
        app.buttons["cover"].tap()
        XCTAssertTrue(app.buttons["cover-fund"].waitForExistence(timeout: 5))
        picture("106-split-night")
        app.buttons["cover-confirm"].tap()
        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5))
        app.buttons["changes"].tap()
        XCTAssertTrue(app.staticTexts["changed-المفاجآت"].waitForExistence(timeout: 5))
        picture("107-changes-night")
    }

    /// A payment bigger than what the week had left, with large text too.
    func testASurpriseBiggerThanTheWeek() {
        var app = launch("-demoHome", "-dentist", "700")
        XCTAssertTrue(app.staticTexts["weekOver"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        XCTAssertLessThan(app.buttons["cover"].frame.maxY, app.tabBars.firstMatch.frame.minY, "the button is above the tab bar")
        picture("110-over")
        app.buttons["cover"].tap()
        XCTAssertTrue(app.buttons["cover-savings"].waitForExistence(timeout: 5))
        picture("111-over-cover")
        app.buttons["إغلاق"].tap()
        app.buttons["changes"].tap()
        XCTAssertTrue(app.staticTexts["changed-الأسبوع الجاي"].waitForExistence(timeout: 5))
        picture("112-over-changes")

        app = launch("-demoHome", "-dentist", "300", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 20))
        picture("113-large-text")
        app.buttons["cover"].tap()
        XCTAssertTrue(app.buttons["cover-savings"].waitForExistence(timeout: 5))
        picture("114-large-text-cover")
    }

    func testTheDesignedMonthAtNight() {
        let app = launch("-demoHome", "-night")
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        picture("70-home-night")
        app.buttons["source"].tap()
        XCTAssertTrue(app.buttons["source-before"].waitForExistence(timeout: 5))
        picture("71-source-night")
        app.buttons["إغلاق"].tap()
        app.buttons["أقدر أشتريه؟"].tap()
        type(250, in: app)
        picture("72-afford-night")
        app.buttons["إغلاق"].tap()
        app.tabBars.buttons["الالتزامات"].tap()
        picture("73-obligations-night")
        app.tabBars.buttons["الرسايل"].tap()
        picture("74-inbox-night")
    }

    // MARK: - Correcting a payment

    /// Digits can be seen while they are typed, not only after the field is left.
    func testTypedDigitsAreDrawn() {
        let app = launch("-demoWeeks")
        let plan = app.tabBars.buttons["الخطة"]
        XCTAssertTrue(plan.waitForExistence(timeout: 20), "plan")
        plan.tap()
        for (name, typed) in [("amount-الادخار", "75"), ("mainAccount", "4321")] {
            let field = app.textFields[name]
            for _ in 0..<6 where !(field.exists && field.isHittable) { app.swipeUp() }
            XCTAssertTrue(field.waitForExistence(timeout: 5), name)
            field.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "keyboard for \(name)")
            Thread.sleep(forTimeInterval: 1)
            field.typeText(typed)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue((field.value as? String ?? "").contains(typed), "\(name) has \(field.value ?? "")")
            picture("50-" + name)
            XCTAssertGreaterThan(ink(field), 200, "\(name) shows what was typed")
            app.buttons["تم"].firstMatch.tap()
        }
    }

    /// How many pixels of an element differ clearly from its background. The cursor alone is
    /// far fewer than one digit.
    private func ink(_ element: XCUIElement) -> Int {
        guard let image = element.screenshot().image.cgImage else { return 0 }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height)
        guard let context = CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var counts = [Int](repeating: 0, count: 256)
        for pixel in pixels { counts[Int(pixel)] += 1 }
        let background = counts.firstIndex(of: counts.max()!)!
        return pixels.filter { abs(Int($0) - background) > 130 }.count
    }

    /// A big instalment sits on a small bill. From that bill's screen it can go to none,
    /// come back, go to another obligation, or stop being one, and every number follows.
    func testMovingAWronglyLinkedPayment() {
        let app = launch("-demoInstalments")
        let home = app.tabBars.buttons["هالأسبوع"]
        XCTAssertTrue(home.waitForExistence(timeout: 20), "home")
        home.tap()
        let bills = app.tabBars.buttons["الالتزامات"]
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 5), "week")
        let weekBefore = number(app.staticTexts["weekLeft"].label)
        bills.tap()
        let internet = app.buttons["obligation-نت"], phone = app.buttons["obligation-جوال"]
        let payment = app.buttons["payment-480"]
        XCTAssertTrue(internet.waitForExistence(timeout: 5), "internet")
        XCTAssertTrue(internet.label.contains("تأكد"), "a payment far above the bill is pointed out: \(internet.label)")
        XCTAssertTrue(phone.label.contains("500"), "instalments nobody placed do not pay the phone: \(phone.label)")
        picture("40-bills-wrong")

        internet.tap()
        XCTAssertTrue(payment.waitForExistence(timeout: 5), "payment")
        picture("41-obligation")
        payment.tap()
        XCTAssertTrue(app.buttons["link-none"].waitForExistence(timeout: 5), "choices")
        picture("42-choices")

        app.buttons["link-none"].tap()
        XCTAssertTrue(app.staticTexts["confirmation"].waitForExistence(timeout: 5), "none")
        XCTAssertTrue(payment.waitForNonExistence(timeout: 5), "moved away")
        picture("43-none")
        app.buttons["تراجع"].tap()
        XCTAssertTrue(payment.waitForExistence(timeout: 5), "undone")

        payment.tap()
        XCTAssertTrue(app.buttons["link-جوال"].waitForExistence(timeout: 5), "choices again")
        app.buttons["link-جوال"].tap()
        XCTAssertTrue(payment.waitForNonExistence(timeout: 5), "moved to the phone")
        app.buttons["إغلاق"].tap()
        XCTAssertTrue(internet.waitForExistence(timeout: 5), "back home")
        XCTAssertTrue(internet.label.contains("100"), "the internet bill is unpaid again: \(internet.label)")
        XCTAssertTrue(phone.label.contains("480"), "the phone has it: \(phone.label)")
        // Only what is really owed is set aside now, so the week has more.
        XCTAssertTrue(phone.label.contains("20"), "and 20 are left: \(phone.label)")
        picture("44-bills-right")
        home.tap()
        XCTAssertTrue(app.staticTexts["weekLeft"].waitForExistence(timeout: 5), "week again")
        XCTAssertGreaterThan(number(app.staticTexts["weekLeft"].label), weekBefore)
        bills.tap()

        // Too big for the bill: asked first, and nothing moves on cancel.
        phone.tap()
        XCTAssertTrue(payment.waitForExistence(timeout: 5), "on the phone")
        payment.tap()
        XCTAssertTrue(app.buttons["link-نت"].waitForExistence(timeout: 5), "choices third")
        app.buttons["link-نت"].tap()
        XCTAssertTrue(app.buttons["إيه، هذي له"].waitForExistence(timeout: 5), "asked")
        picture("45-too-big")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(app.buttons["إيه، هذي له"].waitForNonExistence(timeout: 5), "cancelled")

        // Not an obligation at all: it becomes ordinary spending.
        let ordinary = app.buttons["notAnObligation"]
        for _ in 0..<3 where !ordinary.isHittable { app.swipeUp() }
        ordinary.tap()
        XCTAssertTrue(app.buttons["ملابس"].waitForExistence(timeout: 5), "grid")
        app.buttons["ملابس"].tap()
        XCTAssertTrue(payment.waitForNonExistence(timeout: 5), "gone from the phone")
        app.buttons["إغلاق"].tap()
        XCTAssertTrue(phone.waitForExistence(timeout: 5), "home at the end")
        XCTAssertTrue(phone.label.contains("500"), "the phone is unpaid: \(phone.label)")
        picture("46-home-end")
    }

    private func number(_ label: String) -> Int {
        Int(label.filter { $0.isASCII && $0.isNumber }) ?? -1
    }
}
