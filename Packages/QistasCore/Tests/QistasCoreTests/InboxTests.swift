import XCTest
@testable import QistasCore

/// Every message, name, number and code here is made up.
final class InboxTests: XCTestCase {
    let parser = RajhiSMSParser()

    func shop(_ name: String, _ amount: String = "35", _ stamp: String = "20/12/26 18:40") -> String {
        "شراء PoS\nعبر:1234;مدى-ابل باي\nبـSAR \(amount)\nلـ\(name)\n\(stamp)"
    }

    /// The same steps the app takes: read each message with what is known so far, then answer.
    struct Inbox {
        var items: [InboxItem<Int>] = []
        var rules: [MerchantRule] = []

        mutating func receive(_ sms: String) {
            let message = RajhiSMSParser().parse(sms) ?? BankMessage(kind: .unknown, amount: MessageText.amount(in: sms) ?? .zero)
            let key = LearningKey(kind: message.kind, counterparty: message.counterparty, rawText: sms)
            let categorizer = Categorizer(userRules: rules)
            var filed = categorizer.categorize(message)
            if message.kind == .unknown, message.amount > .zero, let key, let rule = categorizer.learned(key) {
                filed = Categorization(category: rule.category, bucket: rule.bucket, source: .learned)
            }
            items.append(InboxItem(id: items.count, key: key, category: filed.category, bucket: filed.bucket,
                                   needsAnswer: filed.needsAnswer, hasAmount: message.amount > .zero))
        }

        mutating func answer(_ id: Int, _ category: String, _ bucket: Bucket, _ reach: AnswerReach = .everyTime) {
            let outcome = InboxLearner.answer(id, category: category, bucket: bucket, reach: reach, items: items)
            for changed in outcome.changed {
                items[changed].category = category
                items[changed].bucket = bucket
                items[changed].needsAnswer = false
            }
            if let rule = outcome.learned, let key = items[id].key {
                rules.removeAll { $0.matches(key) }
                rules.append(rule)
            }
        }

        var questions: [[Int]] { InboxLearner.questions(items) }
    }

    // MARK: - The promise: a shop answered once is never asked about again

    func testAnsweredShopIsNeverAskedAgain() {
        var inbox = Inbox()
        inbox.receive(shop("NOOR STORE"))
        XCTAssertEqual(inbox.questions, [[0]])
        inbox.answer(0, "بقالة", .daily)
        for day in 10...28 { inbox.receive(shop("NOOR STORE", "\(day)", "\(day)/12/26 09:00")) }
        XCTAssertEqual(inbox.questions, [])
        XCTAssertTrue(inbox.items.allSatisfy { $0.category == "بقالة" && $0.bucket == .daily })
    }

    func testSameShopStaysKnownWhenItsNameIsWrittenDifferently() {
        var inbox = Inbox()
        inbox.receive(shop("LAYAN MART 1021"))
        inbox.answer(0, "بقالة", .daily)
        // Another branch, another case, a shorter cut, and an online purchase.
        inbox.receive(shop("LAYAN MART 88"))
        inbox.receive(shop("Layan  Mart"))
        inbox.receive(shop("LAYAN MAR"))
        inbox.receive("شراء انترنت بـSR 60\nعبر1234;مدى-ابل باي\nمن1111\nلـLayan Mart\n21/12/26 06:30")
        XCTAssertEqual(inbox.questions, [])
    }

    func testAnswerCoversEarlierUnansweredOnes() {
        var inbox = Inbox()
        inbox.receive(shop("NOOR STORE", "10"))
        inbox.receive(shop("OTHER SHOP", "20"))
        inbox.receive(shop("NOOR STORE", "30", "21/12/26 10:00"))
        XCTAssertEqual(inbox.questions, [[0, 2], [1]], "one question per shop")
        inbox.answer(2, "ملابس", .wish)
        XCTAssertEqual(inbox.questions, [[1]])
        XCTAssertEqual(inbox.items[0].category, "ملابس")
    }

    func testUnknownShopIsAskedAboutAndCountedMeanwhile() {
        var inbox = Inbox()
        inbox.receive(shop("NOOR STORE"))
        XCTAssertEqual(inbox.items[0].bucket, .daily)
        XCTAssertTrue(inbox.items[0].needsAnswer)
    }

    // MARK: - Correcting

    func testCorrectionReplacesTheOldAnswer() {
        var inbox = Inbox()
        inbox.receive(shop("NOOR STORE", "10"))
        inbox.answer(0, "قهوة", .daily)
        inbox.receive(shop("NOOR STORE", "20"))
        inbox.receive(shop("NOOR STORE", "30"))
        inbox.answer(2, "هدايا", .wish, .justThis)
        inbox.answer(1, "بقالة", .daily)
        XCTAssertEqual(inbox.items.map(\.category), ["بقالة", "بقالة", "هدايا"], "one set apart by hand stays")
        XCTAssertEqual(inbox.rules.count, 1)
        inbox.receive(shop("NOOR STORE", "40"))
        XCTAssertEqual(inbox.items[3].category, "بقالة")
    }

    func testCorrectionWinsOverABuiltInName() {
        var inbox = Inbox()
        inbox.receive(shop("RIYADH CAFE"))
        XCTAssertEqual(inbox.items[0].category, "قهوة")
        XCTAssertEqual(inbox.questions, [])
        inbox.answer(0, "مطاعم", .daily)
        inbox.receive(shop("RIYADH CAFE"))
        XCTAssertEqual(inbox.items[1].category, "مطاعم")
    }

    // MARK: - Not catching the wrong shop

    func testShortNameDoesNotCatchOthers() {
        var inbox = Inbox()
        inbox.receive(shop("MAX"))
        inbox.answer(0, "ملابس", .wish)
        inbox.receive(shop("MAXIM TOOL"))
        inbox.receive(shop("CLIMAX"))
        XCTAssertEqual(inbox.questions, [[1], [2]])
    }

    func testShopAnswerDoesNotReachAPersonWithTheSameName() {
        let rule = MerchantRule(keyword: "سالم", category: "حلاقة", bucket: .obligation, scope: .purchase)
        XCTAssertTrue(rule.matches(LearningKey(kind: .purchase, counterparty: "سالم")!))
        XCTAssertFalse(rule.matches(LearningKey(kind: .outgoingTransfer, counterparty: "سالم")!))
    }

    // MARK: - People

    func incoming(_ name: String) -> String { "حوالة محلية واردة بـSR 72\nلـ1111\nمن6666;\(name)\n26/12/22 22:57" }
    func outgoing(_ name: String) -> String { "حوالة محلية صادرة بـSR 31\nمن1111\nلـ6666;\(name)\n26/12/15 22:01" }

    func testPersonIsAskedEachTimeUnlessToldOtherwise() {
        var inbox = Inbox()
        inbox.receive(incoming("فلان بن فلان"))
        inbox.receive(incoming("فلان بن فلان"))
        XCTAssertEqual(inbox.questions, [[0], [1]])
        inbox.answer(0, "قسمة فاتورة", .reimbursement, .justThis)
        XCTAssertEqual(inbox.questions, [[1]])
        inbox.answer(1, "دخل إضافي", .income, .everyTime)
        inbox.receive(incoming("فلان بن فلان"))
        XCTAssertEqual(inbox.questions, [])
        XCTAssertEqual(inbox.items[2].category, "دخل إضافي")
        XCTAssertEqual(inbox.items[0].category, "قسمة فاتورة", "the earlier different answer stays")
    }

    func testPersonAnswerKeepsItsDirectionAndFullName() {
        var inbox = Inbox()
        inbox.receive(outgoing("محمد عبدالله"))
        inbox.answer(0, "مصروف الأهل", .obligation)
        inbox.receive(incoming("محمد عبدالله"))
        inbox.receive(outgoing("محمد عبدالله التجريبي"))
        XCTAssertEqual(inbox.questions, [[1], [2]])
    }

    func testRuleSavedBeforeThisVersionStillWorks() {
        let old = MerchantRule(keyword: "فلان الفلاني", category: "مصروف الأهل", bucket: .obligation)
        XCTAssertTrue(old.matches(LearningKey(kind: .outgoingTransfer, counterparty: "فلان الفلاني")!))
        XCTAssertFalse(old.matches(LearningKey(kind: .incomingTransfer, counterparty: "فلان الفلاني")!),
                       "money received is never filed as an obligation")
        XCTAssertTrue(MerchantRule(keyword: "NOOR STORE", category: "بقالة", bucket: .daily)
            .matches(LearningKey(kind: .purchase, counterparty: "Noor Store")!))
    }

    // MARK: - Messages the parser cannot read

    func wallet(_ amount: String, _ shop: String, _ balance: String) -> String {
        "تمت عملية دفع\nالمبلغ \(amount) ريال\nالمتجر \(shop)\nرصيدك \(balance) ريال"
    }

    func testUnreadableMessageIsLearnedByItsWording() {
        var inbox = Inbox()
        inbox.receive(wallet("45.50", "متجر تجريبي", "900"))
        XCTAssertNil(parser.parse(wallet("45.50", "متجر تجريبي", "900")))
        XCTAssertEqual(inbox.questions, [[0]])
        inbox.answer(0, "ملابس", .wish)
        inbox.receive(wallet("1,200", "متجر تجريبي", "12.75"))
        XCTAssertEqual(inbox.questions, [])
        XCTAssertEqual(inbox.items[1].category, "ملابس")
        inbox.receive(wallet("30", "متجر ثاني", "10"))
        XCTAssertEqual(inbox.questions, [[2]])
    }

    func testUnreadableMessageWithoutAmountIsAlwaysAsked() {
        var inbox = Inbox()
        inbox.receive("تمت عملية من متجر تجريبي")
        inbox.answer(0, "ملابس", .wish)
        inbox.receive("تمت عملية من متجر تجريبي")
        XCTAssertEqual(inbox.questions, [[1]])
    }

    func testLearnedWordingKeepsNoText() throws {
        let key = try XCTUnwrap(LearningKey(kind: .unknown, counterparty: nil, rawText: wallet("45", "متجر تجريبي", "900")))
        XCTAssertFalse(key.name.contains("متجر"))
        XCTAssertEqual(key.name, LearningKey(kind: .unknown, counterparty: nil, rawText: wallet("8", "متجر تجريبي", "1"))?.name)
    }

    func testAmountSkipsBalanceAndFees() {
        XCTAssertEqual(MessageText.amount(in: wallet("45.50", "متجر", "900")), Money(halalas: 4550))
        XCTAssertEqual(MessageText.amount(in: "رصيدك 900 ريال\nدفعت ١٢٫٥٠ ريال".replacingOccurrences(of: "٫", with: ".")), Money(halalas: 1250))
        XCTAssertEqual(MessageText.amount(in: "Paid SAR 1,020.75 at Test Shop. Balance SAR 5"), Money(halalas: 102075))
        XCTAssertNil(MessageText.amount(in: "نراك قريب"))
        XCTAssertEqual(MessageText.direction(of: "تم إيداع 50 ريال"), .inflow)
        XCTAssertEqual(MessageText.direction(of: wallet("1", "م", "2")), .outflow)
    }

    // MARK: - Codes are dropped

    func testSecurityCodesAreRecognised() {
        let codes = [
            "رمز التحقق: 4821 لعملية شراء انترنت بـSAR 120 لدى TEST SHOP",
            "شراء انترنت\nبـSAR 120\nلـTEST SHOP\nOTP: 482100",
            "الرمز 4821 لإتمام حوالة بمبلغ 500 ريال، لا تشاركه مع أحد",
            "كود الدخول\n482190",
            "482190 هو رمز شراء بمبلغ 20 ريال",
            "Your code is 482190 for a purchase of SAR 20",
            "رمز التحقق ٤٨٢١ لعملية شراء بمبلغ SAR 20",
            "الرقم السري لمرة واحدة 9911 لعملية شراء SAR 20",
        ]
        for text in codes {
            XCTAssertTrue(MessageText.isSecurityCode(text), text)
            XCTAssertNil(parser.parse(text), text)
        }
    }

    func testRealMessagesAreNotTakenForCodes() {
        let real = [
            shop("QR CODE CAFE", "1250"), incoming("فلان"), outgoing("فلان"), wallet("45", "متجر", "900"),
            "شراء\nبـSAR 20\nلـTEST SHOP\nرمز العملية 482190",
            "تم خصم 20 ريال، الرمز المرجعي 482190",
        ]
        for text in real { XCTAssertFalse(MessageText.isSecurityCode(text), text) }
    }

    // MARK: - Many old messages at once

    func testSplitsMessagesPastedWithoutBlankLines() {
        let all = [shop("NOOR STORE"), incoming("فلان"), shop("OTHER SHOP", "20"),
                   "تم رفض العملية: الرصيد غير كافٍ.\nالعملية: شراء\nالبطاقة: 3333\nالمبلغ: SAR 17.99\nالحساب: TEST SHOP\nالتاريخ: 21:05 20/12/26",
                   "حوالة داخلية صادرة بـSR 100\nمن1111\nرسوم الرسالة الاختيارية SR 0.57\nلـ7777;فلان\n26/12/25 01:30"]
        XCTAssertEqual(MessageSplitter.split(all.joined(separator: "\n")), all)
        XCTAssertEqual(MessageSplitter.split(all.joined(separator: "\n\n")), all)
        XCTAssertEqual(MessageSplitter.split(all.joined(separator: "\r\n \r\n\r\n")), all)
    }

    func testBlankLineInsideAMessageDoesNotCutIt() {
        let sms = "شراء PoS\nعبر:1234;مدى-ابل باي\n\nبـSAR 24\nلـTHE COFFE\n\n20/12/26 18:40"
        let parts = MessageSplitter.split(sms + "\n\n" + wallet("5", "متجر", "9"))
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parser.parse(parts[0])?.counterparty, "THE COFFE")
    }

    func testPastingTheSameMessagesTwiceAddsNothing() {
        let first = [shop("NOOR STORE"), incoming("فلان"), wallet("5", "متجر", "9"), wallet("5", "متجر", "9")]
        var empty = DuplicateFilter(existing: [])
        XCTAssertEqual(first.filter { empty.isNew($0) }.count, 4)
        var filter = DuplicateFilter(existing: first)
        let again = MessageSplitter.split(first.joined(separator: "\r\n\r\n"))
        XCTAssertEqual(again.filter { filter.isNew($0) }, [])
        XCTAssertTrue(filter.isNew(wallet("5", "متجر", "9")), "a third equal one without a time is a new purchase")
    }

    func testSameMessageTwiceInOnePasteCountsOnce() {
        var filter = DuplicateFilter(existing: [])
        XCTAssertTrue(filter.isNew(shop("NOOR STORE")))
        XCTAssertFalse(filter.isNew(shop("NOOR STORE")))
    }

    func testTwoAutomationsForOneMessageCountOnce() {
        let now = Date()
        let timed = shop("NOOR STORE"), untimed = wallet("5", "متجر", "9")
        let old = now.addingTimeInterval(-86400 * 30)
        XCTAssertTrue(DuplicateFilter.isRepeat(timed, at: now, recorded: [(timed, old)]))
        XCTAssertTrue(DuplicateFilter.isRepeat(untimed, at: now, recorded: [(untimed, now.addingTimeInterval(-2))]))
        XCTAssertFalse(DuplicateFilter.isRepeat(untimed, at: now, recorded: [(untimed, old)]))
        XCTAssertFalse(DuplicateFilter.isRepeat(timed, at: now, recorded: [(shop("NOOR STORE", "36"), now), ("", now)]))
    }

    func testOldMessageKeepsItsOwnYear() throws {
        // On 25 Dec 2026, a transfer from 26 Dec 2025 also reads as "today" the other way round.
        let calendar = Calendar.riyadh
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12))!
        let sms = "حوالة محلية واردة بـSR 72\nلـ1111\nمن6666;فلان\n25/12/26 10:00"
        let m = try XCTUnwrap(parser.parse(sms, enteredAt: now))
        XCTAssertEqual(m.date, calendar.date(from: DateComponents(year: 2025, month: 12, day: 26, hour: 10)))
    }

    // MARK: - The choices

    func testEveryChoiceFitsItsDirection() {
        for kind in [TransactionKind.purchase, .incomingTransfer, .outgoingTransfer] {
            let options = AnswerOption.options(for: kind)
            XCTAssertEqual(Set(options.map(\.title)).count, options.count)
            for option in options { XCTAssertTrue(option.bucket.fits(kind.direction), option.title) }
        }
    }

    func testOwnWordsBecomeChoices() {
        let own = [AnswerOption("نادي", .obligation), AnswerOption("أقساط", .obligation), AnswerOption("مكافأة", .income)]
        let titles = AnswerOption.options(for: .purchase, own: own).map(\.title)
        XCTAssertTrue(titles.contains("نادي"))
        XCTAssertFalse(titles.contains("أقساط"), "already there as قسط")
        XCTAssertFalse(titles.contains("مكافأة"), "income is not a purchase")
    }
}
