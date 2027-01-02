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
        return MealClock.calendar(at: noon).date(bySettingHour: hour, minute: 0, second: 0, of: noon) ?? noon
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
    @State private var chosenType: MealType?
    @State private var chosenKind: PlaceKind?
    @State private var place = PlaceValue(kind: .home)
    /// 履歴から自動で入れた店名・URL。手で直していなければ、選び直しに合わせて入れ替える
    @State private var filledPlace = PlaceValue(kind: .home)
    @State private var note = ""
    @State private var sent = false
    /// カメラの「このまま送る」
    @State private var sendAfterCamera = false
    @State private var confirmingCancel = false

    /// 最初は頼まれた食事。時刻を変えても追いかけない（選んだ枠に記録する）
    private var type: MealType { chosenType ?? request.mealType }
    /// 最初に選んだ履歴の品目を、前に記録した場所
    private var previousPlace: PlaceValue? { items.lazy.compactMap(\.place).first }
    private var kind: PlaceKind { chosenKind ?? previousPlace?.kind ?? type.defaultPlaceKind }
    private var method: RecordMethod { request.method }

    private var cannotSend: Bool {
        if sent || capture.isBusy || (kind == .out && !place.url.isEmpty && PlaceURL.extract(place.url) == nil) { return true }
        if method.usesItems { return items.isEmpty || items.count > PickedItem.maxCount || items.contains { !($0.grams > 0 && $0.grams <= 5000) } }
        return capture.photos.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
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
                        if capture.loading > 0 { ProgressView("写真を読み込んでいます…") }
                        Button("撮る", systemImage: "camera") { showCamera = true }.disabled(capture.isFull)
                        PhotosPicker(selection: $picked, maxSelectionCount: max(CaptureModel.maxPhotos - capture.photos.count, 1), matching: .images, preferredItemEncoding: .current, photoLibrary: .shared()) {
                            Label("写真から", systemImage: "photo.on.rectangle")
                        }
                        .disabled(capture.isFull)
                        if method.usesItems {
                            Text(capture.photos.isEmpty && items.contains { $0.picture != nil } ? "写真を付けなければ、履歴の画像を付けます" : "写真は任意です（記録に残すだけで、解析しません）")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let message = capture.message { Text(message).foregroundStyle(.red) }
                    }
                    Section {
                        Picker("食事", selection: Binding(get: { type }, set: { chosenType = $0 })) {
                            ForEach(MealType.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        DatePicker("食べた時刻", selection: $eatenAt, in: ...Date.now.addingTimeInterval(3600))
                            .environment(\.timeZone, MealClock.timeZone(at: eatenAt))
                        Picker("場所", selection: Binding(get: { kind }, set: { chosenKind = $0 })) {
                            ForEach(PlaceKind.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        if kind == .out { PlaceFields(value: $place) }
                        TextField("メモ（任意）例: 半分残した", text: $note)
                    }
                }
                .navigationTitle(method.usesItems ? method.label : "記録")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("やめる") {
                            if hasDraft { confirmingCancel = true } else { dismiss() }
                        }
                        .confirmationDialog("撮った写真と選んだ物を捨てて閉じます", isPresented: $confirmingCancel, titleVisibility: .visible) {
                            Button("捨てて閉じる", role: .destructive) { dismiss() }
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 8) {
                        if items.count > PickedItem.maxCount {
                            Text("1回に記録できるのは\(PickedItem.maxCount)品までです").font(.callout).foregroundStyle(.red)
                        }
                        if method.usesItems {
                            PickedBar(items: items) { withAnimation { proxy.scrollTo(PickedSection.anchor, anchor: .top) } }
                        }
                        Button { send() } label: { Text(method.usesItems ? "記録する" : "送る").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(cannotSend)
                    }
                    .padding()
                    .background(.bar)
                }
            }
        }
        .sensoryFeedback(.success, trigger: sent)
        .fullScreenCover(isPresented: $showCamera, onDismiss: cameraClosed) {
            // 写真の記録のときは、カメラから既定値のまま送れる
            CameraView(capture: capture, send: method.usesItems ? nil : {
                sendAfterCamera = true
                showCamera = false
            })
        }
        .photosPicker(isPresented: $showLibrary, selection: $picked, maxSelectionCount: CaptureModel.maxPhotos, matching: .images, preferredItemEncoding: .current, photoLibrary: .shared())
        .onAppear {
            guard !started else { return }
            started = true
            eatenAt = request.initialDate()
            showCamera = method == .camera
            showLibrary = method == .library
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            capture.message = nil
            // 読み終わるまで「記録する」「送る」を押せないようにする（写真が抜けたまま送らない）
            capture.loading += items.count
            Task {
                let dates = await LibraryDate.of(items.compactMap(\.itemIdentifier))
                for item in items {
                    do {
                        if let data = try await item.loadTransferable(type: Data.self) {
                            await capture.add(data, fromCamera: false, libraryDate: item.itemIdentifier.flatMap { dates[$0] })
                        } else {
                            capture.message = "写真を読み込めませんでした"
                        }
                    } catch {
                        capture.message = "写真を読み込めませんでした: \(error.localizedDescription)"
                    }
                    capture.loading -= 1
                }
                useTakenAt()
            }
        }
        .onChange(of: previousPlace) { _, previous in
            guard place.name == filledPlace.name, place.url == filledPlace.url else { return }
            filledPlace = previous ?? PlaceValue(kind: .home)
            place = filledPlace
        }
        .interactiveDismissDisabled(hasDraft)
    }

    private var hasDraft: Bool { !capture.photos.isEmpty || capture.isBusy || !items.isEmpty }

    private func cameraClosed() {
        useTakenAt()
        if sendAfterCamera {
            sendAfterCamera = false
            send()
        } else if method == .camera, capture.photos.isEmpty, !capture.isBusy {
            // 撮らずに閉じたら、記録の画面ごと閉じる（空の画面を残さない）
            dismiss()
        }
    }

    /// 写真に撮影時刻があれば、それを食べた時刻にする
    private func useTakenAt() {
        if let date = capture.photos.compactMap(\.output.takenAt).min(), date <= .now.addingTimeInterval(60) { eatenAt = date }
    }

    private func send() {
        guard !cannotSend else { return }
        var jpegs = capture.photos.map(\.output.jpeg)
        var takenAt = capture.photos.map { $0.output.takenAt.map(MealClock.iso) ?? "" }
        // 一覧で表示した画像は端末にあるので、圏外でも付けられる
        if method.usesItems, jpegs.isEmpty, let data = items.compactMap(\.picture).lazy.compactMap({ PhotoCache.shared.cached($0) }).first {
            jpegs = [data]
            takenAt = [""]
        }
        let meal = OutboxMeal(
            eatenAt: eatenAt, mealType: type, placeKind: kind,
            placeName: place.name, placeURL: PlaceURL.extract(place.url) ?? "",
            note: note, photoCount: jpegs.count,
            photoTakenAt: takenAt)
        if method.usesItems {
            meal.itemsField = method == .menu ? "menuItems" : "pickedItems"
            meal.itemsJSON = PickedItem.json(items, menu: method == .menu)
            meal.menuId = method == .menu ? menuId ?? "" : ""
        }
        do {
            try model.outbox.add(meal, photos: jpegs)
            sent = true
            model.show(day: MealClock.day(of: eatenAt))
            dismiss()
        } catch {
            capture.message = "端末に保存できませんでした"
        }
    }
}
