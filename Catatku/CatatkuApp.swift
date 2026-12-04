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
    @Environment(\.modelContext) private var context
    @State private var importMessage: String?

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
        // CSV yang dibagikan dari app Files ("Bagikan › Catatku")
        .onOpenURL { url in
            guard url.isFileURL else { return }
            importMessage = CSVService.importFile(at: url, into: context)
        }
        .alert("Impor CSV", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
    }
}
