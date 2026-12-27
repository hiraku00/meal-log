import SwiftUI

/// 確定した食事を、別の日・食事に複製する（品目と場所を写す。写真とメモは写さない）
struct CopySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let meal: MealDTO
    @State private var eatenAt = Date.now
    @State private var mealType: MealType
    @State private var busy = false
    @State private var error: String?

    init(meal: MealDTO) {
        self.meal = meal
        _mealType = State(initialValue: meal.mealType)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("食事", selection: $mealType) {
                        ForEach(MealType.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("食べた時刻", selection: $eatenAt, in: ...Date.now.addingTimeInterval(3600))
                        .environment(\.timeZone, MealClock.timeZone(at: eatenAt))
                } footer: {
                    Text("品目と場所を写します。写真とメモは写りません。")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .disabled(busy)
            .navigationTitle("複製")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("複製する") { copy() }.disabled(busy) }
            }
        }
        .presentationDetents([.medium])
    }

    private func copy() {
        guard let client = model.client, !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await client.copyMeal(id: meal.id, eatenAt: eatenAt, mealType: mealType)
                dismiss()
                model.show(day: MealClock.day(of: eatenAt))
                await model.refresh()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
