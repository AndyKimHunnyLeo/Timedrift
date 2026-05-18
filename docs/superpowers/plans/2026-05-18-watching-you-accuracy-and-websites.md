# Watching You — Accuracy Fix + Website Tracking Plan

> Follow-up to `2026-05-13-watching-you-v1.md` (V1 shipped, but two issues surfaced in real use).

**Goal:** Make the time numbers shown in the dashboard match reality, and start capturing per-website usage for Safari and Chrome so a single browser is no longer one undifferentiated lump.

**Scope:** Strictly Safari + Chrome for V1.5. Other browsers (Arc, Brave, Edge, Firefox) deferred. Existing data is kept — only query logic and tracking pipeline change.

**Architecture deltas:**
- `DashboardQueries` becomes time-aware (takes `now` as a parameter) and clips open sessions to `min(now, day_end)` instead of always to `day_end`.
- `BrowserMonitor` is a new `Core/Tracking` component invoked from `ActivityTracker.tick()` whenever the frontmost app's bundleId matches a known browser. Returns `(url, title)` via NSAppleScript.
- `VisitRecorder` (new) writes/closes `website_visits` rows, mirroring how `SessionRecorder` handles activities.
- `RuleEngine` gains a domain matcher (priority above app, below window-title combinations).
- `Info.plist` gains `NSAppleEventsUsageDescription`; `PermissionsView` gets an "Automation access" surface.

**Tech additions:** `NSAppleScript`, `AEDeterminePermissionToAutomateTarget` for Apple Events trust, `URLComponents` for domain normalization.

---

## Execution Notes

Same as V1 plan: write files under `WatchingYou/`, then `xcodegen generate`, then `xcodebuild test`. Commit each task with the stated message. Install via `./scripts/install-and-run.sh` for manual QA.

**Required browser bundle IDs:**
- Safari: `com.apple.Safari`
- Chrome: `com.google.Chrome`

---

## Phase A — Time accuracy fix

The bug: `DashboardQueries.clippedDuration` uses `activity.endTime ?? end` where `end` is the day's upper bound. For the currently open session that means "from startTime to midnight" — inflating today's totals by many hours. Fix is small, but the dashboard also needs to refresh on a wall clock (currently it only refreshes when GRDB observation fires, and an open session doesn't write to the DB on every tick).

### A1 — Make `clippedDuration` aware of `now`
- [ ] Add a `now: Date` parameter to `DashboardQueries.summary`, `topApps`, `unclassifiedApps`, and the private `clippedDuration` / `aggregate` helpers.
- [ ] Inside `clippedDuration`, compute `clipEnd = min(activity.endTime ?? now, end, now)` so an open session is clipped to "right now" and past-day queries are still clipped to that day's end.
- [ ] Compile.
- **Commit:** `fix(queries): clip open activities to now, not day end`

### A2 — Inject `now` from callers
- [ ] `DashboardViewModel.subscribe`: capture `Date()` inside the `ValueObservation.tracking` closure (re-evaluated on every fire) and pass it through.
- [ ] `MenuBarViewModel.init`: same treatment for its observation closure.
- [ ] Build.
- **Commit:** `fix(viewmodels): pass current time into dashboard queries`

### A3 — Wall-clock refresh ticker
Without this, an idle DB means a stale dashboard: the open session's "now" only advances when something else writes to the DB. Add a lightweight ticker that re-runs the query every 5s for the today view.
- [ ] In `DashboardViewModel`, add a `Timer.publish(every: 5, on: .main, in: .common)` ticker that triggers a manual re-fetch (not via ValueObservation — just `dbPool.read { … }` and assign to published props). Only run the ticker when `Calendar.current.isDateInToday(date)`.
- [ ] In `MenuBarViewModel`, do the same.
- [ ] Build.
- **Commit:** `feat(viewmodels): wall-clock ticker so open sessions update live`

### A4 — Regression test
- [ ] Add `DashboardQueriesTimeTests.swift` (or extend the existing file): insert one activity with `startTime = now - 3600`, `endTime = nil`. Assert `summary(db, day: now, now: now).byCategory[cat] ≈ 3600` (not the seconds-until-midnight number).
- [ ] Add a second case: same activity, but query with `day = yesterday`. Assert it returns 0 (no overlap, since startTime is today).
- [ ] Add a third case: past-day query for an activity that started yesterday and is still open today. Assert duration is "yesterday startTime → yesterday end", not "yesterday startTime → now".
- [ ] Run tests.
- **Commit:** `test(queries): cover open-session clipping`

### A5 — Manual QA
- [ ] `./scripts/install-and-run.sh`, grant permission, switch between 2–3 apps for ~3 minutes.
- [ ] Dashboard total should approximately equal wall-clock minutes elapsed (within ±10s).
- [ ] Open dashboard, leave it for 60s untouched → time block should grow live.
- [ ] If correct: green-light Phase B. If not: stop and debug.

---

## Phase B — Safari + Chrome website tracking

The schema (`website_visits` table, `WebsiteVisit` model) already exists from V1 — only the tracking pipeline and UI are missing.

### B1 — Browser bundle ID constants
- [ ] Create `WatchingYou/Core/Tracking/Browsers.swift`. Export a `KnownBrowser` enum with cases `.safari`, `.chrome` and helpers `bundleId: String`, `init?(bundleId: String)`, `displayName: String`.
- [ ] No test needed (pure data).
- **Commit:** `feat(tracking): KnownBrowser enum for Safari + Chrome`

### B2 — Domain normalization helper
- [ ] Add `WatchingYou/Core/Support/URL+Domain.swift`. Function `func normalizedDomain(from urlString: String) -> String?` — parse with `URLComponents`, take `host`, strip leading `www.`, lowercase. Return nil for `about:`, `chrome://`, `file:`, etc.
- [ ] Add `WatchingYouTests/SupportTests/URLDomainTests.swift` covering: `https://www.youtube.com/watch?v=…` → `youtube.com`; `https://docs.google.com` → `docs.google.com`; `chrome://settings` → nil; empty / malformed → nil.
- [ ] Run tests.
- **Commit:** `feat(support): URL → normalized domain helper`

### B3 — BrowserMonitor protocol + AppleScript implementation
- [ ] Add `WatchingYou/Core/Tracking/BrowserMonitor.swift`. Define:
  ```swift
  struct BrowserTab: Equatable { let url: String; let title: String? }
  protocol BrowserMonitoring { func currentTab(for browser: KnownBrowser) -> BrowserTab? }
  ```
- [ ] Implement `BrowserMonitor` (final class, conforms to protocol). Use `NSAppleScript` to run:
  - Safari: `tell application "Safari" to return {URL, name} of current tab of front window`
  - Chrome: `tell application "Google Chrome" to return {URL, title} of active tab of front window`
- [ ] Cache compiled `NSAppleScript` instances per browser (compile once).
- [ ] If execution fails (browser not running, no window, permission denied) return nil — never throw, never log unless dev-mode.
- [ ] No unit test for the AppleScript path itself (would require running Safari). Tests live in B6 via a mock conforming to `BrowserMonitoring`.
- **Commit:** `feat(tracking): BrowserMonitor for Safari + Chrome via AppleScript`

### B4 — Automation permission plumbing
- [ ] `WatchingYou/project.yml`: under the app target's `info.plist`, add `NSAppleEventsUsageDescription = "Watching You reads the URL of your active browser tab to show per-site time."`. Run `xcodegen generate`.
- [ ] Extend `PermissionsManager`:
  - Add `@Published private(set) var automation: PermissionStatus = .denied`.
  - Function `refreshAutomation()` that calls `AEDeterminePermissionToAutomateTarget` for Safari and Chrome targets (use `typeApplicationBundleID` descriptors).
  - Update `pollAndUpdate` to refresh automation too.
- [ ] In `PermissionsView`, when accessibility is `.granted`, also show a row for "Browser automation" with status circle + a button that triggers a one-off AppleScript (forces the macOS prompt). Make it clear this is optional — accessibility is required, automation is for website tracking only.
- [ ] Build.
- **Commit:** `feat(permissions): Apple Events trust for browser automation`

### B5 — VisitRecorder
- [ ] Add `WatchingYou/Core/Tracking/VisitRecorder.swift`. Mirrors `SessionRecorder`:
  - `record(activityId: Int64, tab: BrowserTab, now: Date)` — open or extend a visit:
    - If an open visit (`endTime == nil`) exists with the same `activityId`, `url`, `title`: noop.
    - Otherwise, close any open visit for this `activityId` with `endTime = now`, then insert a new visit with normalized domain (skip if domain is nil).
  - `closePending(activityId: Int64, now: Date)` — close any open visit for the activity.
  - `closeAllPending(now: Date)` — for app shutdown / sleep.
- [ ] Add `WatchingYouTests/TrackingTests/VisitRecorderTests.swift` mirroring `SessionRecorderTests`: noop on same URL+title, closes-and-opens on URL change, closes-and-opens on title change for same domain, ignores `chrome://` URLs.
- [ ] Run tests.
- **Commit:** `feat(tracking): VisitRecorder writes website_visits rows`

### B6 — Wire BrowserMonitor into ActivityTracker
- [ ] Inject `BrowserMonitoring` and `VisitRecorder` into `ActivityTracker`.
- [ ] In `tick()`, after `recorder.record(...)` succeeds: if the activity's bundleId matches a `KnownBrowser` AND `permissions.automation == .granted`, fetch the tab via `BrowserMonitor`, then call `visitRecorder.record(activityId:, tab:, now:)`. Need to know the just-inserted activity's id — extend `SessionRecorder.record` to return the active row's id, or fetch it.
- [ ] When the frontmost app changes away from a browser, close any pending visit for the previous activity.
- [ ] In `stop()`, call `visitRecorder.closeAllPending`.
- [ ] Build + run existing tests (no regressions).
- **Commit:** `feat(tracker): integrate BrowserMonitor + VisitRecorder`

### B7 — RuleEngine domain matching
- [ ] Extend `RuleEngine.classify` to accept an optional `domain: String?` parameter.
- [ ] Match priority within enabled rules sorted by `priority DESC`:
  1. `.combination` (app + domain or app + windowTitle, future-proof)
  2. `.domain` exact match on the normalized domain
  3. `.windowTitle` substring match (existing)
  4. `.app` bundleId match (existing)
- [ ] Update `SessionRecorder` to pass the current tab's domain into the classify closure when available.
- [ ] Update `RuleEngineTests` with a domain-match case.
- [ ] Seed a few starter domain rules in `Seeds.swift` (e.g., `youtube.com` → play, `github.com` → work, `docs.google.com` → work). Make them `isSeeded = true`, `priority = 8` (between app:5 and user-override:10).
- [ ] Run tests.
- **Commit:** `feat(rules): domain-based classification with seeded examples`

### B8 — DashboardQueries.topDomains
- [ ] Add `static func topDomains(_ db: Database, day: Date, limit: Int, now: Date) throws -> [DomainUsage]`. Mirror `topApps` but:
  - Join `website_visits` to `activities` on `activityId`.
  - Filter visits overlapping the day.
  - Clip duration to `[max(start, day_start), min(end ?? now, day_end, now)]`.
  - Group by `domain`, sum seconds, sort desc, prefix `limit`.
- [ ] Define `struct DomainUsage: Identifiable { var id: String { domain }; let domain: String; let seconds: TimeInterval; let categoryId: Int64? }`. Use the most-recent visit's categoryId (via the parent activity) for color coding.
- [ ] Add `DashboardQueriesTopDomainsTests.swift`: cover empty, single visit, overlapping visits across two activities, clip-to-now.
- [ ] Run tests.
- **Commit:** `feat(queries): topDomains for browser usage`

### B9 — Dashboard "Top sites" section
- [ ] Create `WatchingYou/Features/Dashboard/TopSitesView.swift` modeled on `AppRankingView`. Show favicon-like circle (first letter of domain), domain, formatted duration, category badge.
- [ ] `DashboardViewModel`: add `@Published var topSites: [DomainUsage] = []` and load it in the observation + ticker.
- [ ] `DashboardView`: insert `TopSitesView` between `AppRankingView` and `UnclassifiedListView` with a `Divider` above it. Hide the section entirely if `topSites.isEmpty` (so users without automation permission don't see an empty block).
- [ ] Build.
- **Commit:** `feat(dashboard): Top sites section`

### B10 — Manual QA
- [ ] `./scripts/install-and-run.sh`, grant accessibility, then click the new "Grant browser automation" button → approve Safari + Chrome prompts.
- [ ] Open 2–3 different sites in Safari, switch tabs, switch to Chrome, open 2 more sites. After ~3 minutes, dashboard "Top sites" should list each domain with sensible durations.
- [ ] Verify a known-rule domain (e.g., `youtube.com`) shows the seeded category color.
- [ ] Switch from a browser to Xcode and back — visits should close/open cleanly (check via `sqlite3 … "SELECT url, startTime, endTime FROM website_visits ORDER BY id DESC LIMIT 10;"`).
- [ ] If automation permission is denied, the section disappears gracefully and app-level tracking is unaffected.

---

## Out of scope (deferred)

- Arc, Brave, Edge, Firefox support.
- Per-site rules UI in Settings (rules are seeded + manually editable via SQL for V1.5).
- Path/query-level URL grouping ("youtube.com/watch?…" vs "youtube.com/shorts/…").
- Incognito/private window detection (AppleScript returns URLs anyway; documented limitation).
- Backfill of historical activity rows with synthetic visits (we only track from this version forward).
