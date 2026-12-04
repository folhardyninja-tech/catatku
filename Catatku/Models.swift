import Foundation
import SwiftData
import SwiftUI

enum TxType: String, Codable, CaseIterable, Identifiable {
    case expense, income, transfer

    var id: String { rawValue }

    var label: String {
        switch self {
        case .expense: return "Pengeluaran"
        case .income: return "Pemasukan"
        case .transfer: return "Transfer"
        }
    }

    var color: Color {
        switch self {
        case .expense: return Theme.expense
        case .income: return Theme.income
        case .transfer: return Theme.transfer
        }
    }
}

/// Jenis akun. Kartu kredit punya limit & tagihan; kartu debit/ATM menumpang saldo rekening bank.
enum AccountKind: String, CaseIterable, Identifiable {
    case cash, bank, ewallet, savings, credit, debit, investment, loan, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cash: return "Tunai"
        case .bank: return "Bank"
        case .ewallet: return "E-Wallet"
        case .savings: return "Tabungan"
        case .credit: return "Kartu Kredit"
        case .debit: return "Kartu Debit/ATM"
        case .investment: return "Investasi"
        case .loan: return "Pinjaman"
        case .other: return "Lainnya"
        }
    }

    var icon: String {
        switch self {
        case .cash: return "banknote"
        case .bank: return "building.columns"
        case .ewallet: return "iphone.gen3"
        case .savings: return "lock.shield"
        case .credit: return "creditcard"
        case .debit: return "creditcard.and.123"
        case .investment: return "chart.line.uptrend.xyaxis"
        case .loan: return "hand.raised"
        case .other: return "square.stack"
        }
    }

    var isCard: Bool { self == .credit || self == .debit }

    /// Dari nama grup lama (versi 1.0) ke jenis akun.
    static func fromLegacy(_ group: String) -> AccountKind {
        switch group.lowercased() {
        case "tunai": return .cash
        case "bank": return .bank
        case "e-wallet": return .ewallet
        case "tabungan": return .savings
        case "kartu kredit": return .credit
        case "kartu debit", "kartu debit/atm": return .debit
        case "investasi": return .investment
        case "pinjaman": return .loan
        default: return .other
        }
    }
}

enum CardNetwork: String, CaseIterable, Identifiable {
    case none = "", visa = "VISA", mastercard = "Mastercard", gpn = "GPN", jcb = "JCB", amex = "AMEX"
    var id: String { rawValue }
    var label: String { self == .none ? "Tidak ada" : rawValue }
}

@Model
final class Account {
    var uid: UUID = UUID()
    var name: String = ""
    var group: String = "Lainnya"
    var initialBalance: Double = 0
    var colorHex: String = "5B5BD6"
    var sortIndex: Int = 0
    var isHidden: Bool = false
    var createdAt: Date = Date()

    // 1.2: jenis akun & kartu
    var kindRaw: String = ""
    var creditLimit: Double = 0
    /// Tanggal cetak tagihan (1–31), 0 = tidak diatur.
    var statementDay: Int = 0
    /// Tanggal jatuh tempo (1–31), 0 = tidak diatur.
    var dueDay: Int = 0
    /// Kartu debit/ATM: rekening bank tempat saldonya diambil.
    var linkedAccountID: UUID?
    var cardLast4: String = ""
    var cardNetwork: String = ""
    /// ID asal dari Money Manager, supaya impor ulang tidak dobel.
    var externalID: String = ""

    init(name: String, kind: AccountKind, initialBalance: Double = 0, colorHex: String = "5B5BD6", sortIndex: Int = 0) {
        self.uid = UUID()
        self.name = name
        self.kindRaw = kind.rawValue
        self.group = kind.label
        self.initialBalance = initialBalance
        self.colorHex = colorHex
        self.sortIndex = sortIndex
        self.isHidden = false
        self.createdAt = Date()
    }

    var color: Color { Color(hex: colorHex) }

    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? AccountKind.fromLegacy(group) }
        set {
            kindRaw = newValue.rawValue
            group = newValue.label
        }
    }
}

@Model
final class TxCategory {
    var uid: UUID = UUID()
    var name: String = ""
    var kindRaw: String = TxType.expense.rawValue
    var icon: String = "📦"
    var sortIndex: Int = 0
    var externalID: String = ""

    init(name: String, kind: TxType, icon: String, sortIndex: Int = 0) {
        self.uid = UUID()
        self.name = name
        self.kindRaw = kind.rawValue
        self.icon = icon
        self.sortIndex = sortIndex
    }

    var kind: TxType { TxType(rawValue: kindRaw) ?? .expense }
}

@Model
final class Txn {
    var uid: UUID = UUID()
    var date: Date = Date()
    var typeRaw: String = TxType.expense.rawValue
    var amount: Double = 0
    var accountID: UUID?
    var toAccountID: UUID?
    var categoryID: UUID?
    var subcategory: String = ""
    var note: String = ""
    var createdAt: Date = Date()
    var externalID: String = ""
    var photoCount: Int = 0

    init() {
        self.uid = UUID()
        self.date = Date()
        self.createdAt = Date()
    }

    var txType: TxType {
        get { TxType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }
}

/// Foto nota yang menempel di sebuah transaksi.
@Model
final class TxPhoto {
    var uid: UUID = UUID()
    var txnID: UUID = UUID()
    @Attribute(.externalStorage) var data: Data = Data()
    var createdAt: Date = Date()
    var sortIndex: Int = 0

    init(txnID: UUID, data: Data, sortIndex: Int = 0) {
        self.uid = UUID()
        self.txnID = txnID
        self.data = data
        self.createdAt = Date()
        self.sortIndex = sortIndex
    }
}

// MARK: - Helpers

enum Ledger {
    /// Kartu debit yang terhubung → rekening induknya.
    static func links(_ accounts: [Account]) -> [UUID: UUID] {
        let ids = Set(accounts.map(\.uid))
        var m: [UUID: UUID] = [:]
        for a in accounts where a.kind == .debit {
            if let l = a.linkedAccountID, l != a.uid, ids.contains(l) { m[a.uid] = l }
        }
        return m
    }

    /// Saldo tiap akun = saldo awal + semua pergerakan.
    /// Transaksi lewat kartu debit dibukukan ke rekening induknya, dan kartu debit menampilkan saldo rekening itu.
    static func balances(accounts: [Account], txns: [Txn]) -> [UUID: Double] {
        let link = links(accounts)
        func target(_ id: UUID) -> UUID { link[id] ?? id }

        var b: [UUID: Double] = [:]
        for a in accounts where link[a.uid] == nil { b[a.uid] = a.initialBalance }
        for t in txns {
            switch t.txType {
            case .income:
                if let id = t.accountID { b[target(id), default: 0] += t.amount }
            case .expense:
                if let id = t.accountID { b[target(id), default: 0] -= t.amount }
            case .transfer:
                if let id = t.accountID { b[target(id), default: 0] -= t.amount }
                if let id = t.toAccountID { b[target(id), default: 0] += t.amount }
            }
        }
        for (card, parent) in link { b[card] = b[parent] ?? 0 }
        return b
    }

    static func totals(_ txns: [Txn]) -> (income: Double, expense: Double) {
        var inc = 0.0, exp = 0.0
        for t in txns {
            if t.txType == .income { inc += t.amount }
            if t.txType == .expense { exp += t.amount }
        }
        return (inc, exp)
    }

    /// Hapus transaksi beserta foto notanya.
    static func delete(_ t: Txn, in context: ModelContext) {
        let id = t.uid
        if let photos = try? context.fetch(FetchDescriptor<TxPhoto>(predicate: #Predicate { $0.txnID == id })) {
            for p in photos { context.delete(p) }
        }
        context.delete(t)
    }
}

/// Info kartu kredit untuk ditampilkan.
struct CreditInfo {
    let used: Double
    let available: Double
    let utilization: Double
    let sinceStatement: Double
    let lastStatement: Date?
    let nextDue: Date?
    let daysToDue: Int?

    init(account: Account, balance: Double, txns: [Txn], now: Date = Date()) {
        let cal = Calendar.current
        used = max(0, -balance)
        available = account.creditLimit > 0 ? account.creditLimit - used : 0
        utilization = account.creditLimit > 0 ? min(1, used / account.creditLimit) : 0

        if account.statementDay > 0 {
            let s = CreditInfo.lastOccurrence(day: account.statementDay, onOrBefore: now, cal: cal)
            lastStatement = s
            let start = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: s)) ?? s
            sinceStatement = txns.filter {
                $0.accountID == account.uid && $0.txType == .expense && $0.date >= start
            }.reduce(0) { $0 + $1.amount }
        } else {
            lastStatement = nil
            sinceStatement = 0
        }

        if account.dueDay > 0 {
            let d = CreditInfo.nextOccurrence(day: account.dueDay, onOrAfter: now, cal: cal)
            nextDue = d
            daysToDue = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day
        } else {
            nextDue = nil
            daysToDue = nil
        }
    }

    private static func clampDay(_ day: Int, year: Int, month: Int, cal: Calendar) -> Date {
        let first = cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        let maxDay = cal.range(of: .day, in: .month, for: first)?.count ?? 28
        return cal.date(from: DateComponents(year: year, month: month, day: min(day, maxDay))) ?? first
    }

    static func lastOccurrence(day: Int, onOrBefore now: Date, cal: Calendar) -> Date {
        let c = cal.dateComponents([.year, .month], from: now)
        let thisMonth = clampDay(day, year: c.year ?? 2026, month: c.month ?? 1, cal: cal)
        if thisMonth <= now { return thisMonth }
        let prev = cal.date(byAdding: .month, value: -1, to: now) ?? now
        let p = cal.dateComponents([.year, .month], from: prev)
        return clampDay(day, year: p.year ?? 2026, month: p.month ?? 1, cal: cal)
    }

    static func nextOccurrence(day: Int, onOrAfter now: Date, cal: Calendar) -> Date {
        let today = cal.startOfDay(for: now)
        let c = cal.dateComponents([.year, .month], from: now)
        let thisMonth = clampDay(day, year: c.year ?? 2026, month: c.month ?? 1, cal: cal)
        if thisMonth >= today { return thisMonth }
        let next = cal.date(byAdding: .month, value: 1, to: now) ?? now
        let n = cal.dateComponents([.year, .month], from: next)
        return clampDay(day, year: n.year ?? 2026, month: n.month ?? 1, cal: cal)
    }
}

func indexAccounts(_ list: [Account]) -> [UUID: Account] {
    Dictionary(list.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
}

func indexCategories(_ list: [TxCategory]) -> [UUID: TxCategory] {
    Dictionary(list.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
}

enum Seed {
    /// Membuat akun & kategori bawaan hanya kalau masih kosong.
    static func ensureDefaults(_ context: ModelContext) {
        let accCount = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
        if accCount == 0 {
            let defaults: [(String, AccountKind, String)] = [
                ("Cash", .cash, "27AE60"),
                ("E-Wallet", .ewallet, "2F80ED"),
                ("Bank", .bank, "5B5BD6")
            ]
            for (i, d) in defaults.enumerated() {
                context.insert(Account(name: d.0, kind: d.1, colorHex: d.2, sortIndex: i))
            }
        }
        let catCount = (try? context.fetchCount(FetchDescriptor<TxCategory>())) ?? 0
        if catCount == 0 {
            let expense: [(String, String)] = [
                ("🍜", "Makan"), ("🚌", "Transportasi"), ("🛒", "Belanja"), ("🏠", "Kos"),
                ("📱", "Pulsa & Internet"), ("🎓", "Kuliah"), ("💊", "Kesehatan"),
                ("🎉", "Hiburan"), ("🧾", "Tagihan"), ("📦", "Lainnya")
            ]
            let income: [(String, String)] = [
                ("💰", "Uang Saku"), ("💼", "Gaji"), ("🎁", "Hadiah"), ("➕", "Lainnya")
            ]
            for (i, c) in expense.enumerated() {
                context.insert(TxCategory(name: c.1, kind: .expense, icon: c.0, sortIndex: i))
            }
            for (i, c) in income.enumerated() {
                context.insert(TxCategory(name: c.1, kind: .income, icon: c.0, sortIndex: i))
            }
        }
        try? context.save()
    }
}
