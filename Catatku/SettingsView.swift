import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var txns: [Txn]
    @Query(sort: \Account.sortIndex) private var accounts: [Account]
    @Query(sort: \TxCategory.sortIndex) private var categories: [TxCategory]

    @State private var importing = false
    @State private var isWorking = false
    @State private var message: String?
    @State private var confirmWipe = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { importing = true } label: {
                        HStack {
                            Label("Impor CSV (Money Manager)", systemImage: "square.and.arrow.down")
                            if isWorking {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isWorking)

                    ShareLink(
                        item: CSVExportFile(text: CSVService.export(txns: txns, accounts: accounts, categories: categories)),
                        preview: SharePreview("Backup Catatku")
                    ) {
                        Label("Ekspor CSV / Backup", systemImage: "square.and.arrow.up")
                    }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Bisa membaca file ekspor Money Manager (Period, Accounts, Category, Note, IDR, Income/Expense) maupun file backup dari aplikasi ini. Transaksi yang sudah ada tidak akan dobel. Untuk ekspor, pilih \"Simpan ke File\".")
                }

                Section("Kelola") {
                    NavigationLink {
                        CategoryManagerView()
                    } label: {
                        Label("Kategori", systemImage: "square.grid.2x2")
                    }
                }

                Section {
                    LabeledContent("Transaksi", value: "\(txns.count)")
                    LabeledContent("Akun", value: "\(accounts.count)")
                    LabeledContent("Kategori", value: "\(categories.count)")
                }

                Section {
                    Button(role: .destructive) { confirmWipe = true } label: {
                        Label("Hapus semua data", systemImage: "trash")
                    }
                } footer: {
                    Text("Catatku 1.1 · data hanya tersimpan di iPhone ini. Rutin ekspor backup, ya.")
                }
            }
            .appListBackground()
            .navigationTitle("Lainnya")
            // Hanya satu fileImporter dan tanpa fileExporter: kalau keduanya dipasang di view yang sama,
            // SwiftUI cuma menjalankan salah satunya, jadi tombol impor tidak membuka apa-apa.
            .fileImporter(isPresented: $importing,
                          allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text, .data],
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { runImport(url) }
                case .failure(let e):
                    show("Gagal membuka file: \(e.localizedDescription)")
                }
            }
            .alert("Catatku", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
            .confirmationDialog("Hapus semua transaksi, akun, dan kategori?", isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Hapus semua", role: .destructive) { wipe() }
            } message: {
                Text("Tidak bisa dibatalkan. Ekspor backup dulu kalau ragu.")
            }
        }
    }

    /// Tampilkan pesan setelah jendela pemilih file benar-benar tertutup.
    private func show(_ text: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { message = text }
    }

    private func runImport(_ url: URL) {
        isWorking = true
        defer { isWorking = false }

        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Self.readFile(url)
            guard let text = Self.decode(data), !text.isEmpty else {
                show("File tidak bisa dibaca sebagai teks. Pastikan formatnya CSV.")
                return
            }
            let r = try CSVService.importText(text, into: context)
            var lines = ["\(r.added) transaksi berhasil diimpor."]
            if r.duplicates > 0 { lines.append("\(r.duplicates) dilewati karena sudah ada.") }
            if r.skipped > 0 { lines.append("\(r.skipped) baris tidak terbaca.") }
            if r.added > 0 { lines.append("Cek tab Akun: samakan saldo tiap akun dengan saldo aslimu lewat tombol Ubah.") }
            show(lines.joined(separator: "\n"))
        } catch {
            show(error.localizedDescription)
        }
    }

    /// Membaca file lewat NSFileCoordinator supaya file iCloud Drive yang belum terunduh ikut diunduh dulu.
    private static func readFile(_ url: URL) throws -> Data {
        var coordError: NSError?
        var result: Result<Data, Error> = .failure(ImportError.empty)
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
            result = Result { try Data(contentsOf: readURL) }
        }
        if let e = coordError { throw e }
        return try result.get()
    }

    private static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1)
    }

    private func wipe() {
        try? context.delete(model: Txn.self)
        try? context.delete(model: Account.self)
        try? context.delete(model: TxCategory.self)
        try? context.save()
    }
}

/// File CSV untuk ShareLink (Simpan ke File, AirDrop, dll.).
struct CSVExportFile: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Catatku-\(f.string(from: Date())).csv")
            try file.text.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}

// MARK: - Kategori

struct CategoryManagerView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \TxCategory.sortIndex) private var categories: [TxCategory]
    @State private var kind: TxType = .expense
    @State private var editing: TxCategory?
    @State private var adding = false

    private var list: [TxCategory] { categories.filter { $0.kindRaw == kind.rawValue } }

    var body: some View {
        List {
            Section {
                Picker("Jenis", selection: $kind) {
                    Text("Pengeluaran").tag(TxType.expense)
                    Text("Pemasukan").tag(TxType.income)
                }
                .pickerStyle(.segmented)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            Section {
                ForEach(list) { c in
                    HStack(spacing: 12) {
                        IconBadge(icon: c.icon, tint: kind.color, size: 34)
                        Text(c.name)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = c }
                }
                .onDelete { idx in
                    let current = list
                    for i in idx { context.delete(current[i]) }
                    try? context.save()
                }
                .onMove { from, to in
                    var arr = list
                    arr.move(fromOffsets: from, toOffset: to)
                    for (i, c) in arr.enumerated() { c.sortIndex = i }
                    try? context.save()
                }
            } footer: {
                Text("Geser ke kiri untuk menghapus. Transaksi lama dengan kategori yang dihapus akan tertulis \"Tanpa kategori\".")
            }
        }
        .appListBackground()
        .navigationTitle("Kategori")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = true } label: { Image(systemName: "plus") }
            }
        }
        .onAppear { Seed.ensureDefaults(context) }
        .sheet(isPresented: $adding) { CategoryEditor(category: nil, kind: kind) }
        .sheet(item: $editing) { c in CategoryEditor(category: c, kind: c.kind) }
    }
}

struct CategoryEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let category: TxCategory?
    let kind: TxType

    @State private var icon = "📦"
    @State private var name = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        IconBadge(icon: icon.isEmpty ? "📦" : icon, tint: kind.color, size: 72)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField("Emoji", text: $icon)
                        .onChange(of: icon) { _, new in
                            if new.count > 1, let last = new.last { icon = String(last) }
                        }
                    TextField("Nama kategori", text: $name)
                } footer: {
                    Text("Ketik satu emoji, misalnya 🍜 atau 🚌.")
                }
            }
            .appListBackground()
            .navigationTitle(category == nil ? "Kategori Baru" : "Ubah Kategori")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let c = category { icon = c.icon; name = c.name }
            }
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        let i = icon.isEmpty ? "📦" : icon
        if let c = category {
            c.name = n
            c.icon = i
        } else {
            let count = (try? context.fetchCount(FetchDescriptor<TxCategory>())) ?? 0
            context.insert(TxCategory(name: n, kind: kind, icon: i, sortIndex: count))
        }
        try? context.save()
        dismiss()
    }
}
