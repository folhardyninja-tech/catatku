import SwiftUI
import SwiftData

struct AccountsView: View {
    @Query(sort: \Account.sortIndex) private var accounts: [Account]
    @Query(sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @State private var showingAdd = false
    @State private var showArchive = false

    var body: some View {
        let balances = Ledger.balances(accounts: accounts, txns: txns)
        let links = Ledger.links(accounts)
        // Kartu debit yang terhubung tidak dihitung lagi, karena saldonya milik rekening induk.
        let counted = accounts.filter { !$0.isHidden && links[$0.uid] == nil }
        let assets = counted.map { balances[$0.uid] ?? 0 }.filter { $0 > 0 }.reduce(0, +)
        let debts = counted.map { balances[$0.uid] ?? 0 }.filter { $0 < 0 }.reduce(0, +)
        let active = accounts.filter { !$0.isHidden }
        let archived = accounts.filter { $0.isHidden }
        let groups = Dictionary(grouping: active) { $0.kind }
        let kinds = AccountKind.allCases.filter { groups[$0] != nil }
        let names = indexAccounts(accounts)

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
                            .contentTransition(.numericText())
                        HStack(spacing: 12) {
                            pill("Aset", assets, Theme.income)
                            pill("Utang / minus", debts, Theme.expense)
                        }
                    }
                    .card(padding: 20)

                    if accounts.isEmpty {
                        ContentUnavailableView("Belum ada akun", systemImage: "creditcard",
                                               description: Text("Ketuk + untuk menambah akun atau kartu, atau impor backup dari menu Lainnya."))
                    }

                    ForEach(kinds) { k in
                        let list = groups[k] ?? []
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(k.label, systemImage: k.icon)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if k != .debit {
                                    let sum = list.reduce(0) { $0 + (balances[$1.uid] ?? 0) }
                                    Text(Fmt.money(sum)).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 4)
                            ForEach(list) { a in
                                NavigationLink {
                                    AccountDetailView(account: a)
                                } label: {
                                    AccountCard(account: a,
                                                balance: balances[a.uid] ?? 0,
                                                linkedName: a.linkedAccountID.flatMap { names[$0]?.name },
                                                txns: a.kind == .credit ? txns : [])
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !archived.isEmpty {
                        DisclosureGroup(isExpanded: $showArchive) {
                            VStack(spacing: 10) {
                                ForEach(archived) { a in
                                    NavigationLink {
                                        AccountDetailView(account: a)
                                    } label: {
                                        AccountCard(account: a, balance: balances[a.uid] ?? 0,
                                                    linkedName: nil, txns: [])
                                            .opacity(0.75)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.top, 10)
                        } label: {
                            Label("Arsip & tersembunyi (\(archived.count))", systemImage: "archivebox")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 4)
                    }
                }
                .padding()
            }
            .appBackground()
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
    var linkedName: String? = nil
    var txns: [Txn] = []

    var body: some View {
        let c = account.color
        let kind = account.kind
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: kind.icon).font(.subheadline.weight(.semibold))
                Text(account.name).font(.headline).lineLimit(1)
                Spacer()
                if account.isHidden {
                    Image(systemName: "eye.slash").font(.caption)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).opacity(0.7)
            }
            Spacer(minLength: 14)

            switch kind {
            case .credit:
                creditBody
            case .debit:
                debitBody
            default:
                Text(kind.label.uppercased())
                    .font(.caption2.weight(.semibold))
                    .opacity(0.85)
                Text(Fmt.money(balance))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: kind.isCard ? 150 : 116, alignment: .leading)
        .glassEffect(
            .regular.tint(c.opacity(0.75)).interactive(),
            in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        )
    }

    private var cardFooter: some View {
        HStack {
            if !account.cardLast4.isEmpty {
                Text("•••• \(account.cardLast4)")
                    .font(.subheadline.weight(.semibold).monospaced())
            }
            Spacer()
            if !account.cardNetwork.isEmpty {
                Text(account.cardNetwork)
                    .font(.subheadline.weight(.heavy))
                    .italic()
            }
        }
        .opacity(0.9)
    }

    @ViewBuilder private var creditBody: some View {
        let info = CreditInfo(account: account, balance: balance, txns: txns)
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                Text("TERPAKAI").font(.caption2.weight(.semibold)).opacity(0.85)
                Text(Fmt.money(info.used))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer()
            if account.creditLimit > 0 {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("SISA LIMIT").font(.caption2.weight(.semibold)).opacity(0.85)
                    Text(Fmt.money(info.available))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                }
            }
        }
        if account.creditLimit > 0 {
            ProgressView(value: info.utilization)
                .tint(.white)
                .padding(.vertical, 6)
        }
        HStack {
            cardFooter
            if let d = info.daysToDue {
                Text(d == 0 ? "Jatuh tempo hari ini" : "Jatuh tempo \(d) hari lagi")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(.white.opacity(d <= 3 ? 0.35 : 0.2)))
            }
        }
    }

    @ViewBuilder private var debitBody: some View {
        Text(linkedName.map { "SALDO \($0.uppercased())" } ?? "BELUM TERHUBUNG KE REKENING")
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .opacity(0.85)
        Text(Fmt.money(balance))
            .font(.title2.weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        cardFooter.padding(.top, 8)
    }
}

struct AccountDetailView: View {
    let account: Account
    @Query(sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(sort: \Account.sortIndex) private var accounts: [Account]
    @Query(sort: \TxCategory.sortIndex) private var categories: [TxCategory]
    @State private var editingAccount = false
    @State private var editing: Txn?
    @State private var paying = false

    var body: some View {
        let links = Ledger.links(accounts)
        // Rekening bank ikut menampilkan transaksi dari kartu debitnya.
        let family: Set<UUID> = Set([account.uid] + links.filter { $0.value == account.uid }.map(\.key))
        let mine = txns.filter { t in
            (t.accountID.map(family.contains) ?? false) || (t.toAccountID.map(family.contains) ?? false)
        }
        let balances = Ledger.balances(accounts: accounts, txns: txns)
        let balance = balances[account.uid] ?? account.initialBalance
        let accs = indexAccounts(accounts)
        let cats = indexCategories(categories)
        let byMonth = Dictionary(grouping: mine) { Calendar.current.startOfMonth($0.date) }
        let months = byMonth.keys.sorted(by: >)

        List {
            Section {
                AccountCard(account: account, balance: balance,
                            linkedName: account.linkedAccountID.flatMap { accs[$0]?.name },
                            txns: txns)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            if account.kind == .credit {
                creditSection(CreditInfo(account: account, balance: balance, txns: txns))
            }

            if mine.isEmpty {
                Section {
                    Text("Belum ada transaksi di akun ini.").foregroundStyle(.secondary)
                }
            }

            ForEach(months, id: \.self) { m in
                Section(Fmt.monthYear.string(from: m).capitalized) {
                    ForEach(byMonth[m] ?? []) { t in
                        TxnRow(txn: t, accounts: accs, categories: cats,
                               perspective: (t.toAccountID.map(family.contains) ?? false) ? t.toAccountID : t.accountID,
                               showDate: true)
                            .contentShape(Rectangle())
                            .onTapGesture { editing = t }
                    }
                }
            }
        }
        .listSectionSpacing(.compact)
        .appListBackground()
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
        .sheet(isPresented: $paying) {
            TxnEditor(txn: nil, defaultDate: Date(),
                      preset: TxnPreset(type: .transfer, toAccountID: account.uid,
                                        amount: max(0, -balance), note: "Bayar tagihan \(account.name)"))
        }
    }

    @ViewBuilder
    private func creditSection(_ info: CreditInfo) -> some View {
        Section {
            if account.creditLimit > 0 {
                LabeledContent("Limit", value: Fmt.money(account.creditLimit))
                LabeledContent("Sisa limit") {
                    Text(Fmt.money(info.available)).foregroundStyle(info.available < 0 ? Theme.expense : .primary)
                }
                LabeledContent("Pemakaian", value: info.utilization.formatted(.percent.precision(.fractionLength(0))))
            }
            LabeledContent("Total terpakai", value: Fmt.money(info.used))
            if let s = info.lastStatement {
                LabeledContent("Belanja sejak cetak tagihan \(Fmt.dayMonthShort.string(from: s))",
                               value: Fmt.money(info.sinceStatement))
            }
            if let d = info.nextDue, let n = info.daysToDue {
                LabeledContent("Jatuh tempo", value: "\(Fmt.dayMonth.string(from: d)) · \(n == 0 ? "hari ini" : "\(n) hari lagi")")
            }
            Button {
                paying = true
            } label: {
                Label("Bayar tagihan", systemImage: "arrow.down.left.circle")
            }
            .disabled(info.used <= 0)
        } header: {
            Text("Kartu kredit")
        } footer: {
            Text("Bayar tagihan dicatat sebagai transfer dari rekeningmu ke kartu ini, jadi saldo rekening berkurang dan tagihan kartu ikut turun.")
        }
    }
}

struct AccountEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.sortIndex) private var allAccounts: [Account]

    let account: Account?
    let currentBalance: Double

    @State private var name = ""
    @State private var kind: AccountKind = .cash
    @State private var balanceText = ""
    @State private var isNegative = false
    @State private var colorHex = Theme.palette[0]
    @State private var isHidden = false
    @State private var limitText = ""
    @State private var statementDay = 0
    @State private var dueDay = 0
    @State private var linkedID: UUID?
    @State private var last4 = ""
    @State private var network: CardNetwork = .none
    @State private var confirmDelete = false
    @State private var loaded = false

    private var parentChoices: [Account] {
        allAccounts.filter { $0.uid != account?.uid && !$0.kind.isCard && !$0.isHidden }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(kind.isCard ? "Nama kartu, mis. BCA Debit" : "Nama akun", text: $name)
                    Picker("Jenis", selection: $kind) {
                        ForEach(AccountKind.allCases) { k in
                            Label(k.label, systemImage: k.icon).tag(k)
                        }
                    }
                }

                switch kind {
                case .debit:
                    Section {
                        Picker("Rekening", selection: $linkedID) {
                            Text("Pilih rekening").tag(UUID?.none)
                            ForEach(parentChoices) { a in Text(a.name).tag(Optional(a.uid)) }
                        }
                    } header: {
                        Text("Terhubung ke")
                    } footer: {
                        Text("Kartu debit/ATM memakai saldo rekening ini. Belanja atau tarik tunai lewat kartu langsung mengurangi saldo rekening, dan saldonya tampil real time di kartu.")
                    }
                case .credit:
                    Section("Kartu kredit") {
                        HStack {
                            Text("Limit").foregroundStyle(.secondary)
                            Spacer()
                            Text("Rp").foregroundStyle(.secondary)
                            MoneyField(text: $limitText).multilineTextAlignment(.trailing).frame(maxWidth: 160)
                        }
                        HStack {
                            Text(account == nil ? "Sudah terpakai" : "Terpakai sekarang").foregroundStyle(.secondary)
                            Spacer()
                            Text("Rp").foregroundStyle(.secondary)
                            MoneyField(text: $balanceText).multilineTextAlignment(.trailing).frame(maxWidth: 160)
                        }
                        dayPicker("Tanggal cetak tagihan", $statementDay)
                        dayPicker("Tanggal jatuh tempo", $dueDay)
                    }
                default:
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
                }

                if kind.isCard {
                    Section {
                        TextField("4 digit terakhir (opsional)", text: $last4)
                            .keyboardType(.numberPad)
                            .onChange(of: last4) { _, v in
                                let d = String(v.filter(\.isNumber).prefix(4))
                                if d != v { last4 = d }
                            }
                        Picker("Jaringan", selection: $network) {
                            ForEach(CardNetwork.allCases) { Text($0.label).tag($0) }
                        }
                    } footer: {
                        Text("Cukup 4 digit terakhir untuk membedakan kartu. Jangan simpan nomor kartu lengkap, CVV, atau PIN.")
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
                    Toggle("Sembunyikan / arsipkan", isOn: $isHidden)
                }

                if account != nil {
                    Section {
                        Button("Hapus akun", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .appListBackground()
            .navigationTitle(account == nil ? (kind.isCard ? "Kartu Baru" : "Akun Baru") : "Ubah Akun")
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
                    if let a = account {
                        for card in allAccounts where card.linkedAccountID == a.uid { card.linkedAccountID = nil }
                        context.delete(a)
                    }
                    try? context.save()
                    dismiss()
                }
            } message: {
                Text("Transaksi lama tetap ada, tetapi akan tertulis \"Akun terhapus\". Kalau hanya ingin menyembunyikan, pakai \"Sembunyikan / arsipkan\".")
            }
            .onAppear(perform: load)
        }
    }

    private func dayPicker(_ title: String, _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            Text("Tidak diatur").tag(0)
            ForEach(1...31, id: \.self) { Text("Tanggal \($0)").tag($0) }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let a = account {
            name = a.name
            kind = a.kind
            colorHex = a.colorHex
            isHidden = a.isHidden
            limitText = a.creditLimit > 0 ? Fmt.plain(a.creditLimit) : ""
            statementDay = a.statementDay
            dueDay = a.dueDay
            linkedID = a.linkedAccountID
            last4 = a.cardLast4
            network = CardNetwork(rawValue: a.cardNetwork) ?? .none
            if a.kind == .credit {
                balanceText = Fmt.plain(max(0, -currentBalance))
            } else {
                balanceText = Fmt.plain(abs(currentBalance))
                isNegative = currentBalance < 0
            }
        } else {
            let count = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
            colorHex = Theme.palette[count % Theme.palette.count]
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let raw = Fmt.value(of: balanceText)
        let entered: Double = kind == .credit ? -raw : raw * (isNegative ? -1 : 1)

        let a: Account
        if let existing = account {
            a = existing
            let wasLinked = a.kind == .debit && a.linkedAccountID != nil
            if !wasLinked && kind != .debit {
                let movement = currentBalance - a.initialBalance
                a.initialBalance = entered - movement
            }
        } else {
            let count = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
            a = Account(name: trimmed, kind: kind, initialBalance: kind == .debit ? 0 : entered,
                        colorHex: colorHex, sortIndex: count)
            context.insert(a)
        }
        a.name = trimmed
        a.kind = kind
        a.colorHex = colorHex
        a.isHidden = isHidden
        a.creditLimit = kind == .credit ? Fmt.value(of: limitText) : 0
        a.statementDay = kind == .credit ? statementDay : 0
        a.dueDay = kind == .credit ? dueDay : 0
        a.linkedAccountID = kind == .debit ? linkedID : nil
        a.cardLast4 = kind.isCard ? last4 : ""
        a.cardNetwork = kind.isCard ? network.rawValue : ""
        try? context.save()
        dismiss()
    }
}
