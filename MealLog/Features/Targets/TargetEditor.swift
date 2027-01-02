import SwiftUI

/// 1日の目安（目標）の設定。web の「目標」と同じ項目。
struct TargetEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var draft: TargetRow?
    @State private var current: String?
    @State private var from = Date.now
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if draft != nil {
                    form(Binding(get: { draft ?? .standard }, set: { draft = $0 }))
                } else if let error {
                    ContentUnavailableView("目標を読めませんでした", systemImage: "exclamationmark.triangle", description: Text(error))
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("目標（1日の目安）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(busy || draft == nil || draft?.inputError(on: MealClock.pickedDay(from)) != nil)
                }
            }
        }
        .task { await load() }
    }

    private func form(_ row: Binding<TargetRow>) -> some View {
        let day = MealClock.pickedDay(from)
        let targets = Targets.daily(row.wrappedValue, on: day)
        let kcal = row.wrappedValue.energy(on: day)
        let calculated = row.wrappedValue.mode == "calc"
        return Form {
            if let current { Section { Text(current).font(.callout).foregroundStyle(.secondary) } }
            Section {
                Picker("決め方", selection: row.mode) {
                    Text("計算する").tag("calc")
                    Text("手入力").tag("manual")
                }
                .pickerStyle(.segmented)
                Picker("性別", selection: row.profile.sex) {
                    Text("男性").tag("male")
                    Text("女性").tag("female")
                }
                NumberField(title: "生年", value: row.profile.birthYear)
                NumberField(title: "身長 (cm)", value: row.profile.heightCm)
                NumberField(title: "体重 (kg)", value: row.profile.weightKg)
                if calculated {
                    Picker("身体活動レベル", selection: row.profile.activity) {
                        ForEach(Targets.activityLevels, id: \.key) { Text($0.label).tag($0.key) }
                    }
                    NumberField(title: "調整 (kcal/日。減量は−)", value: row.profile.kcalAdjust)
                } else {
                    NumberField(title: "エネルギー (kcal/日)", value: row.kcal)
                }
            }
            Section {
                LabeledContent("エネルギー", value: kcal.isFinite ? "\(Int(kcal.rounded()))kcal" : "—")
                    .font(.headline)
                NumberField(title: "たんぱく質 (%)", value: row.pfc.p)
                NumberField(title: "脂質 (%)", value: row.pfc.f)
                NumberField(title: "炭水化物 (%)", value: row.pfc.c)
                if kcal.isFinite {
                    Text("P \(grams(targets[.protein]))　F \(grams(targets[.fat]))　C \(grams(targets[.carbs]))")
                        .foregroundStyle(.secondary)
                }
                Button("比率を既定（P20・F25・C55）に戻す") { row.wrappedValue.pfc = .standard }
            } header: {
                Text("PFC の比率")
            }
            Section("手で直す目安（空なら既定）") {
                ForEach([Nutrient.fiber, .salt, .cholesterol], id: \.self) { key in
                    OverrideField(nutrient: key, fallback: defaultValue(key, row.wrappedValue, day), overrides: row.overrides)
                }
                LabeledContent("糖質（炭水化物 − 食物繊維）", value: grams(targets[.sugar]))
            }
            Section {
                DatePicker("この日から効く", selection: $from, in: ...Date.now, displayedComponents: .date)
                    .environment(\.calendar, MealClock.calendar)
                    .environment(\.timeZone, MealClock.timeZone)
            } footer: {
                Text("それより前の日は、そのころの設定で見ます。")
            }
            if let message = row.wrappedValue.inputError(on: day) ?? error {
                Section { Text(message).foregroundStyle(.red) }
            }
        }
        .disabled(busy)
    }

    private func grams(_ target: NutrientTarget?) -> String {
        guard let value = target?.value, value.isFinite else { return "—" }
        return "\(value.formatted())g"
    }

    private func defaultValue(_ key: Nutrient, _ row: TargetRow, _ day: String) -> Double {
        var plain = row
        plain.overrides = [:]
        return Targets.daily(plain, on: day)[key]?.value ?? 0
    }

    private func load() async {
        guard draft == nil, let client = model.client else { return }
        do {
            let row = try await client.targets(day: MealClock.day(of: .now))
            if let row {
                draft = row
                current = "いまの設定は \(row.effectiveFrom) からです。"
            } else {
                var first = TargetRow.standard
                first.mode = "calc"
                if let weight = model.model?.body.latest?.weightKg { first.profile.weightKg = weight }
                draft = first
                current = "まだ設定していません（仮の値を使っています）。"
            }
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() {
        guard let client = model.client, var row = draft, !busy else { return }
        row.effectiveFrom = MealClock.pickedDay(from)
        row.kcal = row.energy(on: row.effectiveFrom)
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await client.saveTarget(row)
                dismiss()
                await model.reloadAll()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct OverrideField: View {
    let nutrient: Nutrient
    let fallback: Double
    @Binding var overrides: [String: Double]
    @State private var text = ""

    var body: some View {
        LabeledContent("\(nutrient.label) (\(nutrient.unit))") {
            TextField("既定 \(fallback.formatted())", text: $text)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
        }
        .onAppear { text = overrides[nutrient.rawValue].map { $0.formatted(.number.grouping(.never)) } ?? "" }
        .onChange(of: text) { _, new in
            if let value = Double(new), value > 0 { overrides[nutrient.rawValue] = value } else { overrides[nutrient.rawValue] = nil }
        }
    }
}
