# Watching You — V1 Design Spec

**Date:** 2026-05-13
**Status:** Draft — pending user review
**Author:** andy.kim@supahuman.ai

---

## 1. Purpose

A macOS time-tracking app that automatically captures active app/window usage, classifies it as `work` / `play` / `neutral`, and shows daily summaries. Initial target is personal use; structure and data model are designed to support future public release without migration.

## 2. Goals (V1)

- Run as a menu-bar resident app (no Dock icon) on macOS 13+.
- Automatically record sessions of foreground app + window title.
- Detect user idle (no input ≥ 3 minutes) and close active session.
- Classify each session via priority-ordered rules. Unmatched sessions = `neutral`.
- Show today's summary in menu-bar popover and a dashboard window with date navigation, app ranking, and quick-classify for unclassified apps.
- Allow user to edit category `displayName` / `color` and tracker parameters (polling, idle threshold).
- Maintain a blacklist of excluded apps (sensitive/system/self) — never recorded.
- Provide a "Developer Mode" toggle to pause data collection during development.

## 3. Non-Goals (V1)

These are deferred to the V2/V3 backlog (`2026-05-13-watching-you-backlog.md`):

- Browser URL/domain tracking (AppleScript per browser).
- Timeline / Gantt view, weekly / monthly charts.
- Rule editor GUI (V1 ships with seeded rules + auto-rule on quick-classify).
- Add/remove categories (V1 has fixed 3 system categories).
- Auto-start on login (`SMAppService`).
- Data export, retention policy, app icon design, notarization, .dmg.
- Server sync, multi-device.

## 4. Decision Log (with reasoning)

| Topic | Decision | Why |
|---|---|---|
| Target | Personal use V1, release-ready data model | Minimize launch-time migration risk while keeping V1 scope tight. |
| MVP scope | Minimal: app/window tracking + auto-classify + today summary | Swift learning curve is the main risk. Browser URL (AppleScript) and charts deferred. |
| Wording | `work` / `play` / `neutral` | English keys in DB for portability; `displayName` user-editable. |
| Tracking policy | Blacklist (track everything except excluded) | Core value of app is "discover time thieves" — needs auto-capture. |
| Storage model | Event-based sessions (not polling snapshots) | ~100–500 rows/day vs 17k/day; matches user mental model; standard for time trackers. |
| Polling | 5s (configurable 3–30s) | Balances accuracy and CPU. |
| Idle threshold | 3 minutes (configurable 1–10min) | Conventional default. |
| Data retention | Permanent in V1 | Retention/cleanup deferred to V3. |
| UI structure | `LSUIElement = YES` + `MenuBarExtra` + separate `Window` for dashboard | Standard for time trackers (Toggl/Timing/ManicTime). |
| Persistence | GRDB.swift on SQLite (`DatabasePool`) | Native Swift API, async support, `ValueObservation` for SwiftUI. |
| Testing | TDD for `RuleEngine`, `SessionRecorder`, queries. Manual QA for OS-API layers. | Pragmatic given Swift-beginner reality; protect core logic. |

## 5. Architecture

### 5.1 Folder structure

```
watching-you/
├── WatchingYouApp.swift              # @main, MenuBarExtra + WindowGroup
├── Core/
│   ├── Database/
│   │   ├── DatabaseManager.swift     # GRDB singleton + migrator
│   │   ├── Migrations.swift          # schema versions
│   │   └── Seeds.swift               # default categories/rules/excluded
│   ├── Models/
│   │   ├── Activity.swift
│   │   ├── Category.swift
│   │   ├── Rule.swift
│   │   ├── ExcludedApp.swift
│   │   └── WebsiteVisit.swift        # empty in V1, schema reserved
│   ├── Tracking/
│   │   ├── ActivityTracker.swift     # orchestrator, owns the Timer
│   │   ├── AppMonitor.swift          # NSWorkspace frontmost
│   │   ├── WindowMonitor.swift       # AX API window title
│   │   ├── IdleDetector.swift        # CGEventSource secondsSinceLastEvent
│   │   ├── SessionRecorder.swift     # event → DB insert/close
│   │   └── PermissionsManager.swift  # AX trust check + prompt
│   ├── Classification/
│   │   └── RuleEngine.swift          # bundleId → categoryId
│   └── Settings/
│       └── AppSettings.swift         # UserDefaults wrapper
├── Features/
│   ├── MenuBar/
│   │   ├── MenuBarView.swift
│   │   └── MenuBarViewModel.swift
│   ├── Dashboard/
│   │   ├── DashboardView.swift
│   │   ├── DashboardViewModel.swift
│   │   ├── TodaySummaryView.swift
│   │   ├── AppRankingView.swift
│   │   └── UnclassifiedListView.swift
│   ├── Onboarding/
│   │   ├── PermissionsView.swift
│   │   └── PermissionsViewModel.swift
│   └── Settings/
│       ├── SettingsView.swift
│       └── SettingsViewModel.swift
└── Resources/
    └── Info.plist
```

### 5.2 Boundary rules

- `Core/Tracking` knows nothing about UI; ViewModels subscribe.
- `Core/Database` exposes CRUD + `ValueObservation` only; no business logic.
- `Features/*` access `Core` through ViewModels; Views never touch the DB.
- Permission failures are loud (logged + UI surfaced), never silent.

### 5.3 Dependency flow

```
View ──▶ ViewModel ──▶ Core (Tracking / Classification / Database)
                            ▲
                            │
                        AppSettings (UserDefaults)
```

`ActivityTracker.shared` is the only singleton; created at `@main`, injected via `.environmentObject`.

## 6. Data Model

### 6.1 Schema (Migration v1)

```sql
CREATE TABLE categories (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid        TEXT NOT NULL UNIQUE,
  key         TEXT NOT NULL UNIQUE,    -- 'work' | 'play' | 'neutral'
  displayName TEXT NOT NULL,
  color       TEXT NOT NULL,
  sortOrder   INTEGER NOT NULL,
  isSystem    INTEGER NOT NULL,        -- all 1 in V1
  createdAt   REAL    NOT NULL
);

CREATE TABLE rules (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid        TEXT NOT NULL UNIQUE,
  priority    INTEGER NOT NULL,        -- lower matches first
  matchType   TEXT NOT NULL,           -- V1: 'app' only
  pattern     TEXT NOT NULL,           -- e.g. 'com.apple.dt.Xcode'
  categoryId  INTEGER NOT NULL REFERENCES categories(id),
  enabled     INTEGER NOT NULL DEFAULT 1,
  isSeeded    INTEGER NOT NULL,
  createdAt   REAL    NOT NULL,
  updatedAt   REAL    NOT NULL
);

CREATE TABLE excluded_apps (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  bundleId    TEXT NOT NULL UNIQUE,
  reason      TEXT NOT NULL,           -- 'system' | 'sensitive' | 'self' | 'user'
  createdAt   REAL NOT NULL
);

CREATE TABLE activities (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid        TEXT NOT NULL UNIQUE,
  bundleId    TEXT NOT NULL,
  appName     TEXT NOT NULL,
  windowTitle TEXT,                    -- nullable
  startTime   REAL NOT NULL,
  endTime     REAL,                    -- NULL = in progress (exactly 0 or 1 row globally)
  isIdle      INTEGER NOT NULL DEFAULT 0,
  categoryId  INTEGER REFERENCES categories(id) ON DELETE SET NULL,
  createdAt   REAL NOT NULL
);

CREATE TABLE website_visits (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  uuid        TEXT NOT NULL UNIQUE,
  activityId  INTEGER NOT NULL REFERENCES activities(id) ON DELETE CASCADE,
  url         TEXT NOT NULL,
  domain      TEXT NOT NULL,
  title       TEXT,
  startTime   REAL NOT NULL,
  endTime     REAL
);

CREATE INDEX idx_activities_startTime         ON activities(startTime);
CREATE INDEX idx_activities_bundleId_start    ON activities(bundleId, startTime);
CREATE INDEX idx_activities_category_start    ON activities(categoryId, startTime);
CREATE INDEX idx_activities_endTime_null      ON activities(endTime) WHERE endTime IS NULL;
CREATE INDEX idx_rules_priority_enabled       ON rules(priority, enabled);
CREATE INDEX idx_website_visits_domain_start  ON website_visits(domain, startTime);
```

### 6.2 Invariants

- **At most one `activities` row has `endTime IS NULL`** at any time. Enforced by `SessionRecorder` in a transaction.
- `isSeeded = 1` rules / categories are not re-inserted on subsequent launches.
- UUID is generated client-side at insert time; `id` is for joins, `uuid` is for future sync.

### 6.3 Seed data

**categories**
| key | displayName | color | sortOrder |
|---|---|---|---|
| work | Work | `#4CAF50` | 0 |
| play | Play | `#FF9800` | 1 |
| neutral | Neutral | `#9E9E9E` | 2 |

**rules** (priority ascending)
| priority | matchType | pattern | category |
|---|---|---|---|
| 10 | app | com.apple.dt.Xcode | work |
| 10 | app | com.microsoft.VSCode | work |
| 10 | app | com.todesktop.230313mzl4w4u92 | work |
| 10 | app | com.figma.Desktop | work |
| 10 | app | com.tinyspeck.slackmacgap | work |
| 10 | app | com.apple.Terminal | work |
| 10 | app | com.googlecode.iterm2 | work |
| 20 | app | com.spotify.client | play |
| 20 | app | com.colliderli.iina | play |
| 20 | app | com.hnc.Discord | play |

No rule for `neutral` — it is the fallback.

**excluded_apps**
- `com.1password.1password` (sensitive)
- `com.apple.keychainaccess` (sensitive)
- `com.apple.systempreferences` (system)
- `com.apple.ActivityMonitor` (system)
- `com.apple.loginwindow` (system)
- `<self bundleId>` (self)

### 6.4 DB file location

```
~/Library/Application Support/WatchingYou/watching-you.sqlite
```

Created on first launch. `DatabaseManager` initializes the migrator and runs seeds (idempotent via `isSeeded`).

## 7. Tracking Engine

### 7.1 Polling loop (every 5s)

```
Timer fires
  └─ paused or developerMode? ─ yes ─▶ skip
  └─ idleSeconds() ≥ threshold? ─ yes ─▶ closePending(isIdle: true)
  └─ frontmost app excluded? ─ yes ─▶ closePending()
  └─ AX windowTitle (nil on failure, logged)
  └─ SessionRecorder.record(app, windowTitle)
```

### 7.2 `SessionRecorder.record()`

```swift
let current = fetchPendingSession()   // endTime IS NULL
if current?.bundleId == app.bundleId,
   current?.windowTitle == windowTitle {
    return                             // no-op
}
db.write { db in                       // atomic close+insert
    if let cur = current { closeSession(db, cur, endTime: .now) }
    let categoryId = ruleEngine.classify(bundleId: app.bundleId,
                                          windowTitle: windowTitle)
    insertSession(db, ...)
}
```

### 7.3 Lifecycle hooks (NSWorkspace notifications)

| Event | Action |
|---|---|
| `willSleepNotification` | close pending session |
| `screensDidLockNotification` | close pending session |
| `sessionDidResignActiveNotification` | close pending session |
| `applicationWillTerminate` | close pending session |
| `didWakeNotification` | next poll resumes naturally |

### 7.4 Crash recovery

On app launch, before starting the timer:

```swift
db.write { db in
    try Activity
        .filter(Column("endTime") == nil)
        .updateAll(db,
                   Column("endTime").set(to: Column("startTime") + 300),
                   Column("isIdle").set(to: 1))
}
```

→ Orphaned sessions get a 5-minute fallback duration marked as idle. Imprecise but bounded.

### 7.5 Permissions

- App launch → `AXIsProcessTrusted()`.
- If `false`: route to `PermissionsView`, tracker stays stopped.
- User grants in System Settings → polled re-check, tracker auto-starts.
- Runtime revocation → AX call fails → tracker pauses, menu-bar icon shows ⚠️.

### 7.6 Threading

| Concern | Thread |
|---|---|
| Timer + polling logic | Main run loop |
| `NSWorkspace` / AX calls | Main (required by APIs) |
| DB read/write | GRDB internal serial queue (`DatabasePool`) |
| ViewModel mutations | `@MainActor` |
| `RuleEngine` | Pure; any thread |

### 7.7 Error handling

| Failure | Handling |
|---|---|
| AX windowTitle fetch failed | Store `windowTitle = nil`, `os_log` warning. |
| DB write failed | Log + menu-bar ⚠️; retry on next poll. |
| Permission revoked at runtime | Pause tracker, surface in UI. |
| `bundleIdentifier == nil` (rare) | Skip this poll. |

## 8. UI

### 8.1 Menu-bar popover

```
●  Tracking                       [⏸]
─────────────────────────────────────
Today
▌ Work       2h 14m
▌ Play       0h 38m
▌ Neutral    0h 12m
─────────────────────────────────────
Open Dashboard            ⌘D
Settings…                 ⌘,
Quit Watching You         ⌘Q
```

`⏸` toggles `isPaused`. Status row turns ⚠️ when permission missing or tracker error.

### 8.2 Dashboard window

```
[<]  May 13, 2026 (Today)  [>]                    [Today]
─────────────────────────────────────────────────────────
[ WORK 2h 14m ]   [ PLAY 0h 38m ]   [ NEUTRAL 0h 12m ]

Top Apps
─────────────────────────────────────────────────────────
Xcode      ████████░░░░  1h 42m   work
Slack      ████░░░░░░░░  0h 32m   work
Safari     ███░░░░░░░░░  0h 28m   neutral
Spotify    ██░░░░░░░░░░  0h 18m   play

Unclassified (3)                          [Classify All ↓]
─────────────────────────────────────────────────────────
• Notion     12m   [ Work ▾ ]
• Telegram    8m   [ Play ▾ ]
• Notes       4m   [ Neutral ▾ ]
```

Quick-classify creates a new `rule` (priority 5, `isSeeded=0`, matchType `app`) and re-classifies all matching activities for the selected date.

### 8.3 Settings

| Section | Items |
|---|---|
| General | Pause tracking; Developer Mode toggle (auto-start placeholder = disabled in V1) |
| Tracking | Polling interval (3–30s) / Idle threshold (1–10min) |
| Categories | Edit `displayName` and `color` for the 3 system categories |
| Excluded Apps | Show current list + user add/remove |
| Data | Show DB file path, "Open in Finder" |

### 8.4 ViewModel pattern

`ValueObservation` from GRDB drives `@Published` properties:

```swift
@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var date: Date = Date()
    @Published var summary: DaySummary = .empty
    @Published var topApps: [AppUsage] = []
    @Published var unclassified: [AppUsage] = []

    private var cancellable: AnyCancellable?

    func subscribe() {
        let (start, end) = date.dayRange
        cancellable = ValueObservation
            .tracking { db in
                try DashboardQueries.summary(db, from: start, to: end)
            }
            .publisher(in: DatabaseManager.shared.dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] in self?.summary = $0 })
    }
}
```

## 9. Testing Strategy

| Layer | Approach |
|---|---|
| `RuleEngine.classify()` | TDD with XCTest. Inputs: bundleId, windowTitle. Expected: categoryId. |
| `SessionRecorder.record()` | TDD with XCTest + GRDB in-memory DB. Cases: no current, identical activity, app change, window change, excluded app, idle. |
| `DashboardQueries` | TDD with XCTest + fixtures. Verify summation across timezones / day boundaries. |
| `IdleDetector` thresholding | XCTest with injected time source. |
| `AppMonitor` / `WindowMonitor` | Manual QA against real OS APIs. Protocol abstraction exists for future swap. |
| Views / Snapshots | Skipped in V1 (YAGNI). |

## 10. Configuration & Build

- Xcode 16+
- Deployment target: macOS 13 (Ventura)
- Swift Package: `GRDB.swift` ≥ 6.0
- Bundle identifier: `ai.supahuman.watching-you` (placeholder, finalize before release)
- `Info.plist` keys:
  - `LSUIElement = YES`
  - `NSAppleEventsUsageDescription` (reserved for V2 browser tracking)

## 11. Open Risks

| Risk | Mitigation |
|---|---|
| AX permission UX confusing on first launch | Explicit `PermissionsView` with screenshot of System Settings panel |
| Polling drift on system sleep/wake | NSWorkspace notifications close pending sessions explicitly |
| GRDB learning overhead | Stay on simple `db.read` / `db.write` blocks; defer `Records` advanced features |
| Forgot to exclude self → app dominates ranking | Self-exclusion seeded at first launch using `Bundle.main.bundleIdentifier` |

## 12. Implementation Order (preview — full plan via `writing-plans` skill)

1. Phase 0: Hello-world `MenuBarExtra` app + Xcode setup
2. Phase 1: Project skeleton (folders, GRDB SPM, `LSUIElement`, `Info.plist`)
3. Phase 2: Data model + migration + seeds + CRUD smoke test
4. Phase 3: Tracking engine (AppMonitor → IdleDetector → SessionRecorder → ActivityTracker → permissions)
5. Phase 4: RuleEngine + quick-classify auto-rule
6. Phase 5: Menu-bar popover + Dashboard (today only)
7. Phase 6: Settings (categories edit, excluded apps, tracker params, developer mode)

Estimated 3–4 weeks at Swift-beginner pace.
