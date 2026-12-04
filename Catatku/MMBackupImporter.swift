import Foundation
import SwiftData
import SQLite3

/// Impor file backup Money Manager (.mmbak). Isinya database SQLite (Core Data) dengan tabel
/// ZASSET (akun), ZCATEGORY (kategori + subkategori), dan ZINOUTCOME (transaksi).
enum MMBackupImporter {

    enum Mode { case replace, merge }

    struct Result {
        var transactions = 0
        var duplicates = 0
        var skipped = 0
        var accounts = 0
        var categories = 0
        var photoRefs = 0
        /// Transfer yang hanya punya satu sisi (pasangannya sudah dihapus di MM).
        var orphanTransfers = 0
    }

    enum Failure: LocalizedError {
        case cannotOpen(String)
        case notMoneyManager

        var errorDescription: String? {
            switch self {
            case .cannotOpen(let m): return "File backup tidak bisa dibuka: \(m)"
            case .notMoneyManager: return "File ini bukan backup Money Manager (tabel ZINOUTCOME tidak ditemukan)."
            }
        }
    }

    /// File SQLite diawali "SQLite format 3\0".
    static func isSQLite(_ data: Data) -> Bool {
        data.count >= 16 && data.prefix(15) == Data("SQLite format 3".utf8)
    }

    static func run(path: String, mode: Mode, into context: ModelContext) throws -> Result {
        let db = try SQLiteReader(path: path)
        guard db.hasTable("ZINOUTCOME"), db.hasTable("ZASSET") else { throw Failure.notMoneyManager }

        if mode == .replace {
            try? context.delete(model: TxPhoto.self)
            try? context.delete(model: Txn.self)
            try? context.delete(model: Account.self)
            try? context.delete(model: TxCategory.self)
            try? context.save()
        }

        var result = Result()

        // ---- Data yang sudah ada (untuk mode gabung) ----
        var accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        var categories = (try? context.fetch(FetchDescriptor<TxCategory>())) ?? []
        let existingTxIDs = Set(((try? context.fetch(FetchDescriptor<Txn>())) ?? []).map(\.externalID).filter { !$0.isEmpty })

        func isDeleted(_ r: Row) -> Bool { r.int("ZISDEL") == 1 }

        // ---- Transaksi aktif dulu, supaya tahu akun terhapus mana yang masih dipakai ----
        let txRows = db.rows("SELECT * FROM ZINOUTCOME").filter { !isDeleted($0) }
        var usedAssets = Set<String>()
        for r in txRows {
            usedAssets.insert(r.str("ZASSETUID"))
            let to = r.str("ZTOASSETUID")
            if !to.isEmpty { usedAssets.insert(to) }
        }

        // Transfer di Money Manager tersimpan sebagai dua baris: ZDO_TYPE 3 (keluar) dan
        // 4 (masuk). Pasangan sisi keluarnya didata dulu, supaya baris "masuk" yang
        // pasangannya sudah dihapus di MM tetap tercatat dan saldo tidak berkurang.
        func pairKey(amount: Double, date: Double, asset: String) -> String {
            "\(String(format: "%.2f", amount))|\(String(format: "%.3f", date))|\(asset)"
        }
        var unpairedOutgoing: [String: Int] = [:]
        for r in txRows where r.str("ZDO_TYPE") == "3" {
            let key = pairKey(amount: abs(r.double("ZAMOUNT") ?? r.double("ZAMOUNTACCOUNT") ?? 0),
                              date: r.double("ZDATE") ?? 0,
                              asset: r.str("ZTOASSETUID"))
            unpairedOutgoing[key, default: 0] += 1
        }

        // ---- Akun ----
        var accountByExt: [String: Account] = [:]
        for a in accounts where !a.externalID.isEmpty { accountByExt[a.externalID] = a }
        var accountByName: [String: Account] = [:]
        for a in accounts { accountByName[a.name.lowercased()] = accountByName[a.name.lowercased()] ?? a }

        let assetRows = db.rows("SELECT * FROM ZASSET ORDER BY ZORDER")
        var pendingLinks: [(Account, String)] = []
        for r in assetRows {
            let ext = r.str("ZUID")
            guard !ext.isEmpty else { continue }
            let deleted = isDeleted(r)
            // Akun yang sudah dihapus di Money Manager dan tidak punya transaksi tidak perlu dibawa.
            if deleted && !usedAssets.contains(ext) { continue }

            let name = r.str("ZNICNAME").isEmpty ? "Akun" : r.str("ZNICNAME")
            let kind = kindFor(group: r.str("ZGROUPUID"))

            let a: Account
            if let found = accountByExt[ext] ?? (deleted ? nil : accountByName[name.lowercased()]) {
                a = found
            } else {
                a = Account(name: deleted ? "\(name) (arsip)" : name,
                            kind: kind,
                            colorHex: Theme.palette[accounts.count % Theme.palette.count],
                            sortIndex: accounts.count)
                a.isHidden = deleted
                context.insert(a)
                accounts.append(a)
                result.accounts += 1
            }
            a.externalID = ext
            if a.kind == .credit {
                a.statementDay = Int(r.str("ZCARD_DAYFIN")) ?? a.statementDay
                a.dueDay = Int(r.str("ZCARD_DAYPAY")) ?? a.dueDay
            }
            if kind == .debit {
                let parent = r.str("ZCARDASSETUID")
                if !parent.isEmpty { pendingLinks.append((a, parent)) }
            }
            accountByExt[ext] = a
            accountByName[a.name.lowercased()] = a
        }
        for (card, parentExt) in pendingLinks {
            if let p = accountByExt[parentExt], p.uid != card.uid { card.linkedAccountID = p.uid }
        }

        // ---- Kategori ----
        struct MMCat { let name: String; let icon: String?; let kind: TxType; let parent: String }
        var mmCats: [String: MMCat] = [:]
        for r in db.rows("SELECT * FROM ZCATEGORY ORDER BY ZORDER") {
            let parts = CSVService.splitEmoji(r.str("ZNAME").trimmingCharacters(in: .whitespaces))
            let kind: TxType = r.str("ZDOTYPE") == "0" ? .income : .expense
            var parent = r.str("ZPUID")
            if parent == "0" { parent = "" }
            mmCats[r.str("ZUID")] = MMCat(name: parts.name, icon: parts.icon, kind: kind, parent: parent)
        }

        var catByKey: [String: TxCategory] = [:]
        for c in categories { catByKey["\(c.kindRaw)|\(c.name.lowercased())"] = catByKey["\(c.kindRaw)|\(c.name.lowercased())"] ?? c }
        var catCount: [String: Int] = [:]
        for c in categories { catCount[c.kindRaw, default: 0] += 1 }

        func category(named name: String, icon: String?, kind: TxType) -> TxCategory {
            let key = "\(kind.rawValue)|\(name.lowercased())"
            if let c = catByKey[key] { return c }
            let idx = catCount[kind.rawValue, default: 0]
            let c = TxCategory(name: name, kind: kind,
                               icon: icon ?? defaultIcon(for: name, kind: kind),
                               sortIndex: idx)
            catCount[kind.rawValue] = idx + 1
            context.insert(c)
            categories.append(c)
            catByKey[key] = c
            result.categories += 1
            return c
        }

        /// Kategori MM → (kategori induk, nama subkategori)
        func resolveCategory(_ uid: String, kind: TxType) -> (TxCategory, String) {
            if uid == "-4" { return (category(named: "Penyesuaian Saldo", icon: "⚖️", kind: kind), "") }
            guard let c = mmCats[uid] else { return (category(named: "Lainnya", icon: nil, kind: kind), "") }
            if !c.parent.isEmpty, let p = mmCats[c.parent] {
                return (category(named: p.name, icon: p.icon, kind: kind), c.name)
            }
            return (category(named: c.name, icon: c.icon, kind: kind), "")
        }

        // ---- Transaksi ----
        for r in txRows {
            let ext = r.str("ZUID")
            let type = r.str("ZDO_TYPE")
            let amount = abs(r.double("ZAMOUNT") ?? r.double("ZAMOUNTACCOUNT") ?? 0)
            let ts = r.double("ZDATE") ?? 0

            // Transfer masuk: kalau sisi keluarnya ada, transaksinya sudah tercatat sekali.
            if type == "4" {
                let key = pairKey(amount: amount, date: ts, asset: r.str("ZASSETUID"))
                if let n = unpairedOutgoing[key], n > 0 {
                    unpairedOutgoing[key] = n - 1
                    continue
                }
            }
            if !ext.isEmpty && existingTxIDs.contains(ext) { result.duplicates += 1; continue }

            guard let acc = accountByExt[r.str("ZASSETUID")] else { result.skipped += 1; continue }
            guard amount > 0, ts > 0 else { result.skipped += 1; continue }

            let t = Txn()
            t.externalID = ext
            t.date = Date(timeIntervalSinceReferenceDate: ts)
            t.amount = amount
            t.accountID = acc.uid
            t.note = [r.str("ZCONTENT"), r.str("ZMEMO")]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " · ")

            switch type {
            case "3":
                if let to = accountByExt[r.str("ZTOASSETUID")] {
                    t.txType = .transfer
                    t.toAccountID = to.uid
                } else {
                    // Tujuan transfernya tidak ada: catat sebagai pengeluaran supaya
                    // saldo tidak bertambah diam-diam.
                    t.txType = .expense
                    t.categoryID = category(named: "Transfer Keluar", icon: "🔁", kind: .expense).uid
                    result.orphanTransfers += 1
                }
            case "4":
                // Transfer masuk tanpa pasangan (sisi keluarnya sudah dihapus di MM).
                t.txType = .income
                t.categoryID = category(named: "Transfer Masuk", icon: "🔁", kind: .income).uid
                result.orphanTransfers += 1
            case "0", "7":
                t.txType = .income
                let (c, sub) = resolveCategory(r.str("ZCATEGORYUID"), kind: .income)
                t.categoryID = c.uid
                t.subcategory = sub
            case "1", "8":
                t.txType = .expense
                let (c, sub) = resolveCategory(r.str("ZCATEGORYUID"), kind: .expense)
                t.categoryID = c.uid
                t.subcategory = sub
            default:
                result.skipped += 1
                continue
            }
            context.insert(t)
            result.transactions += 1
        }

        if db.hasTable("ZPHOTO") {
            result.photoRefs = db.rows("SELECT ZISDEL FROM ZPHOTO").filter { !isDeleted($0) }.count
        }

        try context.save()
        return result
    }

    static func kindFor(group: String) -> AccountKind {
        switch group {
        case "11": return .cash
        case "1": return .bank
        case "2": return .credit
        case "3": return .debit
        case "4": return .savings
        case "6": return .ewallet
        case "8": return .investment
        case "5", "9": return .loan
        default: return .other
        }
    }

    static func defaultIcon(for name: String, kind: TxType) -> String {
        let n = name.lowercased()
        let table: [(String, String)] = [
            ("makan", "🍜"), ("minum", "🥤"), ("food", "🍜"), ("parkir", "🅿️"), ("rokok", "🚬"),
            ("kos", "🏠"), ("transport", "🚌"), ("bensin", "⛽️"), ("pendidikan", "🎓"), ("kuliah", "🎓"),
            ("darurat", "🛟"), ("admin", "🏦"), ("perawatan", "🧴"), ("komunikasi", "📱"), ("pulsa", "📱"),
            ("liburan", "🏖️"), ("gaji", "💼"), ("saku", "💰"), ("bunga", "📈"), ("lupa", "❓"),
            ("hadiah", "🎁"), ("belanja", "🛒"), ("kesehatan", "💊")
        ]
        for (k, icon) in table where n.contains(k) { return icon }
        return kind == .income ? "💰" : "📦"
    }
}

// MARK: - SQLite kecil (read-only)

struct Row {
    let values: [String: Any]

    func str(_ k: String) -> String {
        switch values[k] {
        case let s as String: return s
        case let i as Int64: return String(i)
        case let d as Double: return d == d.rounded() ? String(Int64(d)) : String(d)
        default: return ""
        }
    }

    func int(_ k: String) -> Int64? {
        switch values[k] {
        case let i as Int64: return i
        case let d as Double: return Int64(d)
        case let s as String: return Int64(s)
        default: return nil
        }
    }

    func double(_ k: String) -> Double? {
        switch values[k] {
        case let d as Double: return d
        case let i as Int64: return Double(i)
        case let s as String: return Double(s)
        default: return nil
        }
    }
}

final class SQLiteReader {
    private var db: OpaquePointer?

    init(path: String) throws {
        if sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) != SQLITE_OK {
            let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? "tidak dikenal"
            sqlite3_close(db)
            db = nil
            throw MMBackupImporter.Failure.cannotOpen(msg)
        }
    }

    deinit { sqlite3_close(db) }

    func hasTable(_ name: String) -> Bool {
        !rows("SELECT name FROM sqlite_master WHERE type='table' AND name='\(name)'").isEmpty
    }

    func rows(_ sql: String) -> [Row] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var out: [Row] = []
        let n = sqlite3_column_count(stmt)
        while sqlite3_step(stmt) == SQLITE_ROW {
            var v: [String: Any] = [:]
            for i in 0..<n {
                let name = String(cString: sqlite3_column_name(stmt, i))
                switch sqlite3_column_type(stmt, i) {
                case SQLITE_INTEGER: v[name] = sqlite3_column_int64(stmt, i)
                case SQLITE_FLOAT: v[name] = sqlite3_column_double(stmt, i)
                case SQLITE_TEXT:
                    if let c = sqlite3_column_text(stmt, i) { v[name] = String(cString: c) }
                default: break
                }
            }
            out.append(Row(values: v))
        }
        return out
    }
}
