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
            Tab("Transaksi", systemImage: "list.bullet.rectangle.portrait") {
                TransactionsView()
            }
            Tab("Statistik", systemImage: "chart.pie") {
                StatsView()
            }
            Tab("Akun", systemImage: "creditcard") {
                AccountsView()
            }
            Tab("Lainnya", systemImage: "ellipsis.circle") {
                SettingsView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
