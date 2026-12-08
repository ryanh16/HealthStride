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

No iPhone companion, cloud server, external dependencies or health-data uploads. HealthKit is read-only. A local cached snapshot may be retained to show same-day data when HealthKit is temporarily locked. No health values are printed to logs.

## Data definitions

- Steps: today's cumulative stepCount.
- HRV: latest available heartRateVariabilitySDNN sample, in milliseconds. Sample time is shown in the app.
- Resting energy: today's basalEnergyBurned, kcal. The orange flame is decorative; this measures resting energy expenditure, not fat burned.
- Today: HealthKit cumulative walking + running distance, aggregated hourly, with the current partial hour included.
- Average: mean hourly distances from readable days in the previous seven local calendar days, accumulated across the full 00:00–24:00 day. Days with no readable samples are excluded rather than treated as zero. The available day count is shown in the app. This is a sample-available estimate: partial historical coverage on the watch cannot always be detected. DST transition days of 23/25 hours are excluded. The gray average always covers the entire day; the orange current-day curve stops at the latest refresh time. The x axis is fixed at 0, 6, 12, 18 and 24. A horizontal dashed guide labels the current distance beside the y axis.
- This is **not** Apple's private Daily Highlight algorithm. Apple Watch and iPhone stores can differ temporarily because of synchronization/source availability.
- With no readable data, show an em dash or Open app / No history, never fabricated measurements. Widget gallery previews alone use demonstration data.

## Refresh and diagnostics (December 8 update)

- App and widget share a persisted snapshot and daily average using App Group `group.com.ryan.healthstride`. Both targets must have this group in Signing & Capabilities and their provisioning profiles. If you change the group identifier, also update `LocalStore.group` in `Shared/PowerDiagnostics.swift`. Missing shared storage is explicitly shown in Diagnostics; fallback process-local stores cannot consolidate counts or queries.
- Average is calculated on the first successful query of the local day, then frozen until the next local day. A query failure does not create a daily cache. No promise of a midnight wake-up is made. Late-arriving historical samples are intentionally not incorporated until the next day. If authorization returns no readable history, the empty result is also frozen for that day.
- Reads are event-driven: app activation, successful Health authorization, HealthKit observer delivery, system background refresh, widget timeline/snapshot requests, and manual Refresh. There is no foreground polling timer. A shared snapshot is reused for 5 seconds normally or 60 minutes in saving mode. Today's distance has a separate 10-minute cache normally or 60-minute cache in saving mode. Cache expiry does not itself trigger a query. Manual Refresh requests rendering but respects these caches.
- Low Power Mode OR an active configured Focus filter extends the interval to 60 minutes. Only when both are inactive does the normal interval apply. Background HealthKit delivery requests use immediate delivery (actual delivery is system-controlled); WidgetKit timing remains system-controlled.
- Cross-process locking coalesces queries. Completed statistics collection queries are stopped. Snapshot caches are invalidated on a local-day change, and a midnight timeline entry clears yesterday's totals.
- **Sleep integration is experimental and NOT verified on a watch-only installation.** The code includes a SetFocusFilterIntent and queries its current value. It does not read the name of the current Focus, infer Sleep from a clock or dark screen, or add an iPhone app. A user would need to attach the filter specifically to Sleep through an available system configuration entry. No such entry has been confirmed for this watch-only project. If unavailable or left at Default, Sleep linkage is not established; scheduled saving and system Low Power Mode remain independent triggers. A default false filter value is explicitly NOT proof that Sleep is off. Do not report Sleep following as working until actual on/off callbacks are observed on device.
- Diagnostics is accessible directly in the watch app, without Xcode. It reports storage availability, requested interval, low-power/filter observations, snapshot attempts (`query`), actual HealthKit query starts (`hk-query`), daily average calculations (`average`), system timeline invocations (`timeline`), requested reloads (`reload`), cache hits and failures. Each event has a timestamp and process/reason. The last seven days are retained locally, with up to 80 recent events shown. No health measurements are recorded in diagnostic events.
- View Records is read-only and loads on entry. It does not query HealthKit; activating the parent app may log a separately labelled Foreground request. There is no Night/Today selector.
- Timeline generation is not a screen redraw. Counts demonstrate execution, not battery energy or causation. No additional sensor sampling or workout session is started.

### On-device verification

1. Build/run the watch target after Xcode provisions the same App Group for both targets. Open Diagnostics and check `Shared storage: OK`.
2. Trigger closely spaced app/widget reads within five seconds: the shared snapshot should be reused. Within ten minutes, distance queries should remain cached even when metrics are read again.
3. Toggle the watch's Low Power Mode. Diagnostics must show the corresponding requested interval (60 or 10 minutes). An already cached snapshot may remain visible; system delivery can be delayed.
4. Check Focus filter, then toggle Sleep on and off. If no configured-filter transitions appear, **Sleep following is not working**. Do not count default/unavailable values as success.
5. Across midnight, verify that average is recalculated once on the first successful read. The next morning, review the timestamped diagnostic events. Compare several similar nights; this is not a direct battery profiler.


## Validation

Both watchOS device architectures compile without signing using Xcode 27.2. Plists validate. The cumulative curve logic has been checked for midnight, exact and partial hours, monotonicity, zero distance and end-of-day bounds. The user has installed and run the original version successfully. The latest layout and refresh changes compile; their appearance and refresh behavior still need verification on the watch.

Build without signing:

```sh
xcodebuild -project HealthStride.xcodeproj -scheme HealthStride -sdk watchos -configuration Debug -derivedDataPath ../../work/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Refresh policy checks: `python3 Tests/run-refresh-checks.py`. Device build and policy tests pass; signing, real Sleep delivery and battery savings have not been verified.

## Settings UI update

Below Connect Apple Health and Refresh, the main page links to Scheduled Saving, Focus Saving and Diagnostics. Low Power Saving is always enabled and has no settings page. Each secondary page has an Enabled switch; subordinate controls are disabled and dimmed when off. Scheduled Saving defaults off (22:30–06:30). Its Start/End cards each have large side-by-side hour and minute wheels; minutes are 00/15/30/45. Equal endpoints disable the time window. Any enabled saving condition holds the entire snapshot to a 60-minute query interval. System scheduling may delay transitions.

Diagnostics defaults off; the event logger returns before creating/writing event files when disabled. Existing records and functional health/settings caches remain. Focus Saving is still experimental; this UI does not add a system Focus picker or prove Sleep integration.

Normal operation uses event-driven reads without foreground polling, immediate HealthKit observer delivery requests and 5-minute widget timeline requests. Today's distance is separately cached for 10 minutes, while the seven-day average remains frozen for the local day. In saving mode both sides use a 60-minute query interval. The former section describing all normal reads as 10-minute throttled is superseded by this update.

Debug COPY_PHASE_STRIP is disabled to avoid stripping already-signed embedded debug binaries. Release settings are unchanged. Unsigned device build and refresh/schedule tests pass; time-picker readability on the physical watch still needs confirmation.

### Always-on Low Power Saving

System Low Power Mode always activates the 60-minute saving policy for the entire complication. There is no app setting to disable this behavior; any legacy `lowPower` preference is ignored. When system Low Power Mode ends, other active saving conditions still apply. Requested refresh intervals remain subject to watchOS scheduling.

### Read-only records page (December 8)

View Records now displays only timestamped diagnostic events (latest 80, retained for seven days), with an empty-state message when needed. Removed the Night/Today picker, period counters, status panel, Reload diagnostics and Check Focus filter buttons. Records load on entry; leave and reopen to see new records. The diagnostic logging switch remains on the parent Diagnostics settings page. Start/End editing remains exclusively in Scheduled Saving.

On-device Sleep Focus testing returned Default throughout Sleep and produced no System filter callback. Sleep linkage has therefore NOT passed verification on this installation; Focus Saving remains experimental, not a confirmed source of saving transitions.

### Event-driven reads (December 8)

Removed the foreground repeating loop in both normal and saving modes. App activation still requests one read. HealthKit notifications, system-delivered background tasks, widget timeline/snapshot requests, authorization completion and manual Refresh continue to use the shared loader. Distance and daily-average caches and saving rules are unchanged. A 5-minute widget timeline request remains a system scheduling request, not an app polling timer. No promise of immediate HealthKit delivery or widget rendering is made.
