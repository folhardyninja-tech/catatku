# Catatku

Aplikasi pencatat keuangan iOS (SwiftUI + SwiftData, iOS 17 ke atas).
Fiturnya mirip Money Manager, dengan tampilan kartu yang bersih.

## Fitur

- **Transaksi**: daftar harian per periode (mingguan, bulanan, tahunan, rentang tanggal, keseluruhan), ringkasan pemasukan/pengeluaran/total dengan carry over, pencarian, geser baris untuk memindah tanggal
- **Kalender**: total per hari; ketuk tanggal untuk menyaring, dan tombol + langsung memakai tanggal itu
- **Catat cepat**: pengeluaran, pemasukan, transfer antar-akun; kategori + subkategori; catatan; salin jadi baru
- **Statistik**: donat per kategori (ketuk untuk melihat transaksinya) dan grafik 6 bulan
- **Akun**: kartu warna per akun, total saldo, riwayat per akun, *Saldo sekarang* untuk menyamakan saldo
- **Lainnya**: impor backup/CSV Money Manager, ekspor/backup CSV, kelola kategori
- **Setelan transaksi**: carry over, periode, tanggal mulai bulan, tampilan awal, catatan & jam, tukar warna pemasukan–pengeluaran, urutan input, autocomplete, geser baris

## Struktur

```
project.yml                 konfigurasi XcodeGen (membuat Catatku.xcodeproj)
Tools/MakeIcons.swift       membuat ikon aplikasi (merah saat terang, hitam-merah saat gelap)
.github/workflows/build.yml build otomatis di GitHub → file .ipa
Catatku/
  CatatkuApp.swift          titik masuk + tab bar
  Models.swift              Account, TxCategory, Txn, perhitungan saldo, data bawaan
  Theme.swift               warna, format Rupiah, komponen UI
  TransactionsView.swift    tab Transaksi + kalender
  TxnEditor.swift           form catat/ubah transaksi
  StatsView.swift           tab Statistik
  AccountsView.swift        tab Akun, detail & form akun
  SettingsView.swift        tab Lainnya, kategori
  TxnSettings.swift         setelan transaksi (carry over, tanggal mulai bulan, tampilan)
  Period.swift              periode mingguan/bulanan/tahunan/rentang/keseluruhan
  CSVService.swift          impor & ekspor CSV
```

## Cara build

### A. Punya Mac (paling mudah)
1. `brew install xcodegen`
2. Di folder ini: `swift Tools/MakeIcons.swift` (buat ikon), lalu `xcodegen generate`
3. Buka `Catatku.xcodeproj`, pilih target **Catatku** › *Signing & Capabilities* › pilih Team (Apple ID gratis juga bisa).
   Kalau bundle ID bentrok, ganti `com.catatku.app` jadi unik, misalnya `com.namakamu.catatku`.
4. Colok iPhone, pilih sebagai tujuan, tekan ▶︎.
   Dengan Apple ID gratis, aplikasi perlu dipasang ulang tiap 7 hari.

### B. Tanpa Mac (lewat GitHub)
1. Buat repo baru di GitHub, unggah isi folder ini (termasuk folder `.github`).
2. Buka tab **Actions** › *Build Catatku IPA* › **Run workflow**.
3. Setelah selesai (±5–10 menit), unduh `Catatku-unsigned.ipa` dari bagian *Artifacts*.
4. Pasang ke iPhone dengan alat sideload yang menandatangani ulang memakai Apple ID-mu
   (misalnya Sideloadly, AltStore/SideStore). File ini belum ditandatangani, jadi tidak bisa dipasang langsung.

## Pindah dari Money Manager

1. Di Money Manager, ekspor data ke Excel, lalu simpan sebagai **CSV** (seperti `2026-11-07-Sheet1.csv`).
2. Di Catatku: **Lainnya › Impor CSV (Money Manager)** › pilih file.
3. Akun dan kategori dibuat otomatis (emoji di nama kategori ikut terbawa). Pasangan Transfer-Out/Transfer-In dijadikan satu transfer.
4. Saldo awal sebelum data pertama tidak ada di file ekspor. Jadi buka tab **Akun**, pilih akun › **Ubah**, lalu isi *Saldo sekarang* sesuai saldo asli.

Mengimpor file yang sama dua kali aman, karena transaksi yang sudah ada dilewati.
