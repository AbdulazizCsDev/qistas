import AppIntents
import SwiftData
import QistasCore

/// Called by a Shortcuts automation ("When I get a message containing شراء")
/// so every bank SMS is recorded without opening the app.
struct LogBankMessageIntent: AppIntent {
    static var title: LocalizedStringResource = "سجّل رسالة بنك"
    static var description = IntentDescription("يقرأ رسالة البنك ويسجّلها في قسطاس، ويسألك لو كانت من محل جديد.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "نص الرسالة")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedStore.container.mainContext
        let intake = Ledger.ingest(sms: message, receivedAt: Date(), context: context)
        try context.save()

        let text: String
        switch intake {
        case .recorded(let item) where item.kind == .unknown && item.needsReview:
            text = "وصلت رسالة ما عرفتها. افتح قسطاس وقل لي وش هي"
        case .recorded(let item) where item.needsReview:
            text = "\(item.title) \(item.total.formatted) ر.س. افتح قسطاس وقل لي وش هذي"
        case .recorded(let item) where item.kind == .salary:
            text = "وصل راتبك \(item.total.formatted) ر.س"
        case .recorded(let item):
            text = "تم: \(item.title) \(item.total.formatted) ر.س (\(item.category))"
        case .repeated:
            text = "الرسالة مسجلة من قبل"
        case .notMoney:
            text = "الرسالة ما فيها عملية، ما حفظت منها شي"
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

/// For messages that arrived before the automation was set up. Takes one long text or a
/// list, and skips whatever is already recorded.
struct LogOldMessagesIntent: AppIntent {
    static var title: LocalizedStringResource = "سجّل رسائل قديمة"
    static var description = IntentDescription("يسجّل رسائل بنك كثيرة مرة وحدة، ويتخطى المسجل من قبل.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "الرسائل")
    var messages: [String]

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = SharedStore.container.mainContext
        let summary = Ledger.ingestOld(messages, context: context)
        try context.save()
        return .result(dialog: IntentDialog(stringLiteral: summary.text))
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
