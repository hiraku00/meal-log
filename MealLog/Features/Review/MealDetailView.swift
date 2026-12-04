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
    @State private var busy = false
    @State private var error: String?
    @State private var editing: String?
    @State private var adding = false
    @State private var copying = false
    @State private var saved = false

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
    private var badURL: Bool { place.kind == .out && !place.url.isEmpty && PlaceURL.extract(place.url) == nil }

    private func total(_ key: String) -> Int { Int(items.reduce(0) { $0 + $1.value(key) }.rounded()) }

    var body: some View {
        Form {
            photoSection
            Section {
                LabeledContent("状態", value: meal.status.label)
                if meal.status == .failed, !meal.error.isEmpty { Text(meal.error).foregroundStyle(.red) }
                if waiting { Text("Mac で解析中です。終わると直せます。").foregroundStyle(.secondary) }
            }
            if let questions = meal.notes?.questions, !questions.isEmpty {
                Section("確かめたいこと") {
                    ForEach(questions, id: \.self) { Text($0) }
                    Text("量を直すか、下のメモに答えを書いて解析し直してください").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !waiting {
                itemSection
                memoSection
                Section("時刻・場所") {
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
                }
            }
            Section {
                if meal.status == .confirmed {
                    Button("別の日・食事に複製", systemImage: "plus.square.on.square") { copying = true }
                        .disabled(dirty)
                }
                Button("この食事を消す", role: .destructive) {
                    model.deletion.request(meal.id)
                    dismiss()
                }
            }
        }
        .disabled(busy)
        .navigationTitle("\(meal.mealType.label) \(MealClock.timeLabel(meal.eatenAt))")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack {
                if let error { Text(error).font(.callout).foregroundStyle(.red) }
                if !waiting {
                    HStack {
                        Button { save(confirm: false) } label: { Text("保存").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered)
                            .disabled(!dirty || items.isEmpty || badURL || busy)
                        Button { save(confirm: true) } label: {
                            Text(meal.status == .confirmed && !dirty ? "確定済み" : "確定").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled((meal.status == .confirmed && !dirty) || items.isEmpty || badURL || busy)
                    }
                    .controlSize(.large)
                }
            }
            .padding()
        }
        .onChange(of: eatenAt) { dirty = true }
        .onChange(of: mealType) { dirty = true }
        .onChange(of: place) { dirty = true }
        .sensoryFeedback(.success, trigger: saved)
        .sheet(isPresented: $copying) { CopySheet(meal: meal) }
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
                }))
            }
        }
    }

    /// 写真の変更はその場でサーバーに反映する（保存ボタンは要らない）
    private var photoSection: some View {
        Section {
            if !meal.photoIds.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(meal.photoIds, id: \.self) { photoId in
                            VStack {
                                MealPhoto(id: photoId)
                                if !waiting {
                                    OnePhotoMenu(done: { jpeg in changePhotos { try await $0.putPhoto(mealId: meal.id, jpeg: jpeg, replacing: photoId) } },
                                                 extra: photoActions(photoId)) {
                                        Text("差し替え・消す")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    }
                }
                .listRowInsets(EdgeInsets())
            }
            if !waiting && meal.photoIds.count < CaptureModel.maxPhotos {
                OnePhotoMenu(done: { jpeg in changePhotos { try await $0.putPhoto(mealId: meal.id, jpeg: jpeg, replacing: nil) } }) {
                    Label("写真を足す", systemImage: "plus")
                }
            }
        } footer: {
            if !waiting { Text("差し替えたり消したりした写真は、元に戻せません。") }
        }
    }

    private func photoActions(_ photoId: String) -> [(title: String, role: ButtonRole?, action: () -> Void)] {
        var actions: [(title: String, role: ButtonRole?, action: () -> Void)] = [
            ("この写真を消す", .destructive, { changePhotos { try await $0.deletePhoto(mealId: meal.id, photoId: photoId) } })
        ]
        if meal.photoIds.count > 1 {
            actions.append(("この1枚だけ残す", .destructive, { changePhotos { try await $0.keepOnlyPhoto(mealId: meal.id, photoId: photoId) } }))
        }
        return actions
    }

    /// 画面を閉じずに取り直す（直しかけの品目は残る）
    private func changePhotos(_ work: @escaping @Sendable (APIClient) async throws -> Void) {
        guard let client = model.client, !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await work(client)
                saved.toggle()
                await model.refresh()
            } catch {
                self.error = error.localizedDescription
            }
        }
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
                Button("全部を半分にする（半分食べた）") {
                    for index in items.indices { items[index].setGrams(items[index].grams / 2) }
                    dirty = true
                }
                Text("合計 \(total("kcal"))kcal　P\(total("protein"))　F\(total("fat"))　C\(total("carbs"))").font(.headline)
            }
        }
    }

    private var memoSection: some View {
        Section("メモ（解析のヒント）") {
            TextField("例: ご飯大盛り。半分残した", text: $memo, axis: .vertical)
            Button(memo == meal.note ? "もう一度解析する" : "メモを反映して解析し直す") {
                let note = String(memo.prefix(300))
                run { try await $0.reanalyze(id: meal.id, note: note) } after: {
                    model.watch.add([meal.id])
                }
            }
            Text("解析し直すと、直した品目は置き換わります").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func save(confirm: Bool) {
        let update = MealUpdate(confirm: confirm, eatenAt: eatenAt, mealType: mealType, placeKind: place.kind,
                                placeName: place.name, placeUrl: PlaceURL.extract(place.url) ?? "", items: items)
        run { try await $0.update(id: meal.id, update) }
    }

    /// 送れなければ画面に残してエラーを出す
    private func run(_ work: @escaping @Sendable (APIClient) async throws -> Void, after: @escaping () -> Void = {}) {
        guard let client = model.client, !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await work(client)
                saved.toggle()
                after()
                dismiss()
                await model.refresh()
            } catch {
                self.error = error.localizedDescription
            }
        }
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
        .frame(width: 260, height: 260)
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
