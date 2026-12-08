import SwiftUI
import HealthKit
import WidgetKit
import WatchKit

@MainActor
final class HealthModel: ObservableObject {
    static let shared = HealthModel()
    @Published var data = HealthSnapshot.empty
    @Published var status = "Allow access to Apple Health to begin."
    @Published var busy = false
    private var queries: [HKObserverQuery] = []
    private var refreshTask: Task<Void, Never>?
    private var refreshRequested = false
    private var forceReloadRequested = false
    func connect() async {
        busy = true
        defer { busy = false }
        do {
            try await HealthReader.shared.authorize()
            observe()
            await refresh(forceReload: true)
        } catch { status = error.localizedDescription }
    }
    func refresh(forceReload: Bool = false, reason: String = "App refresh") async {
        refreshRequested = true
        forceReloadRequested = forceReloadRequested || forceReload
        if let task = refreshTask {
            await task.value
            return
        }
        let task = Task { @MainActor in
            while self.refreshRequested {
                self.refreshRequested = false
                let force = self.forceReloadRequested
                self.forceReloadRequested = false
                await self.readAndPublish(forceReload: force, reason: reason)
            }
            self.refreshTask = nil
        }
        refreshTask = task
        await task.value
    }
    private func readAndPublish(forceReload: Bool, reason: String) async {
        do {
            let next = try await SnapshotLoader.shared.load(reason: reason)
            let changed = data.steps != next.steps || data.hrv != next.hrv || data.hrvDate != next.hrvDate || data.energy != next.energy || data.average != next.average || data.today.map(\.km) != next.today.map(\.km) || !Calendar.current.isDate(data.date, inSameDayAs: next.date)
            data = next
            status = data.steps == nil && data.energy == nil && data.hrv == nil ? "No readable data. Check Health permissions and unlock your watch." : "Updated " + data.date.formatted(date: .omitted, time: .shortened)
            if changed || forceReload {
                Diagnostics.record("reload", reason)
                WidgetCenter.shared.reloadTimelines(ofKind: "HealthStride")
            }
        } catch { status = "Unable to refresh: " + error.localizedDescription }
    }
    func observe() {
        if queries.isEmpty {
          for type in HealthReader.shared.types {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
                Task { @MainActor in
                    if error == nil { await self?.refresh(reason: "HealthKit observer") }
                    completion()
                }
            }
            queries.append(query)
            HealthReader.shared.store.execute(query)
          }
        }
        // Retry registration after the user grants access, even if observers already exist.
        for type in HealthReader.shared.types {
            HealthReader.shared.store.enableBackgroundDelivery(for: type, frequency: .immediate) { [weak self] success, error in
                if !success, let error {
                    Task { @MainActor in self?.status = "Background updates: " + error.localizedDescription }
                }
            }
        }
    }
}

final class AppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        Task { @MainActor in HealthModel.shared.observe() }
    }
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            Task { @MainActor in
                if task is WKApplicationRefreshBackgroundTask { await HealthModel.shared.refresh(reason: "Background task") }
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}

@main
struct HealthStrideApp: App {
    @WKApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = HealthModel.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            NavigationStack { ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HealthPanel(data: model.data).frame(height: 90)
                    Button(model.busy ? "Connecting…" : "Connect Apple Health") { Task { await model.connect() } }.disabled(model.busy)
                    Button("Refresh") { Task { await model.refresh(forceReload: true, reason: "Manual refresh") } }
                    NavigationLink("Scheduled Saving") { FeatureSettingsView(feature: .schedule) }
                    NavigationLink("Focus Saving") { FeatureSettingsView(feature: .focus) }
                    NavigationLink("Diagnostics") { FeatureSettingsView(feature: .diagnostics) }
                    Text(model.status).font(.footnote).foregroundStyle(.secondary)
                    Text("Average: \(model.data.historyDays) available days from the previous 7 calendar days. Days without readable samples and daylight-saving transition days are excluded. This is an estimate, not Apple's Daily Highlight average.").font(.footnote).foregroundStyle(.secondary)
                    if let date = model.data.hrvDate {
                        Text("Latest HRV: " + date.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("Add HealthStride to the center rectangular slot of your watch face. Updates follow HealthKit delivery and watchOS scheduling.").font(.footnote).foregroundStyle(.secondary)
                }.padding(.horizontal, 4)
            }.navigationTitle("HealthStride") }
             .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                 Diagnostics.record("power", PowerPolicy.description)
                 WidgetCenter.shared.reloadTimelines(ofKind: "HealthStride")
             }
             .task(id: phase) {
                 model.observe()
                 guard phase == .active else { return }
                 await model.refresh(reason: "Foreground")
             }
        }
    }
}
