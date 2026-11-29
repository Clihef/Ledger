
import Foundation

struct Category: Codable, Identifiable, Equatable {
    var id: Int64
    var name: String
}

struct CategoryRule: Codable, Equatable {
    var id: Int64
    var keyword: String
    var categoryName: String
}

struct Budget: Codable, Equatable {
    var period: String
    var amountCents: Int64
}

enum EntryType: String, Codable, CaseIterable, Identifiable {
    case expense = "EXPENSE", income = "INCOME"
    var id: Self { self }
    var label: String { self == .expense ? "支出" : "收入" }
}

struct Entry: Codable, Identifiable, Equatable {
    var id: Int64 = 0
    var date: String = LedgerDate.key(Date())
    var name = ""
    var amountCents: Int64 = 0
    var categoryId: Int64
    var type: EntryType = .expense
    var note = ""
    var excludeFromDailyStats = false
    var createdAt: Int64 = 0
    var updatedAt: Int64 = 0
}

enum LedgerDate {
    static var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.firstWeekday = 2
        return result
    }

    static func make(_ year: Int, _ month: Int, _ day: Int) -> Date? {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day),
              let value = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              calendar.component(.day, from: value) == day else { return nil }
        return value
    }

    static func parse(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let value = make(parts[0], parts[1], parts[2]), self.key(value) == key else { return nil }
        return value
    }

    static func key(_ date: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 1, p.month ?? 1, p.day ?? 1)
    }
}

enum Period: String, CaseIterable, Identifiable {
    case day = "日", week = "周", month = "月", year = "年"
    var id: Self { self }
    var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }
    func interval(_ date: Date) -> DateInterval {
        LedgerDate.calendar.dateInterval(of: component, for: date)!
    }
    func shift(_ date: Date, by offset: Int) -> Date {
        LedgerDate.calendar.date(byAdding: component, value: offset, to: date) ?? date
    }
}

func cents(_ text: String) -> Int64? {
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard input.range(of: #"^[0-9]+(?:\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
    let parts = input.split(separator: ".")
    guard let whole = Int64(parts[0]), whole <= Int64.max / 100 else { return nil }
    let fraction = parts.count == 2 ? (Int64(parts[1]) ?? 0) * (parts[1].count == 1 ? 10 : 1) : 0
    let (value, overflow) = (whole * 100).addingReportingOverflow(fraction)
    return !overflow && value > 0 ? value : nil
}

func amountText(_ value: Int64) -> String {
    "\(value / 100).\(String(format: "%02lld", value % 100))"
}

func money(_ value: Int64) -> String { "¥" + amountText(value) }

extension Sequence where Element == Entry {
    var total: Int64 {
        reduce(0) { sum, row in
            let (value, overflow) = sum.addingReportingOverflow(row.amountCents)
            return overflow ? Int64.max : value
        }
    }

    func within(_ range: DateInterval) -> [Entry] {
        let start = LedgerDate.key(range.start)
        let end = LedgerDate.key(range.end)
        return filter { $0.date >= start && $0.date < end }
    }
}

struct LedgerData: Codable, Equatable {
    var formatVersion = 1
    var categories = [
        "餐饮", "交通", "购物", "娱乐", "生活用品", "学习", "医疗", "住房", "旅行", "人情/社交", "数码", "运动", "其他"
    ].enumerated().map { Category(id: Int64($0.offset + 1), name: $0.element) }
    var transactions: [Entry] = []
    var rules: [CategoryRule] = []
    var budgets: [Budget] = []

    func category(_ id: Int64) -> String { categories.first { $0.id == id }?.name ?? "其他" }
    var fallbackCategory: Int64 { categories.first { $0.name == "其他" }?.id ?? categories[0].id }
    var expenses: [Entry] { transactions.filter { $0.type == .expense } }

    func validated() throws -> Self {
        let ids = Set(categories.map(\.id))
        guard formatVersion == 1, !ids.isEmpty, ids.count == categories.count,
              Set(categories.map(\.name)).count == categories.count,
              categories.allSatisfy({ $0.id > 0 && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              Set(transactions.map(\.id)).count == transactions.count,
              transactions.allSatisfy({ $0.id > 0 && $0.amountCents > 0 && ids.contains($0.categoryId) &&
                  !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && LedgerDate.parse($0.date) != nil }),
              Set(rules.map(\.id)).count == rules.count, Set(rules.map(\.keyword)).count == rules.count,
              rules.allSatisfy({ $0.id > 0 && !$0.keyword.isEmpty && categories.map(\.name).contains($0.categoryName) }),
              Set(budgets.map(\.period)).count == budgets.count,
              budgets.allSatisfy({ ["日", "周", "月"].contains($0.period) && $0.amountCents >= 0 }) else {
            throw LedgerError.invalidBackup
        }
        return self
    }

    static func read(_ data: Data) throws -> Self {
        try JSONDecoder().decode(Self.self, from: data).validated()
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    func csv() -> String {
        let header = "id,date,name,amount,category,type,note,excludeFromDailyStats,createdAt,updatedAt"
        let lines = transactions.map { row in
            [String(row.id), row.date, row.name, amountText(row.amountCents), category(row.categoryId),
             row.type.rawValue, row.note, String(row.excludeFromDailyStats), String(row.createdAt), String(row.updatedAt)]
                .map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
                .joined(separator: ",")
        }
        return ([header] + lines).joined(separator: "\n") + "\n"
    }
}

enum LedgerError: LocalizedError {
    case invalidBackup, idOverflow, unreadable
    var errorDescription: String? {
        switch self {
        case .invalidBackup: return "备份格式或账单数据无效。"
        case .idOverflow: return "无法分配新的记录编号。"
        case .unreadable: return "本机账本无法读取。可从有效备份恢复。"
        }
    }
}

func nextID(_ ids: [Int64]) throws -> Int64 {
    let (value, overflow) = (ids.max() ?? 0).addingReportingOverflow(1)
    if overflow { throw LedgerError.idOverflow }
    return value
}
