import SwiftUI
import SwiftData

@main
struct CatatkuApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
        }
        .modelContainer(for: [Account.self, TxCategory.self, Txn.self])
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            TransactionsView()
                .tabItem { Label("Transaksi", systemImage: "list.bullet.rectangle.portrait") }
            StatsView()
                .tabItem { Label("Statistik", systemImage: "chart.pie") }
            AccountsView()
                .tabItem { Label("Akun", systemImage: "creditcard") }
            SettingsView()
                .tabItem { Label("Lainnya", systemImage: "ellipsis.circle") }
        }
    }
}
