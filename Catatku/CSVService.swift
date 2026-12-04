import Foundation
import SwiftData
import UniformTypeIdentifiers

struct ImportResult {
    var added = 0
    var duplicates = 0
    var skipped = 0
}

enum ImportError: LocalizedError {
    case empty
    case missingColumns

    var errorDescription: String? {
        switch self {
        case .empty: return "File kosong atau tidak terbaca."
        case .missingColumns: return "Kolom tanggal, jumlah, atau jenis transaksi tidak ditemukan. Pastikan baris pertama berisi judul kolom (mis. Period, IDR, Income/Expense)."
        }
    }
}

enum CSVService {

    static let importTypes: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .text, .data]

    /// Membaca file lalu mengimpornya. Mengembalikan pesan untuk ditampilkan.
    static func importFile(at url: URL, into context: ModelContext) -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try readFile(url)
            guard let text = decode(data), !text.isEmpty else {
                return "File tidak bisa dibaca sebagai teks. Pastikan formatnya CSV."
            }
            let r = try importText(text, into: context)
            var lines = ["\(r.added) transaksi berhasil diimpor."]
            if r.duplicates > 0 { lines.append("\(r.duplicates) dilewati karena sudah ada.") }
            if r.skipped > 0 { lines.append("\(r.skipped) baris tidak terbaca.") }
            if r.added > 0 { lines.append("Cek tab Akun: samakan saldo tiap akun dengan saldo aslimu lewat tombol Ubah.") }
            return lines.joined(separator: "\n")
        } catch {
            return "Gagal impor: \(error.localizedDescription)"
        }
    }

    /// Lewat NSFileCoordinator supaya file iCloud Drive yang belum terunduh ikut diunduh dulu.
    static func readFile(_ url: URL) throws -> Data {
        var coordError: NSError?
        var result: Result<Data, Error> = .failure(ImportError.empty)
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
            result = Result { try Data(contentsOf: readURL) }
        }
        if let e = coordError { throw e }
        return try result.get()
    }

    static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1)
    }

    // MARK: Parsing

    static func parse(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var chars = Array(text)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == delimiter {
                    row.append(field)
                    field = ""
                } else if c == "\n" || c == "\r\n" || c == "\r" {
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                } else {
                    field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    static func detectDelimiter(_ text: String) -> Character {
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r\n" && $0 != "\r" }
        let delims: [Character] = [",", ";", "\t"]
        let counts: [(Character, Int)] = delims.map { d in (d, firstLine.filter { $0 == d }.count) }
        return counts.max { $0.1 < $1.1 }?.0 ?? ","
    }

    /// Angka Excel (46332.85972), ISO, atau dd/MM/yyyy.
    static func parseDate(_ s: String) -> Date? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if let x = Double(t), x > 20000, x < 80000 {
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC") ?? .current
            guard let base = utc.date(from: DateComponents(year: 1899, month: 12, day: 30)) else { return nil }
            let days = x.rounded(.down)
            let dayDate = base.addingTimeInterval(days * 86400)
            var c = utc.dateComponents([.year, .month, .day], from: dayDate)
            let secs = Int(((x - days) * 86400).rounded())
            c.hour = secs / 3600
            c.minute = (secs % 3600) / 60
            c.second = secs % 60
            return Calendar.current.date(from: c)
        }
        for f in dateFormatters {
            if let d = f.date(from: t) { return d }
        }
        return nil
    }

    private static let dateFormatters: [DateFormatter] = [
        "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd",
        "dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm", "dd/MM/yyyy",
        "dd-MM-yyyy HH:mm", "dd-MM-yyyy",
        "M/d/yyyy H:mm:ss", "M/d/yyyy H:mm", "M/d/yyyy"
    ].map { fmt in
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = fmt
        return f
    }

    /// "24000", "24.000", "24,000.50", "Rp 1.250.000", "-5000"
    static func parseAmount(_ s: String) -> Double? {
        var t = s.replacingOccurrences(of: "Rp", with: "")
            .replacingOccurrences(of: "IDR", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
        guard !t.isEmpty else { return nil }
        let negative = t.hasPrefix("-") || (t.hasPrefix("(") && t.hasSuffix(")"))
        t = t.filter { $0.isNumber || $0 == "." || $0 == "," }
        let hasDot = t.contains("."), hasComma = t.contains(",")
        if hasDot && hasComma {
            let lastDot = t.lastIndex(of: ".")!, lastComma = t.lastIndex(of: ",")!
            if lastComma > lastDot {
                t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                t = t.replacingOccurrences(of: ",", with: "")
            }
        } else if hasComma {
            let parts = t.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count > 2 || (parts.count == 2 && parts[1].count == 3) {
                t = t.replacingOccurrences(of: ",", with: "")
            } else {
                t = t.replacingOccurrences(of: ",", with: ".")
            }
        } else if hasDot {
            let parts = t.split(separator: ".", omittingEmptySubsequences: false)
            if parts.count > 2 || (parts.count == 2 && parts[1].count == 3) {
                t = t.replacingOccurrences(of: ".", with: "")
            }
        }
        guard let v = Double(t) else { return nil }
        return negative ? -v : v
    }

    /// "🍜 Food" -> ("🍜", "Food")
    static func splitEmoji(_ s: String) -> (icon: String?, name: String) {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let first = t.first else { return (nil, t) }
        let isEmoji = first.unicodeScalars.contains { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2000) }
        if isEmoji {
            let rest = String(t.dropFirst()).trimmingCharacters(in: .whitespaces)
            return (String(first), rest.isEmpty ? t : rest)
        }
        return (nil, t)
    }

    static func guessKind(_ name: String) -> AccountKind {
        let n = name.lowercased()
        if n.contains("kredit") || n.contains("credit") || n.contains("paylater") { return .credit }
        if n.contains("debit") || n.contains("atm") { return .debit }
        if n.contains("cash") || n.contains("tunai") || n.contains("dompet") { return .cash }
        if n.contains("wallet") || n.contains("gopay") || n.contains("ovo") || n.contains("dana") || n.contains("shopeepay") { return .ewallet }
        if n.contains("darurat") || n.contains("tabungan") { return .savings }
        if n.contains("bank") || n.contains("bca") || n.contains("bri") || n.contains("bni") || n.contains("mandiri") || n.contains("jago") || n.contains("blu") || n.contains("krom") { return .bank }
        return .other
    }

    private static func key(_ t: Txn) -> String {
        "\(Int(t.date.timeIntervalSince1970 / 60))|\(Int(t.amount.rounded()))|\(t.typeRaw)|\(t.accountID?.uuidString ?? "")|\(t.toAccountID?.uuidString ?? "")"
    }

    // MARK: Import

    static func importText(_ raw: String, into context: ModelContext) throws -> ImportResult {
        let delimiter = detectDelimiter(raw)
        let rows = parse(raw, delimiter: delimiter).filter { r in
            r.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        guard let header = rows.first, rows.count > 1 else { throw ImportError.empty }
        let h = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        func col(_ names: [String]) -> Int? {
            for n in names { if let i = h.firstIndex(of: n) { return i } }
            return nil
        }

        guard let dateCol = col(["period", "date", "tanggal"]),
              let amountCol = col(["idr", "amount", "jumlah"]),
              let typeCol = col(["income/expense", "type", "jenis"]) else {
            throw ImportError.missingColumns
        }
        let accountCol = col(["accounts", "account", "akun"])
        let toCol = col(["toaccount", "to account", "ke akun"])
        let catCol = col(["category", "kategori"])
        let subCol = col(["subcategory", "subkategori"])
        let noteCol = col(["note", "catatan"])
        let descCol = col(["description", "deskripsi"])

        var accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let categories = (try? context.fetch(FetchDescriptor<TxCategory>())) ?? []
        let existing = (try? context.fetch(FetchDescriptor<Txn>())) ?? []

        var accByName: [String: Account] = [:]
        for a in accounts { accByName[a.name.lowercased()] = accByName[a.name.lowercased()] ?? a }
        var catByKey: [String: TxCategory] = [:]
        for c in categories { catByKey["\(c.kindRaw)|\(c.name.lowercased())"] = catByKey["\(c.kindRaw)|\(c.name.lowercased())"] ?? c }
        var catCount: [String: Int] = [:]
        for c in categories { catCount[c.kindRaw, default: 0] += 1 }
        // Hanya dicek terhadap data yang sudah ada, supaya dua jajan identik di menit yang sama tetap tercatat.
        let seen = Set(existing.map { key($0) })

        func account(_ name: String) -> Account {
            let k = name.lowercased()
            if let a = accByName[k] { return a }
            var kind = guessKind(name)
            if kind == .debit { kind = .bank }   // dari CSV tidak tahu rekening induknya
            let a = Account(name: name, kind: kind,
                            colorHex: Theme.palette[accounts.count % Theme.palette.count],
                            sortIndex: accounts.count)
            context.insert(a)
            accounts.append(a)
            accByName[k] = a
            return a
        }

        func category(_ raw: String, _ kind: TxType) -> TxCategory {
            let parts = splitEmoji(raw)
            let k = "\(kind.rawValue)|\(parts.name.lowercased())"
            if let c = catByKey[k] { return c }
            let fallback = kind == .income ? "💰" : "📦"
            let idx = catCount[kind.rawValue, default: 0]
            let c = TxCategory(name: parts.name, kind: kind, icon: parts.icon ?? fallback, sortIndex: idx)
            catCount[kind.rawValue] = idx + 1
            context.insert(c)
            catByKey[k] = c
            return c
        }

        var result = ImportResult()

        for r in rows.dropFirst() {
            func v(_ i: Int?) -> String {
                guard let i, i < r.count else { return "" }
                return r[i].trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let typeStr = v(typeCol).lowercased()
            let accName = v(accountCol)
            guard let amt = parseAmount(v(amountCol)) else { result.skipped += 1; continue }

            // Baris saldo awal dari file backup Catatku
            if typeStr == "opening" {
                if !accName.isEmpty { account(accName).initialBalance = amt }
                continue
            }

            guard let date = parseDate(v(dateCol)), amt != 0, !accName.isEmpty else {
                result.skipped += 1
                continue
            }

            let kind: TxType
            var catName = v(catCol)
            var toName = v(toCol)

            switch typeStr {
            case "exp.", "exp", "expense", "pengeluaran", "keluar", "pengel.":
                kind = .expense
            case "income", "inc.", "inc", "pemasukan", "masuk", "pemas.":
                kind = .income
            case "transfer-out", "transfer out", "transfer":
                kind = .transfer
                if toName.isEmpty { toName = catName }
                catName = ""
            case "transfer-in", "transfer in":
                // Pasangan dari Transfer-Out, cukup dicatat sekali.
                continue
            case "income balance":
                kind = .income
                catName = "Penyesuaian Saldo"
            case "expense balance":
                kind = .expense
                catName = "Penyesuaian Saldo"
            default:
                if typeStr.contains("exp") || typeStr.contains("keluar") {
                    kind = .expense
                } else if typeStr.contains("inc") || typeStr.contains("masuk") {
                    kind = .income
                } else if typeStr.isEmpty {
                    kind = amt < 0 ? .expense : .income
                } else {
                    result.skipped += 1
                    continue
                }
            }

            let t = Txn()
            t.date = date
            t.txType = kind
            t.amount = abs(amt)
            t.accountID = account(accName).uid
            if kind == .transfer {
                guard !toName.isEmpty else { result.skipped += 1; continue }
                t.toAccountID = account(toName).uid
            } else {
                t.categoryID = category(catName.isEmpty ? "Lainnya" : catName, kind).uid
                t.subcategory = v(subCol)
            }
            t.note = [v(noteCol), v(descCol)].filter { !$0.isEmpty }.joined(separator: " · ")

            let k = key(t)
            if seen.contains(k) {
                result.duplicates += 1
                continue
            }
            context.insert(t)
            result.added += 1
        }

        try context.save()
        return result
    }

    // MARK: Export

    static func export(txns: [Txn], accounts: [Account], categories: [TxCategory]) -> String {
        let accs = indexAccounts(accounts)
        let cats = indexCategories(categories)
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"

        func esc(_ s: String) -> String {
            if s.contains(",") || s.contains("\"") || s.contains("\n") {
                return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return s
        }
        func num(_ v: Double) -> String {
            v == v.rounded() ? String(Int64(v)) : String(v)
        }

        var lines = ["Date,Type,Amount,Account,ToAccount,Category,Subcategory,Note"]
        for a in accounts where a.initialBalance != 0 {
            lines.append(["", "Opening", num(a.initialBalance), esc(a.name), "", "", "", ""].joined(separator: ","))
        }
        for t in txns.sorted(by: { $0.date < $1.date }) {
            let type: String
            switch t.txType {
            case .expense: type = "Expense"
            case .income: type = "Income"
            case .transfer: type = "Transfer"
            }
            let acc = t.accountID.flatMap { accs[$0]?.name } ?? ""
            let to = t.toAccountID.flatMap { accs[$0]?.name } ?? ""
            let cat = t.categoryID.flatMap { cats[$0] }.map { "\($0.icon) \($0.name)" } ?? ""
            lines.append([
                df.string(from: t.date), type, num(t.amount), esc(acc), esc(to),
                esc(cat), esc(t.subcategory), esc(t.note)
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
