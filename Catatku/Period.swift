import SwiftUI

/// Rentang waktu yang ditampilkan di tab Transaksi.
enum PeriodMode: String, CaseIterable, Identifiable {
    case weekly, monthly, yearly, all, trend

    var id: String { rawValue }

    var label: String {
        switch self {
        case .weekly: return "Mingguan"
        case .monthly: return "Bulanan"
        case .yearly: return "Tahunan"
        case .all: return "Keseluruhan"
        case .trend: return "Rentang"
        }
    }
}

/// Periode yang sedang dilihat. `start` inklusif, `end` eksklusif.
struct Period {
    let mode: PeriodMode
    let anchor: Date

    private var cal: Calendar { Calendar.current }

    var start: Date {
        switch mode {
        case .weekly: return cal.startOfWeek(anchor)
        case .monthly: return cal.startOfMonth(anchor)
        case .yearly: return cal.startOfYear(anchor)
        case .all: return .distantPast
        case .trend: return cal.startOfDay(for: Prefs.trendRange.start)
        }
    }

    var end: Date {
        switch mode {
        case .weekly: return cal.date(byAdding: .day, value: 7, to: start) ?? anchor
        case .monthly: return cal.endOfMonth(anchor)
        case .yearly: return cal.date(byAdding: .year, value: 1, to: start) ?? anchor
        case .all: return .distantFuture
        case .trend:
            let last = cal.startOfDay(for: Prefs.trendRange.end)
            return cal.date(byAdding: .day, value: 1, to: last) ?? anchor
        }
    }

    var canShift: Bool {
        mode == .weekly || mode == .monthly || mode == .yearly
    }

    var title: String {
        switch mode {
        case .weekly:
            let last = cal.date(byAdding: .day, value: -1, to: end) ?? start
            return "\(Fmt.dayMonthShort.string(from: start)) – \(Fmt.dayMonth.string(from: last))"
        case .monthly:
            return Fmt.monthYear.string(from: start).capitalized
        case .yearly:
            return Fmt.year.string(from: start)
        case .all:
            return "Semua transaksi"
        case .trend:
            let last = cal.date(byAdding: .day, value: -1, to: end) ?? start
            return "\(Fmt.dayMonthShort.string(from: start)) – \(Fmt.dayMonth.string(from: last))"
        }
    }

    /// Titik acuan baru setelah digeser (tombol ‹ ›).
    func shifted(_ n: Int) -> Date {
        switch mode {
        case .weekly: return cal.date(byAdding: .day, value: 7 * n, to: start) ?? anchor
        case .monthly: return cal.date(byAdding: .month, value: n, to: start) ?? anchor
        case .yearly: return cal.date(byAdding: .year, value: n, to: start) ?? anchor
        case .all, .trend: return anchor
        }
    }
}

/// Judul periode dengan tombol geser ‹ ›.
struct PeriodHeader: View {
    let period: Period
    var onShift: (Int) -> Void
    var onEditRange: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if period.canShift {
                Button { onShift(-1) } label: { chevron("chevron.left") }
                    .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            VStack(spacing: 2) {
                Text(period.title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
                if period.mode == .trend {
                    Button("Ubah tanggal", action: onEditRange)
                        .font(.caption2)
                }
            }
            Spacer(minLength: 0)
            if period.canShift {
                Button { onShift(1) } label: { chevron("chevron.right") }
                    .buttonStyle(.plain)
            }
        }
    }

    private func chevron(_ name: String) -> some View {
        Image(systemName: name)
            .font(.subheadline.weight(.bold))
            .frame(width: 36, height: 36)
            .foregroundStyle(.primary)
            .glassEffect(.regular.interactive(), in: Circle())
    }
}

/// Pemilih tanggal untuk periode "Rentang".
struct TrendRangeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.trendStart) private var startStamp = 0.0
    @AppStorage(Prefs.trendEnd) private var endStamp = 0.0
    @State private var start = Prefs.trendRange.start
    @State private var end = Prefs.trendRange.end

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Dari", selection: $start, displayedComponents: .date)
                DatePicker("Sampai", selection: $end, in: start..., displayedComponents: .date)
            }
            .appListBackground()
            .navigationTitle("Rentang Tanggal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        startStamp = start.timeIntervalSince1970
                        endStamp = end.timeIntervalSince1970
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
