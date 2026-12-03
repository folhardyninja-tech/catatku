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

    init(name: String, group: String, initialBalance: Double = 0, colorHex: String = "5B5BD6", sortIndex: Int = 0) {
        self.uid = UUID()
        self.name = name
        self.group = group
        self.initialBalance = initialBalance
        self.colorHex = colorHex
        self.sortIndex = sortIndex
        self.isHidden = false
        self.createdAt = Date()
    }

    var color: Color { Color(hex: colorHex) }
}

@Model
final class TxCategory {
    var uid: UUID = UUID()
    var name: String = ""
    var kindRaw: String = TxType.expense.rawValue
    var icon: String = "📦"
    var sortIndex: Int = 0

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

// MARK: - Helpers

enum Ledger {
    /// Saldo tiap akun = saldo awal + semua pergerakan.
    static func balances(accounts: [Account], txns: [Txn]) -> [UUID: Double] {
        var b: [UUID: Double] = [:]
        for a in accounts { b[a.uid] = a.initialBalance }
        for t in txns {
            switch t.txType {
            case .income:
                if let id = t.accountID { b[id, default: 0] += t.amount }
            case .expense:
                if let id = t.accountID { b[id, default: 0] -= t.amount }
            case .transfer:
                if let id = t.accountID { b[id, default: 0] -= t.amount }
                if let id = t.toAccountID { b[id, default: 0] += t.amount }
            }
        }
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
            let defaults: [(String, String, String)] = [
                ("Cash", "Tunai", "27AE60"),
                ("E-Wallet", "E-Wallet", "2F80ED"),
                ("Bank", "Bank", "5B5BD6")
            ]
            for (i, d) in defaults.enumerated() {
                context.insert(Account(name: d.0, group: d.1, colorHex: d.2, sortIndex: i))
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
