import ImageIO
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var recording: RecordRequest?
    /// 記録の方法を選ぶ対象の食事
    @State private var choosing: MealType?
    @State private var pickingDay = false
    @State private var copying: MealDTO?
    @State private var weighing = false
    @State private var editingTarget = false
    @State private var failure: String?
    @State private var path: [String] = []
    @State private var showsDayNutrients = false
    @State private var expiryNotice: String?
    @Environment(\.scenePhase) private var phase
    private let actions = QuickActions.shared

    private var waiting: [OutboxMeal] {
        model.outbox.items.filter { MealClock.day(of: $0.eatenAt) == model.day }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                notices
                if let data = model.model { inboxBanner(model.visible(data.inbox)) }
                if !waiting.isEmpty {
                    Section("送信待ち") {
                        ForEach(waiting) { OutboxRow(item: $0) }
                    }
                }
                let elsewhere = model.outbox.items.count - waiting.count
                if elsewhere > 0 {
                    Section { Label("ほかの日の送信待ち \(elsewhere)件（設定で確認）", systemImage: "clock.arrow.circlepath") }
                }
                if let data = model.model {
                    summary(data)
                } else if model.isLoading {
                    ProgressView().frame(maxWidth: .infinity)
                }
                let meals = model.visible(model.model?.meals ?? [])
                if model.model != nil, meals.isEmpty, waiting.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label("まだ記録がありません", systemImage: "fork.knife")
                        } description: {
                            Text(model.day == MealClock.day(of: .now) ? "下の「撮る」か、各食事の「記録」から" : "各食事の「記録」から足せます")
                        }
                    }
                }
                // 記録が無くても、4つの枠は常に出す
                ForEach([MealType.breakfast, .lunch, .dinner, .snack], id: \.self) { type in
                    mealSection(type, meals.filter { $0.mealType == type })
                }
            }
            .confirmationDialog(choosing.map { "\($0.label)の記録" } ?? "", isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }),
                                titleVisibility: .visible, presenting: choosing) { type in
                ForEach(RecordMethod.allCases, id: \.self) { method in
                    Button(method.label) { recording = RecordRequest(method: method, mealType: type, day: model.day) }
                }
            }
            .navigationTitle(MealClock.title(of: model.day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("前の日", systemImage: "chevron.left") { model.show(day: MealClock.shift(model.day, by: -1)) }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if model.day != MealClock.day(of: .now) {
                        Button("今日") { model.show(day: MealClock.day(of: .now)) }
                    }
                    Button("カレンダー", systemImage: "calendar") { pickingDay = true }
                    Button("次の日", systemImage: "chevron.right") { model.show(day: MealClock.shift(model.day, by: 1)) }
                        .disabled(model.day >= MealClock.day(of: .now))
                }
            }
            .sheet(isPresented: $pickingDay) { DayPicker() }
            .navigationDestination(for: String.self) { target in
                if target == "inbox" {
                    InboxView()
                } else if let meal = model.meal(id: target) {
                    MealDetailView(meal: meal).id(meal.id)
                } else {
                    ContentUnavailableView("この食事は見つかりません", systemImage: "questionmark")
                }
            }
            .onChange(of: model.day) { failure = nil }
            // ファイルを読むので、描き直しのたびではなく前に来たときだけ
            .onChange(of: phase, initial: true) { _, phase in
                guard phase == .active else { return }
                expiryNotice = DeviceSchedule.expiryNotice(expiration: ProvisioningInfo.expirationDate(), rebuild: RebuildStatus.load())
            }
            .onChange(of: !path.isEmpty || weighing) { _, open in model.holdDay(open) }
            .refreshable {
                failure = nil
                model.outbox.flush(ignoringDelay: true)
                await model.refresh()
            }
            .fullScreenCover(item: $recording) { RecordSheet(request: $0) }
            .sheet(item: $copying) { CopySheet(meal: $0) }
            .sheet(isPresented: $weighing) { WeightSheet() }
            .sheet(isPresented: $editingTarget) { TargetEditor() }
            .onChange(of: actions.requested, initial: true) { _, requested in
                guard let requested else { return }
                actions.requested = nil
                // 撮る・体重は「いま」の記録なので、今日にする
                let today = MealClock.day(of: .now)
                model.show(day: today)
                switch requested {
                case .camera: recording = RecordRequest(method: .camera, mealType: MealClock.defaultMealType(at: .now), day: today)
                case .weight: weighing = true
                case .inbox: path = ["inbox"]
                case .meal(let id): open(meal: id)
                }
            }
        }
    }

    private func mealSection(_ type: MealType, _ meals: [MealDTO]) -> some View {
        Section {
            ForEach(meals) { meal in
                NavigationLink(value: meal.id) { MealRow(meal: meal) }
                    .swipeActions {
                        Button("消す", systemImage: "trash", role: .destructive) { model.deletion.request(meal.id) }
                        if meal.status == .confirmed {
                            Button("複製", systemImage: "plus.square.on.square") { copying = meal }.tint(.blue)
                        }
                    }
                    .contextMenu {
                        if meal.status == .confirmed {
                            Button("別の日・食事に複製", systemImage: "plus.square.on.square") { copying = meal }
                        }
                        if !meal.photoIds.isEmpty && meal.status != .pending && meal.status != .analyzing {
                            Button("解析し直す", systemImage: "arrow.clockwise") { reanalyze(meal) }
                        }
                        Button("消す", systemImage: "trash", role: .destructive) { model.deletion.request(meal.id) }
                    }
            }
            // 記録のある枠は見出しの＋だけにして、画面を短くする
            if meals.isEmpty {
                Button("\(type.label)を記録", systemImage: "plus.circle.fill") { choosing = type }
            }
        } header: {
            HStack {
                Text(meals.isEmpty ? type.label : "\(type.label)　\(Int(meals.total("kcal").rounded()))kcal")
                Spacer()
                if !meals.isEmpty {
                    Button("\(type.label)を足す", systemImage: "plus.circle.fill") { choosing = type }
                        .labelStyle(.iconOnly)
                        .font(.title3)
                }
            }
        }
    }

    /// 通知から開く。手元に無ければ1回だけ取り直し、それでも無ければ（消された・確定したなど）確認待ちの一覧にする。
    /// 今日へ移ったときの取り直しが走っていれば、もう1回は送らずにそれを待つ
    private func open(meal id: String) {
        func known() -> Bool { model.meal(id: id) != nil }
        Task {
            if !known() { await model.refreshIfStale(maxAge: 0) }
            path = known() ? [id] : ["inbox"]
        }
    }

    /// 写真の無い記録は解析できないので、サーバーが断る（そのときは理由を出す）
    private func reanalyze(_ meal: MealDTO) {
        guard let client = model.client else { return }
        Task {
            do {
                try await client.reanalyze(id: meal.id, note: meal.note)
                model.watch.add([meal.id])
                await model.refresh()
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private struct Notice: Identifiable {
        var id: String
        var icon: String
        var text: String
        var action: (title: String, run: () -> Void)?
    }

    /// 知らせることを1つの帯にまとめる（ばらばらの区切りで並べない）
    private var noticeList: [Notice] {
        var list: [Notice] = []
        if model.outbox.isOffline {
            let count = model.outbox.items.count
            list.append(Notice(id: "offline", icon: "wifi.slash",
                               text: count > 0 ? "オフライン — 送信待ち \(count)件。つながると送ります" : "オフライン — 撮った記録は、つながると送ります"))
        }
        if model.outboxStoreFailed {
            list.append(Notice(id: "store", icon: "externaldrive.badge.exclamationmark", text: "送信待ちの保存先を開けませんでした。送る前にアプリを閉じると、その記録は消えます。"))
        }
        if model.outbox.isBlocked {
            list.append(Notice(id: "blocked", icon: "key.slash", text: "接続できません。設定の「接続」を確かめてください。",
                               action: ("送り直す", { model.outbox.unblock() })))
        }
        if let message = model.errorMessage {
            list.append(Notice(id: "error", icon: "exclamationmark.triangle", text: message,
                               action: ("もう一度", { Task { await model.refresh() } })))
        }
        if let failure {
            list.append(Notice(id: "failure", icon: "exclamationmark.triangle", text: failure, action: ("閉じる", { self.failure = nil })))
        }
        if let expiryNotice {
            list.append(Notice(id: "expiry", icon: "calendar.badge.exclamationmark", text: expiryNotice))
        }
        if model.needsAppUpdate {
            list.append(Notice(id: "update", icon: "arrow.down.circle", text: "アプリの更新が必要です（Mac の自動の再ビルドで直ります）"))
        }
        return list
    }

    @ViewBuilder
    private var notices: some View {
        let list = noticeList
        if !list.isEmpty {
            Section {
                ForEach(list) { notice in
                    HStack(alignment: .firstTextBaseline) {
                        Label(notice.text, systemImage: notice.icon).foregroundStyle(.red)
                        Spacer(minLength: 8)
                        if let action = notice.action {
                            Button(action.title, action: action.run).buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                    .font(.callout)
                }
            }
            .listRowBackground(Color.red.opacity(0.08))
        }
    }

    /// 確認が要るもの（自分の操作が要る）と、解析中のもの（待つだけ）を分けて、いちばん上に出す
    @ViewBuilder
    private func inboxBanner(_ inbox: [MealDTO]) -> some View {
        let review = inbox.filter { $0.status.needsReview }.count
        let analyzing = inbox.count - review
        if !inbox.isEmpty {
            Section {
                NavigationLink(value: "inbox") {
                    HStack(spacing: 12) {
                        Image(systemName: review > 0 ? "checklist" : "hourglass")
                            .font(.title2)
                            .foregroundStyle(review > 0 ? Color.accentColor : Color.secondary)
                            .frame(width: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            if review > 0 {
                                Text("確認待ち \(review)件").font(.headline)
                                Text(analyzing > 0 ? "タップして確かめる・解析中 \(analyzing)件" : "タップして確かめる")
                                    .font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text("解析中 \(analyzing)件").font(.headline)
                                Text("Mac で解析しています。終わると知らせます").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .listRowBackground(review > 0 ? Color.accentColor.opacity(0.12) : nil)
        }
    }

    private func summary(_ data: MealsModelDTO) -> some View {
        Section {
            SummaryView(day: data.day, meals: model.visible(data.meals), target: data.target) { editingTarget = true }
                // 左右に払って日を移る（ボタンと同じ。未来の日へは行かない）
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
                    guard abs(drag.translation.width) > 80, abs(drag.translation.width) > abs(drag.translation.height) * 2 else { return }
                    let next = MealClock.shift(model.day, by: drag.translation.width < 0 ? 1 : -1)
                    guard next <= MealClock.day(of: .now) else { return }
                    model.show(day: next)
                })
            Button("23項目を見る", systemImage: "list.bullet.rectangle") { showsDayNutrients = true }
                .sheet(isPresented: $showsDayNutrients) {
                    let meals = model.visible(data.meals).filter(\.status.countsInTotals)
                    NutrientTableSheet(title: "\(MealClock.title(of: data.day))の栄養",
                                       totals: Dictionary(uniqueKeysWithValues: NutrientInfo.all.map { ($0.key, meals.total($0.key)) }),
                                       incomplete: meals.contains { $0.items.contains { $0.hasExtra == false } })
                }
            Button { weighing = true } label: {
                LabeledContent("体重") {
                    if let weight = data.body.today {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(weight.weightKg.formatted(.number.precision(.fractionLength(1))))kg\(weight.bodyFatPct.map { "　\($0.formatted())%" } ?? "")")
                            if let previous = data.body.previous {
                                Text(WeightChange.text(weight.weightKg - previous.weightKg, since: previous.day))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text("記録する")
                    }
                }
            }
            .tint(.primary)
        }
    }
}

struct MealRow: View {
    @Environment(AppModel.self) private var model
    let meal: MealDTO
    @State private var image: UIImage?

    private var title: String {
        let names = meal.items.map(\.name).joined(separator: "・")
        // メモは解析のための長い文になるので、一覧には出さない（詳細で見る）
        return names.isEmpty ? meal.status.label : names
    }

    var body: some View {
        HStack(spacing: 12) {
            if let photoId = meal.photoIds.first {
                ZStack {
                    Color.secondary.opacity(0.15)
                    if let image { Image(uiImage: image).resizable().scaledToFill() }
                }
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 8))
                .task(id: photoId) {
                    if let client = model.client { image = await PhotoCache.shared.thumbnail(.photo(photoId), client: client) }
                }
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).lineLimit(2)
                Text([MealClock.timeLabel(meal.eatenAt), meal.placeName].filter { !$0.isEmpty }.joined(separator: "　"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                if meal.status.countsInTotals { Text("\(Int(meal.kcal.rounded()))kcal").font(.subheadline) }
                StatusChip(status: meal.status)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 日を直接選ぶ
struct DayPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DatePicker("日", selection: Binding(
            get: { MealClock.date(of: model.day) ?? .now },
            set: {
                model.show(day: MealClock.pickedDay($0))
                dismiss()
            }), in: ...Date.now, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .environment(\.calendar, MealClock.calendar)
            .environment(\.timeZone, MealClock.timeZone)
            .environment(\.locale, Locale(identifier: "ja_JP"))
            .padding()
            .presentationDetents([.medium])
    }
}

struct OutboxRow: View {
    @Environment(AppModel.self) private var model
    let item: OutboxMeal
    @State private var confirming = false
    @State private var fixing = false
    @State private var thumbnail: UIImage?

    private var status: String {
        switch item.stateValue {
        case .uploading: "送信中…"
        case .queued: item.lastError.isEmpty ? "送信待ち" : "送信待ち（\(item.lastError)）"
        case .failed: "送れませんでした: \(item.lastError)"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            if let image = thumbnail {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 56, height: 56)
                    .clipShape(.rect(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(MealType(rawValue: item.mealType)?.label ?? "")　\(item.eatenAt.formatted(date: .numeric, time: .shortened))")
                Text(status).font(.caption).foregroundStyle(item.stateValue == .failed ? Color.red : Color.secondary)
            }
            Spacer()
            if item.stateValue != .uploading {
                Menu("操作", systemImage: "ellipsis.circle") {
                    if item.canFix { Button("直して送る", systemImage: "pencil") { fixing = true } }
                    Button("いま送る", systemImage: "arrow.up.circle") { model.outbox.retry(item) }
                    Button("消す", systemImage: "trash", role: .destructive) { confirming = true }
                }
                .labelStyle(.iconOnly)
            }
        }
        .confirmationDialog("送っていない記録と写真を消します。元に戻せません。", isPresented: $confirming, titleVisibility: .visible) {
            Button("消す", role: .destructive) { model.outbox.discard(item) }
        }
        .sheet(isPresented: $fixing) { OutboxFixSheet(item: item) }
        // 送る写真は長辺1568px。描き直しのたびに読まないよう、縮小した画像を1回だけ作る
        .task(id: item.clientRequestId) {
            guard let file = model.outbox.thumbnailFile(item) else { return }
            thumbnail = await Task.detached(priority: .utility) { PhotoThumbnail.make(file, maxPixel: 168) }.value
        }
    }
}

/// ファイルから、縮小した画像だけを読む（元の大きさでは展開しない）
enum PhotoThumbnail {
    nonisolated static func make(_ file: URL, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
              ] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }
}

/// 状態ごとに見分けられるように（色だけに頼らず、記号も変える）
struct StatusChip: View {
    let status: MealStatus

    var body: some View {
        HStack(spacing: 3) {
            switch status {
            case .pending, .analyzing:
                ProgressView().controlSize(.mini)
            case .ready:
                Image(systemName: "exclamationmark.circle.fill")
            case .failed:
                Image(systemName: "xmark.octagon.fill")
            case .confirmed:
                Image(systemName: "checkmark")
            }
            Text(status.label)
        }
        .font(.caption2)
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch status {
        case .pending, .analyzing, .confirmed: .secondary
        case .ready: .accentColor
        case .failed: .red
        }
    }
}

/// 画面の外（テスト）からも呼べるように View の外に置く（View の中は MainActor に縛られる）
enum WeightChange {
    /// 前回から ±0.0kg（前回の日付つき）
    nonisolated static func text(_ delta: Double, since day: String) -> String {
        let rounded = (delta * 10).rounded() / 10
        let sign = rounded > 0 ? "+" : rounded < 0 ? "−" : "±"
        let parts = day.split(separator: "-").compactMap { Int($0) }
        let date = parts.count == 3 ? "\(parts[1])/\(parts[2])" : day
        return "前回（\(date)）から \(sign)\(abs(rounded).formatted(.number.precision(.fractionLength(1))))kg"
    }
}
