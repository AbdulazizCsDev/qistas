import SwiftUI
import SwiftData

@main
struct QistasApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar_SA"))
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
