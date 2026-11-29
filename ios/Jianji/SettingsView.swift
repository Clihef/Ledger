
import SwiftUI
import UniformTypeIdentifiers

private struct LedgerDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw LedgerError.invalidBackup }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct SettingsView: View {
    @ObservedObject var store: LedgerStore
    @State private var budgetPeriod: Period?
    @State private var budgetInput = ""
    @State private var importing = false
    @State private var pendingBackup: LedgerData?
    @State private var confirmRestore = false
    @State private var confirmClear = false
    @State private var exporting = false
    @State private var document: LedgerDocument?
    @State private var contentType: UTType = .json

    var body: some View {
        List {
            Section("预算") {
                ForEach([Period.day, .week, .month]) { period in
                    let budget = store.data.budgets.first { $0.period == period.rawValue }?.amountCents ?? 0
                    let spent = store.data.expenses.within(period.interval(Date())).total
                    Button {
                        budgetInput = budget > 0 ? amountText(budget) : ""
                        budgetPeriod = period
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            LabeledContent("每\(period.rawValue)预算", value: budget > 0 ? money(budget) : "未设置")
                            if budget > 0 {
                                ProgressView(value: min(1, Double(spent) / Double(budget)))
                                Text("已用 \(money(spent))，剩余 \(money(max(0, budget - spent)))")
                                    .font(.footnote).foregroundStyle(.secondary)
                                if spent >= budget { Text("已达到预算").font(.footnote).foregroundStyle(.red) }
                                else if Double(spent) >= Double(budget) * 0.8 {
                                    Text("即将达到预算").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }.buttonStyle(.plain)
                }
            }
            Section("本机数据") {
                Button("导出 JSON 备份") {
                    do { export(try store.data.json(), as: .json) }
                    catch { store.error = error.localizedDescription }
                }
                Button("导出 CSV") { export(Data(store.data.csv().utf8), as: .commaSeparatedText) }
                Button("从 JSON 恢复") { importing = true }
                Button("清空本机账本", role: .destructive) { confirmClear = true }
            }
        }
        .navigationTitle("我的")
        .sheet(item: $budgetPeriod) { period in
            NavigationStack {
                Form {
                    TextField("金额（元）", text: $budgetInput).keyboardType(.decimalPad)
                    Button("移除预算", role: .destructive) { saveBudget(period, amount: nil) }
                }
                .navigationTitle("每\(period.rawValue)预算")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { budgetPeriod = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            if let amount = cents(budgetInput) { saveBudget(period, amount: amount) }
                        }.disabled(cents(budgetInput) == nil)
                    }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                pendingBackup = try LedgerData.read(Data(contentsOf: url))
                confirmRestore = true
            } catch { store.error = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: contentType,
                      defaultFilename: contentType == .json ? "简记备份" : "简记账单") { result in
            if case .failure(let error) = result { store.error = error.localizedDescription }
        }
        .confirmationDialog("覆盖本机账本？", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("确认恢复", role: .destructive) {
                if let pendingBackup { store.replace(pendingBackup) }
                pendingBackup = nil
            }
            Button("取消", role: .cancel) { pendingBackup = nil }
        } message: {
            Text("恢复会替换当前账单、分类、规则和预算。")
        }
        .confirmationDialog("清空本机账本？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("确认清空", role: .destructive) { store.edit { $0 = LedgerData() } }
        } message: {
            Text("此操作无法撤销。可以先导出 JSON 备份。")
        }
    }

    private func saveBudget(_ period: Period, amount: Int64?) {
        if store.edit({ data in
            data.budgets.removeAll { $0.period == period.rawValue }
            if let amount { data.budgets.append(Budget(period: period.rawValue, amountCents: amount)) }
        }) { budgetPeriod = nil }
    }

    private func export(_ data: Data, as type: UTType) {
        document = LedgerDocument(data: data)
        contentType = type
        exporting = true
    }
}
