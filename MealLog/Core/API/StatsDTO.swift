import Foundation

/// GET /api/meals/stats（食事のある日だけが返る）
struct StatsDTO: Decodable, Sendable {
    struct Day: Decodable, Identifiable, Sendable {
        var day: String
        var totals: [String: Double]
        var mealCount: Int
        var pending: Int
        var id: String { day }
    }

    var days: [Day]
    var body: [BodyLogDTO]
    var targets: [TargetRow]
}

struct TargetsDTO: Decodable, Sendable {
    var row: TargetRow?
}
