# Timedrift — Weekly Report + Heatmap Design Spec

**Date:** 2026-05-20
**Status:** Draft — pending user review
**Author:** andy.kim@supahuman.ai

---

## 1. Purpose

Add a **reflective**, retrospective weekly report to Timedrift. The philosophy is **"mirror, not coach"** — the app does not prescribe behavior, set goals, or send productivity nudges. Instead, it presents a curated, structured view of last week so the user can quietly reflect on their own patterns.

The first feature in this direction is the **Weekly Report** — generated automatically, persisted indefinitely, and surfaced through the lightest possible ambient signal so the user can read it whenever they want.

A reusable **7×24 Heatmap** component is introduced alongside the Report; it doubles as both a report card and a future standalone exploration view.

## 2. Goals

- Auto-generated weekly report, **persisted as a long-lived artifact** (not recomputed every view)
- Past reports accumulate over time; user can scroll back through their own history (archive)
- Reusable 7×24 hourly heatmap component (used in report, future standalone view)
- **Ambient unread signal** — user pulls the report; app does not push
- No prescriptive features (no goals, alerts, focus modes)
- Notifications OFF by default; user opts in via Settings

## 3. Non-Goals

- Monthly / yearly report (deferred — same primitives, future spec)
- Personal annotations / journal on report (deferred to Time Capsule concept)
- Sankey / flow visualizations (deferred)
- Server-side report generation / email delivery
- Editable thresholds in V1 (deep-work cutoff, fragmentation cutoff — sensible defaults shipped, exposed later if needed)

## 4. Decision Log

| Topic | Decision | Why |
|---|---|---|
| Week boundary | `Calendar.current.firstWeekday` (system setting) | Respects locale: Korean macOS = Mon, US = Sun. App follows the OS. |
| Time zone | `Calendar.current.timeZone` | Same approach as existing `Date+DayRange`. |
| Report "ready" trigger | New week's first day **05:00 local** | Late-night work crossing midnight stays attributed to the correct week. |
| Heatmap encoding | Dominant category **hue** + activity-share **opacity** | High information density — answers "when" *and* "what" in one cell. |
| Deep-work threshold | **≥ 30 minutes** uninterrupted `work` activity | Standard deep-work definition. Hardcoded in V1, surfaced later. |
| Fragmentation threshold | Sessions **< 5 minutes** | Captures attention switching as a single, intuitive ratio. |
| Top-N | Top 5 apps + Top 5 sites | Keeps the card scannable. |
| Rank-change badges | `▲N` `▼N` `NEW` `OUT` vs previous week | Lightweight retrospective signal. |
| Newcomers / Departed | Combined into one card (apps + domains) | Avoid card sprawl. |
| Notifications | Default **OFF**, user toggles in Settings | "Mirror, not coach" — user pulls, app does not push. |
| Data-insufficient state | Explicit message: "≥ 3 days of tracking data needed" | Better than empty charts. |
| Storage of report | **Persisted in `reports` table** as JSON payload + read state | Reports are a long-lived reflective asset; outlive raw activity retention; small footprint (≈ 52 rows/year). |
| Generation trigger | New week's first day **05:00 local**, via in-app `ReportScheduler` timer; backfill on app launch for any missed weeks | Idempotent (`weekStart` UNIQUE). Backfill covers laptop-closed weekends. |
| Unread signal | **Ambient dots** on menu-bar icon + sidebar entry. No popover row, no banner. | User pulls. Lightest possible cue per "mirror" philosophy. |
| Read tracking | `readAt` column, set when user opens that week's report view | One-shot; dot disappears once opened. |
| Report retention | **Unlimited** (no auto-prune) | Activity pruner does not touch `reports`. Report is the long-term memory; raw activity is the short-term. |
| Report naming | User-facing label: "Report" / "리포트". Code identifiers: `Report*` | More intuitive than "Digest"; consistent across UI and code. |

## 5. Architecture

### 5.1 Folder layout (additions)

```
Timedrift/
├── Core/
│   ├── Database/
│   │   └── Migrations.swift            # EXTENDED — v2 adds `reports` table
│   ├── Reports/                        # NEW — generation + persistence
│   │   ├── ReportGenerator.swift       # builds WeeklyReport from activities
│   │   ├── ReportScheduler.swift       # 5am trigger + backfill on launch
│   │   └── ReportStore.swift           # load/save/markRead/unreadCount
│   ├── Models/
│   │   └── ReportRecord.swift          # NEW — row mapping + Codable payload
│   ├── Queries/
│   │   └── ReportQueries.swift         # NEW — pure aggregation primitives
│   └── Support/
│       └── Date+DayRange.swift         # EXTENDED — weekRange()
├── Features/
│   └── Report/                         # NEW — UI
│       ├── WeeklyReportView.swift
│       ├── WeeklyReportViewModel.swift
│       ├── ReportArchiveView.swift     # past-weeks list with read/unread state
│       ├── HeatmapView.swift           # Reusable component
│       └── Cards/
│           ├── WeekSummaryCard.swift
│           ├── HeatmapCard.swift
│           ├── TopRankCard.swift
│           ├── DeepWorkCard.swift
│           ├── FragmentationCard.swift
│           └── ChangesCard.swift
```

### 5.2 Generation vs Query split

- `ReportQueries` — pure functions, no persistence. Input: `(db, dateRange)`. Output: sub-models (totals, heatmap cells, etc.). TDD-friendly.
- `ReportGenerator` — composes `ReportQueries` calls into a complete `WeeklyReportPayload`.
- `ReportStore` — persists payloads to the `reports` table. Owns `readAt` updates and unread-count observation.
- `ReportScheduler` — owns the hourly timer + app-launch backfill loop; calls `Generator` → `Store`.

The boundary lets UI code subscribe to `ReportStore` (a stable interface) without re-running expensive aggregations on every view appearance.

### 5.3 Boundary rules

- `ReportQueries` is pure GRDB; no UI dependencies.
- `WeeklyReportViewModel` subscribes via `ValueObservation` on `ReportStore`; data comes from a stored row, not live aggregation.
- `HeatmapView` is a presentation-only component taking `[[HeatmapCell]]` — no DB access.
- Cards are stateless views; they receive computed sub-models from the ViewModel.

### 5.4 Dependency flow

```
Launch / Hourly Timer
        │
        ▼
ReportScheduler ──▶ ReportGenerator ──▶ ReportQueries ──▶ GRDB (activities)
        │                  │
        ▼                  ▼
   ReportStore ◀───── WeeklyReportPayload
        ▲
        │ ValueObservation
        │
WeeklyReportViewModel ──▶ WeeklyReportView ──▶ Cards / HeatmapView
        ▲
        │ unreadCount
        │
   MenuBarViewModel ──▶ menu-bar icon dot
   DashboardSidebar  ──▶ sidebar entry dot
```

## 6. Data Layer

### 6.0 Schema — Migration v2

```sql
CREATE TABLE reports (
  id           INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid         TEXT NOT NULL UNIQUE,
  weekStart    REAL NOT NULL UNIQUE,        -- unix timestamp at 00:00 on firstWeekday
  generatedAt  REAL NOT NULL,
  readAt       REAL,                        -- NULL = unread
  payload      TEXT NOT NULL,               -- JSON-encoded WeeklyReportPayload
  createdAt    REAL NOT NULL
);

CREATE INDEX idx_reports_weekStart   ON reports(weekStart);
CREATE INDEX idx_reports_readAt_null ON reports(readAt) WHERE readAt IS NULL;
```

**Invariants:**
- At most one row per `weekStart` (UNIQUE).
- `payload` decodes via `JSONDecoder` into `WeeklyReportPayload` (all sub-models conform to `Codable`).
- `weekStart` stored as REAL (seconds since epoch). Read back through `Calendar.current` for display.
- **Not touched by `RetentionPruner`** — only `activities` is pruned at 365 days.

### 6.1 Date+DayRange extension

```swift
extension Date {
    /// Returns the half-open interval [weekStart, weekStart + 7 days)
    /// using Calendar.current (respects user's firstWeekday and timeZone).
    var weekRange: (start: Date, end: Date) {
        let cal = Calendar.current
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: self)
        let start = cal.date(from: comps)!   // 00:00 on firstWeekday
        let end = cal.date(byAdding: .day, value: 7, to: start)!
        return (start, end)
    }

    /// True if `Date.now` is past 05:00 local on the start day of the week
    /// immediately AFTER the week containing `self`.
    var isReportReady: Bool {
        let cal = Calendar.current
        let nextWeekStart = cal.date(byAdding: .day, value: 7, to: self.weekRange.start)!
        let readyAt = cal.date(bySettingHour: 5, minute: 0, second: 0, of: nextWeekStart)!
        return Date.now >= readyAt
    }
}
```

### 6.2 Output models

All payload types conform to `Codable` so they round-trip through `reports.payload`.

```swift
struct WeeklyReportPayload: Codable {
    let totals: CategoryTotals
    let previousTotals: CategoryTotals
    let heatmap: [[HeatmapCell]]              // 7 rows × 24 cols
    let topApps: [RankedItem]                 // ≤ 5
    let topSites: [RankedItem]                // ≤ 5
    let deepWorkSessions: [DeepWorkSession]
    let fragmentationRatio: Double            // 0.0 – 1.0
    let newcomers: [ReportEntity]
    let departed: [ReportEntity]
    let dataDays: Int
}

/// Hydrated record returned by ReportStore — payload + persistence metadata.
struct WeeklyReport {
    let weekStart: Date
    let generatedAt: Date
    let readAt: Date?
    let payload: WeeklyReportPayload
    var isUnread: Bool { readAt == nil }
}

struct CategoryTotals: Codable {
    let workSeconds: Int
    let playSeconds: Int
    let neutralSeconds: Int
    var totalSeconds: Int { workSeconds + playSeconds + neutralSeconds }
}

struct HeatmapCell: Codable {
    let dayIndex: Int                         // 0 = firstWeekday
    let hour: Int                             // 0 – 23
    let totalSeconds: Int
    let dominantCategoryId: Int64?
}

struct RankedItem: Codable {
    let identifier: String                    // bundleId or domain
    let displayName: String
    let categoryId: Int64?
    let totalSeconds: Int
    let rankChange: RankChange
}

enum RankChange: Codable { case new, out, up(Int), down(Int), same }

struct DeepWorkSession: Codable {
    let startTime: Date
    let endTime: Date
    let bundleId: String
    let appName: String
    var durationSeconds: Int { Int(endTime.timeIntervalSince(startTime)) }
}

enum ReportEntity: Codable {
    case app(bundleId: String, appName: String)
    case site(domain: String)
}
```

### 6.3 Query contracts (ReportQueries)

| Function | Returns | Notes |
|---|---|---|
| `payload(_ db, for weekStart)` | `WeeklyReportPayload?` | Orchestrator. Returns `nil` if `dataDays < 3`. |
| `totals(_ db, from, to)` | `CategoryTotals` | Sum `endTime - startTime` grouped by `categoryId`, clamped to range. |
| `heatmap(_ db, weekStart)` | `[[HeatmapCell]]` | 168 cells; clip activities at hour boundaries. |
| `topApps(_ db, weekStart, limit: 5)` | `[RankedItem]` | Compare ranks vs previous week. |
| `topSites(_ db, weekStart, limit: 5)` | `[RankedItem]` | Uses `website_visits`. |
| `deepWorkSessions(_ db, weekStart, minSeconds: 1800)` | `[DeepWorkSession]` | Continuous `work` activities of the **same `bundleId`** ≥ threshold. |
| `fragmentationRatio(_ db, weekStart, sub: 300)` | `Double` | `Σ duration of sessions < 5min / Σ all activity`. |
| `newcomersAndDeparted(_ db, weekStart)` | `(newcomers, departed)` | Set diff vs previous week, apps + domains combined. |
| `dataDays(_ db, weekStart)` | `Int` | Distinct local days with any activity. |
| `hourBreakdown(_ db, weekStart, dayIndex, hour)` | `[RankedItem]` | Top-2 apps for heatmap hover. Live query (not stored). |

### 6.4 ReportStore contract

```swift
final class ReportStore {
    func save(_ payload: WeeklyReportPayload, weekStart: Date) throws  // upsert
    func load(weekStart: Date) -> WeeklyReport?
    func recent(limit: Int) -> [WeeklyReport]                          // desc
    func markRead(weekStart: Date) throws                              // readAt = .now
    func unreadCount() -> Int

    /// Drives menu-bar icon dot and sidebar dot.
    func observeUnreadCount() -> ValueObservation<ValueReducers.Fetch<Int>>

    /// Drives ReportArchiveView's list.
    func observeRecent(limit: Int) -> ValueObservation<ValueReducers.Fetch<[WeeklyReport]>>
}
```

UI never polls; it reacts to `ValueObservation` publishers.

### 6.5 ReportGenerator + ReportScheduler

```swift
final class ReportGenerator {
    /// - Returns nil if `weekStart.isReportReady == false`
    /// - Returns nil if `dataDays(weekStart) < 3`
    /// - Otherwise composes ReportQueries into a WeeklyReportPayload
    func generate(weekStart: Date, in db: Database) throws -> WeeklyReportPayload?
}

final class ReportScheduler {
    init(store: ReportStore, generator: ReportGenerator, dbPool: DatabasePool)

    /// On app launch: backfill every missing-but-ready week within retention window.
    func backfillOnLaunch() async

    /// Long-running timer: every hour, check if a new week became ready and generate.
    func startHourlyCheck()
}
```

**Backfill rules:**
- Walk back from `Date().weekRange.start - 7d` (previous week) by 7-day steps.
- Stop conditions:
  - `weekStart` older than 365-day retention floor, OR
  - row already exists in `reports`.
- For each candidate `weekStart` that is `isReportReady` and has no row:
  - Generate. If generator returns `nil` (`dataDays < 3`) → skip silently (no row inserted), so a later launch can retry if more data accumulates inside retention.

**Hourly check:**
- Cheap: compute `previousWeekStart = Date().weekRange.start - 7d`. If no row and `isReportReady` → generate.
- One `Timer` in `ReportScheduler`, started by `TimedriftApp` alongside the existing tracker.
- On wake from sleep, the same check runs (via `NSWorkspace.didWakeNotification`).

### 6.6 Edge cases

- **Activity spans hour/day/week boundary** → clip duration to overlap with the queried range.
- **`endTime IS NULL`** (in-flight session) → only matters for the *current* week, which is never generated. Past-week queries exclude these.
- **`dataDays < 3`** → `ReportGenerator.generate` returns `nil`; no row inserted; UI shows empty-state when opening that week.
- **Idle activities (`isIdle = 1`)** → excluded from totals, heatmap, deep-work, fragmentation, top-N.
- **`firstWeekday` changed by user mid-history** → past `reports` rows keep their original `weekStart`; new generations use the new boundary. No retroactive rewrite.

## 7. UI

### 7.1 Entry points & ambient signals

**Dashboard sidebar:**
```
Dashboard / History / [Reports ●] / Settings
```
- "Reports" entry. A small filled dot appears to its right when `unreadCount > 0`.
- Clicking opens `ReportArchiveView`.

**Menu-bar icon:**
- A small overlay dot in the top-right corner of the icon when `unreadCount > 0`.
- Disappears as soon as the most recent unread report is opened (i.e. `unreadCount` drops to 0).
- **No** "ready" row inside the popover; **no** banner.

**Optional notification** (Settings toggle, default OFF):
- When ON, posts an `NSUserNotification` at the report-ready moment (new week's first day 05:00).
- One notification per week, never repeated for the same `weekStart`.

### 7.2 ReportArchiveView (past reports list)

Opened from the sidebar. Lists `ReportStore.recent(limit: 52)`.

```
┌───────────────────────────────────────────────────┐
│ Reports                                           │
├───────────────────────────────────────────────────┤
│  ● May 11 – May 17, 2026     (unread)             │
│    May 4  – May 10, 2026                          │
│    Apr 27 – May 3, 2026                           │
│    ...                                            │
└───────────────────────────────────────────────────┘
```
- Selecting a row pushes `WeeklyReportView` for that week.
- On view appear, `ReportStore.markRead(weekStart:)` is called and the dot disappears.

### 7.3 WeeklyReportView

```
┌─────────────────────────────────────────────────────────────┐
│ [<]  Week of May 11–17, 2026  [>]              [This Week]  │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│  ┌─ Week summary ──────────────────────────────────────┐   │
│  │  Work    18h 32m   ▲ 2h 14m vs last week           │   │
│  │  Play     4h 12m   ▼ 1h 30m                        │   │
│  │  Neutral  6h 04m   ▲ 0h 22m                        │   │
│  └────────────────────────────────────────────────────┘    │
│                                                             │
│  ┌─ When did you spend your time ──────────────────────┐   │
│  │  [ 7×24 heatmap ]                                  │   │
│  │  Hover for hourly breakdown                        │   │
│  └────────────────────────────────────────────────────┘    │
│                                                             │
│  ┌─ Top apps (rank vs last week) ─┐ ┌─ Top sites ────┐    │
│  │  1. Xcode      6h 12m  ▲1     │ │ 1. github.com  │    │
│  │  2. VS Code    3h 08m  NEW    │ │ 2. linear.app  │    │
│  │  ...                          │ │ ...            │    │
│  └────────────────────────────────┘ └────────────────┘    │
│                                                             │
│  ┌─ Deep-work moments (≥ 30 min) ──────────────────────┐   │
│  │  Wed, May 14 · 10:14 → 12:08  (1h 54m) · Xcode    │   │
│  │  Thu, May 15 · 14:30 → 15:42  (1h 12m) · VS Code  │   │
│  │  ...                                               │   │
│  └────────────────────────────────────────────────────┘    │
│                                                             │
│  ┌─ Fragmented time ─────────────────────────────────┐    │
│  │  18% of activity was in sessions under 5 minutes  │    │
│  └────────────────────────────────────────────────────┘    │
│                                                             │
│  ┌─ What changed ────────────────────────────────────┐    │
│  │  New this week:  Linear, notion.so                │    │
│  │  Not seen:       discord.com                      │    │
│  └───────────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────────────┘
```

### 7.4 HeatmapView

- Layout: `LazyVGrid` with 24 fixed-width columns, 7 rows.
- Cell size: ~14×14 with 2px gap on default density (responsive to container width).
- Y-axis labels (left): localized weekday short names in user's locale, ordered from `firstWeekday`.
- X-axis labels (top): hours (`0`, `3`, `6`, `9`, `12`, `15`, `18`, `21`).
- Cell color:
  - Background: `dominantCategoryId` → category color from `categories.color`
  - `opacity = max(0.1, totalSeconds / 3600)` for active cells
  - `dominantCategoryId == nil` → `DesignTokens.surface` (no fill)
- Hover popover: `"Wed 10:00 · Work 47m (Xcode 32m, Slack 15m)"` — fires `ReportQueries.hourBreakdown` against live DB (not stored payload).

### 7.5 Card visual standards

- Reuse existing `DesignTokens` (spacing, typography, colors).
- Each card: header row (title + optional trailing meta) → content → optional footer link.
- Cards are full-width `VStack` items inside a `ScrollView`.
- No animations beyond system defaults (calm, retrospective tone).

### 7.6 Empty states

| Condition | View |
|---|---|
| Selected week has no row, current week | "This week's report will be ready at 5:00 AM on {nextStart}." |
| Selected week has no row, past week with `dataDays < 3` | "Not enough tracking data for this week (need ≥ 3 days)." |
| `ReportArchiveView` is empty (brand-new user) | "Your first report will appear after your first full week of tracking." |

### 7.7 ViewModel pattern

```swift
@MainActor
final class WeeklyReportViewModel: ObservableObject {
    @Published private(set) var report: WeeklyReport?
    @Published private(set) var emptyReason: EmptyReason?
    @Published var weekStart: Date

    private var cancellable: AnyCancellable?

    init(store: ReportStore, weekStart: Date) {
        self.weekStart = weekStart
        // load + observe future updates for this week
    }

    func onAppear() {
        if let report = store.load(weekStart: weekStart), report.isUnread {
            try? store.markRead(weekStart: weekStart)
        }
    }

    func goPrevious() { /* weekStart - 7d, reload */ }
    func goNext()     { /* weekStart + 7d, capped at most recent */ }
}

enum EmptyReason {
    case currentWeekNotReady(nextStart: Date)
    case insufficientData(dataDays: Int)
}
```

## 8. Testing Strategy

| Layer | Approach |
|---|---|
| `Date.weekRange` | XCTest — firstWeekday Mon (ko_KR) vs Sun (en_US), DST transition weeks, ISO-week year edge cases. |
| `Date.isReportReady` | XCTest with injected `Date.now` — boundary at 04:59 vs 05:00 local. |
| `ReportQueries.totals` | XCTest + GRDB in-memory DB — activities spanning midnight, week boundary, idle excluded. |
| `ReportQueries.heatmap` | XCTest — activity crossing hour boundary split correctly; dominant category resolution; cell count = 168. |
| `ReportQueries.deepWorkSessions` | XCTest — exactly 30 min boundary (inclusive), bundleId change breaks session, idle breaks session, gap < polling interval does not break. |
| `ReportQueries.fragmentationRatio` | XCTest — known fixtures; zero-activity week returns 0. |
| `ReportQueries.newcomersAndDeparted` | XCTest — apps and domains, no overlap, empty-week edge. |
| `ReportQueries.topApps / topSites` | XCTest — rank-change (`new`, `out`, `up`, `down`, `same`); tie-break: total time desc → identifier asc. |
| `ReportGenerator` | XCTest — `nil` when not ready, `nil` when `dataDays < 3`, full payload otherwise. |
| `ReportStore` | XCTest — `save` upserts on `weekStart`, `markRead` sets timestamp, `unreadCount` reflects state, `observeRecent` emits on insert/update. |
| `ReportScheduler.backfillOnLaunch` | XCTest with seeded `activities` spanning multiple weeks — verify exactly missing-and-ready weeks are inserted; idempotent on second run. |
| `ReportScheduler.startHourlyCheck` | XCTest with injected clock — fires generation right after 05:00 boundary, skips otherwise. |
| `WeeklyReportViewModel` / `ReportArchiveView` | Manual QA + lightweight test of read marking. |
| `HeatmapView` / Cards | Manual QA (snapshots skipped per V1 convention). |
| Migration v2 | XCTest — applying v2 over v1 produces empty `reports` table; existing data intact. |

## 9. Configuration & Build

- No new packages.
- `Info.plist`: add `NSUserNotificationsUsageDescription` **only if** the optional notification toggle ships in V1. Otherwise defer with the feature.
- `TimedriftApp` wires `ReportScheduler` alongside `ActivityTracker` on launch and starts `backfillOnLaunch` + `startHourlyCheck`.

## 10. Open Risks

| Risk | Mitigation |
|---|---|
| Heatmap perf on weeks with thousands of activities | Group-by-hour SQL at the DB layer, not in Swift. Verify with seeded 50k-row fixture. |
| Rank-change comparison misleading when previous week is sparse | Show rank-change badge only when `dataDays(prev) ≥ 3`. |
| Long activity spans (idle threshold misfires) skewing totals | Idle filter already at recorder level; verify in `totals` test. |
| User changes `firstWeekday` mid-week | New generations use new boundary; existing rows keep theirs. No retroactive rewrite. |
| Notification permission denial (if toggle shipped) | Soft fail; toggle remains on with "permission required" hint. |
| Backfill on first migration generates many rows at once | Single transaction; <100 rows expected; cheap. Verify on 365-day-old seeded DB. |
| Stored payload format changes between app versions | `WeeklyReportPayload` is versioned via `CodingKeys` defaults; unknown fields ignored. If breaking change needed, migration v3 can regenerate from `activities` if still in retention window. |
| User opens this-week's Report repeatedly looking for fresh data | UI displays "ready at 5 AM on {date}" — sets expectation explicitly. |

## 11. Implementation Order (preview — full plan via `writing-plans`)

Bundled into 5 phases by dependency. Within a phase, items can share context or run in parallel where noted.

### Phase 1 — Data foundation
*Sequential. Single PR. TDD with GRDB in-memory.*
- `Date.weekRange` + `Date.isReportReady` extensions
- Migration v2 (`reports` table) + `ReportRecord` row mapping
- `ReportQueries`: `totals`, `heatmap`, `topApps`, `topSites`, `deepWorkSessions`, `fragmentationRatio`, `newcomersAndDeparted`, `dataDays`, `hourBreakdown`

### Phase 2 — Generation pipeline
*Sequential, tight loop. Single PR.*
- `ReportGenerator` (composes queries → payload)
- `ReportStore` (upsert, load, recent, markRead, unreadCount + `ValueObservation`)
- `ReportScheduler` (backfill on launch + hourly check + wake hook)
- Wire into `TimedriftApp` alongside `ActivityTracker`

### Phase 3 — UI building blocks
*Two parallel tracks. Same PR or split, doesn't matter.*
- **Track A:** `HeatmapView` reusable component (manual QA with seeded payloads)
- **Track B:** Six cards (`WeekSummaryCard`, `HeatmapCard`, `TopRankCard`, `DeepWorkCard`, `FragmentationCard`, `ChangesCard`) — pure presentation, take sub-models

### Phase 4 — Screens + ambient signals
*Sequential within. One PR; the dots are tiny add-ons of the Store observers.*
- `WeeklyReportView` + `WeeklyReportViewModel` + week navigator + empty states
- `ReportArchiveView` + Dashboard sidebar entry
- Sidebar unread dot + menu-bar icon overlay dot (both subscribe to `observeUnreadCount`)

### Phase 5 — Notifications (optional, deferrable)
*Independent. Ship later if not needed for V1.*
- Settings toggle "Weekly report notification"
- `NSUserNotification` posted by `ReportScheduler` at ready moment
- `NSUserNotificationsUsageDescription` in `Info.plist`

**Estimated 5–7 days** for Phases 1–4; +0.5 day for Phase 5.
