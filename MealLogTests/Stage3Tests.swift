import Foundation
import Testing
@testable import MealLog

/// 期待値は dashboard の app/lib/meal-targets.ts を同じ入力で動かした結果
struct Stage3Tests {
    private let row = TargetRow(effectiveFrom: "2026-01-01", mode: "calc",
                                profile: TargetProfile(sex: "female", birthYear: 1970, heightCm: 160, weightKg: 55.5, activity: "low", kcalAdjust: -200),
                                kcal: 0, pfc: PFCRatio(p: 18, f: 27, c: 55), overrides: ["fiber": 25])

    private func values(_ targets: [Nutrient: NutrientTarget]) -> [Double] {
        Nutrient.allCases.map { targets[$0]!.value }
    }

    @Test func targetsMatchTheDashboard() {
        #expect(values(Targets.daily(row, on: "2026-03-01")) == [1523, 68.5, 45.7, 209.4, 184.4, 25, 6.5, 200])
        #expect(values(Targets.daily(nil, on: "2026-03-01")) == [2200, 110, 61.1, 302.5, 280.5, 22, 7.5, 200])
        #expect(values(Targets.share(Targets.daily(nil, on: "2026-03-01"), of: .lunch)) == [770, 38.5, 21.39, 105.88, 98.18, 7.7, 2.63, 70])
    }

    @Test func statusWordsMatchTheDashboard() {
        let cases: [(Double, Double, NutrientTarget.Direction, String)] = [
            (100, 200, .range, "あと 100"), (200, 200, .range, "適量"), (250.25, 200, .range, "+50.3"),
            (5, 20, .min, "あと 15"), (23.4, 20, .min, "達成 +3.4"), (7.5, 7.5, .max, "残り 0"), (9, 7.5, .max, "+1.5"),
        ]
        for (value, goal, direction, label) in cases {
            #expect(Targets.status(value, NutrientTarget(value: goal, direction: direction)).label == label)
        }
    }

    @Test func picksTheTargetThatAppliesOnTheDay() {
        var later = row
        later.effectiveFrom = "2026-02-01"
        #expect(TargetRow.effective([later, row], on: "2026-01-15")?.effectiveFrom == "2026-01-01")
        #expect(TargetRow.effective([later, row], on: "2026-03-01")?.effectiveFrom == "2026-02-01")
        #expect(TargetRow.effective([later, row], on: "2025-12-01")?.effectiveFrom == "2026-01-01")
        #expect(TargetRow.effective([], on: "2026-01-01") == nil)
        #expect(row.inputError(on: "2026-03-01") == nil)
        later.pfc.p = 30
        #expect(later.inputError(on: "2026-03-01") != nil)
        later = row
        later.profile.heightCm = .nan
        #expect(later.inputError(on: "2026-03-01") != nil)
    }

    @Test func decodesStats() throws {
        let json = #"{"days":[{"day":"2026-01-01","totals":{"kcal":500},"mealTypeKcal":{"lunch":500},"mealCount":1,"outCount":0,"pending":0}],"body":[{"day":"2026-01-01","weightKg":60,"bodyFatPct":null}],"targets":[{"effectiveFrom":"2026-01-01","mode":"manual","profile":{"sex":"male","birthYear":1990,"heightCm":170,"weightKg":65,"activity":"normal","kcalAdjust":0},"kcal":2000,"pfc":{"p":20,"f":25,"c":55},"overrides":{}}]}"#
        let stats = try JSONDecoder().decode(StatsDTO.self, from: Data(json.utf8))
        #expect(stats.days.first?.totals["kcal"] == 500)
        #expect(stats.targets.first?.kcal == 2000)
    }

    @MainActor @Test func deletionCanBeUndoneAndIsSentAfterTheDelay() async throws {
        var sent: [String] = []
        let deletion = UndoableDelete(delay: .milliseconds(100))
        deletion.perform = { sent.append($0); return $0 != "fails" }

        deletion.request("a")
        deletion.undo()
        try await Task.sleep(for: .milliseconds(300))
        #expect(sent.isEmpty)
        #expect(deletion.hidden.isEmpty)

        deletion.request("b")
        deletion.request("fails")  // 次を消すと、前のはすぐ送る
        try await Task.sleep(for: .milliseconds(400))
        #expect(sent == ["b", "fails"])
        #expect(deletion.hidden == ["b"])
        #expect(deletion.pending == nil)
    }

    @Test func theWidgetSnapshotGoesThroughTheSharedKeychain() {
        let before = WidgetSnapshot.load()
        defer { WidgetSnapshot.save(before) }
        let snapshot = WidgetSnapshot(day: "2026-01-01", eaten: 2500.4, goal: 2000, updatedAt: Date(timeIntervalSince1970: 0))
        WidgetSnapshot.save(snapshot)
        #expect(WidgetSnapshot.load() == snapshot)
        #expect(snapshot.remaining == -500)
        WidgetSnapshot.save(nil)
        #expect(WidgetSnapshot.load() == nil)
    }

    @Test func photoChangesAreKeptUntilSaved() {
        var edits = PhotoEdits()
        edits.replace("a", with: Data([1]))
        edits.added.append(Data([2]))
        #expect(edits.count(of: ["a", "b"]) == 3)
        edits.keepOnly("b", of: ["a", "b"])
        #expect(edits.removed == ["a"])
        #expect(edits.replaced.isEmpty && edits.added.isEmpty)
        edits.replace("a", with: Data([3]))
        #expect(edits.removed.isEmpty)
    }
}
