import SwiftUI
import SwiftData
import UniformTypeIdentifiers

extension UTType {
    /// File backup Money Manager (.mmbak).
    static let moneyManagerBackup = UTType(importedAs: "com.catatku.mmbak", conformingTo: .data)
}

/// Menangani file yang dipilih / dibagikan ke Catatku: CSV langsung diimpor,
/// backup Money Manager ditanya dulu mau mengganti atau menggabungkan data.
struct ImportHandler: ViewModifier {
    @Environment(\.modelContext) private var context
    @Binding var url: URL?

    @State private var pendingBackup: URL?
    @State private var working = false
    @State private var message: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: url) { _, new in
                guard let new else { return }
                url = nil
                receive(new)
            }
            .confirmationDialog(
                "Impor backup Money Manager",
                isPresented: Binding(get: { pendingBackup != nil }, set: { if !$0 { cancelBackup() } }),
                titleVisibility: .visible
            ) {
                Button("Ganti semua data (disarankan)", role: .destructive) { runBackup(.replace) }
                Button("Gabungkan dengan data sekarang") { runBackup(.merge) }
                Button("Batal", role: .cancel) { cancelBackup() }
            } message: {
                Text("\"Ganti semua data\" menghapus isi Catatku lalu mengisinya dari backup, termasuk akun, kategori, dan semua transaksi. \"Gabungkan\" hanya menambah yang belum ada, tapi transaksi hasil impor CSV sebelumnya bisa jadi dobel.")
            }
            .overlay {
                if working {
                    ProgressView("Mengimpor…")
                        .padding(24)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            .alert("Impor", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
    }

    private func receive(_ source: URL) {
        let local: URL
        do {
            local = try Self.copyToTemp(source)
        } catch {
            show("File tidak bisa dibuka: \(error.localizedDescription)")
            return
        }
        let head = Data(((try? Data(contentsOf: local, options: .alwaysMapped)) ?? Data()).prefix(16))
        if MMBackupImporter.isSQLite(head) {
            // Tunggu jendela pemilih file tertutup dulu sebelum menampilkan pilihan.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { pendingBackup = local }
        } else {
            working = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                let text = CSVService.importFile(at: local, into: context)
                try? FileManager.default.removeItem(at: local)
                working = false
                message = text
            }
        }
    }

    private func cancelBackup() {
        if let f = pendingBackup { try? FileManager.default.removeItem(at: f) }
        pendingBackup = nil
    }

    private func runBackup(_ mode: MMBackupImporter.Mode) {
        guard let file = pendingBackup else { return }
        pendingBackup = nil
        working = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            defer {
                try? FileManager.default.removeItem(at: file)
                working = false
            }
            do {
                let r = try MMBackupImporter.run(path: file.path, mode: mode, into: context)
                var lines = ["\(r.transactions) transaksi berhasil diimpor dari backup Money Manager."]
                if r.accounts > 0 { lines.append("\(r.accounts) akun dan \(r.categories) kategori dibuat.") }
                if r.duplicates > 0 { lines.append("\(r.duplicates) transaksi dilewati karena sudah ada.") }
                if r.skipped > 0 { lines.append("\(r.skipped) baris tidak terbaca.") }
                if r.orphanTransfers > 0 {
                    lines.append("\(r.orphanTransfers) transfer yang pasangannya sudah dihapus di Money Manager dicatat sebagai pemasukan/pengeluaran, supaya saldo tetap sama.")
                }
                if r.photoRefs > 0 {
                    lines.append("Foto nota (\(r.photoRefs)) tidak ikut, karena file backup Money Manager tidak menyimpan fotonya.")
                }
                lines.append("Akun yang sudah kamu hapus di Money Manager disimpan sebagai arsip (tersembunyi) supaya riwayatnya tetap lengkap.")
                message = lines.joined(separator: "\n\n")
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func show(_ text: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { message = text }
    }

    /// Salin ke folder sementara milik aplikasi supaya file tetap bisa dibaca setelah dialog.
    static func copyToTemp(_ url: URL) throws -> URL {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try CSVService.readFile(url)
        let ext = url.pathExtension.isEmpty ? "dat" : url.pathExtension
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("impor-\(UUID().uuidString).\(ext)")
        try data.write(to: dest)
        return dest
    }
}

extension View {
    func importHandler(url: Binding<URL?>) -> some View {
        modifier(ImportHandler(url: url))
    }
}
