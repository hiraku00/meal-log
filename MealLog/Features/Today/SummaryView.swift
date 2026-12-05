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
        VStack(alignment: .leading, spacing: 10) {
            if let kcal = targets[.kcal] {
                headline(total: shown.total("kcal"), goal: kcal)
            }
            ForEach([Nutrient.protein, .fat, .carbs, .fiber, .salt], id: \.self) { key in
                if let goal = targets[key] { nutrientRow(key, total: shown.total(key.rawValue), goal: goal) }
            }
            Button(target == nil ? "目標を設定する（いまは仮の値）" : "目標を直す", systemImage: "target", action: editTarget)
                .font(.footnote)
                .buttonStyle(.borderless)
        }
    }

    /// 大きな数字はいままでに食べた kcal（web と同じ）。目標との差は右に小さく出す
    private func headline(total: Double, goal: NutrientTarget) -> some View {
        let status = Targets.status(total, goal)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("食べた").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                // 1日か、食事ごとか。使うことは少ないので小さく
                Picker("範囲", selection: $scope) {
                    Text("1日").tag(MealType?.none)
                    ForEach(MealType.allCases, id: \.self) { Text($0.label).tag(MealType?.some($0)) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .font(.footnote)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Int(total.rounded()).formatted())
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text("/ \(Int(goal.value.rounded()).formatted()) kcal")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                StatusLabel(status: status, unit: "kcal").font(.subheadline.weight(.semibold))
            }
            ProgressView(value: min(1, total / max(1, goal.value)))
                .tint(status.state == .over ? .orange : .accentColor)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Int(total.rounded()))キロカロリー食べた。目標\(Int(goal.value.rounded()))。\(status.label)")
    }

    private func nutrientRow(_ key: Nutrient, total: Double, goal: NutrientTarget) -> some View {
        let status = Targets.status(total, goal)
        let digits = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(key.label)
                Spacer()
                Text("\(total.formatted(digits)) / \(goal.value.formatted(digits))\(key.unit)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                StatusLabel(status: status, unit: key.unit)
                    .frame(minWidth: 80, alignment: .trailing)
            }
            .font(.footnote)
            Capsule()
                .fill(Color.secondary.opacity(0.15))
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(StatusLabel.color(status.state))
                            .frame(width: proxy.size.width * min(1, total / max(0.001, goal.value)))
                    }
                }
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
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
        .monospacedDigit()
        .foregroundStyle(status.state == .low ? Color.secondary : Self.color(status.state))
    }

    static func color(_ state: TargetStatus.State) -> Color {
        switch state {
        case .over: .orange
        case .ok: .green
        case .low: .accentColor
        }
    }
}
