import Foundation

/// GET /api/meals の応答を日ごとにそのまま置く。正本ではないので、読めなければ捨てて取り直す。
struct DayCache {
    private let directory = URL.cachesDirectory.appending(path: "Days")

    private func url(_ day: String) -> URL { directory.appending(path: "\(day).json") }

    func load(day: String) -> (model: MealsModelDTO, fetchedAt: Date)? {
        guard let data = try? Data(contentsOf: url(day)),
              let model = try? JSONDecoder().decode(MealsModelDTO.self, from: data),
              let date = try? url(day).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        return (model, date)
    }

    func save(_ data: Data, day: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url(day), options: .atomic)
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}
