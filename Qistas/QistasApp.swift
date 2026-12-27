import SwiftUI
import SwiftData

@main
struct QistasApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.layoutDirection, .rightToLeft)
                // Arabic text with Western digits everywhere, the same digits the bank
                // messages and amounts use. Plain "ar_SA" mixes ١٢ and 12 on one screen.
                .environment(\.locale, Locale(identifier: "ar_SA@numbers=latn"))
                // Swiping down on any list or form hides the keyboard.
                .scrollDismissesKeyboard(.interactively)
        }
        .modelContainer(SharedStore.container)
    }
}

struct RootView: View {
    private enum Tab { case inbox, month, plan }

    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<TransactionItem> { $0.needsReview }) private var waiting: [TransactionItem]
    @Query private var settingsList: [PlanSettings]
    @Query private var obligations: [ObligationItem]
    @Query private var transactions: [TransactionItem]
    @Query private var decisions: [WeekDecisionItem]
    @State private var tab: Tab = .inbox

    var body: some View {
        TabView(selection: $tab) {
            InboxView()
                .tabItem { Label("الرسايل", systemImage: "tray.full") }
                .badge(Ledger.questions(waiting).count)
                .tag(Tab.inbox)
            DashboardView(openInbox: { tab = .inbox })
                .tabItem { Label("الرئيسية", systemImage: "house") }
                .badge(finishedWeeks)
                .tag(Tab.month)
            PlanView()
                .tabItem { Label("الخطة", systemImage: "slider.horizontal.3") }
                .tag(Tab.plan)
        }
        .task {
            DemoData.fill(context)
            Ledger.askAboutOldGuesses(context: context)
            Ledger.startWeeks(context: context)
        }
    }

    /// Finished weeks that wait for an answer.
    private var finishedWeeks: Int {
        guard let settings = settingsList.first, settings.salaryHalalas > 0 else { return 0 }
        return Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions).waiting.count
    }
}
