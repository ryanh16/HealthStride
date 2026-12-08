import SwiftUI
import WidgetKit

struct Entry: TimelineEntry { let date: Date; let data: HealthSnapshot }
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), data: .preview) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview { completion(Entry(date: Date(), data: .preview)); return }
        load(completion)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Diagnostics.record("timeline", "System requested timeline generation")
        load { entry in
            let now = Date()
            // An explicit midnight entry clears yesterday's totals even before HealthKit writes new samples.
            let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
            var empty = HealthSnapshot.empty
            empty.date = midnight
            let entries = [entry, Entry(date: midnight, data: empty)]
            completion(Timeline(entries: entries, policy: .after(min(now.addingTimeInterval(PowerPolicy.interval == 3600 ? 3600 : 300), midnight))))
        }
    }
    private func load(_ completion: @escaping (Entry) -> Void) {
        Task {
            let now = Date()
            do {
                let value = try await SnapshotLoader.shared.load(reason: "Widget load")
                if let encoded = try? JSONEncoder().encode(value) { UserDefaults.standard.set(encoded, forKey: "lastSnapshot") }
                completion(Entry(date: now, data: value))
            } catch {
                // Only reuse same-day data, retaining its original timestamp on the x axis.
                let cached = UserDefaults.standard.data(forKey: "lastSnapshot").flatMap { try? JSONDecoder().decode(HealthSnapshot.self, from: $0) }
                let value = cached.flatMap { Calendar.current.isDate($0.date, inSameDayAs: now) ? $0 : nil } ?? .empty
                completion(Entry(date: now, data: value))
            }
        }
    }
}
@main
struct HealthStrideWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HealthStride", provider: Provider()) { entry in
            HealthPanel(data: entry.data)
                .containerBackground(.black, for: .widget)
                .widgetURL(URL(string: "healthstride://health"))
        }
        .configurationDisplayName("HealthStride")
        .description("Steps, HRV, resting energy and your walking distance comparison.")
        .supportedFamilies([.accessoryRectangular])
    }
}
