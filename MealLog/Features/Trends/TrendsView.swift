import Charts
import SwiftUI

/// 推移（DESIGN §8.7）。週・月・3か月を、前後の期間へ移れる。
struct TrendsView: View {
    @Environment(AppModel.self) private var model
    /// 日を開くとき（今日タブへ）
    let open: (String) -> Void

    @State private var span = 7
    /// 何期間前か
    @State private var back = 0
    @State private var stats: StatsDTO?
    @State private var selected: Date?
    @State private var error: String?
    @State private var loading = false

    private var to: String { MealClock.shift(MealClock.day(of: .now), by: -span * back) }
    private var from: String { MealClock.shift(to, by: -(span - 1)) }

    private func date(_ day: String) -> Date { MealClock.date(of: day) ?? .now }
    private var domain: ClosedRange<Date> { date(from).addingTimeInterval(-43200)...date(to).addingTimeInterval(43200) }
    private var selectedDay: String? { selected.map(MealClock.pickedDay) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("期間", selection: $span) {
                        Text("週").tag(7)
                        Text("月").tag(30)
                        Text("3か月").tag(90)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Button("前の期間", systemImage: "chevron.left") { back += 1 }
                        Spacer()
                        Text("\(MealClock.title(of: from)) 〜 \(MealClock.title(of: to))")
                        Spacer()
                        Button("次の期間", systemImage: "chevron.right") { back -= 1 }.disabled(back == 0)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    // グラフをなぞる操作と分けるため、横の払いは期間の行で受ける
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 40).onEnded { value in
                        if value.translation.width > 0 { back += 1 } else if back > 0 { back -= 1 }
                    })
                }
                if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) } }
                if let stats {
                    if let day = selectedDay { selection(day, stats) }
                    // 取り直しのあいだは前のグラフを薄く出しておく（ちらつかせない）
                    charts(stats).opacity(loading ? 0.4 : 1)
                } else if error == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("推移")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: span) { back = 0 }
            .task(id: "\(from)|\(to)|\(model.dataVersion)") { await load() }
            .refreshable { await load(force: true) }
        }
    }

    private func selection(_ day: String, _ stats: StatsDTO) -> some View {
        let stat = stats.days.first { $0.day == day }
        let weight = stats.body.first { $0.day == day }
        return Section(MealClock.title(of: day)) {
            if let stat, stat.mealCount > 0 {
                Text("\(Int((stat.totals["kcal"] ?? 0).rounded()))kcal　P\(value(stat, "protein"))　F\(value(stat, "fat"))　C\(value(stat, "carbs"))")
                Text("塩分 \(value(stat, "salt"))g　食物繊維 \(value(stat, "fiber"))g　\(stat.mealCount)食").font(.footnote)
            } else {
                Text("食事の記録はありません").foregroundStyle(.secondary)
            }
            if let weight { Text("体重 \(weight.weightKg.formatted(.number.precision(.fractionLength(1))))kg") }
            Button("この日を開く", systemImage: "arrow.right.circle") { open(day) }
        }
    }

    private func value(_ stat: StatsDTO.Day, _ key: String) -> String {
        (stat.totals[key] ?? 0).formatted(.number.precision(.fractionLength(0...1)))
    }

    @ViewBuilder
    private func charts(_ stats: StatsDTO) -> some View {
        let recorded = stats.days.filter { $0.mealCount > 0 }
        let days = (0..<span).map { MealClock.shift(from, by: $0) }
        let goals = days.map { day in (day: day, targets: Targets.daily(TargetRow.effective(stats.targets, on: day), on: day)) }
        Section {
            Chart {
                ForEach(recorded) { stat in
                    let kcal = stat.totals["kcal"] ?? 0
                    let goal = goals.first { $0.day == stat.day }?.targets[.kcal]?.value ?? 0
                    // 目標を1割超えた日は色を変える（今日の画面の「超過」と同じ境目）
                    BarMark(x: .value("日", date(stat.day), unit: .day), y: .value("kcal", kcal))
                        .foregroundStyle(goal > 0 && kcal > goal * 1.1 ? Color.orange : Color.accentColor)
                }
                ForEach(goals, id: \.day) { goal in
                    LineMark(x: .value("日", date(goal.day), unit: .day), y: .value("目標", goal.targets[.kcal]?.value ?? 0))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .interpolationMethod(.stepCenter)
                }
                rule
            }
            .modifier(DayAxis(domain: domain, selected: $selected))
            if !recorded.isEmpty {
                let average = recorded.reduce(0) { $0 + ($1.totals["kcal"] ?? 0) } / Double(recorded.count)
                Text("記録した\(recorded.count)日の平均 \(Int(average.rounded()))kcal").font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("エネルギー（線は目標）")
        }
        Section("たんぱく質・脂質・炭水化物 (g)") {
            Chart {
                ForEach(recorded) { stat in
                    ForEach([Nutrient.protein, .fat, .carbs], id: \.self) { key in
                        BarMark(x: .value("日", date(stat.day), unit: .day), y: .value("g", stat.totals[key.rawValue] ?? 0))
                            .foregroundStyle(by: .value("栄養素", key.label))
                    }
                }
                rule
            }
            .modifier(DayAxis(domain: domain, selected: $selected))
        }
        ForEach([Nutrient.salt, .fiber], id: \.self) { key in
            Section("\(key.label) (g)（線は目安）") {
                Chart {
                    ForEach(recorded) { stat in
                        BarMark(x: .value("日", date(stat.day), unit: .day), y: .value("g", stat.totals[key.rawValue] ?? 0))
                    }
                    ForEach(goals, id: \.day) { goal in
                        LineMark(x: .value("日", date(goal.day), unit: .day), y: .value("目安", goal.targets[key]?.value ?? 0))
                            .foregroundStyle(.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .interpolationMethod(.stepCenter)
                    }
                    rule
                }
                .modifier(DayAxis(domain: domain, selected: $selected, height: 120))
            }
        }
        Section("体重 (kg)") {
            if stats.body.isEmpty {
                Text("この期間の記録はありません").foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(stats.body, id: \.day) { log in
                        LineMark(x: .value("日", date(log.day), unit: .day), y: .value("kg", log.weightKg))
                        PointMark(x: .value("日", date(log.day), unit: .day), y: .value("kg", log.weightKg))
                    }
                    rule
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .modifier(DayAxis(domain: domain, selected: $selected))
            }
        }
    }

    @ChartContentBuilder
    private var rule: some ChartContent {
        if let day = selectedDay {
            RuleMark(x: .value("日", date(day), unit: .day)).foregroundStyle(.gray.opacity(0.5))
        }
    }

    /// 同じ期間は10分覚えておく（DESIGN §7.3）
    private func load(force: Bool = false) async {
        guard let client = model.client else { return }
        let from = from, to = to
        selected = nil
        error = nil
        if !force, let cached = model.cachedStats(from: from, to: to) {
            stats = cached
            return
        }
        loading = true
        defer { loading = false }
        do {
            let found = try await client.stats(from: from, to: to)
            model.cache(found, from: from, to: to)
            guard from == self.from, to == self.to else { return }
            stats = found
        } catch {
            if !Task.isCancelled { stats = nil }
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

private struct DayAxis: ViewModifier {
    let domain: ClosedRange<Date>
    @Binding var selected: Date?
    var height: CGFloat = 180

    func body(content: Content) -> some View {
        content
            .chartXScale(domain: domain)
            .chartXSelection(value: Binding(get: { selected }, set: { if let value = $0 { selected = value } }))
            .frame(height: height)
            .environment(\.calendar, MealClock.calendar)
            .environment(\.timeZone, MealClock.timeZone)
            .environment(\.locale, Locale(identifier: "ja_JP"))
    }
}
