import SwiftUI

/// 確認・修正（DESIGN §8.5）。保存と確定はオンラインで行う（編集の送信待ちは作らない）。
struct MealDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let meal: MealDTO

    @State private var items: [EditItem]
    @State private var eatenAt: Date
    @State private var mealType: MealType
    @State private var place: PlaceValue
    @State private var memo: String
    @State private var dirty = false
    @State private var photos = PhotoEdits()
    @State private var busy = false
    @State private var error: String?
    @State private var editing: String?
    @State private var adding = false
    @State private var copying = false
    @State private var saved = false
    @State private var confirmingLeave = false
    @State private var confirmingReanalyze = false
    @State private var showsWhenWhere = false
    /// 保存しようとしたら、開いた後にほかの画面（Web など）で直されていた
    @State private var staleConflict = false
    @State private var lastConfirm = false
    @State private var showsNutrients = false
    @FocusState private var memoFocused: Bool

    init(meal: MealDTO) {
        self.meal = meal
        _items = State(initialValue: meal.items.map(EditItem.init))
        _eatenAt = State(initialValue: MealClock.parse(meal.eatenAt) ?? .now)
        _mealType = State(initialValue: meal.mealType)
        _place = State(initialValue: PlaceValue(kind: PlaceKind(rawValue: meal.placeKind ?? "") ?? meal.mealType.defaultPlaceKind,
                                                name: meal.placeName, url: meal.placeUrl ?? ""))
        _memo = State(initialValue: meal.note)
    }

    private var waiting: Bool { meal.status == .pending || meal.status == .analyzing }
    /// 写真の無い記録（マイメニュー・履歴から）は解析できない（サーバーが断る）
    private var canAnalyze: Bool { !meal.photoIds.isEmpty }
    private var memoChanged: Bool { memo != meal.note }
    private var changed: Bool { dirty || memoChanged || !photos.isEmpty }
    private var badURL: Bool { place.kind == .out && !place.url.isEmpty && PlaceURL.extract(place.url) == nil }

    private func total(_ key: String) -> Int { Int(items.reduce(0) { $0 + $1.value(key) }.rounded()) }

    var body: some View {
        Form {
            photoSection
            if meal.status != .confirmed {
                Section {
                    LabeledContent("状態") { StatusChip(status: meal.status).font(.body) }
                    if meal.status == .failed, !meal.error.isEmpty { Text(meal.error).foregroundStyle(.red) }
                    if waiting { Text("Mac で解析中です。終わると直せます。").foregroundStyle(.secondary) }
                }
            }
            if let questions = meal.notes?.questions, !questions.isEmpty {
                Section("確かめたいこと") {
                    ForEach(questions, id: \.self) { question in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(question)
                            if !waiting {
                                HStack {
                                    if !items.isEmpty {
                                        Button("半分だった") { halveAll() }
                                    }
                                    Button("メモで答える") { answer(question) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                    Text("量を直すか、メモに答えを書いて解析し直してください").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !waiting {
                itemSection
                memoSection
                // 直すことは少ないので、ふだんは1行にたたむ
                Section {
                    DisclosureGroup(isExpanded: $showsWhenWhere) {
                        DatePicker("食べた時刻", selection: $eatenAt, in: ...Date.now.addingTimeInterval(3600))
                            .environment(\.timeZone, MealClock.timeZone)
                        Picker("食事", selection: $mealType) {
                            ForEach(MealType.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Picker("場所", selection: $place.kind) {
                            ForEach(PlaceKind.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        if place.kind == .out { PlaceFields(value: $place) }
                    } label: {
                        LabeledContent("時刻・場所", value: whenWhere)
                    }
                }
            }
        }
        .disabled(busy)
        // 直したまま戻ると捨てることになるので、戻る前に確かめる（端からの払いも止まる）
        .navigationBarBackButtonHidden(changed)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("ほかの操作", systemImage: "ellipsis.circle") {
                    if meal.status == .confirmed {
                        Button("別の日・食事に複製", systemImage: "plus.square.on.square") { copying = true }
                            .disabled(changed)
                    }
                    Button("この食事を消す", systemImage: "trash", role: .destructive) {
                        model.deletion.request(meal.id)
                        dismiss()
                    }
                }
            }
            if changed {
                ToolbarItem(placement: .topBarLeading) {
                    Button("戻る", systemImage: "chevron.backward") { confirmingLeave = true }
                        .confirmationDialog("保存していない変更があります", isPresented: $confirmingLeave, titleVisibility: .visible) {
                            Button("変更を捨てて戻る", role: .destructive) { dismiss() }
                        }
                }
            }
        }
        .navigationTitle("\(meal.mealType.label) \(MealClock.timeLabel(meal.eatenAt))")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack {
                if let error { Text(error).font(.callout).foregroundStyle(.red) }
                if busy { ProgressView("保存中…") }
                if waiting {
                } else if meal.status == .confirmed {
                    // 確定した食事は、確定のまま保存する（confirm: false で送ると確認待ちに戻ってしまう）
                    Button { save(confirm: !items.isEmpty) } label: { Text(changed ? "保存" : "確定済み").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!changed || (items.isEmpty && (dirty || photos.isEmpty)) || badURL || busy)
                } else {
                    HStack {
                        Button { save(confirm: false) } label: { Text("あとで").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered)
                            .disabled(!changed || (items.isEmpty && (dirty || photos.isEmpty)) || badURL || busy)
                        Button { save(confirm: true) } label: { Text("確定").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent)
                            .disabled(items.isEmpty || badURL || busy)
                    }
                    .controlSize(.large)
                    Text("「あとで」は直した所だけ保存して確認待ちに残します。「確定」で確認を終えます。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .onChange(of: eatenAt) { dirty = true }
        .onChange(of: mealType) { dirty = true }
        .onChange(of: place) { dirty = true }
        .sensoryFeedback(.success, trigger: saved)
        .alert("ほかの画面で直されていました", isPresented: $staleConflict) {
            Button("閉じて読み直す") {
                dismiss()
                Task { await model.refresh() }
            }
            Button("この内容で上書きする", role: .destructive) { save(confirm: lastConfirm, force: true) }
            Button("やめる", role: .cancel) {}
        } message: {
            Text("この画面を開いた後に、Web などで直されています。上書きすると、そちらで直した内容は消えます。")
        }
        .sheet(isPresented: $copying) { CopySheet(meal: meal) }
        .sheet(isPresented: $showsNutrients) {
            NutrientTableSheet(title: "この食事の栄養", totals: nutrientTotals, incomplete: items.contains { !$0.hasExtra })
        }
        .sheet(isPresented: $adding) {
            AddFoodSheet(mealType: mealType) { new in
                items.append(contentsOf: new)
                dirty = true
            }
        }
        .sheet(item: Binding(get: { editing.map(EditingID.init) }, set: { editing = $0?.id })) { target in
            if let index = items.firstIndex(where: { $0.id == target.id }) {
                GramSheet(item: Binding(get: { items[index] }, set: {
                    items[index] = $0
                    dirty = true
                }), units: units(for: items[index]))
            }
        }
    }

    /// 写真の変更は、下の「保存」「確定」を押すまで反映しない
    private var photoSection: some View {
        Section {
            if !meal.photoIds.isEmpty || !photos.added.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(meal.photoIds.filter { !photos.removed.contains($0) }, id: \.self) { photoId in
                            VStack {
                                if let jpeg = photos.replaced[photoId] {
                                    PickedPhoto(jpeg: jpeg, note: "差し替え（未保存）")
                                } else {
                                    MealPhoto(id: photoId)
                                }
                                if !waiting {
                                    OnePhotoMenu(done: { photos.replace(photoId, with: $0) }, extra: photoActions(photoId)) {
                                        Text("差し替え・消す")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                        ForEach(Array(photos.added.enumerated()), id: \.offset) { index, jpeg in
                            VStack {
                                PickedPhoto(jpeg: jpeg, note: "追加（未保存）")
                                Button("取りやめる") { photos.added.remove(at: index) }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
                .listRowInsets(EdgeInsets())
            }
            if !waiting && photos.count(of: meal.photoIds) < CaptureModel.maxPhotos {
                OnePhotoMenu(done: { photos.added.append($0) }) {
                    Label("写真を足す", systemImage: "plus")
                }
            }
            if !photos.isEmpty {
                Button("写真の変更を取り消す", systemImage: "arrow.uturn.backward") { photos = PhotoEdits() }
            }
        } footer: {
            if !waiting { Text("写真の変更は「保存」か「確定」で反映します。反映した後は元に戻せません。") }
        }
    }

    private func photoActions(_ photoId: String) -> [(title: String, role: ButtonRole?, action: () -> Void)] {
        var actions: [(title: String, role: ButtonRole?, action: () -> Void)] = [
            ("この写真を消す", .destructive, { photos.remove(photoId) })
        ]
        if meal.photoIds.count > 1 {
            actions.append(("この1枚だけ残す", .destructive, { photos.keepOnly(photoId, of: meal.photoIds) }))
        }
        return actions
    }

    private var itemSection: some View {
        Section("品目") {
            ForEach(items) { item in
                Button { editing = item.id } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(item.name)
                            Text("\(item.grams.formatted())g").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(Int(item.value("kcal").rounded()))kcal").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
                .tint(.primary)
            }
            .onDelete {
                items.remove(atOffsets: $0)
                dirty = true
            }
            Button("食べたものを足す", systemImage: "plus") { adding = true }
            if !items.isEmpty {
                Button("全部を半分にする（半分食べた）") { halveAll() }
                Button { showsNutrients = true } label: {
                    HStack {
                        Text("合計 \(total("kcal"))kcal　P\(total("protein"))　F\(total("fat"))　C\(total("carbs"))").font(.headline)
                        Spacer()
                        Image(systemName: "list.bullet.rectangle").foregroundStyle(.secondary)
                    }
                }
                .tint(.primary)
                .accessibilityHint("23項目の一覧を開きます")
            }
        }
    }

    private func halveAll() {
        for index in items.indices { items[index].setGrams(items[index].grams / 2) }
        dirty = true
    }

    /// 質問をメモに書き足す（答えを続けて書いて、解析し直してもらう）
    private func answer(_ question: String) {
        let line = "\(question) → "
        memo = memo.isEmpty ? line : "\(memo)\n\(line)"
        memoFocused = true
    }

    private var nutrientTotals: [String: Double] {
        Dictionary(uniqueKeysWithValues: NutrientInfo.all.map { info in (info.key, items.reduce(0) { $0 + $1.value(info.key) }) })
    }

    private var memoSection: some View {
        Section(canAnalyze ? "メモ（解析のヒント）" : "メモ") {
            TextField("例: ご飯大盛り。半分残した", text: $memo, axis: .vertical)
                .focused($memoFocused)
            // 写真の無い記録（マイメニュー・履歴から）は解析できない（サーバーが断る）
            if canAnalyze {
                Button(memoChanged ? "メモを反映して解析し直す" : "もう一度解析する") {
                    if dirty || !photos.isEmpty { confirmingReanalyze = true } else { reanalyze() }
                }
                .confirmationDialog("直した品目・時刻・場所・写真は保存されず、解析の結果に置き換わります", isPresented: $confirmingReanalyze, titleVisibility: .visible) {
                    Button("解析し直す", role: .destructive) { reanalyze() }
                }
                Text("解析し直すと、直した品目は置き換わります").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// その食品にマイメニューで単位を付けていれば、それを使う（同じ単位は1つに）
    private func units(for item: EditItem) -> [FoodUnit] {
        guard let code = item.singleFoodCode else { return [] }
        var seen = Set<FoodUnit>()
        return (model.model?.menus ?? []).flatMap(\.items).filter { $0.foodCode == code }.compactMap(\.unit).filter { seen.insert($0).inserted }
    }

    private var whenWhere: String {
        let time = eatenAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: MealClock.timeZone))
        let where_ = place.kind == .out ? (place.name.isEmpty ? PlaceKind.out.label : place.name) : PlaceKind.home.label
        return "\(mealType.label)・\(time)・\(where_)"
    }

    private func reanalyze() {
        let note = String(memo.prefix(300))
        run { try await $0.reanalyze(id: meal.id, note: note) } after: {
            model.watch.add([meal.id])
        }
    }

    /// force: ほかの画面で直されていても上書きする（人がそう決めたとき）
    private func save(confirm: Bool, force: Bool = false) {
        lastConfirm = confirm
        let update = MealUpdate(confirm: confirm, eatenAt: eatenAt, mealType: mealType, placeKind: place.kind,
                                placeName: place.name, placeUrl: PlaceURL.extract(place.url) ?? "",
                                note: String(memo.prefix(300)), items: items)
        // 品目の無い食事（解析の失敗）は、写真の変更だけを送る
        let sendsMeal = !items.isEmpty
        let mealId = meal.id
        // 開いたときの時刻（dashboard が返さない版なら nil で、確かめずに上書きする）。DESIGN §5.5
        let opened = force ? nil : meal.updatedAt
        let photosChanged = !photos.isEmpty
        run(check: { client in
            // 写真を送ると時刻が変わるので、送る前に、ほかの画面で直されていないかを確かめる（主キーで1行読むだけ）
            guard sendsMeal, photosChanged, let opened else { return }
            if let now = try await client.statuses(ids: [mealId]).first?.updatedAt, now != opened {
                throw APIError.stale("ほかの画面で直されていました")
            }
        }) { client in
            guard sendsMeal else { return }
            var update = update
            if opened != nil {
                // 自分で送った写真の分だけ時刻が進んでいるので、送った後の時刻を元にする
                update.baseUpdatedAt = photosChanged ? try await client.statuses(ids: [mealId]).first?.updatedAt : opened
            }
            try await client.update(id: mealId, update)
        }
    }

    /// 先に写真の変更を送る。送れなければ画面に残してエラーを出す
    private func run(check: @escaping @Sendable (APIClient) async throws -> Void = { _ in },
                     _ work: @escaping @Sendable (APIClient) async throws -> Void, after: @escaping () -> Void = {}) {
        guard let client = model.client, !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            var pending = photos
            do {
                try await check(client)
                do {
                    try await pending.apply(mealId: meal.id, client: client)
                    photos = pending
                } catch {
                    photos = pending
                    await model.refresh()
                    throw error
                }
                try await work(client)
                saved.toggle()
                after()
                dismiss()
                await model.refresh()
            } catch APIError.stale {
                // 直した内容は画面に残したまま、どうするかを聞く
                staleConflict = true
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct PickedPhoto: View {
    let jpeg: Data
    let note: String

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.secondary.opacity(0.15)
            if let image = UIImage(data: jpeg) { Image(uiImage: image).resizable().scaledToFit() }
            Text(note).font(.caption).padding(4).background(.regularMaterial, in: .capsule).padding(4)
        }
        .frame(width: 220, height: 220)
    }
}

private struct EditingID: Identifiable { let id: String }

struct MealPhoto: View {
    @Environment(AppModel.self) private var model
    let id: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.15)
            if let image { Image(uiImage: image).resizable().scaledToFit() } else { ProgressView() }
        }
        .frame(width: 220, height: 220)
        .task {
            if let client = model.client, let data = await PhotoCache.shared.data(.photo(id), client: client) { image = UIImage(data: data) }
        }
    }
}

/// 日をまたいだ確認・解析待ち
struct InboxView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(model.visible(model.model?.inbox ?? [])) { meal in
                NavigationLink(value: meal.id) {
                    VStack(alignment: .leading) {
                        Text(MealClock.title(of: meal.day)).font(.caption).foregroundStyle(.secondary)
                        MealRow(meal: meal)
                    }
                }
            }
        }
        .navigationTitle("確認・解析待ち")
    }
}
