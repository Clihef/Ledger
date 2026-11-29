
import Foundation

enum LedgerParser {
    private static let rules: [(String, [String])] = [
        ("餐饮", ["早餐", "午饭", "午餐", "晚饭", "晚餐", "夜宵", "咖啡", "奶茶", "食堂", "包子", "豆浆", "面包", "聚餐", "饭团", "便利蜂", "便利店", "零食", "餐厅", "外卖", "库迪"]),
        ("交通", ["地铁", "公交", "打车", "滴滴", "出租车", "车票", "高铁"]),
        ("娱乐", ["ktv", "电影", "台球", "颐和园", "游戏", "门票"]),
        ("运动", ["健身", "篮球", "羽毛球", "游泳"]),
        ("购物", ["购物", "衣服", "鞋", "超市"]),
        ("生活用品", ["棉签", "纸巾", "洗发", "牙膏"]),
        ("学习", ["书", "课程", "文具"]),
        ("医疗", ["药", "医院", "诊所"]),
        ("住房", ["房租", "水电", "物业"]),
        ("旅行", ["旅游", "酒店", "住宿", "机票"]),
        ("人情/社交", ["红包", "礼物", "请客"]),
        ("数码", ["电脑", "手机", "耳机"]),
    ]
    private static let datePattern = #"(?:(\d{4})[.年/-])?(\d{1,2})[.月/-](\d{1,2})日?"#
    private static let dateOnly = regex("^" + datePattern + "$")
    private static let prefix = regex(#"^(今天|昨天|前天|"# + datePattern + #")\s*"#)
    private static let entry = regex(#"^(.+?)\s*(?<![0-9.])([0-9]+(?:\.[0-9]{1,2})?)\s*(?:元|块)?$"#)
    private static let boundary = regex(#"(?<=\d)\s+(?=[^\d\s])"#)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    private static func groups(_ regex: NSRegularExpression, _ text: String) -> [String]? {
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }

    static func infer(_ name: String, remembered: [CategoryRule] = []) -> String {
        let lower = name.lowercased()
        if let match = remembered.filter({ lower.contains($0.keyword.lowercased()) }).max(by: { $0.keyword.count < $1.keyword.count }) {
            return match.categoryName
        }
        return rules.first { $0.1.contains(where: { lower.contains($0) }) }?.0 ?? "其他"
    }

    static func parse(_ text: String, data: LedgerData, today: Date = Date()) -> [Entry] {
        var activeDate: Date? = today
        return text.replacingOccurrences(of: "，", with: "\n").replacingOccurrences(of: "；", with: "\n")
            .components(separatedBy: .newlines).flatMap { line -> [Entry] in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let split = boundary.stringByReplacingMatches(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed), withTemplate: "\n")
                return split.components(separatedBy: "\n").compactMap { raw in
                    var part = raw.trimmingCharacters(in: .whitespaces)
                    if let match = groups(prefix, part) {
                        activeDate = resolve(match[1], today: today)
                        part = String(part.dropFirst(match[0].count)).trimmingCharacters(in: .whitespaces)
                    }
                    guard let date = activeDate, groups(dateOnly, part) == nil,
                          let match = groups(entry, part), let amount = cents(match[2]) else { return nil }
                    let name = match[1].trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "：:")))
                    guard !name.isEmpty else { return nil }
                    let income = ["收入", "工资", "奖金", "退款"].contains(where: { name.hasPrefix($0) })
                    let category = income ? "其他" : infer(name, remembered: data.rules)
                    return Entry(date: LedgerDate.key(date), name: name, amountCents: amount,
                                 categoryId: data.categories.first { $0.name == category }?.id ?? data.fallbackCategory,
                                 type: income ? .income : .expense)
                }
            }
    }

    private static func resolve(_ text: String, today: Date) -> Date? {
        let calendar = LedgerDate.calendar
        if let offset = ["今天": 0, "昨天": -1, "前天": -2][text] {
            return calendar.date(byAdding: .day, value: offset, to: today)
        }
        guard let match = groups(dateOnly, text), let month = Int(match[2]), let day = Int(match[3]) else { return nil }
        return LedgerDate.make(Int(match[1]) ?? calendar.component(.year, from: today), month, day)
    }
}
