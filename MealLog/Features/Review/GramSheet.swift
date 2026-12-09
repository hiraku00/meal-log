import SwiftUI

/// 量を直す（DESIGN §8.5）
struct GramSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var item: EditItem
    /// マイメニューで決めた単位（茶碗1杯など）。あればチップで量を入れられる
    var units: [FoodUnit] = []
    @FocusState private var typing: Bool
    /// 数字を横になぞって増減する（4pt で 1g）
    @State private var dragStart: Double?

    private let steps: [Double] = [-50, -10, -5, 5, 10, 50]
    private let factors: [Double] = [0.5, 0.75, 1.5, 2]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack(alignment: .firstTextBaseline) {
                        TextField("g", value: Binding(get: { item.grams }, set: { item.setGrams($0) }), format: .number)
                            .keyboardType(.decimalPad)
                            .focused($typing)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .frame(maxWidth: 220)
                        Text("g").font(.title)
                    }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 8).onChanged { value in
                        let start = dragStart ?? item.grams
                        dragStart = start
                        item.setGrams(start + (value.translation.width / 4).rounded())
                    }.onEnded { _ in dragStart = nil })
                    .accessibilityAdjustableAction { direction in
                        item.setGrams(item.grams + (direction == .increment ? 10 : -10))
                    }
                    Text("左右になぞると 1g ずつ").font(.caption2).foregroundStyle(.secondary)
                    Text("\(Int(item.value("kcal").rounded()))kcal　P\(Int(item.value("protein").rounded()))　F\(Int(item.value("fat").rounded()))　C\(Int(item.value("carbs").rounded()))")
                        .monospacedDigit()
                    if !units.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                            ForEach(units, id: \.self) { unit in
                                ForEach([1.0, 2.0], id: \.self) { count in
                                    Button("\(count.formatted())\(unit.name) \((unit.grams * count).formatted())g") {
                                        item.setGrams(unit.grams * count)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .tint(.accentColor)
                                }
                            }
                        }
                    }
                    // 文字を大きくしても、はみ出さずに折り返す
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                        ForEach(steps, id: \.self) { delta in
                            Button(delta > 0 ? "+\(Int(delta))" : "\(Int(delta))") { item.setGrams(item.grams + delta) }
                                .frame(maxWidth: .infinity)
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                        ForEach(factors, id: \.self) { factor in
                            Button("×\(factor.formatted())") { item.setGrams(item.grams * factor) }
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .padding()
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("閉じる") { typing = false }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: item.grams)
        .presentationDetents([.medium, .large])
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
            ScrollViewReader { proxy in
                Form {
                    HistorySections(mealType: mealType, items: $items)
                    PickedSection(items: $items)
                }
                .safeAreaInset(edge: .bottom) {
                    PickedBar(items: items) { withAnimation { proxy.scrollTo(PickedSection.anchor, anchor: .top) } }
                        .padding()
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
}
