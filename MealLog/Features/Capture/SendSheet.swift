import PhotosUI
import SwiftUI

/// 地図アプリの共有は「店名＋URL」の文章になることがあるので、URL の部分だけを取る
enum PlaceURL {
    static func extract(_ text: String) -> String? {
        guard let word = text.split(whereSeparator: \.isWhitespace).first(where: { $0.hasPrefix("https://") || $0.hasPrefix("http://") }),
              word.count <= 500, URL(string: String(word))?.host() != nil else { return nil }
        return String(word)
    }
}

enum RecordMethod: String, CaseIterable {
    case camera, library, menu, history

    var label: String {
        switch self {
        case .camera: "撮る"
        case .library: "写真から"
        case .menu: "マイメニュー"
        case .history: "履歴・検索"
        }
    }

    var usesItems: Bool { self == .menu || self == .history }
}

struct RecordRequest: Identifiable {
    let id = UUID()
    var method: RecordMethod
    var mealType: MealType
    var day: String

    /// 今日ならいま。ほかの日なら、その食事のふつうの時刻
    func initialDate(now: Date = .now) -> Date {
        if day == MealClock.day(of: now) { return now }
        let hour = switch mealType {
        case .breakfast: 8
        case .lunch: 12
        case .snack: 15
        case .dinner: 19
        }
        let noon = MealClock.date(of: day) ?? now
        return MealClock.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: noon) ?? noon
    }
}

/// 記録する画面。写真の記録は解析待ちになり、マイメニュー・履歴からは解析なしで確定する（DESIGN §8.4・§8.6）。
struct RecordSheet: View {
    let request: RecordRequest
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var capture = CaptureModel()
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var started = false
    @State private var items: [PickedItem] = []
    @State private var menuId: String?
    @State private var picked: [PhotosPickerItem] = []
    @State private var eatenAt = Date.now
    @State private var mealType = MealClock.defaultMealType(at: .now)
    @State private var chosenType: MealType?
    @State private var chosenKind: PlaceKind?
    @State private var place: RecentPlaceDTO?
    @State private var newPlace = ""
    @State private var placeURL = ""
    /// リンクから入れた店名。手で直した名前は上書きしない
    @State private var autoName = ""
    @State private var linkNote: String?
    @State private var note = ""
    @State private var sent = false

    private var type: MealType { chosenType ?? mealType }
    private var kind: PlaceKind { chosenKind ?? type.defaultPlaceKind }
    private var method: RecordMethod { request.method }

    private var cannotSend: Bool {
        if sent || (kind == .out && !placeURL.isEmpty && PlaceURL.extract(placeURL) == nil) { return true }
        if method.usesItems { return items.isEmpty || items.contains { !($0.grams > 0 && $0.grams <= 5000) } }
        return capture.photos.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if method == .menu { MenuSection(menus: model.model?.menus ?? [], mealType: type, menuId: $menuId, items: $items) }
                if method == .history { HistorySections(mealType: type, items: $items) }
                if method.usesItems { PickedSection(items: $items) }
                Section {
                    if !capture.photos.isEmpty { PhotoStrip(capture: capture).listRowInsets(EdgeInsets()) }
                    ForEach(Array(capture.photos.enumerated()), id: \.element.id) { index, photo in
                        if let date = photo.output.takenAt {
                            Button("\(index + 1)枚目の時刻 \(date.formatted(.dateTime.month().day().hour().minute())) を使う") { eatenAt = date }
                                .font(.callout)
                        } else {
                            Text("\(index + 1)枚目は撮影時刻が読めません").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Button("撮る", systemImage: "camera") { showCamera = true }.disabled(capture.isFull)
                    PhotosPicker(selection: $picked, maxSelectionCount: max(CaptureModel.maxPhotos - capture.photos.count, 1), matching: .images, preferredItemEncoding: .current, photoLibrary: .shared()) {
                        Label("写真から", systemImage: "photo.on.rectangle")
                    }
                    .disabled(capture.isFull)
                    if method.usesItems { Text("写真は任意です（記録に残すだけで、解析しません）").font(.caption).foregroundStyle(.secondary) }
                    if let message = capture.message { Text(message).foregroundStyle(.red) }
                }
                Section {
                    Picker("食事", selection: Binding(get: { type }, set: { chosenType = $0 })) {
                        ForEach(MealType.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("食べた時刻", selection: $eatenAt, in: ...Date.now.addingTimeInterval(3600))
                        .environment(\.timeZone, MealClock.timeZone)
                    Picker("場所", selection: Binding(get: { kind }, set: { chosenKind = $0 })) {
                        ForEach(PlaceKind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if kind == .out { placeFields }
                    TextField("メモ（任意）例: 半分残した", text: $note)
                }
            }
            .navigationTitle(method.usesItems ? method.label : "記録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button { send() } label: { Text(method.usesItems ? "記録する" : "送る").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(cannotSend)
                    .padding()
            }
        }
        .sensoryFeedback(.success, trigger: sent)
        .fullScreenCover(isPresented: $showCamera, onDismiss: useTakenAt) { CameraView(capture: capture) }
        .photosPicker(isPresented: $showLibrary, selection: $picked, maxSelectionCount: CaptureModel.maxPhotos, matching: .images, preferredItemEncoding: .current, photoLibrary: .shared())
        .onAppear {
            guard !started else { return }
            started = true
            chosenType = request.mealType
            eatenAt = request.initialDate()
            showCamera = method == .camera
            showLibrary = method == .library
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task {
                let dates = await LibraryDate.of(items.compactMap(\.itemIdentifier))
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        capture.add(data, fromCamera: false, libraryDate: item.itemIdentifier.flatMap { dates[$0] })
                    }
                }
                picked = []
                useTakenAt()
            }
        }
        .onChange(of: eatenAt) { _, date in mealType = MealClock.defaultMealType(at: date) }
        .interactiveDismissDisabled(!capture.photos.isEmpty || !items.isEmpty)
    }

    @ViewBuilder private var placeFields: some View {
        let places = model.model?.recentPlaces ?? []
        if !places.isEmpty {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(places, id: \.self) { candidate in
                        Button(candidate.name) {
                            place = place == candidate ? nil : candidate
                            newPlace = ""
                            placeURL = place?.url ?? ""
                        }
                        .buttonStyle(.bordered)
                        .tint(place == candidate ? Color.accentColor : Color.secondary)
                    }
                }
            }
        }
        TextField("新しい店の名前", text: $newPlace)
            .onChange(of: newPlace) { _, text in if !text.isEmpty { place = nil } }
        HStack {
            TextField("地図の URL（任意）", text: $placeURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            PasteButton(payloadType: String.self) { texts in placeURL = texts.first ?? "" }
                .labelStyle(.iconOnly)
        }
        .task(id: placeURL) { await readLink() }
        if let linkNote { Text(linkNote).font(.caption).foregroundStyle(.secondary) }
        if !placeURL.isEmpty && PlaceURL.extract(placeURL) == nil {
            Text("http(s) で始まる500字までの URL を入れてください").font(.caption).foregroundStyle(.red)
        }
    }

    /// 入力が止まってから1回だけ読む。最近の店を選んだときは読まない
    private func readLink() async {
        linkNote = nil
        guard place == nil, PlaceURL.extract(placeURL) != nil, let client = model.client else { return }
        do {
            try await Task.sleep(for: .milliseconds(700))
            linkNote = "店名を読み取り中…"
            let result = try await client.placeLink(text: placeURL)
            if let name = result.name, newPlace.isEmpty || newPlace == autoName {
                autoName = name
                newPlace = name
                linkNote = "リンクから店名を入れました"
            } else {
                linkNote = result.name == nil ? "店名は読み取れませんでした。入力してください" : nil
            }
        } catch {
            if !Task.isCancelled { linkNote = "リンクを読めませんでした（店名は手で入れられます）" }
        }
    }

    /// 写真に撮影時刻があれば、それを食べた時刻にする
    private func useTakenAt() {
        if let date = capture.photos.compactMap(\.output.takenAt).min(), date <= .now.addingTimeInterval(60) { eatenAt = date }
    }

    private func send() {
        let photos = capture.photos
        let meal = OutboxMeal(
            eatenAt: eatenAt, mealType: type, placeKind: kind,
            placeName: place?.name ?? newPlace, placeURL: PlaceURL.extract(placeURL) ?? "",
            note: note, photoCount: photos.count,
            photoTakenAt: photos.map { $0.output.takenAt.map(MealClock.iso) ?? "" })
        if method.usesItems {
            meal.itemsField = method == .menu ? "menuItems" : "pickedItems"
            meal.itemsJSON = PickedItem.json(items, menu: method == .menu)
            meal.menuId = method == .menu ? menuId ?? "" : ""
        }
        do {
            try model.outbox.add(meal, photos: photos.map(\.output.jpeg))
            sent = true
            model.show(day: MealClock.day(of: eatenAt))
            dismiss()
        } catch {
            capture.message = "端末に保存できませんでした"
        }
    }
}
