import SwiftUI
import SwiftData

/// Isian awal untuk transaksi baru (mis. tombol "Bayar tagihan").
struct TxnPreset {
    var type: TxType = .expense
    var accountID: UUID? = nil
    var toAccountID: UUID? = nil
    var amount: Double = 0
    var note: String = ""
}

struct TxnEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.sortIndex) private var accounts: [Account]
    @Query(sort: \TxCategory.sortIndex) private var categories: [TxCategory]
    @Query(sort: \Txn.date, order: .reverse) private var recentTxns: [Txn]

    let txn: Txn?
    let defaultDate: Date
    var preset: TxnPreset? = nil

    @State private var type: TxType = .expense
    @State private var amountText = ""
    @State private var date = Date()
    @State private var accountID: UUID?
    @State private var toAccountID: UUID?
    @State private var categoryID: UUID?
    @State private var subcategory = ""
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var photos: [PhotoItem] = []
    @AppStorage(Prefs.autocomplete) private var autocomplete = true
    @FocusState private var amountFocused: Bool

    private var amount: Double { Fmt.value(of: amountText) }

    /// Catatan lama yang awalannya sama dengan yang sedang diketik.
    private var noteSuggestions: [String] {
        guard autocomplete, note.count >= 2 else { return [] }
        let typed = note.lowercased()
        var seen: Set<String> = [note]
        var out: [String] = []
        for t in recentTxns {
            let candidate = t.note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard candidate.count > note.count, candidate.lowercased().hasPrefix(typed) else { continue }
            if seen.insert(candidate).inserted { out.append(candidate) }
            if out.count == 3 { break }
        }
        return out
    }

    private var visibleAccounts: [Account] { accounts.filter { !$0.isHidden || $0.uid == accountID || $0.uid == toAccountID } }

    private var canSave: Bool {
        guard amount > 0, accountID != nil else { return false }
        if type == .transfer { return toAccountID != nil && toAccountID != accountID }
        return true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    TypePicker(selection: $type)

                    VStack(spacing: 6) {
                        Text("Jumlah").font(.caption).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("Rp")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            MoneyField(text: $amountText)
                                .font(.system(size: 40, weight: .bold, design: .rounded))
                                .foregroundStyle(type.color)
                                .multilineTextAlignment(.leading)
                                .focused($amountFocused)
                                .fixedSize()
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .card()

                    VStack(spacing: 4) {
                        FieldRow("Tanggal") {
                            DatePicker("", selection: $date)
                                .labelsHidden()
                        }
                        Divider()
                        FieldRow(type == .transfer ? "Dari akun" : "Akun") {
                            accountPicker($accountID)
                        }
                        if type == .transfer {
                            Divider()
                            FieldRow("Ke akun") {
                                accountPicker($toAccountID)
                            }
                        }
                    }
                    .card(padding: 14)

                    if type != .transfer {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Kategori").font(.subheadline.weight(.semibold))
                            CategoryGrid(
                                categories: categories.filter { $0.kindRaw == type.rawValue },
                                selection: $categoryID,
                                tint: type.color
                            )
                            TextField("Subkategori (opsional)", text: $subcategory)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color(.tertiarySystemGroupedBackground))
                                )
                        }
                        .card()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Catatan").font(.subheadline.weight(.semibold))
                        TextField("Misal: makan siang", text: $note, axis: .vertical)
                            .lineLimit(1...4)
                        if !noteSuggestions.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(noteSuggestions, id: \.self) { s in
                                        Button { note = s } label: {
                                            Text(s)
                                                .font(.caption)
                                                .lineLimit(1)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(Capsule().fill(Color(.tertiarySystemGroupedBackground)))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .card()

                    PhotoAttachmentSection(photos: $photos)

                    if txn != nil {
                        HStack(spacing: 12) {
                            Button {
                                duplicate()
                            } label: {
                                Label("Salin jadi baru", systemImage: "doc.on.doc")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)

                            Button(role: .destructive) {
                                confirmDelete = true
                            } label: {
                                Label("Hapus", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                        }
                        .controlSize(.large)
                    }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .appBackground()
            .navigationTitle(txn == nil ? "Catat Baru" : "Ubah Transaksi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .confirmationDialog("Hapus transaksi ini?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Hapus", role: .destructive) {
                    if let t = txn { Ledger.delete(t, in: context) }
                    try? context.save()
                    dismiss()
                }
            }
            .onAppear(perform: load)
            .onChange(of: type) { _, newType in
                if let id = categoryID, let c = categories.first(where: { $0.uid == id }), c.kindRaw != newType.rawValue {
                    categoryID = nil
                }
            }
        }
    }

    private func accountPicker(_ binding: Binding<UUID?>) -> some View {
        Picker("", selection: binding) {
            Text("Pilih").tag(UUID?.none)
            ForEach(visibleAccounts) { a in
                Label(a.name, systemImage: a.kind.icon).tag(Optional(a.uid))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let t = txn {
            type = t.txType
            amountText = Fmt.plain(t.amount)
            date = t.date
            accountID = t.accountID
            toAccountID = t.toAccountID
            categoryID = t.categoryID
            subcategory = t.subcategory
            note = t.note
            let id = t.uid
            let stored = (try? context.fetch(FetchDescriptor<TxPhoto>(
                predicate: #Predicate { $0.txnID == id },
                sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]
            ))) ?? []
            photos = stored.map { PhotoItem(id: $0.uid, data: $0.data, storedID: $0.uid) }
        } else {
            Seed.ensureDefaults(context)
            date = defaultDate
            let first = accounts.first(where: { !$0.isHidden })?.uid
                ?? (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortIndex)])))?.first?.uid
            accountID = first
            if let p = preset {
                type = p.type
                if let a = p.accountID { accountID = a }
                toAccountID = p.toAccountID
                if accountID == toAccountID {
                    accountID = accounts.first(where: { !$0.isHidden && $0.uid != p.toAccountID && !$0.kind.isCard })?.uid
                }
                if p.amount > 0 { amountText = Fmt.plain(p.amount) }
                note = p.note
            }
            amountFocused = true
        }
    }

    private func apply(to t: Txn) {
        t.txType = type
        t.amount = amount
        t.date = date
        t.accountID = accountID
        t.toAccountID = type == .transfer ? toAccountID : nil
        t.categoryID = type == .transfer ? nil : categoryID
        t.subcategory = type == .transfer ? "" : subcategory.trimmingCharacters(in: .whitespaces)
        t.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        let t = txn ?? Txn()
        apply(to: t)
        if txn == nil { context.insert(t) }
        syncPhotos(for: t)
        try? context.save()
        dismiss()
    }

    /// Simpan foto baru, hapus yang dibuang, dan perbarui urutannya.
    private func syncPhotos(for t: Txn) {
        let id = t.uid
        let stored = (try? context.fetch(FetchDescriptor<TxPhoto>(predicate: #Predicate { $0.txnID == id }))) ?? []
        let keep = Set(photos.compactMap(\.storedID))
        for p in stored where !keep.contains(p.uid) { context.delete(p) }
        let byID = Dictionary(stored.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        for (i, item) in photos.enumerated() {
            if let sid = item.storedID, let existing = byID[sid] {
                existing.sortIndex = i
            } else {
                context.insert(TxPhoto(txnID: id, data: item.data, sortIndex: i))
            }
        }
        t.photoCount = photos.count
    }

    private func duplicate() {
        let t = Txn()
        apply(to: t)
        t.date = Date()
        context.insert(t)
        try? context.save()
        dismiss()
    }
}

struct TypePicker: View {
    @Binding var selection: TxType

    var body: some View {
        HStack(spacing: 4) {
            ForEach(TxType.allCases) { t in
                Text(t.label)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(selection == t ? t.color : Color.clear))
                    .foregroundStyle(selection == t ? Color.white : Color.primary)
                    .contentShape(Capsule())
                    .onTapGesture {
                        withAnimation(.snappy) { selection = t }
                    }
            }
        }
        .padding(4)
        .glassEffect(.regular, in: Capsule())
    }
}

struct CategoryGrid: View {
    let categories: [TxCategory]
    @Binding var selection: UUID?
    let tint: Color

    var body: some View {
        if categories.isEmpty {
            Text("Belum ada kategori. Tambahkan di Lainnya › Kategori.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                ForEach(categories) { c in
                    let isSel = selection == c.uid
                    VStack(spacing: 4) {
                        Text(c.icon).font(.title2)
                        Text(c.name)
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(isSel ? tint.opacity(0.18) : Color(.tertiarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(isSel ? tint : Color.clear, lineWidth: 1.5)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.snappy) { selection = c.uid }
                    }
                }
            }
        }
    }
}
