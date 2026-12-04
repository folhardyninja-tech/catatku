import SwiftUI
import SwiftData

@main
struct CatatkuApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
        }
        .modelContainer(for: [Account.self, TxCategory.self, Txn.self, TxPhoto.self])
    }
}

struct RootView: View {
    @State private var openedURL: URL?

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
        // File yang dibagikan dari app Files ("Bagikan › Catatku"): CSV atau backup Money Manager
        .onOpenURL { url in
            if url.isFileURL { openedURL = url }
        }
        .importHandler(url: $openedURL)
    }
}
