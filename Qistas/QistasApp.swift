import SwiftUI
import SwiftData

@main
struct QistasApp: App {
    init() { AppFont.register() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.layoutDirection, .rightToLeft)
                // Arabic text with Western digits everywhere, the same digits the bank
                // messages and amounts use. Plain "ar_SA" mixes ١٢ and 12 on one screen.
                .environment(\.locale, Locale(identifier: "ar_SA@numbers=latn"))
                .font(.app(.body))
                .tint(Water.accent)
                .preferredColorScheme(DemoData.isNight ? .dark : nil)
                // Swiping down on any list or form hides the keyboard.
                .scrollDismissesKeyboard(.interactively)
        }
        .modelContainer(SharedStore.container)
    }
}

struct RootView: View {
    private enum Tab { case week, obligations, inbox, plan }

    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<TransactionItem> { $0.needsReview }) private var waiting: [TransactionItem]
    @Query private var settingsList: [PlanSettings]
    @Query private var obligations: [ObligationItem]
    @Query private var transactions: [TransactionItem]
    @Query private var decisions: [WeekDecisionItem]
    @State private var tab: Tab = .week

    var body: some View {
        TabView(selection: $tab) {
            DashboardView(openPlan: { tab = .plan })
                .tabItem { Label("هالأسبوع", systemImage: "drop.fill") }
                .badge(finishedWeeks)
                .tag(Tab.week)
            ObligationsView()
                .tabItem { Label { Text("الالتزامات") } icon: { Image("jar") } }
                .tag(Tab.obligations)
            InboxView()
                .tabItem { Label("الرسايل", systemImage: "bubble.left.and.text.bubble.right.fill") }
                .badge(Ledger.questions(waiting).count)
                .tag(Tab.inbox)
            PlanView()
                .tabItem { Label("الخطة", systemImage: "slider.horizontal.3") }
                .tag(Tab.plan)
        }
        .task {
            DemoData.fill(context)
            Ledger.askAboutOldGuesses(context: context)
            Ledger.startWeeks(context: context)
            // Before there is a salary, everything starts from the messages.
            if Ledger.settings(in: context).salaryHalalas == 0 { tab = .inbox }
        }
    }

    /// Finished weeks that wait for an answer.
    private var finishedWeeks: Int {
        guard let settings = settingsList.first, settings.salaryHalalas > 0 else { return 0 }
        return Ledger.month(transactions: transactions, settings: settings, obligations: obligations, decisions: decisions).waiting.count
    }
}
