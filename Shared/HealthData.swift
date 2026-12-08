import Foundation
import HealthKit

struct DistancePoint: Codable, Equatable { let hour: Double; let km: Double }
struct HealthSnapshot: Codable {
    var date: Date
    var steps: Double?
    var hrv: Double?
    var hrvDate: Date?
    var energy: Double?
    var today: [DistancePoint]
    var average: [DistancePoint]
    var historyDays: Int
    static var empty: Self { .init(date: Date(), today: [], average: [], historyDays: 0) }
    static var preview: Self {
        .init(date: Calendar.current.date(bySettingHour: 21, minute: 10, second: 0, of: Date())!, steps: 812, hrv: 42, hrvDate: Date(), energy: 1486,
              today: (0...21).map { .init(hour: Double($0), km: max(0, Double($0 - 6)) * 0.038) },
              average: (0...24).map { .init(hour: Double($0), km: max(0, Double($0 - 6)) * 4.1 / 15) }, historyDays: 7)
    }
    var elapsedHour: Double {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 + Double(c.second ?? 0) / 3600
    }
}

final class HealthReader {
    static let shared = HealthReader()
    let store = HKHealthStore()
    let types: [HKQuantityType] = [.stepCount, .heartRateVariabilitySDNN, .basalEnergyBurned, .distanceWalkingRunning].map { HKQuantityType.quantityType(forIdentifier: $0)! }

    func authorize() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw NSError(domain: "HealthStride", code: 1, userInfo: [NSLocalizedDescriptionKey: "Health data is not available on this device."]) }
        try await store.requestAuthorization(toShare: [], read: Set(types))
    }
    func sum(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date) async throws -> Double? {
        Diagnostics.record("hk-query", identifier.rawValue)
        let type = HKQuantityType.quantityType(forIdentifier: identifier)!
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: end), options: .cumulativeSum) { _, result, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: result?.sumQuantity()?.doubleValue(for: unit)) }
            }
            store.execute(query)
        }
    }
    func latestHRV() async throws -> (Double?, Date?) {
        Diagnostics.record("hk-query", "Latest HRV")
        return try await withCheckedThrowingContinuation { continuation in
            let q = HKSampleQuery(sampleType: types[1], predicate: nil, limit: 1, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, error in
                if let error { continuation.resume(throwing: error); return }
                let sample = samples?.first as? HKQuantitySample
                continuation.resume(returning: (sample?.quantity.doubleValue(for: .secondUnit(with: .milli)), sample?.endDate))
            }
            store.execute(q)
        }
    }
    func distanceHours(start: Date, end: Date) async throws -> HKStatisticsCollection? {
        Diagnostics.record("hk-query", "Distance hourly statistics")
        return try await withCheckedThrowingContinuation { continuation in
            let q = HKStatisticsCollectionQuery(quantityType: types[3], quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: end), options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(hour: 1))
            q.initialResultsHandler = { [store] query, result, error in
                store.stop(query)
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: result) }
            }
            store.execute(q)
        }
    }
    func snapshot(now: Date = Date()) async throws -> HealthSnapshot {
        let cal = Calendar.current
        let midnight = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -7, to: midnight)!
        async let steps = sum(.stepCount, unit: .count(), start: midnight, end: now)
        async let energy = sum(.basalEnergyBurned, unit: .kilocalorie(), start: midnight, end: now)
        async let hrv = latestHRV()
        let averageCache = LocalStore.read("average.json", as: HealthSnapshot.self)
        let cachedAverage = averageCache.flatMap { cal.isDate($0.date, inSameDayAs: now) ? $0 : nil }
        // Only today's data is fetched after the first successful daily calculation.
        let queryStart = cachedAverage == nil ? start : midnight
        let previousCurve = LocalStore.read("curve.json", as: HealthSnapshot.self)
        let cachedCurve = previousCurve.flatMap {
            RefreshRules.reusable(date: $0.date, now: now, interval: PowerPolicy.interval) && cachedAverage != nil ? $0 : nil
        }
        let collection = cachedCurve == nil ? try await distanceHours(start: queryStart, end: now) : nil
        var days: [Date: [Double]] = [:]
        collection?.enumerateStatistics(from: queryStart, to: now) { stat, _ in
            guard stat.startDate < now, let amount = stat.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo)) else { return }
            let day = cal.startOfDay(for: stat.startDate)
            let hour = cal.component(.hour, from: stat.startDate)
            var bins = days[day] ?? Array(repeating: 0.0, count: 24)
            bins[hour] += amount
            days[day] = bins
        }
        // Exclude days with no accessible samples: missing authorization/history is not zero activity.
        // Skip 23/25-hour DST days to keep wall-clock comparison unambiguous.
        let historical = days.filter { day, _ in
            day < midnight && abs(cal.date(byAdding: .day, value: 1, to: day)!.timeIntervalSince(day) - 86400) < 1
        }.map(\.value)
        let h = try await hrv
        var value = HealthSnapshot(date: now, steps: try await steps, hrv: h.0, hrvDate: h.1, energy: try await energy, today: [], average: [], historyDays: historical.count)
        let current = value.elapsedHour
        func curve(_ bins: [Double], live: Bool) -> [DistancePoint] {
            let end = live ? current : 24.0
            var result = [DistancePoint(hour: 0, km: 0)]
            var total = 0.0
            for hour in 0..<24 {
                guard Double(hour) < end else { break }
                let fraction = min(1, end - Double(hour))
                total += bins[hour] * (live ? 1 : fraction)
                result.append(.init(hour: min(Double(hour + 1), end), km: total))
            }
            return result
        }
        if let today = days[midnight] { value.today = curve(today, live: true) }
        if !historical.isEmpty {
            let bins = (0..<24).map { hour in historical.reduce(0.0) { $0 + $1[hour] } / Double(historical.count) }
            value.average = curve(bins, live: false)
        }
        if let cachedAverage {
            value.average = cachedAverage.average
            value.historyDays = cachedAverage.historyDays
        } else {
            LocalStore.write(value, "average.json")
            Diagnostics.record("average", "Calculated and frozen for local day; \(historical.count) available days")
        }
        if let cachedCurve { value.today = cachedCurve.today }
        else { LocalStore.write(value, "curve.json") }
        return value
    }
}
