
import SwiftUI

@main
@MainActor
struct JianjiApp: App {
    @StateObject private var store = LedgerStore()

    var body: some Scene {
        WindowGroup { LedgerTabs(store: store).tint(Color("AccentColor")) }
    }
}

@MainActor
final class LedgerStore: ObservableObject {
    @Published private(set) var data = LedgerData()
    @Published var error: String?
    private var readable = true
    private let url = URL.applicationSupportDirectory.appendingPathComponent("ledger-v1.json")

    init() {
        do {
            data = try LedgerData.read(Data(contentsOf: url))
        } catch let failure as CocoaError where failure.code == .fileReadNoSuchFile {
            return
        } catch {
            readable = false
            self.error = LedgerError.unreadable.localizedDescription
        }
    }

    @discardableResult
    func replace(_ next: LedgerData) -> Bool {
        do {
            let bytes = try next.validated().json()
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            data = next
            readable = true
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func edit(_ update: (inout LedgerData) throws -> Void) -> Bool {
        do {
            guard readable else { throw LedgerError.unreadable }
            var next = data
            try update(&next)
            return replace(next)
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func save(_ entries: [Entry], learned: Set<String> = []) -> Bool {
        edit { data in
            for var row in entries {
                let now = Int64(Date().timeIntervalSince1970 * 1000)
                row.updatedAt = now
                if row.id == 0 {
                    row.id = try nextID(data.transactions.map(\.id))
                    row.createdAt = now
                    data.transactions.append(row)
                } else if let index = data.transactions.firstIndex(where: { $0.id == row.id }) {
                    data.transactions[index] = row
                }
                let category = data.category(row.categoryId)
                if learned.contains(row.name), row.type == .expense {
                    if let index = data.rules.firstIndex(where: { $0.keyword == row.name }) {
                        data.rules[index].categoryName = category
                    } else {
                        data.rules.append(CategoryRule(id: try nextID(data.rules.map(\.id)), keyword: row.name, categoryName: category))
                    }
                }
            }
        }
    }
}

private enum LedgerTab: Hashable { case home, bills, stats, settings }

struct BillFilter: Equatable {
    var range: DateInterval? = nil
    var category: Int64? = nil
    var expensesOnly = false
    var dailyOnly = false
}

struct LedgerTabs: View {
    @ObservedObject var store: LedgerStore
    @State private var tab = LedgerTab.home
    @State private var filter = BillFilter()

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { HomeView(store: store) }
                .tabItem { Label("首页", systemImage: "house") }.tag(LedgerTab.home)
            NavigationStack { BillsView(store: store, filter: $filter) }
                .tabItem { Label("账单", systemImage: "list.bullet.rectangle") }.tag(LedgerTab.bills)
            NavigationStack {
                StatsView(data: store.data) { selection in
                    filter = selection
                    tab = .bills
                }
            }
            .tabItem { Label("统计", systemImage: "chart.bar.xaxis") }.tag(LedgerTab.stats)
            NavigationStack { SettingsView(store: store) }
                .tabItem { Label("我的", systemImage: "person.crop.circle") }.tag(LedgerTab.settings)
        }
        .alert("无法完成操作", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("好") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }
}
