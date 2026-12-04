import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                if let message = model.errorMessage {
                    Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
                if model.needsAppUpdate {
                    Section { Label("アプリの更新が必要です", systemImage: "arrow.down.circle") }
                }
                if let data = model.model {
                    summary(data)
                    if data.meals.isEmpty {
                        ContentUnavailableView("まだ記録がありません", systemImage: "fork.knife")
                    }
                    ForEach(MealType.allCases, id: \.self) { type in
                        let meals = data.meals.filter { $0.mealType == type }
                        if !meals.isEmpty {
                            Section("\(type.label)　\(Int(meals.total("kcal").rounded()))kcal") {
                                ForEach(meals) { MealRow(meal: $0) }
                            }
                        }
                    }
                } else if model.isLoading {
                    ProgressView().frame(maxWidth: .infinity)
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
                    Button("次の日", systemImage: "chevron.right") { model.show(day: MealClock.shift(model.day, by: 1)) }
                        .disabled(model.day >= MealClock.day(of: .now))
                }
            }
            .refreshable { await model.refresh() }
        }
    }

    private func summary(_ data: MealsModelDTO) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(Int(data.meals.total("kcal").rounded())) kcal")
                    .font(.largeTitle.bold())
                    .minimumScaleFactor(0.5)
                HStack(spacing: 16) {
                    Text("たんぱく質 \(Int(data.meals.total("protein").rounded()))g")
                    Text("脂質 \(Int(data.meals.total("fat").rounded()))g")
                    Text("炭水化物 \(Int(data.meals.total("carbs").rounded()))g")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                if let weight = data.body.today {
                    Text("体重 \(weight.weightKg.formatted(.number.precision(.fractionLength(1))))kg")
                        .font(.footnote)
                }
            }
            if !data.inbox.isEmpty {
                Label("確認・解析待ち \(data.inbox.count)件", systemImage: "tray")
            }
        }
    }
}

struct MealRow: View {
    @Environment(AppModel.self) private var model
    let meal: MealDTO
    @State private var image: UIImage?

    private var title: String {
        let names = meal.items.map(\.name).joined(separator: "・")
        return names.isEmpty ? (meal.note.isEmpty ? meal.status.label : meal.note) : names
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
                    if let client = model.client { image = await PhotoCache.shared.thumbnail(id: photoId, client: client) }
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
                Text(meal.status.label)
                    .font(.caption2)
                    .foregroundStyle(meal.status == .confirmed ? Color.secondary : Color.orange)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
