import SwiftUI

/// マイメニューを選ぶ
struct MenuSection: View {
    let menus: [MenuDTO]
    let mealType: MealType
    @Binding var menuId: String?
    @Binding var items: [PickedItem]

    var body: some View {
        // いまの食事の種類に合うものを先に（同じ中では、サーバーの順＝よく使う順）
        let ordered = menus.filter { $0.mealType == mealType.rawValue } + menus.filter { $0.mealType != mealType.rawValue }
        Section("マイメニュー") {
            if menus.isEmpty { Text("まだありません").foregroundStyle(.secondary) }
            ForEach(ordered) { menu in
                Button {
                    menuId = menu.id
                    items = menu.items.map { PickedItem(source: .food(code: $0.foodCode), name: $0.label, grams: $0.grams, per100: $0.per100, unit: $0.unit) }
                } label: {
                    HStack {
                        Text(menu.name)
                        Spacer()
                        Text("\(Int(menu.items.reduce(0) { $0 + ($1.per100["kcal"] ?? 0) * $1.grams / 100 }.rounded()))kcal").foregroundStyle(.secondary)
                        if menuId == menu.id { Image(systemName: "checkmark") }
                    }
                }
                .tint(.primary)
            }
            NavigationLink { MenuListView() } label: { Label("メニューを作る・直す", systemImage: "square.and.pencil") }
        }
    }
}

/// 履歴（過去60日）と成分表から選ぶ
struct HistorySections: View {
    @Environment(AppModel.self) private var model
    let mealType: MealType
    @Binding var items: [PickedItem]

    @State private var term = ""
    @State private var history: [HistoryItemDTO]?
    @State private var foods: [FoodDTO] = []
    @State private var cache: [String: [HistoryItemDTO]] = [:]
    @State private var message: String?
    /// 画像を差し替えたら取り直す
    @State private var reload = 0
    /// 選んだタブ。nil は記録する食事に合わせる、空は全部の食事
    @State private var tab: String?
    /// 一覧を全部出すか。最初は少しだけ出して、選んだ物と入力が埋もれないようにする
    @State private var showAll = false

    /// 最初に出す件数
    static let shortCount = 8

    private var type: String { tab ?? mealType.rawValue }
    private var typeLabel: String { MealType(rawValue: type)?.label ?? "すべて" }
    private var query: String { term.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Section("履歴・検索") {
            TextField("探す（例: ガパオ、ご飯）。空ならよく食べる物", text: $term)
            Picker("履歴の食事", selection: Binding(get: { type }, set: { tab = $0 })) {
                ForEach(MealType.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                Text("すべて").tag("")
            }
            .pickerStyle(.segmented)
            if let message { Text(message).foregroundStyle(.red) }
        }
        .task(id: "\(type)|\(query)|\(reload)") { await load() }
        .onChange(of: mealType) { tab = nil }
        .onChange(of: "\(type)|\(query)") { showAll = false }
        Section("\(query.isEmpty ? "よく食べる物" : "履歴")（\(typeLabel)・過去60日）") {
            if let history {
                if history.isEmpty { Text("見つかりません").foregroundStyle(.secondary) }
                let shown = showAll ? history : Array(history.prefix(Self.shortCount))
                ForEach(shown) { item in
                    HStack {
                        OnePhotoMenu(done: { setImage(item.name, $0) }) { HistoryThumbnail(picture: item.picture) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("\(item.name)の画像を変える")
                        row(item.name, detail: "\(Int(item.grams.rounded()))g・\(item.count)回", kcal: (item.per100["kcal"] ?? 0) * item.grams / 100,
                            source: .past(itemId: item.itemId), grams: item.grams, per100: item.per100, picture: item.picture, place: item.place)
                            .buttonStyle(.borderless)
                    }
                }
                if history.count > Self.shortCount {
                    Button(showAll ? "少なくする" : "もっと見る（あと\(history.count - Self.shortCount)件）",
                           systemImage: showAll ? "chevron.up" : "chevron.down") {
                        withAnimation { showAll.toggle() }
                    }
                }
            } else {
                ProgressView()
            }
        }
        if !query.isEmpty {
            Section("成分表（100gあたり）") {
                if foods.isEmpty { Text("見つかりません").foregroundStyle(.secondary) }
                ForEach(foods) { food in
                    row(food.name, detail: food.source == "custom" ? "自分の食品" : "", kcal: food.per100["kcal"] ?? 0,
                        source: .food(code: food.code), grams: 100, per100: food.per100)
                }
            }
        }
    }

    private func row(_ name: String, detail: String, kcal: Double, source: PickedItem.Source, grams: Double, per100: [String: Double], picture: Picture? = nil, place: PlaceValue? = nil) -> some View {
        let picked = items.contains { $0.source == source }
        return Button {
            if picked {
                items.removeAll { $0.source == source }
            } else {
                items.append(PickedItem(source: source, name: name, grams: grams, per100: per100, picture: picture, place: place))
            }
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(name)
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Text("\(Int(kcal.rounded()))kcal").foregroundStyle(.secondary)
                Image(systemName: picked ? "checkmark.circle.fill" : "plus.circle")
            }
        }
        .tint(.primary)
    }

    private func setImage(_ name: String, _ jpeg: Data) {
        guard let client = model.client else { return }
        message = nil
        Task {
            do {
                try await client.putItemImage(name: name, jpeg: jpeg)
                cache = [:]
                reload += 1
            } catch {
                message = "画像を変えられませんでした: \(error.localizedDescription)"
            }
        }
    }

    /// 入力が止まってから1回だけ読む。同じ条件は覚えておく（本番を叩き続けない）
    private func load() async {
        let query = query
        if !query.isEmpty {
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        }
        guard let client = model.client else { return }
        message = nil
        do {
            try await FoodCatalog.shared.load(client: client)
        } catch is CancellationError {
            return
        } catch {
            message = "成分表を取れませんでした: \(error.localizedDescription)"
        }
        foods = FoodCatalog.shared.search(query)
        let type = type
        let key = "\(type)|\(query)"
        if let cached = cache[key] {
            history = cached
            return
        }
        history = nil
        do {
            let found = try await client.history(mealType: type, term: query)
            cache[key] = found
            history = found
        } catch {
            if Task.isCancelled { return }
            history = []
            message = error.localizedDescription
        }
    }
}

/// 選んだ物の量を直す
struct PickedSection: View {
    @Binding var items: [PickedItem]

    private func total(_ key: String) -> Double { items.reduce(0) { $0 + $1.value(key) } }

    var body: some View {
        if !items.isEmpty {
            Section("選んだ物 \(items.count)品") {
                ForEach($items) { $item in
                    VStack(alignment: .leading) {
                        HStack {
                            Text(item.name)
                            Spacer()
                            Text("\(Int(item.value("kcal").rounded()))kcal").foregroundStyle(.secondary)
                        }
                        HStack {
                            StepButton(title: "\(item.name)を減らす", icon: "minus") { item.adjust(by: -item.step) }
                            TextField("g", value: $item.grams, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 70)
                            Text(item.unit.map { "g（1\($0.name) = \($0.grams.formatted())g）" } ?? "g")
                            Spacer()
                            StepButton(title: "\(item.name)を増やす", icon: "plus") { item.adjust(by: item.step) }
                        }
                    }
                }
                .onDelete { items.remove(atOffsets: $0) }
                Text("合計 \(Int(total("kcal").rounded()))kcal　P\(Int(total("protein").rounded()))　F\(Int(total("fat").rounded()))　C\(Int(total("carbs").rounded()))")
                    .font(.headline)
            }
            .id(Self.anchor)
        }
    }

    /// 下の帯から飛ぶ先
    static let anchor = "picked"
}

/// 量の ± ボタン。指で押せる大きさ（44pt）にする
private struct StepButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 52, height: 44)
                .background(Color.accentColor.opacity(0.15), in: .rect(cornerRadius: 10))
        }
        // 行の中で別々に押せるように
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
    }
}

/// 画面の下に出す、選んだ物の帯。押すと量を直すところへ飛ぶ
struct PickedBar: View {
    let items: [PickedItem]
    let jump: () -> Void

    var body: some View {
        if !items.isEmpty {
            Button(action: jump) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("選んだ物 \(items.count)品・\(Int(items.reduce(0) { $0 + $1.value("kcal") }.rounded()))kcal").font(.subheadline.bold())
                        Text(items.map(\.name).joined(separator: "、")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Label("量を直す", systemImage: "chevron.down").font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: .rect(cornerRadius: 10))
            }
            .tint(.primary)
            .accessibilityHint("選んだ物の量を直すところへ移る")
        }
    }
}

struct HistoryThumbnail: View {
    @Environment(AppModel.self) private var model
    let picture: Picture?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.15)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo.badge.plus").foregroundStyle(.secondary)
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(.rect(cornerRadius: 8))
        .task(id: picture) {
            image = nil
            if let picture, let client = model.client { image = await PhotoCache.shared.thumbnail(picture, client: client) }
        }
    }
}
