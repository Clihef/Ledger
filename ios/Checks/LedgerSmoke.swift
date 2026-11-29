
import Foundation

@main
struct LedgerSmoke {
    static func main() throws {
        let today = LedgerDate.make(2026, 11, 29)!
        let data = LedgerData()
        let rows = LedgerParser.parse("昨天 晚饭28 打车16.5\n2026-11-24 工资2000\n11.31\n午餐25", data: data, today: today)
        precondition(rows.map(\.date) == ["2026-11-28", "2026-11-28", "2026-11-24"])
        precondition(rows.map(\.amountCents) == [2800, 1650, 200000])
        precondition(rows.map(\.type) == [.expense, .expense, .income])
        precondition(rows.map { data.category($0.categoryId) } == ["餐饮", "交通", "其他"])
        precondition(LedgerParser.parse("午餐2.345", data: data, today: today).isEmpty)
        precondition(cents("92233720368547758.08") == nil)

        let week = Period.week.interval(today)
        precondition(LedgerDate.key(week.start) == "2026-11-23")
        precondition(LedgerDate.key(week.end) == "2026-11-30")
        precondition(rows.within(week).total == 204450)

        let androidJSON = Data("""
        {"formatVersion":1,"categories":[{"id":9,"name":"餐饮"}],
         "transactions":[{"id":7,"date":"2026-11-28","name":"午餐","amountCents":1234,
           "categoryId":9,"type":"EXPENSE","note":"","excludeFromDailyStats":true,"createdAt":1,"updatedAt":2}],
         "rules":[{"id":1,"keyword":"午餐","categoryName":"餐饮"}],
         "budgets":[{"period":"月","amountCents":5000}]}
        """.utf8)
        let backup = try LedgerData.read(androidJSON)
        let roundTrip = try LedgerData.read(backup.json())
        precondition(roundTrip == backup)
        precondition(roundTrip.transactions[0].excludeFromDailyStats)
        precondition(backup.csv().contains("\"12.34\""))
        var broken = backup
        broken.transactions.append(backup.transactions[0])
        do {
            _ = try LedgerData.read(broken.json())
            preconditionFailure("Accepted duplicate entry IDs")
        } catch LedgerError.invalidBackup {}
        print("Ledger smoke checks passed")
    }
}
