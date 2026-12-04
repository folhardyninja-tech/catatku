import SwiftUI
import SwiftData
import Charts

struct CategorySlice: Identifiable {
    let id: String
    let categoryID: UUID?
    let name: String
    let icon: String
    let amount: Double
    let color: Color
}

struct MonthBar: Identifiable {
    let id = UUID()
    let label: String
    let kind: String
    let value: Double
}

struct StatsView: View {
    @Query(sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(sort: \TxCategory.sortIndex) private var categories: [TxCategory]
    @Query(sort: \Account.sortIndex) private var accounts: [Account]

    @State private var month = Calendar.current.startOfMonth(Date())
    @State private var kind: TxType = .expense

    private var cal: Calendar { Calendar.current }

    private func monthTxns(_ m: Date) -> [Txn] {
        let end = cal.endOfMonth(m)
        return txns.filter { $0.date >= m && $0.date < end }
    }

    private var slices: [CategorySlice] {
        let cats = indexCategories(categories)
        let list = monthTxns(month).filter { $0.txType == kind }
        let grouped = Dictionary(grouping: list) { $0.categoryID }
        let sorted = grouped
            .map { (key: $0.key, total: $0.value.reduce(0) { $0 + $1.amount }) }
            .sorted { $0.total > $1.total }
        return sorted.enumerated().map { i, e in
            let c = e.key.flatMap { cats[$0] }
            return CategorySlice(
                id: e.key?.uuidString ?? "none",
                categoryID: e.key,
                name: c?.name ?? "Tanpa kategori",
                icon: c?.icon ?? "📦",
                amount: e.total,
                color: Color(hex: Theme.palette[i % Theme.palette.count])
            )
        }
    }

    private var trend: [MonthBar] {
        (0..<6).reversed().flatMap { i -> [MonthBar] in
            let m = cal.date(byAdding: .month, value: -i, to: month) ?? month
            let t = Ledger.totals(monthTxns(m))
            let label = Fmt.shortMonth.string(from: m).capitalized
            return [
                MonthBar(label: label, kind: "Pemasukan", value: t.income),
                MonthBar(label: label, kind: "Pengeluaran", value: t.expense)
            ]
        }
    }

    var body: some View {
        let data = slices
        let total = data.reduce(0) { $0 + $1.amount }

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    MonthSwitcher(month: $month).card()

                    Picker("Jenis", selection: $kind) {
                        Text("Pengeluaran").tag(TxType.expense)
                        Text("Pemasukan").tag(TxType.income)
                    }
                    .pickerStyle(.segmented)

                    VStack {
                        if data.isEmpty {
                            ContentUnavailableView("Tidak ada data", systemImage: "chart.pie",
                                                   description: Text("Belum ada \(kind.label.lowercased()) di bulan ini."))
                        } else {
                            ZStack {
                                Chart(data) { s in
                                    SectorMark(
                                        angle: .value("Jumlah", s.amount),
                                        innerRadius: .ratio(0.64),
                                        angularInset: 1.5
                                    )
                                    .cornerRadius(5)
                                    .foregroundStyle(s.color)
                                }
                                .frame(height: 230)

                                VStack(spacing: 2) {
                                    Text("Total").font(.caption).foregroundStyle(.secondary)
                                    Text(Fmt.money(total))
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(kind.color)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                    .card()

                    if !data.isEmpty {
                        VStack(spacing: 14) {
                            ForEach(data) { s in
                                NavigationLink {
                                    CategoryTxnList(
                                        title: "\(s.icon) \(s.name)",
                                        txns: monthTxns(month).filter { $0.txType == kind && $0.categoryID == s.categoryID },
                                        accounts: accounts,
                                        categories: categories
                                    )
                                } label: {
                                    sliceRow(s, total: total)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .card()
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("6 bulan terakhir").font(.subheadline.weight(.semibold))
                        Chart(trend) { b in
                            BarMark(
                                x: .value("Bulan", b.label),
                                y: .value("Jumlah", b.value)
                            )
                            .foregroundStyle(by: .value("Jenis", b.kind))
                            .position(by: .value("Jenis", b.kind))
                            .cornerRadius(4)
                        }
                        .chartForegroundStyleScale(["Pemasukan": Theme.income, "Pengeluaran": Theme.expense])
                        .chartYAxis {
                            AxisMarks { v in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let d = v.as(Double.self) { Text(Fmt.short(d)) }
                                }
                            }
                        }
                        .frame(height: 200)
                    }
                    .card()
                }
                .padding()
            }
            .appBackground()
            .navigationTitle("Statistik")
        }
    }

    private func sliceRow(_ s: CategorySlice, total: Double) -> some View {
        let pct = total > 0 ? s.amount / total : 0
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                IconBadge(icon: s.icon, tint: s.color, size: 34)
                Text(s.name).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(pct, format: .percent.precision(.fractionLength(0)))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(s.color.opacity(0.15)))
                    .foregroundStyle(s.color)
                Spacer()
                Text(Fmt.money(s.amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            ProgressView(value: pct)
                .tint(s.color)
        }
        .contentShape(Rectangle())
    }
}

struct CategoryTxnList: View {
    let title: String
    let txns: [Txn]
    let accounts: [Account]
    let categories: [TxCategory]
    @State private var editing: Txn?

    var body: some View {
        let accs = indexAccounts(accounts)
        let cats = indexCategories(categories)
        List {
            Section {
                LabeledContent("Total", value: Fmt.money(txns.reduce(0) { $0 + $1.amount }))
                LabeledContent("Jumlah transaksi", value: "\(txns.count)")
            }
            Section {
                ForEach(txns.sorted { $0.date > $1.date }) { t in
                    TxnRow(txn: t, accounts: accs, categories: cats, showDate: true)
                        .contentShape(Rectangle())
                        .onTapGesture { editing = t }
                }
            }
        }
        .appListBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { t in TxnEditor(txn: t, defaultDate: t.date) }
    }
}
