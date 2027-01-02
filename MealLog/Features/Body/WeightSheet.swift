import SwiftUI

/// 体重（0.1kg 刻み、前回の値から）と体脂肪率（任意）。DESIGN §8.8
struct WeightSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// 0.1kg を 1 とする
    @State private var tenths = 600
    @State private var fat = ""
    @State private var started = false
    @State private var busy = false
    @State private var error: String?
    @State private var confirmingDelete = false

    /// 前回の値の前後 20kg だけ（2,800 行のホイールは重い）
    /// 回しているあいだに範囲が動かないように、開いたときの値で決める
    @State private var center = 600
    private var range: ClosedRange<Int> { max(200, center - 200)...min(3000, max(200, center - 200) + 400) }
    private var existing: BodyLogDTO? { model.model?.body.today }
    private var fatValue: Double? { Double(fat.trimmingCharacters(in: .whitespaces)) }
    private var badFat: Bool { !fat.isEmpty && !(fatValue.map { $0 >= 2 && $0 <= 70 } ?? false) }

    var body: some View {
        NavigationStack {
            Form {
                Picker("体重", selection: $tenths) {
                    ForEach(range, id: \.self) { Text("\((Double($0) / 10).formatted(.number.precision(.fractionLength(1)))) kg").tag($0) }
                }
                .pickerStyle(.wheel)
                LabeledContent("体脂肪率 (%)") {
                    TextField("任意", text: $fat)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                if badFat { Text("体脂肪率は2〜70%にしてください").foregroundStyle(.red) }
                if let error { Text(error).foregroundStyle(.red) }
                if existing != nil {
                    Button("この日の記録を消す", role: .destructive) { confirmingDelete = true }
                        .confirmationDialog("\(MealClock.title(of: model.day))の体重と体脂肪率を消します。元に戻せません。", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("消す", role: .destructive) {
                                let day = model.day
                                run { try await $0.deleteBody(day: day) }
                            }
                        }
                }
            }
            .disabled(busy)
            .navigationTitle("\(MealClock.title(of: model.day))の体重")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let day = model.day, weight = Double(tenths) / 10, percent = fatValue
                        run { try await $0.saveBody(day: day, weightKg: weight, bodyFatPct: percent) }
                    }
                    .disabled(busy || badFat || model.model == nil)
                }
            }
        }
        .onAppear { start() }
        // 取得の前に開いた（ショートカット）ときは、届いてから前回の値にする
        .onChange(of: model.model?.day) { start() }
    }

    private func start() {
        guard !started, let body = model.model?.body else { return }
        started = true
        if let last = body.today ?? body.latest {
            tenths = Int((last.weightKg * 10).rounded())
            center = tenths
        }
        if let value = body.today?.bodyFatPct { fat = value.formatted() }
    }

    private func run(_ work: @escaping @Sendable (APIClient) async throws -> Void) {
        guard let client = model.client, !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await work(client)
                dismiss()
                await model.reloadAll()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
