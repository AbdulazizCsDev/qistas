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

    @MainActor
    static func fill(_ context: ModelContext) {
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
}
