import SwiftUI

/// 量を直す（DESIGN §8.5）
struct GramSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var item: EditItem

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                HStack {
                    TextField("g", value: Binding(get: { item.grams }, set: { item.setGrams($0) }), format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .frame(maxWidth: 200)
                    Text("g").font(.title)
                }
                Text("\(Int(item.value("kcal").rounded()))kcal　P\(Int(item.value("protein").rounded()))　F\(Int(item.value("fat").rounded()))　C\(Int(item.value("carbs").rounded()))")
                HStack {
                    ForEach([-50.0, -10, -5, 5, 10, 50], id: \.self) { delta in
                        Button(delta > 0 ? "+\(Int(delta))" : "\(Int(delta))") { item.setGrams(item.grams + delta) }
                    }
                }
                HStack {
                    ForEach([0.5, 0.75, 1.5, 2], id: \.self) { factor in
                        Button("×\(factor.formatted())") { item.setGrams(item.grams * factor) }
                    }
                }
                Spacer()
            }
            .buttonStyle(.bordered)
            .padding()
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } } }
        }
        .sensoryFeedback(.selection, trigger: item.grams)
        .presentationDetents([.medium])
    }
}

/// 食べたものを足す（履歴と成分表）
struct AddFoodSheet: View {
    @Environment(\.dismiss) private var dismiss
    let mealType: MealType
    let add: ([EditItem]) -> Void
    @State private var items: [PickedItem] = []

    var body: some View {
        NavigationStack {
            Form {
                HistorySections(mealType: mealType, items: $items)
                PickedSection(items: $items)
            }
            .navigationTitle("食べたものを足す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("足す") {
                        add(items.map { EditItem(adding: $0) })
                        dismiss()
                    }
                    .disabled(items.isEmpty)
                }
            }
        }
    }
}
