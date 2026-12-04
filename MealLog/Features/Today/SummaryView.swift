import SwiftUI

/// その日の合計と目安（DESIGN §8.3）。1日か、食事ごと。
struct SummaryView: View {
    let day: String
    let meals: [MealDTO]
    let target: TargetRow?
    let editTarget: () -> Void
    @State private var scope: MealType?

    var body: some View {
        let daily = Targets.daily(target, on: day)
        let targets = scope.map { Targets.share(daily, of: $0) } ?? daily
        let shown = scope.map { type in meals.filter { $0.mealType == type } } ?? meals
        VStack(alignment: .leading, spacing: 8) {
            Picker("範囲", selection: $scope) {
                Text("1日").tag(MealType?.none)
                ForEach(MealType.allCases, id: \.self) { Text($0.label).tag(MealType?.some($0)) }
            }
            .pickerStyle(.segmented)
            if let kcal = targets[.kcal] {
                let total = shown.total("kcal")
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Int(total.rounded())) kcal")
                        .font(.largeTitle.bold())
                        .minimumScaleFactor(0.5)
                    Text("/ \(Int(kcal.value.rounded()))").foregroundStyle(.secondary)
                    Spacer()
                    StatusLabel(status: Targets.status(total, kcal), unit: "kcal")
                }
                .accessibilityElement(children: .combine)
                ProgressView(value: min(1, total / max(1, kcal.value)))
            }
            ForEach([Nutrient.protein, .fat, .carbs, .fiber, .salt], id: \.self) { key in
                if let goal = targets[key] {
                    let total = shown.total(key.rawValue)
                    HStack {
                        Text(key.label)
                        Spacer()
                        Text("\(total.formatted(.number.precision(.fractionLength(0...1)))) / \(goal.value.formatted(.number.precision(.fractionLength(0...1))))\(key.unit)")
                            .foregroundStyle(.secondary)
                        StatusLabel(status: Targets.status(total, goal), unit: key.unit)
                            .frame(minWidth: 90, alignment: .trailing)
                    }
                    .font(.footnote)
                    .accessibilityElement(children: .combine)
                }
            }
            Button(target == nil ? "目標を設定する（いまは仮の値）" : "目標を直す", systemImage: "target", action: editTarget)
                .font(.footnote)
                .buttonStyle(.borderless)
        }
    }
}

/// 色だけで超過を表さない（文言と記号を出す）
struct StatusLabel: View {
    let status: TargetStatus
    let unit: String

    var body: some View {
        HStack(spacing: 2) {
            if status.state == .over { Image(systemName: "exclamationmark.triangle.fill").accessibilityLabel("超過") }
            if status.state == .ok { Image(systemName: "checkmark") .accessibilityHidden(true) }
            Text(status.label)
        }
        .foregroundStyle(status.state == .over ? Color.orange : status.state == .ok ? Color.green : Color.secondary)
    }
}
