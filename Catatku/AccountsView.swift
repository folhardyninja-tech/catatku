import SwiftUI
import SwiftData

struct AccountsView: View {
    @Query(sort: \Account.sortIndex) private var accounts: [Account]
    @Query(sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @State private var showingAdd = false

    static let groupOrder = ["Tunai", "Bank", "E-Wallet", "Tabungan", "Kartu Kredit", "Investasi", "Lainnya"]

    var body: some View {
        let balances = Ledger.balances(accounts: accounts, txns: txns)
        let visible = accounts.filter { !$0.isHidden }
        let assets = visible.map { balances[$0.uid] ?? 0 }.filter { $0 > 0 }.reduce(0, +)
        let debts = visible.map { balances[$0.uid] ?? 0 }.filter { $0 < 0 }.reduce(0, +)
        let groups = Dictionary(grouping: accounts) { $0.group }
        let groupNames = groups.keys.sorted {
            (Self.groupOrder.firstIndex(of: $0) ?? 99, $0) < (Self.groupOrder.firstIndex(of: $1) ?? 99, $1)
        }

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Total saldo").font(.subheadline).foregroundStyle(.secondary)
                        Text(Fmt.money(assets + debts))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        HStack(spacing: 12) {
                            pill("Aset", assets, Theme.income)
                            pill("Minus", debts, Theme.expense)
                        }
                    }
                    .card(padding: 20)

                    if accounts.isEmpty {
                        ContentUnavailableView("Belum ada akun", systemImage: "creditcard",
                                               description: Text("Ketuk + untuk menambah akun, atau impor CSV dari menu Lainnya."))
                    }

                    ForEach(groupNames, id: \.self) { g in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(g).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                Spacer()
                                let sum = (groups[g] ?? []).filter { !$0.isHidden }.reduce(0) { $0 + (balances[$1.uid] ?? 0) }
                                Text(Fmt.money(sum)).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 4)
                            ForEach(groups[g] ?? []) { a in
                                NavigationLink {
                                    AccountDetailView(account: a)
                                } label: {
                                    AccountCard(account: a, balance: balances[a.uid] ?? 0)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Akun")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) {
                AccountEditor(account: nil, currentBalance: 0)
            }
        }
    }

    private func pill(_ title: String, _ v: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Fmt.money(v)).font(.subheadline.weight(.semibold)).foregroundStyle(c).monospacedDigit()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(c.opacity(0.1)))
    }
}

struct AccountCard: View {
    let account: Account
    let balance: Double

    var body: some View {
        let c = account.color
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(account.name).font(.headline).lineLimit(1)
                Spacer()
                if account.isHidden {
                    Image(systemName: "eye.slash").font(.caption)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).opacity(0.7)
            }
            Spacer(minLength: 14)
            Text(account.group.uppercased())
                .font(.caption2.weight(.semibold))
                .opacity(0.8)
            Text(Fmt.money(balance))
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(LinearGradient(colors: [c, c.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(alignment: .bottomTrailing) {
            Circle()
                .fill(.white.opacity(0.10))
                .frame(width: 120, height: 120)
                .offset(x: 30, y: 40)
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .shadow(color: c.opacity(0.25), radius: 8, y: 4)
    }
}

struct AccountDetailView: View {
    let account: Account
    @Query(sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(sort: \Account.sortIndex) private var accounts: [Account]
    @Query(sort: \TxCategory.sortIndex) private var categories: [TxCategory]
    @State private var editingAccount = false
    @State private var editing: Txn?

    var body: some View {
        let mine = txns.filter { $0.accountID == account.uid || $0.toAccountID == account.uid }
        let balance = Ledger.balances(accounts: [account], txns: mine)[account.uid] ?? account.initialBalance
        let accs = indexAccounts(accounts)
        let cats = indexCategories(categories)
        let byMonth = Dictionary(grouping: mine) { Calendar.current.startOfMonth($0.date) }
        let months = byMonth.keys.sorted(by: >)

        List {
            Section {
                AccountCard(account: account, balance: balance)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            if mine.isEmpty {
                Section {
                    Text("Belum ada transaksi di akun ini.").foregroundStyle(.secondary)
                }
            }

            ForEach(months, id: \.self) { m in
                Section(Fmt.monthYear.string(from: m).capitalized) {
                    ForEach(byMonth[m] ?? []) { t in
                        TxnRow(txn: t, accounts: accs, categories: cats, perspective: account.uid, showDate: true)
                            .contentShape(Rectangle())
                            .onTapGesture { editing = t }
                    }
                }
            }
        }
        .listSectionSpacing(.compact)
        .navigationTitle(account.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Ubah") { editingAccount = true }
            }
        }
        .sheet(isPresented: $editingAccount) {
            AccountEditor(account: account, currentBalance: balance)
        }
        .sheet(item: $editing) { t in TxnEditor(txn: t, defaultDate: t.date) }
    }
}

struct AccountEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let account: Account?
    let currentBalance: Double

    @State private var name = ""
    @State private var group = "Tunai"
    @State private var balanceText = ""
    @State private var isNegative = false
    @State private var colorHex = Theme.palette[0]
    @State private var isHidden = false
    @State private var confirmDelete = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nama akun", text: $name)
                    Picker("Grup", selection: $group) {
                        ForEach(AccountsView.groupOrder, id: \.self) { Text($0).tag($0) }
                    }
                }

                Section {
                    HStack {
                        Text("Rp").foregroundStyle(.secondary)
                        MoneyField(text: $balanceText)
                    }
                    Toggle("Saldo minus", isOn: $isNegative)
                } header: {
                    Text(account == nil ? "Saldo awal" : "Saldo sekarang")
                } footer: {
                    if account != nil {
                        Text("Samakan angka ini dengan saldo aslimu. Riwayat transaksi tidak berubah, aplikasi hanya menyesuaikan saldo awal.")
                    }
                }

                Section("Warna kartu") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Theme.palette, id: \.self) { hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if hex == colorHex {
                                            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                                        }
                                    }
                                    .onTapGesture { colorHex = hex }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    Toggle("Sembunyikan dari total", isOn: $isHidden)
                }

                if account != nil {
                    Section {
                        Button("Hapus akun", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(account == nil ? "Akun Baru" : "Ubah Akun")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Batal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") { save() }
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Hapus akun ini?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Hapus", role: .destructive) {
                    if let a = account { context.delete(a) }
                    try? context.save()
                    dismiss()
                }
            } message: {
                Text("Transaksi lama tetap ada, tetapi akan tertulis \"Akun terhapus\".")
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let a = account {
            name = a.name
            group = a.group
            colorHex = a.colorHex
            isHidden = a.isHidden
            balanceText = Fmt.plain(abs(currentBalance))
            isNegative = currentBalance < 0
        } else {
            let count = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
            colorHex = Theme.palette[count % Theme.palette.count]
        }
    }

    private func save() {
        let entered = Fmt.value(of: balanceText) * (isNegative ? -1 : 1)
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let a = account {
            let movement = currentBalance - a.initialBalance
            a.initialBalance = entered - movement
            a.name = trimmed
            a.group = group
            a.colorHex = colorHex
            a.isHidden = isHidden
        } else {
            let count = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
            let a = Account(name: trimmed, group: group, initialBalance: entered, colorHex: colorHex, sortIndex: count)
            a.isHidden = isHidden
            context.insert(a)
        }
        try? context.save()
        dismiss()
    }
}
