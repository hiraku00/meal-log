import SwiftUI

/// 23項目の一覧（DESIGN §8.3・§8.5）。食事の品目の合計か、その日の合計を出す。
struct NutrientTableSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let totals: [String: Double]
    /// ビタミンなどの値を持たない品目（前の成分表で記録したもの）があるとき
    var incomplete = false

    var body: some View {
        NavigationStack {
            List {
                if incomplete {
                    Section {
                        Label("ビタミン・ミネラルの値が無い品目があります（その分は数えていません）", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(NutrientInfo.Group.allCases, id: \.self) { group in
                    Section(group.label) {
                        ForEach(NutrientInfo.all.filter { $0.group == group }) { info in
                            LabeledContent(info.label) {
                                Text("\(info.format(totals[info.key] ?? 0)) \(info.unit)").monospacedDigit()
                            }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
