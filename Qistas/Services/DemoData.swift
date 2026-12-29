import Foundation
import SwiftData
import QistasCore

/// Made-up messages in a store that is never saved, for the UI tests and screenshots.
/// It does nothing in the version people install.
enum DemoData {
    #if DEBUG
    private static let mode = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("-demo") }
    #else
    private static let mode: String? = nil
    #endif

    static var isOn: Bool { mode != nil }

    /// Pictures of the night colors, whatever the simulator is set to.
    static let isNight = isOn && ProcessInfo.processInfo.arguments.contains("-night")

    /// "-demoHome" always shows the same day, so its pictures can be compared.
    /// "-on 9" makes it another day of that month, "-spend 700" adds a purchase that day,
    /// "-dentist 300" a payment nobody planned, and "-fund 550" set that aside from its salary.
    static let fixedNow: Date? = mode == "-demoHome" ? day(2027, 1, number(after: "-on") ?? 6, 13) : nil

    private static func number(after name: String) -> Int? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let place = arguments.firstIndex(of: name), place + 1 < arguments.count else { return nil }
        return Int(arguments[place + 1])
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        Calendar.riyadh.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @MainActor
    static func fill(_ context: ModelContext) {
        if mode == "-demoHome" { fillHome(context) }
        if mode == "-demoWeeks" { fillWeeks(context) }
        if mode == "-demoInstalments" { fillInstalments(context) }
        guard mode == "-demo", ((try? context.fetchCount(FetchDescriptor<TransactionItem>())) ?? 0) == 0 else { return }
        let calendar = Calendar.riyadh
        func stamp(_ hoursAgo: Int, yearFirst: Bool = false) -> String {
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: Date().addingTimeInterval(-3600 * Double(hoursAgo)))
            let (year, month, day) = (parts.year! % 100, parts.month!, parts.day!)
            let numbers = yearFirst ? [year, month, day] : [day, month, year]
            return numbers.map { String(format: "%02d", $0) }.joined(separator: "/")
                + String(format: " %02d:%02d", parts.hour!, parts.minute!)
        }
        func shop(_ name: String, _ amount: String, _ hoursAgo: Int) -> String {
            "شراء PoS\nعبر:1234;مدى-ابل باي\nبـSAR \(amount)\nلـ\(name)\n\(stamp(hoursAgo))"
        }
        // So the salary below is on time whatever day this runs.
        Ledger.settings(in: context).payday = calendar.component(.day, from: Date().addingTimeInterval(-3600 * 8))
        let messages = [
            "حوالة واردة راتب\nمبلغ:SAR 5000\nالى:1111\n\(stamp(8))",
            shop("NOOR STORE", "42.50", 1),
            shop("RIYADH CAFE", "19", 2),
            "حوالة محلية واردة بـSR 72\nلـ1111\nمن6666;فلان بن فلان\n\(stamp(3, yearFirst: true))",
            shop("NOOR STORE", "18", 4),
            "تمت عملية دفع\nالمبلغ 65 ريال\nالمتجر متجر تجريبي\nرصيدك 900 ريال",
            shop("RIYADH CAFE", "23", 6),
            shop("NOOR STORE", "31.75", 7),
            "رمز التحقق: 4821 لعملية شراء بـSAR 120",
        ]
        // The ones with no date of their own go after the rest.
        for message in messages { Ledger.ingest(sms: message, receivedAt: Date().addingTimeInterval(-3600 * 5), context: context) }
    }

    /// Two obligations saved under "أقساط", with instalments of one provider for both, and
    /// the big one linked to the small bill.
    @MainActor
    private static func fillInstalments(_ context: ModelContext) {
        guard ((try? context.fetchCount(FetchDescriptor<ObligationItem>())) ?? 0) == 0 else { return }
        let settings = Ledger.settings(in: context)
        let today = Calendar.riyadh.startOfDay(for: Date())
        settings.payday = Calendar.riyadh.component(.day, from: today)
        settings.salaryHalalas = 500_000
        let internet = ObligationItem(name: "نت", category: Categorizer.installments, amount: Money(riyals: 100), schedule: .monthly)
        context.insert(internet)
        context.insert(ObligationItem(name: "جوال", category: Categorizer.installments, amount: Money(riyals: 500), schedule: .monthly))
        for (name, riyals) in [("TAMARA", 300), ("TABBY", 130), ("TABBY", 480)] {
            let item = TransactionItem(
                date: today.addingTimeInterval(Double(riyals)), amount: Money(riyals: riyals), kind: .onlinePurchase,
                bucket: .obligation, category: Categorizer.installments, counterparty: name
            )
            if riyals == 480 { item.obligationID = internet.uid }
            context.insert(item)
        }
        try? context.save()
    }

    /// Twelve days into a salary month: a week that just finished with money left, and
    /// obligations in every state.
    @MainActor
    private static func fillWeeks(_ context: ModelContext) {
        guard ((try? context.fetchCount(FetchDescriptor<ObligationItem>())) ?? 0) == 0 else { return }
        let calendar = Calendar.riyadh
        let today = calendar.startOfDay(for: Date())
        func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today)!.addingTimeInterval(1) }

        let settings = Ledger.settings(in: context)
        settings.payday = calendar.component(.day, from: ago(12))
        settings.salaryHalalas = 600_000
        settings.savingsTargetHalalas = 80_000
        // Only the week that ended in the last seven days is asked about.
        settings.weeksSince = ago(7)

        let rent = ObligationItem(name: "السكن", category: "سكن", amount: Money(riyals: 1200), schedule: .monthly)
        for item in [
            rent,
            ObligationItem(name: "بنزين", category: "بنزين", amount: Money(riyals: 300), schedule: .monthly),
            ObligationItem(name: "النت", category: "نت", amount: Money(riyals: 150), schedule: .monthly),
            ObligationItem(name: "النادي", category: "نادي", amount: Money(riyals: 200), schedule: .monthly),
        ] { context.insert(item) }

        func add(_ days: Int, _ riyals: Int, _ kind: TransactionKind, _ bucket: Bucket, _ category: String, _ name: String) {
            context.insert(TransactionItem(date: ago(days), amount: Money(riyals: riyals), kind: kind, bucket: bucket, category: category, counterparty: name))
        }
        add(12, 6000, .salary, .income, AnswerOption.salaryCategory, "")
        add(12, 1200, .outgoingTransfer, .obligation, "سكن", "فلان بن فلان")
        add(11, 120, .purchase, .obligation, "بنزين", "DEMO FUEL")
        // Filed as something the plan calls by another name.
        add(9, 200, .purchase, .obligation, "رياضة", "DEMO GYM")
        for day in 1...12 { add(day, 60 + day * 3, .purchase, .daily, day % 3 == 0 ? "قهوة" : "بقالة", day % 3 == 0 ? "RIYADH CAFE" : "NOOR STORE") }
        add(0, 24, .purchase, .daily, "قهوة", "RIYADH CAFE")
        try? context.save()
    }

    /// The month in the design: 8,000 in, 2,800 for obligations, 1,000 saved, and 570 of
    /// 910 left on the Wednesday.
    @MainActor
    private static func fillHome(_ context: ModelContext) {
        guard ((try? context.fetchCount(FetchDescriptor<ObligationItem>())) ?? 0) == 0 else { return }
        let settings = Ledger.settings(in: context)
        settings.payday = 25
        settings.salaryHalalas = 800_000
        settings.savingsTargetHalalas = 100_000
        settings.weeksSince = fixedNow

        for (index, line) in [("البنزين", "بنزين", 360), ("النت", "نت", 240), ("النادي", "نادي", 230), ("السكن", "سكن", 1500), ("قسط الجوال", "قسط الجوال", 350), ("فاتورة الجوال", "جوال", 120)].enumerated() {
            let item = ObligationItem(name: line.0, category: line.1, amount: Money(riyals: line.2), schedule: .monthly)
            item.createdAt = day(2026, 11, 1, 12, index)
            context.insert(item)
        }
        func add(_ date: Date, _ riyals: Int, _ bucket: Bucket, _ category: String, _ name: String, _ kind: TransactionKind = .purchase) {
            context.insert(TransactionItem(date: date, amount: Money(riyals: riyals), kind: kind, bucket: bucket, category: category, counterparty: name))
        }
        add(day(2026, 12, 25, 9), 8000, .income, AnswerOption.salaryCategory, "", .salary)
        add(day(2026, 12, 25, 10), 1500, .obligation, "سكن", "فلان بن فلان", .outgoingTransfer)
        add(day(2026, 12, 26), 350, .obligation, "قسط الجوال", "DEMO MOBILE")
        add(day(2026, 12, 27), 120, .obligation, "جوال", "DEMO TELECOM")
        add(day(2026, 12, 28), 150, .obligation, "بنزين", "DEMO FUEL")
        add(day(2026, 12, 29, 19), 640, .wish, "ملابس", "LAYAN WEAR")
        add(day(2026, 12, 31, 18), 480, .daily, "بقالة", "NOOR MARKET")
        add(day(2027, 1, 1, 21), 220, .daily, "مطاعم", "LAMAR GRILL")
        add(day(2027, 1, 3, 19, 20), 92, .daily, "بقالة", "NOOR MARKET")
        add(day(2027, 1, 3, 8, 10), 18, .daily, "قهوة", "RIYADH CAFE")
        add(day(2027, 1, 4, 14, 30), 64, .daily, "مطاعم", "LAMAR GRILL")
        add(day(2027, 1, 5, 21, 15), 78, .daily, "توصيل أكل", "DEMO DELIVERY")
        add(day(2027, 1, 5, 17, 40), 37, .daily, "صيدلية", "CARE PHARMACY")
        add(day(2027, 1, 5, 8, 5), 21, .daily, "قهوة", "RIYADH CAFE")
        add(day(2027, 1, 6, 8), 18, .daily, "قهوة", "RIYADH CAFE")
        add(day(2027, 1, 6, 10, 5), 12, .daily, "بقالة", "CORNER SHOP")
        if let more = number(after: "-spend"), let fixedNow { add(fixedNow, more, .wish, "إلكترونيات", "DEMO TECH") }
        if let more = number(after: "-dentist") { add(day(2027, 1, 6, 11, 30), more, .daily, "أسنان", "عيادة تجريبية") }
        if let fund = number(after: "-fund") {
            settings.fundSettings = [.init(monthStart: day(2026, 11, 25, 0), amount: Money(riyals: fund))]
        }
        context.insert(GoalItem(name: "لابتوب", target: Money(riyals: 4000), priority: 1))
        try? context.save()
    }
}
