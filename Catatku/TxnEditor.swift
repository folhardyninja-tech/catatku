import SwiftUI
import SwiftData

struct TxnEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.sortIndex) private var accounts: [Account]
    @Query(sort: \TxCategory.sortIndex) private var categories: [TxCategory]

    let txn: Txn?
    let defaultDate: Date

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
    @FocusState private var amountFocused: Bool

    private var amount: Double { Fmt.value(of: amountText) }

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
                    }
                    .card()

                    if txn != nil {
                        HStack(spacing: 12) {
                            Button {
                                duplicate()
                            } label: {
                                Label("Salin jadi baru", systemImage: "doc.on.doc")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            Button(role: .destructive) {
                                confirmDelete = true
                            } label: {
                                Label("Hapus", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                        .controlSize(.large)
                    }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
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
                    if let t = txn { context.delete(t) }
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
                Text(a.name).tag(Optional(a.uid))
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
        } else {
            Seed.ensureDefaults(context)
            date = defaultDate
            let first = accounts.first(where: { !$0.isHidden })?.uid
                ?? (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortIndex)])))?.first?.uid
            accountID = first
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
        try? context.save()
        dismiss()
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
        .background(Capsule().fill(Color(.secondarySystemGroupedBackground)))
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
