import SwiftUI
import SwiftData

struct DayGroup: Identifiable {
    let day: Date
    let items: [Txn]
    var id: Date { day }
}

struct TransactionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Txn.date, order: .reverse) private var allTxns: [Txn]
    @Query(sort: \Account.sortIndex) private var accounts: [Account]
    @Query(sort: \TxCategory.sortIndex) private var categories: [TxCategory]

    @State private var month = Calendar.current.startOfMonth(Date())
    @State private var mode: Mode = .daily
    @State private var selectedDay: Date?
    @State private var editing: Txn?
    @State private var showingAdd = false
    @State private var search = ""

    enum Mode: String, CaseIterable, Identifiable {
        case daily = "Harian"
        case calendar = "Kalender"
        var id: String { rawValue }
    }

    private var accountMap: [UUID: Account] { indexAccounts(accounts) }
    private var categoryMap: [UUID: TxCategory] { indexCategories(categories) }

    private var monthTxns: [Txn] {
        let start = month
        let end = Calendar.current.endOfMonth(month)
        return allTxns.filter { $0.date >= start && $0.date < end }
    }

    private var filtered: [Txn] {
        var list = monthTxns
        if mode == .calendar, let d = selectedDay {
            list = list.filter { Calendar.current.isDate($0.date, inSameDayAs: d) }
        }
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            let cats = categoryMap
            let accs = accountMap
            list = list.filter { t in
                let cat = t.categoryID.flatMap { cats[$0]?.name } ?? ""
                let acc = t.accountID.flatMap { accs[$0]?.name } ?? ""
                return t.note.lowercased().contains(q)
                    || t.subcategory.lowercased().contains(q)
                    || cat.lowercased().contains(q)
                    || acc.lowercased().contains(q)
                    || Fmt.plain(t.amount).contains(q)
            }
        }
        return list
    }

    private var groups: [DayGroup] {
        let dict = Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.date) }
        return dict.keys.sorted(by: >).map { day in
            DayGroup(day: day, items: (dict[day] ?? []).sorted { $0.date > $1.date })
        }
    }

    var body: some View {
        let totals = Ledger.totals(monthTxns)
        let accs = accountMap
        let cats = categoryMap

        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                List {
                    Section {
                        VStack(spacing: 16) {
                            MonthSwitcher(month: $month)
                            SummaryRow(income: totals.income, expense: totals.expense)
                        }
                        .card()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                    Section {
                        Picker("Tampilan", selection: $mode) {
                            ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                    if mode == .calendar {
                        Section {
                            CalendarGrid(month: month, txns: monthTxns, selected: $selectedDay)
                                .card(padding: 10)
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }

                    if groups.isEmpty {
                        Section {
                            ContentUnavailableView(
                                "Belum ada transaksi",
                                systemImage: "tray",
                                description: Text("Ketuk + untuk mencatat pemasukan atau pengeluaran.")
                            )
                        }
                        .listRowBackground(Color.clear)
                    }

                    ForEach(groups) { g in
                        Section {
                            ForEach(g.items) { t in
                                TxnRow(txn: t, accounts: accs, categories: cats)
                                    .contentShape(Rectangle())
                                    .onTapGesture { editing = t }
                                    .swipeActions {
                                        Button(role: .destructive) {
                                            context.delete(t)
                                            try? context.save()
                                        } label: {
                                            Label("Hapus", systemImage: "trash")
                                        }
                                    }
                            }
                        } header: {
                            DayHeader(day: g.day, items: g.items)
                        }
                    }

                    Color.clear.frame(height: 70)
                        .listRowBackground(Color.clear)
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(.compact)
                .searchable(text: $search, prompt: "Cari catatan, kategori, akun")
                .navigationTitle("Transaksi")

                Button { showingAdd = true } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 58, height: 58)
                        .background(Circle().fill(Theme.accent))
                        .shadow(color: Theme.accent.opacity(0.35), radius: 10, y: 5)
                }
                .padding(20)
            }
            .onChange(of: month) { selectedDay = nil }
            .sheet(isPresented: $showingAdd) {
                TxnEditor(txn: nil, defaultDate: defaultNewDate)
            }
            .sheet(item: $editing) { t in
                TxnEditor(txn: t, defaultDate: t.date)
            }
        }
    }

    /// Kalau sedang pilih tanggal di kalender, transaksi baru memakai tanggal itu.
    private var defaultNewDate: Date {
        guard mode == .calendar, let d = selectedDay else { return Date() }
        let cal = Calendar.current
        let now = cal.dateComponents([.hour, .minute], from: Date())
        return cal.date(bySettingHour: now.hour ?? 12, minute: now.minute ?? 0, second: 0, of: d) ?? d
    }
}

struct DayHeader: View {
    let day: Date
    let items: [Txn]

    var body: some View {
        let t = Ledger.totals(items)
        HStack(alignment: .center, spacing: 10) {
            Text(Calendar.current.component(.day, from: day), format: .number)
                .font(.title2.weight(.bold))
                .foregroundStyle(.primary)
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.weekday.string(from: day).capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(Fmt.monthYear.string(from: day).capitalized)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if t.income > 0 {
                Text(Fmt.money(t.income)).font(.caption.weight(.semibold)).foregroundStyle(Theme.income)
            }
            if t.expense > 0 {
                Text(Fmt.money(t.expense)).font(.caption.weight(.semibold)).foregroundStyle(Theme.expense)
            }
        }
        .monospacedDigit()
        .textCase(nil)
        .padding(.top, 6)
    }
}

struct TxnRow: View {
    let txn: Txn
    let accounts: [UUID: Account]
    let categories: [UUID: TxCategory]
    var perspective: UUID? = nil
    var showDate = false

    private var category: TxCategory? { txn.categoryID.flatMap { categories[$0] } }
    private var accountName: String { txn.accountID.flatMap { accounts[$0]?.name } ?? "Akun terhapus" }
    private var toName: String { txn.toAccountID.flatMap { accounts[$0]?.name } ?? "Akun terhapus" }
    private var categoryName: String { category?.name ?? "Tanpa kategori" }

    private var icon: String {
        txn.txType == .transfer ? "🔁" : (category?.icon ?? "📦")
    }

    private var title: String {
        if txn.txType == .transfer { return txn.note.isEmpty ? "Transfer" : txn.note }
        return txn.note.isEmpty ? categoryName : txn.note
    }

    private var subtitle: String {
        if txn.txType == .transfer { return "\(accountName) → \(toName)" }
        let sub = txn.subcategory.isEmpty ? "" : " · \(txn.subcategory)"
        if txn.note.isEmpty { return txn.subcategory.isEmpty ? accountName : txn.subcategory }
        return categoryName + sub
    }

    private var signedAmount: Double {
        switch txn.txType {
        case .income: return txn.amount
        case .expense: return -txn.amount
        case .transfer:
            if let p = perspective {
                return p == txn.toAccountID ? txn.amount : -txn.amount
            }
            return txn.amount
        }
    }

    private var amountText: String {
        if perspective != nil { return Fmt.money(signedAmount, sign: true) }
        return Fmt.money(txn.amount)
    }

    private var caption: String {
        if showDate { return Fmt.dayMonthShort.string(from: txn.date) }
        if txn.txType == .transfer { return Fmt.time.string(from: txn.date) }
        return accountName
    }

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(icon: icon, tint: txn.txType.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(amountText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(txn.txType.color)
                    .monospacedDigit()
                Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

struct CalendarGrid: View {
    let month: Date
    let txns: [Txn]
    @Binding var selected: Date?

    private var cal: Calendar { Calendar.current }

    private var weekdaySymbols: [String] {
        let s = cal.veryShortWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }

    private var leadingBlanks: Int {
        (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
    }

    private var days: [Date] {
        guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    /// Total (pemasukan, pengeluaran) tiap hari.
    private var totals: [Date: (Double, Double)] {
        var result: [Date: (Double, Double)] = [:]
        for t in txns {
            let d = cal.startOfDay(for: t.date)
            var cur = result[d] ?? (0, 0)
            if t.txType == .income { cur.0 += t.amount }
            if t.txType == .expense { cur.1 += t.amount }
            result[d] = cur
        }
        return result
    }

    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        let symbols = weekdaySymbols
        let totals = self.totals

        LazyVGrid(columns: cols, spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                Text(symbols[i])
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            ForEach(0..<leadingBlanks, id: \.self) { _ in
                Color.clear.frame(height: 52)
            }
            ForEach(days, id: \.self) { d in
                let t = totals[d] ?? (0, 0)
                let isSel = selected.map { cal.isDate($0, inSameDayAs: d) } ?? false
                let isToday = cal.isDateInToday(d)
                VStack(spacing: 1) {
                    Text(cal.component(.day, from: d), format: .number)
                        .font(.caption.weight(isToday ? .bold : .semibold))
                        .foregroundStyle(isToday ? Theme.accent : .primary)
                    if t.0 > 0 {
                        Text(Fmt.short(t.0)).font(.system(size: 9, weight: .medium)).foregroundStyle(Theme.income)
                    }
                    if t.1 > 0 {
                        Text(Fmt.short(t.1)).font(.system(size: 9, weight: .medium)).foregroundStyle(Theme.expense)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .top)
                .padding(.top, 4)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSel ? Theme.accent.opacity(0.18) : Color.clear)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.snappy) { selected = isSel ? nil : d }
                }
            }
        }
    }
}
