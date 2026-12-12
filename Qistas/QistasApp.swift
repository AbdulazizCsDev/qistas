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
    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("الرئيسية", systemImage: "house") }
            TransactionsView()
                .tabItem { Label("العمليات", systemImage: "list.bullet.rectangle") }
            PlanView()
                .tabItem { Label("الخطة", systemImage: "slider.horizontal.3") }
        }
    }
}
