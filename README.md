# HealthStride

Watch-only SwiftUI app and WidgetKit accessoryRectangular complication, watchOS 10+.
Open `HealthStride.xcodeproj` and choose the HealthStride scheme.

## Install

1. Xcode Settings → Accounts: sign in with your Apple Account.
2. Select the project, then each target (HealthStride and HealthStrideWidget). Under Signing & Capabilities, enable automatic signing and choose the same Team. Change the bundle IDs to unique values if Xcode reports a conflict; keep the widget ID prefixed by the app ID.
3. Pair your real Apple Watch with Xcode using Window → Devices and Simulators. Keep the paired iPhone connected/unlocked if requested. Enable Developer Mode on the watch if Xcode asks. A downloaded watchOS simulator runtime is not a physical watch connection.
4. Select the real watch as the run destination and press Run.
5. On the watch, open HealthStride → Connect Apple Health and authorize the four read types.
6. Edit your watch face, select the central rectangular complication slot, and choose HealthStride. Choose a multicolor face style where available; watchOS may tint complications or change them in night/Always On modes.

No iPhone companion, cloud server, external dependencies or health-data uploads. HealthKit is read-only. A widget-local cached snapshot may be retained to show same-day data when HealthKit is temporarily locked. No health values are printed to logs.

## Data definitions

- Steps: today's cumulative stepCount.
- HRV: latest available heartRateVariabilitySDNN sample, in milliseconds. Sample time is shown in the app.
- Resting energy: today's basalEnergyBurned, kcal. The orange flame is decorative; this measures resting energy expenditure, not fat burned.
- Today: HealthKit cumulative walking + running distance, aggregated hourly, with the current partial hour included.
- Average: mean hourly distances from readable days in the previous seven local calendar days, accumulated across the full 00:00–24:00 day. Days with no readable samples are excluded rather than treated as zero. The available day count is shown in the app. This is a sample-available estimate: partial historical coverage on the watch cannot always be detected. DST transition days of 23/25 hours are excluded. The gray average always covers the entire day; the orange current-day curve stops at the latest refresh time. The x axis is fixed at 0, 6, 12, 18 and 24 hours. A horizontal dashed guide labels the current distance beside the y axis.
- This is **not** Apple's private Daily Highlight algorithm. Apple Watch and iPhone stores can differ temporarily because of synchronization/source availability.
- With no readable data, show an em dash or Open app / No history, never fabricated measurements. Widget gallery previews alone use demonstration data.

HealthKit observer notifications request timeline reloads. The foreground app checks for new data every 5 seconds while active, avoids overlapping queries, and requests a widget reload when the data changes or the user opens the app or requests a refresh. Polling stops when the app leaves the active state. Widget timelines request refresh after 5 minutes; the OS controls actual timing. No additional sensor sampling or workout session is started. Midnight has an explicit clearing entry so yesterday's totals are not presented as today's. Cached data retains its original timestamp. A 5-second query does not force a new HRV measurement or a 5-second complication refresh.

## Validation

Both watchOS device architectures compile without signing using Xcode 27.2. Plists validate. The cumulative curve logic has been checked for midnight, exact and partial hours, monotonicity, zero distance and end-of-day bounds. The user has installed and run the original version successfully. The latest layout and refresh changes compile; their appearance and refresh behavior still need verification on the watch.

Build without signing:

```sh
xcodebuild -project HealthStride.xcodeproj -scheme HealthStride -sdk watchos -configuration Debug -derivedDataPath ../../work/DerivedData CODE_SIGNING_ALLOWED=NO build
```
