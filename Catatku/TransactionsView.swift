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

    @AppStorage(Prefs.carryOver) private var carryOver = true
    @AppStorage(Prefs.period) private var periodRaw = PeriodMode.monthly.rawValue

    @State private var anchor = Date()
    @State private var editingRange = false
    @State private var mode: Mode = Prefs.startScreenIsCalendar ? .calendar : .daily
    @State private var selectedDay: Date?
    @State private var editing: Txn?
    @State private var showingAdd = false
    @State private var search = ""
    @State private var pendingDelete: Txn?

    enum Mode: String, CaseIterable, Identifiable {
        case daily = "Harian"
        case calendar = "Kalender"
        var id: String { rawValue }
    }

    private var accountMap: [UUID: Account] { indexAccounts(accounts) }
    private var categoryMap: [UUID: TxCategory] { indexCategories(categories) }

    private var period: Period {
        Period(mode: PeriodMode(rawValue: periodRaw) ?? .monthly, anchor: anchor)
    }

    private var periodTxns: [Txn] {
        let start = period.start
        let end = period.end
        return allTxns.filter { $0.date >= start && $0.date < end }
    }

    /// Ringkasan periode yang dilihat. Dengan carry over, Pemasukan ikut membawa saldo
    /// dari semua transaksi sebelum periode ini (ditambah saldo awal akun), jadi Total
    /// sama dengan saldo sampai akhir periode — seperti Money Manager.
    private var summary: (income: Double, expense: Double, carried: Double) {
        let current = Ledger.totals(periodTxns)
        guard carryOver else { return (current.income, current.expense, 0) }
        let before = Ledger.totals(allTxns.filter { $0.date < period.start })
        let opening = accounts.reduce(0) { $0 + $1.initialBalance }
        let carried = before.income - before.expense + opening
        return (current.income + carried, current.expense, carried)
    }

    private var filtered: [Txn] {
        var list = periodTxns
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
        let totals = summary
        let accs = accountMap
        let cats = categoryMap
        let dayGroups = groups

        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    VStack(spacing: 14) {
                        HStack {
                            Picker("Periode", selection: $periodRaw) {
                                ForEach(PeriodMode.allCases) { Text($0.label).tag($0.rawValue) }
                            }
                            .pickerStyle(.menu)
                            .tint(.secondary)
                            Spacer(minLength: 0)
                        }
                        PeriodHeader(period: period,
                                     onShift: { shiftPeriod($0) },
                                     onEditRange: { editingRange = true })
                        SummaryRow(income: totals.income,
                                   expense: totals.expense,
                                   carried: totals.carried)
                    }
                    .card()

                    Picker("Tampilan", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if mode == .calendar {
                        CalendarGrid(month: Calendar.current.startOfMonth(anchor),
                                     txns: periodTxns,
                                     selected: $selectedDay)
                            .card(padding: 10)
                    }

                    if dayGroups.isEmpty {
                        ContentUnavailableView(
                            "Belum ada transaksi",
                            systemImage: "tray",
                            description: Text("Ketuk + untuk mencatat pemasukan atau pengeluaran.")
                        )
                        .padding(.top, 30)
                    }

                    ForEach(dayGroups) { g in
                        VStack(spacing: 0) {
                            DayHeader(day: g.day, items: g.items)
                                .padding(.bottom, 8)
                            ForEach(Array(g.items.enumerated()), id: \.element.id) { i, t in
                                if i > 0 { Divider().padding(.leading, 52) }
                                TxnRow(txn: t, accounts: accs, categories: cats,
                                       onShiftDate: { shiftDate(t, days: $0) })
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                                    .onTapGesture { editing = t }
                                    .contextMenu {
                                        Button { editing = t } label: { Label("Ubah", systemImage: "pencil") }
                                        Button { duplicate(t) } label: { Label("Salin jadi baru", systemImage: "doc.on.doc") }
                                        Button(role: .destructive) { pendingDelete = t } label: { Label("Hapus", systemImage: "trash") }
                                    }
                            }
                        }
                        .card(padding: 14)
                    }

                    Color.clear.frame(height: 80)
                }
                .padding(.horizontal)
                .padding(.top, 4)
            }
            .appBackground()
            .searchable(text: $search, prompt: "Cari catatan, kategori, akun")
            .navigationTitle("Transaksi")
            .overlay(alignment: .bottomTrailing) {
                Button { showingAdd = true } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.bold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(Theme.accent)
                .padding(.trailing, 20)
                .padding(.bottom, 16)
            }
            .onChange(of: periodRaw) { _, new in
                selectedDay = nil
                if new == PeriodMode.trend.rawValue { editingRange = true }
            }
            .onChange(of: anchor) { _, _ in selectedDay = nil }
            .sheet(isPresented: $editingRange) {
                TrendRangeSheet()
            }
            .sheet(isPresented: $showingAdd) {
                TxnEditor(txn: nil, defaultDate: defaultNewDate)
            }
            .sheet(item: $editing) { t in
                TxnEditor(txn: t, defaultDate: t.date)
            }
            .confirmationDialog("Hapus transaksi ini?",
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Hapus", role: .destructive) {
                    if let t = pendingDelete {
                        Ledger.delete(t, in: context)
                        try? context.save()
                    }
                    pendingDelete = nil
                }
            }
        }
    }

    private func duplicate(_ src: Txn) {
        let t = Txn()
        t.txType = src.txType
        t.amount = src.amount
        t.accountID = src.accountID
        t.toAccountID = src.toAccountID
        t.categoryID = src.categoryID
        t.subcategory = src.subcategory
        t.note = src.note
        t.date = Date()
        context.insert(t)
        try? context.save()
    }

    private func shiftPeriod(_ n: Int) {
        withAnimation(.snappy) { anchor = period.shifted(n) }
    }

    /// Geser satu baris untuk memindahkan tanggalnya (-1 = sehari sebelumnya).
    private func shiftDate(_ t: Txn, days: Int) {
        guard let d = Calendar.current.date(byAdding: .day, value: days, to: t.date) else { return }
        t.date = d
        try? context.save()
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
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.weekday.string(from: day).capitalized)
                    .font(.caption.weight(.semibold))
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
    }
}

struct TxnRow: View {
    let txn: Txn
    let accounts: [UUID: Account]
    let categories: [UUID: TxCategory]
    var perspective: UUID? = nil
    var showDate = false
    /// Kalau diisi, baris bisa digeser ke kiri/kanan untuk memindah tanggalnya.
    var onShiftDate: ((Int) -> Void)? = nil

    @AppStorage(Prefs.showNote) private var showNote = true
    @AppStorage(Prefs.showTime) private var showTime = true
    @AppStorage(Prefs.swipeDate) private var swipeEnabled = true
    @State private var dragOffset: CGFloat = 0

    private var category: TxCategory? { txn.categoryID.flatMap { categories[$0] } }
    private var accountName: String { txn.accountID.flatMap { accounts[$0]?.name } ?? "Akun terhapus" }
    private var toName: String { txn.toAccountID.flatMap { accounts[$0]?.name } ?? "Akun terhapus" }
    private var categoryName: String { category?.name ?? "Tanpa kategori" }

    private var icon: String {
        txn.txType == .transfer ? "🔁" : (category?.icon ?? "📦")
    }

    private var title: String {
        if txn.txType == .transfer {
            return (showNote && !txn.note.isEmpty) ? txn.note : "Transfer"
        }
        if showNote, !txn.note.isEmpty { return txn.note }
        return categoryName
    }

    private var subtitle: String {
        let base: String
        if txn.txType == .transfer {
            base = "\(accountName) → \(toName)"
        } else if !showNote || txn.note.isEmpty {
            base = txn.subcategory.isEmpty ? accountName : txn.subcategory
        } else {
            base = categoryName + (txn.subcategory.isEmpty ? "" : " · \(txn.subcategory)")
        }
        return showTime ? "\(Fmt.time.string(from: txn.date)) · \(base)" : base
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
        return accountName
    }

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(icon: icon, tint: txn.txType.color)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if txn.photoCount > 0 {
                        Image(systemName: "paperclip")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                }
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
        .offset(x: dragOffset)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(abs(dragOffset) > 60 ? Theme.accent.opacity(0.14) : Color.clear)
        )
        .simultaneousGesture(swipeGesture)
    }

    /// Geser ke kiri = tanggal maju sehari, ke kanan = tanggal mundur sehari.
    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard swipeEnabled, onShiftDate != nil,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                dragOffset = max(-120, min(120, value.translation.width))
            }
            .onEnded { value in
                guard swipeEnabled, onShiftDate != nil,
                      abs(value.translation.width) > abs(value.translation.height) else {
                    withAnimation(.snappy) { dragOffset = 0 }
                    return
                }
                let dx = value.translation.width
                withAnimation(.snappy) { dragOffset = 0 }
                guard abs(dx) > 60 else { return }
                onShiftDate?(dx < 0 ? 1 : -1)
            }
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
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isSel ? Theme.accent.opacity(0.22) : Color.clear)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.snappy) { selected = isSel ? nil : d }
                }
            }
        }
    }
}
