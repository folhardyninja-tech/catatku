import SwiftUI

/// Pilihan perilaku layar Transaksi. Disimpan di UserDefaults supaya tetap ada
/// setelah aplikasi ditutup, dan bisa diubah di Lainnya › Pengaturan Transaksi.
enum Prefs {
    static let carryOver = "pref.carryOver"
    static let monthStartDay = "pref.monthStartDay"
    static let startScreen = "pref.startScreen"
    static let showNote = "pref.showNote"
    static let showTime = "pref.showTime"
    static let autocomplete = "pref.autocomplete"
    static let period = "pref.period"
    static let swapColors = "pref.swapColors"
    static let swipeDate = "pref.swipeDate"
    static let inputOrder = "pref.inputOrder"
    static let trendStart = "pref.trendStart"
    static let trendEnd = "pref.trendEnd"

    /// Tanggal mulai periode bulanan (1–28).
    static var monthStart: Int {
        let v = UserDefaults.standard.integer(forKey: monthStartDay)
        return v < 1 ? 1 : min(v, 28)
    }

    static var carryOverEnabled: Bool { bool(carryOver, fallback: true) }
    static var showNoteEnabled: Bool { bool(showNote, fallback: true) }
    static var showTimeEnabled: Bool { bool(showTime, fallback: true) }
    static var autocompleteEnabled: Bool { bool(autocomplete, fallback: true) }
    static var swapColorsOn: Bool { bool(swapColors, fallback: false) }
    static var swipeDateOn: Bool { bool(swipeDate, fallback: true) }
    static var startScreenIsCalendar: Bool { UserDefaults.standard.string(forKey: startScreen) == "kalender" }

    /// Rentang tanggal untuk periode "Rentang". Bawaannya 30 hari terakhir.
    static var trendRange: (start: Date, end: Date) {
        let defaults = UserDefaults.standard
        let now = Date()
        let savedStart = defaults.double(forKey: trendStart)
        let savedEnd = defaults.double(forKey: trendEnd)
        let from = savedStart > 0
            ? Date(timeIntervalSince1970: savedStart)
            : Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now
        let to = savedEnd > 0 ? Date(timeIntervalSince1970: savedEnd) : now
        return (Calendar.current.startOfDay(for: from), Calendar.current.startOfDay(for: to))
    }

    private static func bool(_ key: String, fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }
}

struct TxnSettingsView: View {
    @AppStorage(Prefs.carryOver) private var carryOver = true
    @AppStorage(Prefs.monthStartDay) private var monthStartDay = 1
    @AppStorage(Prefs.period) private var period = PeriodMode.monthly.rawValue
    @AppStorage(Prefs.startScreen) private var startScreen = "harian"
    @AppStorage(Prefs.showNote) private var showNote = true
    @AppStorage(Prefs.showTime) private var showTime = true
    @AppStorage(Prefs.swapColors) private var swapColors = false
    @AppStorage(Prefs.autocomplete) private var autocomplete = true
    @AppStorage(Prefs.inputOrder) private var inputOrder = "jumlah"
    @AppStorage(Prefs.swipeDate) private var swipeDate = true

    var body: some View {
        Form {
            Section {
                Toggle("Carry over", isOn: $carryOver)
                Picker("Periode", selection: $period) {
                    ForEach(PeriodMode.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Tanggal mulai bulan", selection: $monthStartDay) {
                    ForEach(1...28, id: \.self) { Text("\($0)").tag($0) }
                }
            } header: {
                Text("Hitungan")
            } footer: {
                Text("Carry over menambahkan sisa saldo sebelum periode ini ke kolom Pemasukan, jadi Total sama dengan saldo sampai akhir periode. Tanggal mulai bulan dipakai kalau gajian bukan tanggal 1 — misalnya 25, maka 25 November sampai 24 Desember dihitung satu bulan.")
            }

            Section {
                Picker("Tampilan awal", selection: $startScreen) {
                    Text("Harian").tag("harian")
                    Text("Kalender").tag("kalender")
                }
                Toggle("Tampilkan catatan", isOn: $showNote)
                Toggle("Tampilkan jam", isOn: $showTime)
                Toggle("Tukar warna pemasukan & pengeluaran", isOn: $swapColors)
            } header: {
                Text("Tampilan")
            } footer: {
                Text("Tampilan awal menentukan tab Transaksi dibuka dalam mode Harian atau Kalender. Tampilkan jam menaruh jam transaksi di baris keterangan. Tukar warna membuat pemasukan merah dan pengeluaran biru.")
            }

            Section {
                Picker("Urutan input", selection: $inputOrder) {
                    Text("Dari jumlah").tag("jumlah")
                    Text("Dari kategori").tag("kategori")
                }
                Toggle("Autocomplete catatan", isOn: $autocomplete)
                Toggle("Geser baris untuk ganti tanggal", isOn: $swipeDate)
            } header: {
                Text("Input")
            } footer: {
                Text("Dari kategori menaruh pilihan kategori di atas kolom jumlah dan tidak membuka keyboard angka. Autocomplete menawarkan catatan lama yang awalannya sama. Geser baris ke kiri atau ke kanan untuk memundurkan atau memajukan tanggalnya satu hari.")
            }
        }
        .appListBackground()
        .navigationTitle("Pengaturan Transaksi")
        .navigationBarTitleDisplayMode(.inline)
    }
}
