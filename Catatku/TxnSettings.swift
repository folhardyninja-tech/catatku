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

    /// Tanggal mulai periode bulanan (1–28).
    static var monthStart: Int {
        let v = UserDefaults.standard.integer(forKey: monthStartDay)
        return v < 1 ? 1 : min(v, 28)
    }

    static var carryOverEnabled: Bool { bool(carryOver, fallback: true) }
    static var showNoteEnabled: Bool { bool(showNote, fallback: true) }
    static var showTimeEnabled: Bool { bool(showTime, fallback: true) }
    static var autocompleteEnabled: Bool { bool(autocomplete, fallback: true) }
    static var startScreenIsCalendar: Bool { UserDefaults.standard.string(forKey: startScreen) == "kalender" }

    private static func bool(_ key: String, fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }
}

struct TxnSettingsView: View {
    @AppStorage(Prefs.carryOver) private var carryOver = true
    @AppStorage(Prefs.monthStartDay) private var monthStartDay = 1
    @AppStorage(Prefs.startScreen) private var startScreen = "harian"
    @AppStorage(Prefs.showNote) private var showNote = true
    @AppStorage(Prefs.showTime) private var showTime = true
    @AppStorage(Prefs.autocomplete) private var autocomplete = true

    var body: some View {
        Form {
            Section {
                Toggle("Carry over", isOn: $carryOver)
                Picker("Tanggal mulai bulan", selection: $monthStartDay) {
                    ForEach(1...28, id: \.self) { Text("\($0)").tag($0) }
                }
            } header: {
                Text("Hitungan")
            } footer: {
                Text("Carry over menambahkan sisa saldo bulan sebelumnya ke kolom Pemasukan, jadi Total sama dengan saldo sampai akhir bulan itu. Tanggal mulai bulan dipakai kalau gajian bukan tanggal 1 — misalnya 25, maka 25 November sampai 24 Desember dihitung satu bulan.")
            }

            Section {
                Picker("Tampilan awal", selection: $startScreen) {
                    Text("Harian").tag("harian")
                    Text("Kalender").tag("kalender")
                }
                Toggle("Tampilkan catatan", isOn: $showNote)
                Toggle("Tampilkan jam", isOn: $showTime)
            } header: {
                Text("Tampilan")
            } footer: {
                Text("Tampilan awal menentukan tab Transaksi dibuka dalam mode Harian atau Kalender. Tampilkan jam menaruh jam transaksi di baris keterangan.")
            }

            Section {
                Toggle("Autocomplete catatan", isOn: $autocomplete)
            } header: {
                Text("Input")
            } footer: {
                Text("Saat mengetik catatan, Catatku menawarkan catatan lama yang awalannya sama.")
            }
        }
        .appListBackground()
        .navigationTitle("Pengaturan Transaksi")
        .navigationBarTitleDisplayMode(.inline)
    }
}
