
import SwiftUI

private struct Draft: Identifiable {
    let id = UUID()
    var entry: Entry
    var learn = false
}

struct HomeView: View {
    @ObservedObject var store: LedgerStore
    @State private var input = ""
    @State private var drafts: [Draft] = []
    @State private var reviewing = false
    @State private var parseError = false
    @State private var editing: Draft?

    var body: some View {
        List {
            Section("本月支出") {
                Text(money(store.data.expenses.within(Period.month.interval(Date())).total))
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
                LabeledContent("今日", value: money(store.data.expenses.within(Period.day.interval(Date())).total))
                LabeledContent("本周", value: money(store.data.expenses.within(Period.week.interval(Date())).total))
                let previous = store.data.expenses.within(Period.month.interval(Period.month.shift(Date(), by: -1))).total
                LabeledContent("上月整月", value: money(previous))
            }
            Section("快速记账") {
                TextEditor(text: $input).frame(minHeight: 110)
                    .accessibilityLabel("输入账单")
                Text("示例：昨天 晚饭28 打车16.5").font(.footnote).foregroundStyle(.secondary)
                Button("解析账单") {
                    let entries = LedgerParser.parse(input, data: store.data)
                    drafts = entries.map { Draft(entry: $0) }
                    parseError = drafts.isEmpty
                    reviewing = !drafts.isEmpty
                }
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("手动记一笔") { editing = Draft(entry: Entry(categoryId: store.data.fallbackCategory)) }
            }
            Section("最近账单") {
                let entries = store.data.transactions.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
                if entries.isEmpty { Text("还没有账单").foregroundStyle(.secondary) }
                ForEach(entries.prefix(5)) { row in
                    Button { editing = Draft(entry: row) } label: { EntryRow(entry: row, category: store.data.category(row.categoryId)) }
                        .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("简记")
        .navigationDestination(isPresented: $reviewing) {
            List {
                ForEach(drafts) { draft in
                    Button { editing = draft } label: { EntryRow(entry: draft.entry, category: store.data.category(draft.entry.categoryId)) }
                        .buttonStyle(.plain)
                }
                .onDelete { drafts.remove(atOffsets: $0) }
                Button("新增一笔") { editing = Draft(entry: Entry(categoryId: store.data.fallbackCategory)) }
                Button("全部记入（\(drafts.count) 笔）") {
                    if store.save(drafts.map(\.entry), learned: Set(drafts.filter(\.learn).map { $0.entry.name })) {
                        input = ""
                        reviewing = false
                    }
                }.disabled(drafts.isEmpty)
            }
            .navigationTitle("确认账单")
        }
        .sheet(item: $editing) { draft in
            EntryEditor(entry: draft.entry, categories: store.data.categories) { entry, learn in
                if reviewing {
                    let updated = Draft(entry: entry, learn: draft.learn || learn)
                    if let index = drafts.firstIndex(where: { $0.id == draft.id }) { drafts[index] = updated }
                    else { drafts.append(updated) }
                    return true
                }
                return store.save([entry], learned: learn ? [entry.name] : [])
            }
        }
        .alert("没有识别到账单", isPresented: $parseError) {
            Button("好", role: .cancel) {}
        } message: { Text("请在每个项目后写金额，例如「午餐25」。") }
    }
}

struct BillsView: View {
    @ObservedObject var store: LedgerStore
    @Binding var filter: BillFilter
    @State private var query = ""
    @State private var editing: Entry?
    @State private var deleting: Entry?

    private var rows: [Entry] {
        let all = filter.range.map { store.data.transactions.within($0) } ?? store.data.transactions
        return all.filter { row in
            (filter.category == nil || row.categoryId == filter.category) &&
            (!filter.expensesOnly || row.type == .expense) &&
            (!filter.dailyOnly || !row.excludeFromDailyStats) &&
            (query.isEmpty || row.name.localizedCaseInsensitiveContains(query) || row.note.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        let groups = Dictionary(grouping: rows, by: \.date)
        List {
            Section {
                Menu {
                    Button("不限日期") { filter.range = nil }
                    ForEach(Period.allCases) { period in
                        Button("本\(period.rawValue)") { filter.range = period.interval(Date()) }
                    }
                } label: {
                    LabeledContent("日期", value: filter.range.map(rangeLabel) ?? "不限")
                }
                Picker("分类", selection: $filter.category) {
                    Text("全部分类").tag(nil as Int64?)
                    ForEach(store.data.categories) { Text($0.name).tag(Optional($0.id)) }
                }
                if filter.expensesOnly || filter.dailyOnly {
                    Button("清除统计筛选") { filter = BillFilter() }
                }
            }
            if groups.isEmpty { Text("此范围内没有账单").foregroundStyle(.secondary) }
            ForEach(groups.keys.sorted(by: >), id: \.self) { date in
                Section(date) {
                    ForEach((groups[date] ?? []).sorted { $0.id > $1.id }) { row in
                        Button { editing = row } label: { EntryRow(entry: row, category: store.data.category(row.categoryId)) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button("删除", role: .destructive) { deleting = row }
                            }
                    }
                }
            }
        }
        .navigationTitle("账单")
        .searchable(text: $query, prompt: "搜索项目或备注")
        .onChange(of: filter) { _ in query = "" }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = Entry(categoryId: store.data.fallbackCategory) } label: { Label("新增账单", systemImage: "plus") }
            }
        }
        .sheet(item: $editing) { row in
            EntryEditor(entry: row, categories: store.data.categories) { entry, learn in
                store.save([entry], learned: learn ? [entry.name] : [])
            }
        }
        .confirmationDialog("删除这笔账单？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            if let row = deleting {
                Button("删除", role: .destructive) { store.edit { $0.transactions.removeAll { $0.id == row.id } } }
            }
        }
    }
}

struct EntryRow: View {
    let entry: Entry
    let category: String
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name)
                Text("\(entry.date)  \(category)" + (entry.excludeFromDailyStats ? "  特殊支出" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text((entry.type == .expense ? "−" : "+") + money(entry.amountCents))
                .monospacedDigit().fontWeight(.medium)
        }.accessibilityElement(children: .combine)
    }
}

struct EntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entry: Entry
    @State private var date: Date
    @State private var amount: String
    let categories: [Category]
    let originalCategory: Int64
    let onSave: (Entry, Bool) -> Bool

    init(entry: Entry, categories: [Category], onSave: @escaping (Entry, Bool) -> Bool) {
        _entry = State(initialValue: entry)
        _date = State(initialValue: LedgerDate.parse(entry.date) ?? Date())
        _amount = State(initialValue: entry.amountCents > 0 ? amountText(entry.amountCents) : "")
        self.categories = categories
        originalCategory = entry.categoryId
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("项目名称", text: $entry.name)
                TextField("金额（元）", text: $amount).keyboardType(.decimalPad)
                DatePicker("日期", selection: $date, displayedComponents: .date)
                Picker("分类", selection: $entry.categoryId) {
                    ForEach(categories) { Text($0.name).tag($0.id) }
                }
                Picker("收支", selection: $entry.type) {
                    ForEach(EntryType.allCases) { Text($0.label).tag($0) }
                }
                TextField("备注", text: $entry.note)
                if entry.type == .expense { Toggle("排除出日常统计", isOn: $entry.excludeFromDailyStats) }
            }
            .navigationTitle(entry.id == 0 ? "账单详情" : "编辑账单")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let value = cents(amount) else { return }
                        entry.amountCents = value
                        entry.date = LedgerDate.key(date)
                        entry.name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if entry.type == .income { entry.excludeFromDailyStats = false }
                        if onSave(entry, entry.categoryId != originalCategory) { dismiss() }
                    }
                    .disabled(cents(amount) == nil || entry.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
