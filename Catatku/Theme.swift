import SwiftUI

enum Theme {
    static let accent = Color("AccentColor")
    /// Biru & merah dasar. Bisa ditukar lewat setelan "Tukar warna".
    private static let blue = Color(hex: "2F80ED")
    private static let red = Color(hex: "EB5757")
    static var income: Color { Prefs.swapColorsOn ? red : blue }
    static var expense: Color { Prefs.swapColorsOn ? blue : red }
    static let transfer = Color(hex: "8E8E93")
    static let radius: CGFloat = 22

    static let palette = [
        "5B5BD6", "2F80ED", "27AE60", "F2994A", "EB5757",
        "9B51E0", "00A3A3", "E0559B", "8D6E63", "607D8B"
    ]
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

enum Fmt {
    static let idLocale = Locale(identifier: "id_ID")

    static let number: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = idLocale
        f.maximumFractionDigits = 0
        return f
    }()

    static func plain(_ v: Double) -> String {
        number.string(from: NSNumber(value: v.rounded())) ?? "0"
    }

    static func money(_ v: Double, sign: Bool = false) -> String {
        let s = plain(abs(v))
        let prefix = v < 0 ? "-" : (sign && v > 0 ? "+" : "")
        return "\(prefix)Rp\(s)"
    }

    /// 24.000 -> "24rb", 1.250.000 -> "1,3jt"
    static func short(_ v: Double) -> String {
        let a = abs(v)
        if a >= 1_000_000 {
            return String(format: "%.1fjt", a / 1_000_000)
                .replacingOccurrences(of: ".0jt", with: "jt")
                .replacingOccurrences(of: ".", with: ",")
        }
        if a >= 1000 { return "\(Int((a / 1000).rounded()))rb" }
        return "\(Int(a))"
    }

    static func value(of text: String) -> Double {
        Double(text.filter { $0.isASCII && $0.isNumber }) ?? 0
    }

    private static func df(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = idLocale
        f.dateFormat = format
        return f
    }

    static let monthYear = df("LLLL yyyy")
    static let year = df("yyyy")
    static let shortMonth = df("MMM")
    static let weekday = df("EEEE")
    static let dayMonth = df("d MMM yyyy")
    static let dayMonthShort = df("d MMM")
    static let time = df("HH.mm")
}

extension Calendar {
    /// Awal periode bulanan. Tanggalnya mengikuti setelan "Tanggal mulai bulan":
    /// kalau diisi 25, periode 25 November – 24 Desember dihitung satu bulan.
    func startOfMonth(_ d: Date) -> Date {
        guard let first = date(from: dateComponents([.year, .month], from: d)) else { return d }
        let shifted = date(byAdding: .day, value: Prefs.monthStart - 1, to: first) ?? first
        if d >= shifted { return shifted }
        return date(byAdding: .month, value: -1, to: shifted) ?? shifted
    }

    func endOfMonth(_ d: Date) -> Date {
        date(byAdding: .month, value: 1, to: startOfMonth(d)) ?? d
    }

    /// Awal minggu menurut kalender perangkat (Senin/Minggu mengikuti regional).
    func startOfWeek(_ d: Date) -> Date {
        date(from: dateComponents([.yearForWeekOfYear, .weekOfYear], from: d)) ?? startOfDay(for: d)
    }

    func startOfYear(_ d: Date) -> Date {
        date(from: dateComponents([.year], from: d)) ?? d
    }
}

// MARK: - Reusable UI

/// Kartu Liquid Glass (iOS 26).
struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    var tint: Color? = nil
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(
                tint.map { Glass.regular.tint($0) } ?? .regular,
                in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            )
    }
}

/// Latar berwarna lembut supaya efek kaca terlihat.
struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let k: Double = scheme == .dark ? 1.3 : 1.0
        ZStack {
            Color(.systemGroupedBackground)
            Circle()
                .fill(Theme.accent.opacity(0.30 * k))
                .frame(width: 360, height: 360)
                .blur(radius: 90)
                .offset(x: -150, y: -320)
            Circle()
                .fill(Theme.income.opacity(0.22 * k))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: 170, y: -40)
            Circle()
                .fill(Color(hex: "E0559B").opacity(0.18 * k))
                .frame(width: 340, height: 340)
                .blur(radius: 100)
                .offset(x: -120, y: 340)
        }
        .ignoresSafeArea()
    }
}

extension View {
    func card(padding: CGFloat = 16, tint: Color? = nil) -> some View {
        modifier(CardModifier(padding: padding, tint: tint))
    }

    func appBackground() -> some View {
        background { AppBackground() }
    }

    /// Untuk List/Form: sembunyikan latar bawaan dan pakai latar aplikasi.
    func appListBackground() -> some View {
        scrollContentBackground(.hidden).background { AppBackground() }
    }
}

struct IconBadge: View {
    let icon: String
    let tint: Color
    var size: CGFloat = 40

    var body: some View {
        Text(icon)
            .font(.system(size: size * 0.5))
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                    .fill(tint.opacity(0.15))
            )
    }
}

struct MonthSwitcher: View {
    @Binding var month: Date

    var body: some View {
        HStack {
            Button { shift(-1) } label: { chevron("chevron.left") }
                .buttonStyle(.borderless)
            Spacer()
            Text(Fmt.monthYear.string(from: month).capitalized)
                .font(.headline)
                .contentTransition(.numericText())
            Spacer()
            Button { shift(1) } label: { chevron("chevron.right") }
                .buttonStyle(.borderless)
        }
    }

    private func chevron(_ name: String) -> some View {
        Image(systemName: name)
            .font(.subheadline.weight(.bold))
            .frame(width: 36, height: 36)
            .foregroundStyle(.primary)
            .glassEffect(.regular.interactive(), in: Circle())
    }

    private func shift(_ n: Int) {
        withAnimation(.snappy) {
            month = Calendar.current.date(byAdding: .month, value: n, to: month) ?? month
        }
    }
}

struct SummaryRow: View {
    let income: Double
    let expense: Double
    /// Bagian dari `income` yang dibawa dari bulan sebelumnya.
    var carried: Double = 0

    var body: some View {
        HStack(spacing: 0) {
            item("Pemasukan", income, Theme.income,
                 note: carried == 0 ? nil : "carry over \((carried < 0 ? "-" : "") + Fmt.short(carried))")
            Divider().frame(height: 34)
            item("Pengeluaran", expense, Theme.expense)
            Divider().frame(height: 34)
            item("Total", income - expense, .primary)
        }
    }

    private func item(_ title: String, _ v: Double, _ c: Color, note: String? = nil) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Fmt.money(v))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(c)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let note {
                Text(note)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// TextField angka yang otomatis memberi titik ribuan (15.000).
struct MoneyField: View {
    @Binding var text: String
    var placeholder = "0"

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.numberPad)
            .onChange(of: text) { _, new in
                let digits = new.filter { $0.isASCII && $0.isNumber }
                let formatted = digits.isEmpty ? "" : Fmt.plain(Double(digits) ?? 0)
                if formatted != new { text = formatted }
            }
    }
}

struct FieldRow<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            content
        }
        .padding(.vertical, 4)
    }
}
