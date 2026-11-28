import AppIntents
import SwiftData
import QistasCore

/// Called by a Shortcuts automation ("When I get a message from AlRajhiBank")
/// so every bank SMS is recorded without opening the app.
struct LogBankMessageIntent: AppIntent {
    static var title: LocalizedStringResource = "سجّل رسالة بنك"
    static var description = IntentDescription("يقرأ رسالة الراجحي ويسجّل العملية في قسطاس.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "نص الرسالة")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedStore.container.mainContext
        let item = Ledger.ingest(sms: message, receivedAt: Date(), context: context)
        try context.save()

        let text: String
        if let item, item.kind != .unknown {
            text = "تم: \(item.title) \(item.total.formatted) ر.س"
        } else if item != nil {
            text = "ما قدرت أقرأ الرسالة، حفظتها للمراجعة"
        } else {
            text = "الرسالة ما فيها عملية مالية"
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct QistasShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogBankMessageIntent(),
            phrases: ["سجّل رسالة بنك في \(.applicationName)"],
            shortTitle: "سجّل رسالة بنك",
            systemImageName: "banknote"
        )
    }
}
