import SwiftUI
import WidgetKit

@main
struct MealLogWidgets: WidgetBundle {
    var body: some Widget {
        RemainingWidget()
        CaptureControl()
    }
}

/// コントロールセンター・ロック画面・アクションボタンから撮る
struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.hiraku.MealLog.capture") {
            ControlWidgetButton(action: CaptureMealIntent()) {
                Label("食事を撮る", systemImage: "camera")
            }
        }
        .displayName("食事を撮る")
    }
}

struct RemainingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "remaining", provider: Provider()) { entry in
            RemainingView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("今日の残り")
        .description("今日あと何 kcal か。数字はアプリを開いたときに更新します。")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct Entry: TimelineEntry {
    var date: Date
    /// その日の記録を取っていなければ nil
    var snapshot: WidgetSnapshot?
}

struct Provider: TimelineProvider {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        return calendar
    }

    private func day(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    private func entry(_ date: Date) -> Entry {
        let saved = WidgetSnapshot.load()
        return Entry(date: date, snapshot: saved?.day == day(date) ? saved : nil)
    }

    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, snapshot: WidgetSnapshot(day: "", eaten: 1200, goal: 2000, updatedAt: .now))
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(.now))
    }

    /// 日が変わったら、前の日の数字を出さない
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date.now
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        completion(Timeline(entries: [entry(now), entry(midnight)], policy: .after(midnight)))
    }
}

struct RemainingView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    private var over: Bool { (entry.snapshot?.remaining ?? 0) < 0 }
    private var word: String { over ? "超過" : "あと" }
    private var number: String { entry.snapshot.map { String(abs($0.remaining)) } ?? "—" }
    private var fraction: Double { entry.snapshot.map { min(1, $0.eaten / max(1, $0.goal)) } ?? 0 }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: fraction) {
                Text(word)
            } currentValueLabel: {
                Text(number).minimumScaleFactor(0.5)
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("今日の\(word)").font(.caption)
                Text("\(number) kcal").font(.title2.bold()).minimumScaleFactor(0.5)
                ProgressView(value: fraction)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                Text("今日の\(word)").font(.caption).foregroundStyle(.secondary)
                Text(number)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(over ? Color.orange : Color.primary)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text("kcal").font(.caption)
                ProgressView(value: fraction).tint(over ? .orange : .green)
                if let snapshot = entry.snapshot {
                    Text("\(snapshot.updatedAt.formatted(date: .omitted, time: .shortened)) 時点").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("開くと更新します").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
