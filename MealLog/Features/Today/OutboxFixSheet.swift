import SwiftUI

/// サーバーが断った記録を直して送る
struct OutboxFixSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: OutboxMeal
    @State private var fix: OutboxFix

    init(item: OutboxMeal) {
        self.item = item
        _fix = State(initialValue: OutboxFix(item))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(item.lastError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                } header: {
                    Text("送れなかった理由")
                } footer: {
                    if item.photoCount > 0 { Text("写真\(item.photoCount)枚はそのまま送ります。") }
                }
                if fix.usesItems {
                    Section("品目 \(fix.rows.count)個（左に払うと消せます）") {
                        ForEach($fix.rows) { $row in
                            LabeledContent(row.name) {
                                HStack {
                                    TextField("g", value: $row.grams, format: .number)
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                    Text("g")
                                }
                            }
                        }
                        .onDelete { fix.rows.remove(atOffsets: $0) }
                    }
                }
                Section {
                    Picker("食事", selection: $fix.mealType) {
                        ForEach(MealType.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("食べた時刻", selection: $fix.eatenAt, in: ...Date.now.addingTimeInterval(3600))
                        .environment(\.timeZone, MealClock.timeZone(at: fix.eatenAt))
                    Picker("場所", selection: $fix.place.kind) {
                        ForEach(PlaceKind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if fix.place.kind == .out { PlaceFields(value: $fix.place) }
                    TextField("メモ（任意）", text: $fix.note, axis: .vertical)
                }
                if let problem = fix.problem { Section { Text(problem).foregroundStyle(.red) } }
            }
            .navigationTitle("直して送る")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("送る") {
                        model.outbox.resend(item, with: fix)
                        dismiss()
                    }
                    .disabled(fix.problem != nil)
                }
            }
        }
        .interactiveDismissDisabled()
    }
}
