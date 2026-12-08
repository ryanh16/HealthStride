// Appended to the production RefreshRules declaration by run-refresh-checks.py.
import Foundation
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8))!
let noon = midnight.addingTimeInterval(12 * 3600)
for low in [false, true] {
    for focus: Bool? in [nil, false, true] {
        let expected: TimeInterval = low || focus == true ? 3600 : 600
        assert(RefreshRules.interval(lowPower: low, focusReduced: focus) == expected)
    }
}
assert(RefreshRules.reusable(date: noon, now: noon.addingTimeInterval(599), interval: 600, calendar: calendar))
assert(!RefreshRules.reusable(date: noon, now: noon.addingTimeInterval(600), interval: 600, calendar: calendar))
assert(!RefreshRules.reusable(date: midnight.addingTimeInterval(-1), now: midnight, interval: 3600, calendar: calendar))
assert(!RefreshRules.reusable(date: noon, now: noon.addingTimeInterval(-1), interval: 600, calendar: calendar))
assert(RefreshRules.reusable(date: noon, now: noon.addingTimeInterval(1800), interval: 3600, calendar: calendar))
assert(!RefreshRules.reusable(date: noon, now: noon.addingTimeInterval(1800), interval: 600, calendar: calendar))
print("PASS: low-power / Focus OR logic, unknown Focus, interval boundaries, midnight invalidation, clock rollback, recovery from saving")

assert(RefreshRules.inSchedule(minute: 1350, start: 1350, end: 390))
assert(RefreshRules.inSchedule(minute: 0, start: 1350, end: 390))
assert(!RefreshRules.inSchedule(minute: 390, start: 1350, end: 390))
assert(!RefreshRules.inSchedule(minute: 1349, start: 1350, end: 390))
assert(RefreshRules.inSchedule(minute: 600, start: 540, end: 1020))
assert(!RefreshRules.inSchedule(minute: 600, start: 600, end: 600))
print("PASS: overnight / daytime schedules, inclusive start, exclusive end, equal endpoints")
