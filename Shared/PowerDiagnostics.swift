import Foundation
import SwiftUI
import AppIntents
import WidgetKit
import Darwin

enum RefreshRules {
    static func inSchedule(minute: Int, start: Int, end: Int) -> Bool {
        guard start != end else { return false }
        return start < end ? minute >= start && minute < end : minute >= start || minute < end
    }
    static func interval(lowPower: Bool, focusReduced: Bool?) -> TimeInterval {
        lowPower || focusReduced == true ? 3600 : 600
    }
    static func reusable(date: Date, now: Date, interval: TimeInterval, calendar: Calendar = .current) -> Bool {
        calendar.isDate(date, inSameDayAs: now) && now >= date && now.timeIntervalSince(date) < interval
    }
}

struct FeatureSettings: Codable {
    var diagnostics = false
    var schedule = false
    var focus = true
    var start = 22 * 60 + 30
    var end = 6 * 60 + 30
    static var current: Self { LocalStore.read("settings.json", as: Self.self) ?? Self() }
    func scheduled(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard schedule, start != end else { return false }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return RefreshRules.inSchedule(minute: minute, start: start, end: end)
    }
}
final class SettingsModel: ObservableObject {
    @Published var value = FeatureSettings.current
    func binding<T>(_ key: WritableKeyPath<FeatureSettings, T>) -> Binding<T> {
        Binding(get: { self.value[keyPath: key] }, set: {
            self.value[keyPath: key] = $0
            LocalStore.write(self.value, "settings.json")
            WidgetCenter.shared.reloadTimelines(ofKind: "HealthStride")
        })
    }
}
struct TimeSelectionBox: View {
    let title: String
    @Binding var minutes: Int
    private var hour: Binding<Int> {
        Binding(get: { minutes / 60 }, set: { minutes = $0 * 60 + minutes % 60 })
    }
    private var quarter: Binding<Int> {
        Binding(get: { minutes % 60 }, set: { minutes = minutes / 60 * 60 + $0 })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            HStack(spacing: 4) {
                Picker("Hour", selection: hour) {
                    ForEach(0..<24, id: \.self) { Text(String(format: "%02d", $0)).font(.system(size: 26, weight: .semibold)).tag($0) }
                }.frame(maxWidth: .infinity)
                Text(":").font(.title2)
                Picker("Minute", selection: quarter) {
                    ForEach([0, 15, 30, 45], id: \.self) { Text(String(format: "%02d", $0)).font(.system(size: 26, weight: .semibold)).tag($0) }
                }.frame(maxWidth: .infinity)
            }.pickerStyle(.wheel).frame(height: 110)
        }.padding(8).background(.gray.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
    }
}
struct FeatureSettingsView: View {
    enum Feature { case schedule, diagnostics, focus }
    let feature: Feature
    @StateObject private var model = SettingsModel()
    private var title: String {
        switch feature { case .schedule: return "Scheduled Saving"; case .diagnostics: return "Diagnostics"; case .focus: return "Focus Saving" }
    }
    private var enabled: Binding<Bool> {
        switch feature { case .schedule: return model.binding(\.schedule); case .diagnostics: return model.binding(\.diagnostics); case .focus: return model.binding(\.focus) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Enabled", isOn: enabled)
                Group {
                    switch feature {
                    case .schedule:
                        TimeSelectionBox(title: "Start", minutes: model.binding(\.start))
                        TimeSelectionBox(title: "End", minutes: model.binding(\.end))
                        Text("Local time. Equal start and end means no scheduled saving. Other saving conditions remain independent.").font(.footnote)
                    case .diagnostics:
                        NavigationLink("View Records") { DiagnosticsView() }
                        Text("Records stay on your watch. Turning this off stops new diagnostic events; existing records are retained.").font(.footnote)
                    case .focus:
                        Button("Check Filter Status") { Task { await PowerPolicy.checkFocus() } }
                        Text("Requires a system-configured Focus filter. Watch-only availability is unverified. This switch does not enable a system Focus.").font(.footnote)
                    }
                }.disabled(!enabled.wrappedValue).opacity(enabled.wrappedValue ? 1 : 0.4)
            }.padding(.horizontal, 4)
        }.navigationTitle(title)
    }
}

// Both processes use the same on-device cache. No health values are logged.
enum LocalStore {
    static let group = "group.com.ryan.healthstride"
    static var sharedAvailable: Bool { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil }
    static var root: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("HealthStrideRuntime", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func read<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    static func write<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: root.appendingPathComponent(name), options: .atomic)
    }
}
struct DiagnosticEvent: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let source: String
    let kind: String
    let detail: String
}
enum Diagnostics {
    static var source: String { Bundle.main.bundleURL.pathExtension == "appex" ? "Widget" : "App" }
    static var directory: URL {
        let url = LocalStore.root.appendingPathComponent("events", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func record(_ kind: String, _ detail: String) {
        guard FeatureSettings.current.diagnostics else { return }
        // Prune once a day per process, rather than scanning logs on every event.
        let day = Calendar.current.startOfDay(for: Date())
        if UserDefaults.standard.object(forKey: "diagnosticPruneDay") as? Date != day {
            _ = events()
            UserDefaults.standard.set(day, forKey: "diagnosticPruneDay")
        }
        let event = DiagnosticEvent(source: source, kind: kind, detail: detail)
        if let data = try? JSONEncoder().encode(event) {
            try? data.write(to: directory.appendingPathComponent(event.id.uuidString + ".json"), options: .atomic)
        }
    }
    static func events() -> [DiagnosticEvent] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            guard let data = try? Data(contentsOf: url), let event = try? JSONDecoder().decode(DiagnosticEvent.self, from: data) else { return nil }
            if event.date < Date().addingTimeInterval(-7 * 86400) { try? FileManager.default.removeItem(at: url); return nil }
            return event
        }.sorted { $0.date > $1.date }
    }
}
struct FocusObservation: Codable {
    let date: Date
    let reduced: Bool?
    let origin: String
}
struct HealthStrideFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "Reduce HealthStride Refreshes"
    static var description = IntentDescription("Add this filter to Sleep Focus to reduce health queries. Requires a system configuration entry; availability on a watch-only installation must be verified.")
    @Parameter(title: "Reduce refreshes", default: false) var reduced: Bool
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "HealthStride", subtitle: "Reduce refreshes: \(reduced ? "On" : "Off")") }
    func perform() async throws -> some IntentResult {
        PowerPolicy.save(reduced, origin: "System filter callback")
        WidgetCenter.shared.reloadTimelines(ofKind: "HealthStride")
        return .result()
    }
}
enum PowerPolicy {
    static func save(_ reduced: Bool?, origin: String) {
        let previous = LocalStore.read("focus.json", as: FocusObservation.self)
        LocalStore.write(FocusObservation(date: Date(), reduced: reduced, origin: origin), "focus.json")
        if previous?.reduced != reduced || previous == nil || previous?.origin != origin {
            Diagnostics.record("focus", "\(origin): \(reduced.map { $0 ? "reduced" : "normal" } ?? "unavailable")")
        }
    }
    static func checkFocus() async {
        guard FeatureSettings.current.focus else { return }
        do { let filter = try await HealthStrideFocusFilter.current; save(filter.reduced, origin: "Current filter query") }
        catch { save(nil, origin: "Filter unavailable / not configured") }
    }
    static var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
    static var interval: TimeInterval {
        let settings = FeatureSettings.current
        return RefreshRules.interval(lowPower: lowPower || settings.scheduled(), focusReduced: settings.focus ? LocalStore.read("focus.json", as: FocusObservation.self)?.reduced : false)
    }
    static var description: String {
        "\(Int(interval / 60)) min requested; Low Power: \(lowPower ? "On" : "Off"); Focus filter: " + (LocalStore.read("focus.json", as: FocusObservation.self)?.reduced.map { $0 ? "Reduced" : "Default (not proof of Sleep off)" } ?? "Unavailable")
    }
}
actor SnapshotLoader {
    static let shared = SnapshotLoader()
    private var pending: Task<HealthSnapshot, Error>?
    func load(reason: String) async throws -> HealthSnapshot {
        if let pending { return try await pending.value }
        let task = Task { try await self.performLoad(reason: reason) }
        pending = task
        defer { pending = nil }
        return try await task.value
    }
    private func performLoad(reason: String) async throws -> HealthSnapshot {
        await PowerPolicy.checkFocus()
        // Lock spans the query to avoid App + Widget computing the same day twice.
        let fd = open(LocalStore.root.appendingPathComponent("query.lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { flock(fd, LOCK_UN); close(fd) }
        var acquired = false
        for _ in 0..<50 {
            if flock(fd, LOCK_EX | LOCK_NB) == 0 { acquired = true; break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard acquired else { throw CocoaError(.fileLocking) }
        let now = Date()
        if let cache = LocalStore.read("snapshot.json", as: HealthSnapshot.self),
           RefreshRules.reusable(date: cache.date, now: now, interval: PowerPolicy.interval == 3600 ? 3600 : 5) {
            Diagnostics.record("cache", "\(reason); \(PowerPolicy.description)")
            return cache
        }
        Diagnostics.record("query", "\(reason); \(PowerPolicy.description)")
        do {
            let snapshot = try await HealthReader.shared.snapshot(now: now)
            LocalStore.write(snapshot, "snapshot.json")
            Diagnostics.record("success", "\(reason); \(Int(Date().timeIntervalSince(now) * 1000)) ms")
            return snapshot
        } catch {
            Diagnostics.record("error", "Health query failed: \((error as NSError).domain)/\((error as NSError).code)")
            throw error
        }
    }
}
final class DiagnosticsModel: ObservableObject {
    @Published var events: [DiagnosticEvent] = []
}
struct DiagnosticsView: View {
    @StateObject private var model = DiagnosticsModel()
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recent events · last 7 days").font(.headline)
                Text("Showing up to 80 latest events. Records load when this page opens.")
                    .font(.footnote).foregroundStyle(.secondary)
                if model.events.isEmpty {
                    Text("No diagnostic records yet.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(model.events.prefix(80)) { event in
                    Text("\(event.date.formatted(date: .abbreviated, time: .standard)) · \(event.source) · \(event.kind)\n\(event.detail)").font(.caption2)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
        }.navigationTitle("View Records")
         .onAppear { model.events = Diagnostics.events() }
    }
}
