
import SwiftUI
import Charts

func rangeLabel(_ range: DateInterval) -> String {
    let end = Period.day.shift(range.end, by: -1)
    let startKey = LedgerDate.key(range.start)
    let endKey = LedgerDate.key(end)
    return startKey == endKey ? startKey : "\(startKey) 至 \(endKey)"
}

private struct TrendPoint: Identifiable {
    var id: Date { range.start }
    let range: DateInterval
    let amount: Int64
}

private struct CategoryTotal: Identifiable {
    let id: Int64
    let name: String
    let amount: Int64
}

struct StatsView: View {
    private let chartColors: [Color] = [.teal, .orange, .blue, .purple, .pink, .indigo, .green, .brown, .cyan, .red, .mint, .yellow, .gray]
    let data: LedgerData
    let openBills: (BillFilter) -> Void
    @State private var period: Period? = .week
    @State private var anchor = Date()
    @State private var customStart = Period.day.shift(Date(), by: -29)
    @State private var customEnd = Date()
    @State private var dailyOnly = false

    private var range: DateInterval {
        if let period { return period.interval(anchor) }
        let start = Period.day.interval(customStart).start
        return DateInterval(start: start, end: Period.day.interval(max(customStart, customEnd)).end)
    }

    private var options: [Date] {
        guard let period else { return [] }
        let current = period.interval(Date()).start
        let recent = period.shift(current, by: period == .year ? -4 : -11)
        let firstEntry = data.expenses.map(\.date).min().flatMap(LedgerDate.parse) ?? recent
        let minimum = min(recent, period.interval(firstEntry).start)
        return Array(sequence(first: current) { value in
            let previous = period.shift(value, by: -1)
            return previous >= minimum ? previous : nil
        }.prefix(120)).withSelected(period.interval(anchor).start)
    }

    var body: some View {
        let range = range
        let all = data.expenses.within(range)
        let rows = dailyOnly ? all.filter { !$0.excludeFromDailyStats } : all
        let total = rows.total
        let special = all.filter(\.excludeFromDailyStats).total
        let elapsedEnd = min(range.end, Period.day.interval(Date()).end)
        let days = max(1, LedgerDate.calendar.dateComponents([.day], from: range.start, to: elapsedEnd).day ?? 1)
        let previousTotal = previousSpending(before: range)
        let groups = Dictionary(grouping: rows, by: \.date)
        let peak = groups.map { (date: $0.key, amount: $0.value.total) }
            .max { ($0.amount, $0.date) < ($1.amount, $1.date) }
        let categories = Dictionary(grouping: rows, by: \.categoryId)
            .map { CategoryTotal(id: $0.key, name: data.category($0.key), amount: $0.value.total) }
            .sorted { ($0.amount, $0.id) > ($1.amount, $1.id) }

        List {
            Section {
                Picker("统计周期", selection: $period) {
                    ForEach([Period.week, .month, .year]) { Text($0.rawValue).tag(Optional($0)) }
                    Text("自定义").tag(nil as Period?)
                }.pickerStyle(.segmented)
                if let period {
                    HStack {
                        Button { anchor = period.shift(range.start, by: -1) } label: {
                            Label("上一\(period.rawValue)", systemImage: "chevron.left").labelStyle(.iconOnly)
                        }
                        Spacer()
                        Menu(rangeLabel(range)) {
                            ForEach(options, id: \.self) { date in
                                Button(rangeLabel(period.interval(date))) { anchor = date }
                            }
                        }
                        Spacer()
                        Button { anchor = period.shift(range.start, by: 1) } label: {
                            Label("下一\(period.rawValue)", systemImage: "chevron.right").labelStyle(.iconOnly)
                        }
                        .disabled(range.start >= period.interval(Date()).start)
                    }.buttonStyle(.borderless)
                } else {
                    DatePicker("开始日期", selection: $customStart, displayedComponents: .date)
                    DatePicker("结束日期", selection: $customEnd, in: Period.day.interval(customStart).start..., displayedComponents: .date)
                }
                Picker("消费口径", selection: $dailyOnly) {
                    Text("全部消费").tag(false)
                    Text("日常消费").tag(true)
                }.pickerStyle(.segmented)
            }
            Section(dailyOnly ? "日常支出" : "总支出") {
                Text(money(total)).font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
                LabeledContent("日均", value: money(total / Int64(days)))
                LabeledContent("特殊支出", value: money(special))
                if let previousTotal {
                    let difference = total - previousTotal
                    LabeledContent("较上一期", value: difference == 0 ? "持平" : "\(difference > 0 ? "增加" : "减少") \(money(abs(difference)))")
                }
                if let peak { LabeledContent("最高消费日", value: "\(peak.date)  \(money(peak.amount))") }
            }
            if rows.isEmpty {
                Text("这个时间段还没有支出").foregroundStyle(.secondary)
            } else {
                let spanDays = LedgerDate.calendar.dateComponents([.day], from: range.start, to: range.end).day ?? 1
                let bucket: Period = spanDays > 1_095 ? .year : (spanDays > 62 ? .month : .day)
                trendSection("\(bucket.rawValue)支出趋势", points: trend(rows, range: range, bucket: bucket), bucket: bucket)
                Section("分类消费") {
                    Chart(categories) { category in
                        SectorMark(angle: .value("金额", Double(category.amount)), innerRadius: .ratio(0.62), angularInset: 1)
                            .foregroundStyle(by: .value("分类", category.name))
                    }
                    .chartForegroundStyleScale(domain: categories.map(\.name), range: categories.indices.map { chartColors[$0 % chartColors.count] })
                    .chartLegend(.hidden)
                    .frame(height: 170)
                    ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                        Button {
                            openBills(BillFilter(range: range, category: category.id, expensesOnly: true, dailyOnly: dailyOnly))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                LabeledContent {
                                    Text("\(money(category.amount))  \(Int(Double(category.amount) / Double(total) * 100))%")
                                } label: {
                                    Label {
                                        Text(category.name)
                                    } icon: {
                                        Circle().fill(chartColors[index % chartColors.count]).frame(width: 10, height: 10)
                                    }
                                }
                                ProgressView(value: Double(category.amount) / Double(categories[0].amount))
                                    .tint(chartColors[index % chartColors.count])
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
                if let period {
                    let comparisonRows = dailyOnly ? data.expenses.filter { !$0.excludeFromDailyStats } : data.expenses
                    let points = (-5...0).map { offset in
                        let span = period.interval(period.shift(range.start, by: offset))
                        return TrendPoint(range: span, amount: comparisonRows.within(span).total)
                    }
                    trendSection("近六\(period.rawValue)对比", points: points, bucket: period)
                }
                Section("消费洞察") {
                    if let top = categories.first {
                        Text("\(top.name)占比最高，支出 \(money(top.amount))。")
                    }
                    let rides = rows.filter { $0.name.contains("打车") || $0.name.contains("滴滴") }
                    if !rides.isEmpty { Text("打车 \(rides.count) 次，共 \(money(rides.total))。") }
                }
            }
        }
        .navigationTitle("消费统计")
        .onChange(of: period) { _ in anchor = Date() }
        .onChange(of: customStart) { value in
            if LedgerDate.key(value) > LedgerDate.key(customEnd) { customEnd = value }
        }
    }

    private func previousSpending(before range: DateInterval) -> Int64? {
        let previous: DateInterval
        if let period {
            previous = period.interval(period.shift(range.start, by: -1))
        } else {
            let days = LedgerDate.calendar.dateComponents([.day], from: range.start, to: range.end).day ?? 1
            previous = DateInterval(start: Period.day.shift(range.start, by: -days), end: range.start)
        }
        let rows = data.expenses.within(previous).filter { !dailyOnly || !$0.excludeFromDailyStats }
        return rows.isEmpty ? nil : rows.total
    }

    private func trend(_ rows: [Entry], range: DateInterval, bucket: Period) -> [TrendPoint] {
        let groups = Dictionary(grouping: rows) { row in
            bucket.interval(LedgerDate.parse(row.date) ?? range.start).start
        }
        let first = bucket.interval(range.start).start
        return sequence(first: first) { value in
            let next = bucket.shift(value, by: 1)
            return next < range.end ? next : nil
        }.compactMap { start in
            let span = bucket.interval(start)
            return TrendPoint(range: DateInterval(start: max(span.start, range.start), end: min(span.end, range.end)),
                              amount: groups[start]?.total ?? 0)
        }
    }

    private func trendSection(_ title: String, points: [TrendPoint], bucket: Period) -> some View {
        Section(title) {
            Chart(points) { point in
                BarMark(x: .value("日期", point.range.start), y: .value("支出", Double(point.amount) / 100))
                    .foregroundStyle(Color("AccentColor"))
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { tick in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let date = tick.as(Date.self) {
                            if bucket == .year { Text(date, format: .dateTime.year()) }
                            else if bucket == .month { Text(date, format: .dateTime.month()) }
                            else { Text(date, format: .dateTime.month().day()) }
                        }
                    }
                }
            }
            .frame(height: 156)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let frame = proxy.plotFrame {
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .onTapGesture { location in
                                let plot = geometry[frame]
                                guard plot.contains(location), let date: Date = proxy.value(atX: location.x - plot.minX),
                                      let point = points.min(by: { abs($0.id.timeIntervalSince(date)) < abs($1.id.timeIntervalSince(date)) }) else { return }
                                openBills(BillFilter(range: point.range, expensesOnly: true, dailyOnly: dailyOnly))
                            }
                    }
                }
            }
            DisclosureGroup("查看各期账单") {
                ForEach(points.filter { $0.amount > 0 }) { point in
                    Button {
                        openBills(BillFilter(range: point.range, expensesOnly: true, dailyOnly: dailyOnly))
                    } label: { LabeledContent(rangeLabel(point.range), value: money(point.amount)) }
                }
            }
        }
    }
}

private extension Array where Element == Date {
    func withSelected(_ selected: Date) -> Self {
        contains(selected) ? self : (self + [selected]).sorted(by: >)
    }
}
