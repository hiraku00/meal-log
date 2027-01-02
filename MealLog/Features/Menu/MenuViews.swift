import SwiftUI

/// マイメニューの一覧・作成・編集
struct MenuListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if let menus = model.model?.menus {
                if menus.isEmpty { Text("まだありません").foregroundStyle(.secondary) }
                ForEach(menus) { menu in
                    NavigationLink {
                        MenuEditor(menu: menu)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(menu.name)
                            Text("\(MealType(rawValue: menu.mealType)?.label ?? "どれでも")　\(menu.items.map(\.label).joined(separator: "・"))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                NavigationLink { MenuEditor(menu: nil) } label: { Label("新しいメニュー", systemImage: "plus") }
            } else {
                Text("まだ読み込めていません").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("マイメニュー")
        .task { await model.refreshIfStale() }
    }
}

struct MenuEditor: View {
    struct Row: Identifiable {
        let id = UUID()
        var foodCode, label: String
        var grams: Double
        var per100: [String: Double]
        var unitName: String
        var unitGrams: Double
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let menu: MenuDTO?

    @State private var name: String
    @State private var mealType: String
    @State private var rows: [Row]
    @State private var term = ""
    @State private var foods: [FoodDTO] = []
    @State private var busy = false
    @State private var error: String?
    @State private var confirmingDelete = false
    @State private var confirmingLeave = false
    /// 開いたときの内容（直したかどうかを比べる）
    @State private var original: [String]

    init(menu: MenuDTO?) {
        self.menu = menu
        _name = State(initialValue: menu?.name ?? "")
        _mealType = State(initialValue: menu?.mealType ?? "")
        let rows = (menu?.items ?? []).map {
            Row(foodCode: $0.foodCode, label: $0.label, grams: $0.grams, per100: $0.per100, unitName: $0.unit?.name ?? "", unitGrams: $0.unit?.grams ?? .nan)
        }
        _rows = State(initialValue: rows)
        _original = State(initialValue: Self.content(name: menu?.name ?? "", mealType: menu?.mealType ?? "", rows: rows))
    }

    /// 空の数字は NaN で、NaN どうしは等しくならないので、文字にして比べる
    private static func content(name: String, mealType: String, rows: [Row]) -> [String] {
        [name, mealType] + rows.map { "\($0.foodCode)|\($0.label)|\($0.grams)|\($0.unitName)|\($0.unitGrams)" }
    }

    private var changed: Bool { Self.content(name: name, mealType: mealType, rows: rows) != original }

    private var invalid: String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "名前を入れてください" }
        if rows.isEmpty { return "食材を1つ以上入れてください" }
        if rows.count > 30 { return "食材は30個までです" }
        if rows.contains(where: { !($0.grams > 0 && $0.grams <= 5000) }) { return "量は0より大きく5000g以下にしてください" }
        // 単位は、名前と1つぶんのグラムの両方がそろっているときだけ
        if rows.contains(where: { $0.unitName.isEmpty != !($0.unitGrams > 0 && $0.unitGrams <= 5000) }) { return "単位は、名前と1つぶんのグラムの両方を入れてください" }
        return nil
    }

    private var totalKcal: Double { rows.reduce(0) { $0 + ($1.grams.isFinite ? ($1.per100["kcal"] ?? 0) * $1.grams / 100 : 0) } }

    var body: some View {
        Form {
            Section {
                TextField("名前（例: 朝の定番）", text: $name)
                Picker("食事", selection: $mealType) {
                    Text("どれでも").tag("")
                    ForEach(MealType.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                }
            }
            Section("食材　\(Int(totalKcal.rounded()))kcal") {
                ForEach($rows) { $row in
                    VStack(alignment: .leading) {
                        Text(row.label)
                        NumberField(title: "量 (g)", value: $row.grams)
                        DisclosureGroup(row.unitName.isEmpty ? "単位を設定（個数で量を直す）" : "単位: 1\(row.unitName)") {
                            TextField("単位の名前（房・個・パック）", text: $row.unitName)
                            NumberField(title: "1つぶん (g)", value: $row.unitGrams)
                        }
                        .font(.callout)
                    }
                }
                .onDelete { rows.remove(atOffsets: $0) }
                if rows.isEmpty { Text("下の検索から足してください").foregroundStyle(.secondary) }
            }
            Section("成分表から足す（100gあたり）") {
                TextField("探す（例: ご飯、鶏むね）", text: $term)
                ForEach(foods) { food in
                    Button {
                        rows.append(Row(foodCode: food.code, label: food.name, grams: 100, per100: food.per100, unitName: "", unitGrams: .nan))
                        term = ""
                    } label: {
                        HStack {
                            Text(food.name)
                            Spacer()
                            Text("\(Int((food.per100["kcal"] ?? 0).rounded()))kcal").foregroundStyle(.secondary)
                            Image(systemName: "plus.circle")
                        }
                    }
                    .tint(.primary)
                }
            }
            if let message = error ?? invalid { Section { Text(message).foregroundStyle(error == nil ? Color.secondary : Color.red) } }
            if let menu {
                Section {
                    Button("このメニューを消す", role: .destructive) { confirmingDelete = true }
                        .confirmationDialog("このメニューを消します。これまでの食事の記録は残ります。", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("消す", role: .destructive) { run { try await $0.deleteMenu(id: menu.id) } }
                        }
                }
            }
        }
        .disabled(busy)
        .navigationTitle(menu == nil ? "新しいメニュー" : "メニューを直す")
        .navigationBarTitleDisplayMode(.inline)
        // 直したまま戻ると捨てることになるので、戻る前に確かめる（端からの払い・下への払いも止まる）
        .navigationBarBackButtonHidden(changed)
        .interactiveDismissDisabled(changed)
        .toolbar {
            if changed {
                ToolbarItem(placement: .topBarLeading) {
                    Button("戻る", systemImage: "chevron.backward") { confirmingLeave = true }
                        .confirmationDialog("保存していない変更があります", isPresented: $confirmingLeave, titleVisibility: .visible) {
                            Button("変更を捨てて戻る", role: .destructive) { dismiss() }
                        }
                }
            }
            ToolbarItem(placement: .confirmationAction) { Button("保存") { save() }.disabled(busy || invalid != nil) }
        }
        .task(id: term) {
            // 入力が止まってから探す
            if !term.isEmpty {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            do {
                try await FoodCatalog.shared.load(client: model.client)
            } catch is CancellationError {
                return
            } catch {
                self.error = "成分表を取れませんでした: \(error.localizedDescription)"
            }
            foods = FoodCatalog.shared.search(term)
        }
    }

    private func save() {
        let input = MenuInput(name: String(name.trimmingCharacters(in: .whitespaces).prefix(60)), mealType: mealType, items: rows.map {
            MenuInput.Item(foodCode: $0.foodCode, label: String($0.label.prefix(100)), grams: $0.grams,
                           unitName: $0.unitName.isEmpty ? nil : String($0.unitName.prefix(10)), unitGrams: $0.unitName.isEmpty ? nil : $0.unitGrams)
        })
        let id = menu?.id
        run { try await $0.saveMenu(id: id, input) }
    }

    private func run(_ work: @escaping @Sendable (APIClient) async throws -> Void) {
        guard let client = model.client, !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await work(client)
                await model.reloadAll()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
