# Watching You V1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a personal-use macOS time-tracking app (`Watching You`) that auto-captures foreground app + window title every 5 seconds, classifies each session as `work` / `play` / `neutral`, and shows a daily summary in a menu-bar popover plus a dashboard window — with a release-ready data model.

**Architecture:** Single Xcode project. `Core` layer (Database / Models / Tracking / Classification / Queries / Settings) has zero UI dependency. `Features` layer (MenuBar / Dashboard / Onboarding / Settings) wraps `Core` via `@MainActor` ViewModels that subscribe to `GRDB ValueObservation`. `ActivityTracker` is a single shared instance owning a 5-second `Timer`; OS notifications (sleep/lock/wake) supplement polling. Permissions are loud (UI-surfaced), never silent.

**Tech Stack:** Swift 5.9+ · SwiftUI · `MenuBarExtra` · `NSWorkspace` / AX API / CGEventSource · GRDB.swift 6.x (SQLite) · XCTest · macOS 13+ deployment.

**Reference spec:** `docs/superpowers/specs/2026-05-13-watching-you-design.md`
**Reference backlog:** `docs/superpowers/specs/2026-05-13-watching-you-backlog.md`

---

## Execution Notes — XcodeGen + CLI (FULL AUTOMATION MODE)

**The project is bootstrapped via XcodeGen, not Xcode GUI.** This makes the entire pipeline scriptable. All subagents and humans use the same commands.

**Commands every task uses:**
```bash
# After adding/renaming any .swift file:
xcodegen generate

# Build:
xcodebuild -project WatchingYou.xcodeproj -scheme WatchingYou \
  -destination 'platform=macOS' -derivedDataPath build build

# Run all tests:
xcodebuild -project WatchingYou.xcodeproj -scheme WatchingYou \
  -destination 'platform=macOS' -derivedDataPath build test

# Run only one test class:
xcodebuild -project WatchingYou.xcodeproj -scheme WatchingYou \
  -destination 'platform=macOS' -derivedDataPath build \
  -only-testing:WatchingYouTests/SeedsTests test
```

**Source-of-truth files (committed to git):**
- `project.yml` — XcodeGen spec
- `WatchingYou/**/*.swift` — app source
- `WatchingYouTests/**/*.swift` — test source
- `.gitignore` excludes `*.xcodeproj/`, `build/`, `DerivedData/`

**What XcodeGen handles automatically (so we don't):**
- File → target inclusion (anything under `WatchingYou/` is in the app target)
- Test target linkage (`@testable import WatchingYou` works)
- GRDB Swift Package dependency
- `LSUIElement = YES`, bundle ID, deployment target, ad-hoc signing
- Generated `Info.plist` for the test target

**Task rewrite — Phase 0 and Phase 1.1, 1.2 are already done in commit `8b17210`.** The plan tasks below for those sections describe the equivalent manual Xcode flow for documentation; the actual implementation is the XcodeGen `project.yml`. Begin execution at **Task 1.3 (Date+DayRange.swift)**.

**Subagent guidelines:**
1. Write Swift files directly to the filesystem under `WatchingYou/...` or `WatchingYouTests/...`.
2. After creating new files, run `xcodegen generate` once to refresh `WatchingYou.xcodeproj`.
3. Build with `xcodebuild ... build`; run tests with `xcodebuild ... test` (or `-only-testing:` for a specific test).
4. Never edit `WatchingYou.xcodeproj/project.pbxproj` directly — it's regenerated. Edit `project.yml` if project settings need changes.
5. Commit after each task (the plan specifies the message).

---

## File Structure

```
WatchingYou.xcodeproj/                  # Xcode project file
WatchingYou/
├── WatchingYouApp.swift                # @main, MenuBarExtra + Window + Settings scenes
├── Core/
│   ├── Database/
│   │   ├── DatabaseManager.swift       # Shared DatabasePool, file location, init
│   │   ├── Migrations.swift            # DatabaseMigrator, schema v1
│   │   └── Seeds.swift                 # Idempotent inserts for categories/rules/excluded_apps
│   ├── Models/
│   │   ├── Activity.swift              # GRDB record + helpers
│   │   ├── Category.swift              # GRDB record
│   │   ├── Rule.swift                  # GRDB record + MatchType enum
│   │   ├── ExcludedApp.swift           # GRDB record + Reason enum
│   │   └── WebsiteVisit.swift          # GRDB record (V1 unused)
│   ├── Tracking/
│   │   ├── AppMonitor.swift            # Protocol + NSWorkspace impl
│   │   ├── WindowMonitor.swift         # Protocol + AX impl
│   │   ├── IdleDetector.swift          # Protocol + CGEventSource impl
│   │   ├── PermissionsManager.swift    # AX trust check + prompt + observation
│   │   ├── SessionRecorder.swift       # event → DB transaction, the core unit
│   │   └── ActivityTracker.swift       # Timer + orchestration + NSWorkspace hooks
│   ├── Classification/
│   │   └── RuleEngine.swift            # bundleId → categoryId via priority rules
│   ├── Queries/
│   │   └── DashboardQueries.swift      # day summary, top apps, unclassified
│   ├── Settings/
│   │   └── AppSettings.swift           # UserDefaults wrapper (Combine-friendly)
│   └── Support/
│       └── Date+DayRange.swift         # startOfDay / endOfDay helpers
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
├── Resources/
│   ├── Info.plist                      # LSUIElement = YES
│   └── WatchingYou.entitlements        # App Sandbox = NO (AX requires)
WatchingYouTests/
├── DatabaseTests/
│   ├── MigrationsTests.swift
│   └── SeedsTests.swift
├── ClassificationTests/
│   └── RuleEngineTests.swift
├── TrackingTests/
│   ├── IdleDetectorTests.swift
│   └── SessionRecorderTests.swift
└── QueriesTests/
    └── DashboardQueriesTests.swift
```

**Boundary rules (locked):**

- `Core/*` modules never `import SwiftUI` or `import AppKit` (except where strictly required: `AppMonitor`, `WindowMonitor`, `PermissionsManager`, `ActivityTracker`). Models / Database / Queries / Classification / Settings stay pure.
- `Features/*` Views never call GRDB directly. They read through ViewModels only.
- DB writes go through `DatabaseManager.shared.dbPool.write { }`. Never raw SQL strings outside `Migrations.swift` / `Seeds.swift`.

---

## Pre-Flight Checklist (do once before Task 0.1)

- [ ] Xcode 16+ installed (`xcodebuild -version` ≥ 16.0)
- [ ] Sign in to your Apple ID in Xcode (Settings → Accounts). Free account is fine for local dev.
- [ ] You can run `git --version` (Xcode bundles git; system git works too).

---

# Phase 0 — Xcode Project Bootstrap

**Goal of phase:** A buildable macOS app with a "Hello World" menu-bar icon. No business logic yet.

### Task 0.1: Create the Xcode project

**Files:**
- Create: `/Users/andykim/Documents/watching-you/WatchingYou.xcodeproj/` (generated by Xcode)
- Create: `/Users/andykim/Documents/watching-you/WatchingYou/WatchingYouApp.swift`

- [ ] **Step 1: Launch Xcode and start a new project**

In Xcode: `File → New → Project…`

- Template: **macOS → App**
- Click **Next**

- [ ] **Step 2: Fill in project metadata**

- Product Name: `WatchingYou`
- Team: your Apple ID (or "None")
- Organization Identifier: `ai.supahuman` (yields bundle ID `ai.supahuman.WatchingYou`)
- Interface: **SwiftUI**
- Language: **Swift**
- Storage: **None**
- Include Tests: **YES** (checked)
- Click **Next**

- [ ] **Step 3: Save into existing folder**

When the file dialog appears:
- Navigate to `/Users/andykim/Documents/watching-you/`
- **Uncheck** "Create Git repository on my Mac" (we already have one at the project root)
- Click **Create**

Xcode will place `WatchingYou.xcodeproj` and a `WatchingYou/` folder inside `watching-you/`.

- [ ] **Step 4: Set deployment target to macOS 13**

Click the blue project icon at the top of the file navigator → select the `WatchingYou` target → `General` tab → `Minimum Deployments` → set **macOS 13.0**.

- [ ] **Step 5: Build to verify**

`Product → Build` (⌘B). Expected: **Build Succeeded**.

- [ ] **Step 6: Commit**

```bash
cd /Users/andykim/Documents/watching-you
git add .
git commit -m "feat: bootstrap Xcode project (macOS 13, SwiftUI)"
```

---

### Task 0.2: Hello World menu-bar app

**Files:**
- Modify: `WatchingYou/WatchingYouApp.swift`

- [ ] **Step 1: Replace the generated app entrypoint**

Open `WatchingYou/WatchingYouApp.swift` and replace its entire contents with:

```swift
import SwiftUI

@main
struct WatchingYouApp: App {
    var body: some Scene {
        MenuBarExtra("Watching You", systemImage: "clock.fill") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Watching You")
                    .font(.headline)
                Divider()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .padding(12)
            .frame(width: 220)
        }
        .menuBarExtraStyle(.window)
    }
}
```

- [ ] **Step 2: Delete the auto-generated `ContentView.swift`**

In the file navigator, right-click `ContentView.swift` → `Delete` → `Move to Trash`. We don't need it — `MenuBarExtra` provides its own content.

- [ ] **Step 3: Run the app**

`Product → Run` (⌘R). Expected: a clock icon appears in the macOS menu bar. Click it — you see a popover with "Watching You" and a Quit button. Click Quit to terminate.

- [ ] **Step 4: Commit**

```bash
git add .
git commit -m "feat: hello-world MenuBarExtra with quit action"
```

---

### Task 0.3: Configure `LSUIElement` (no Dock icon)

**Files:**
- Modify: `WatchingYou` target's `Info` settings

- [ ] **Step 1: Set `Application is agent (UIElement)` to YES**

Click the blue project icon → `WatchingYou` target → `Info` tab → click `+` under "Custom macOS Application Target Properties" → add key `Application is agent (UIElement)` with type `Boolean` and value `YES`.

(Xcode stores this as `LSUIElement = true` in the generated `Info.plist`.)

- [ ] **Step 2: Run the app**

⌘R. Expected: clock icon still in menu bar, **no Dock icon** appears. Quit via the menu-bar popover.

- [ ] **Step 3: Commit**

```bash
git add .
git commit -m "feat: hide Dock icon via LSUIElement"
```

---

### Task 0.4: Disable App Sandbox (required for AX/NSWorkspace introspection)

**Files:**
- Modify: `WatchingYou/WatchingYou.entitlements` (auto-created)

- [ ] **Step 1: Disable App Sandbox**

Click the blue project icon → `WatchingYou` target → `Signing & Capabilities` tab → find the **App Sandbox** capability → click the small trash/X to **remove** it entirely.

> Why: a sandboxed app cannot read the frontmost app of other processes or use the Accessibility API on other apps. We accept the trade-off of not being App-Store-distributable; release will be via direct `.dmg`.

- [ ] **Step 2: Build and run**

⌘R. Expected: still works, menu-bar icon appears.

- [ ] **Step 3: Commit**

```bash
git add .
git commit -m "build: remove App Sandbox entitlement (AX cross-process access needed)"
```

---

# Phase 1 — Project Skeleton + Dependencies

**Goal of phase:** Folders set up, GRDB integrated, project compiles with new groups.

### Task 1.1: Create the folder/group structure

**Files:**
- Create: `WatchingYou/Core/{Database,Models,Tracking,Classification,Queries,Settings,Support}/.gitkeep`
- Create: `WatchingYou/Features/{MenuBar,Dashboard,Onboarding,Settings}/.gitkeep`
- Create: `WatchingYou/Resources/.gitkeep`

- [ ] **Step 1: Create the directories on disk**

```bash
cd /Users/andykim/Documents/watching-you/WatchingYou
mkdir -p Core/Database Core/Models Core/Tracking Core/Classification Core/Queries Core/Settings Core/Support
mkdir -p Features/MenuBar Features/Dashboard Features/Onboarding Features/Settings
mkdir -p Resources
touch Core/Database/.gitkeep Core/Models/.gitkeep Core/Tracking/.gitkeep Core/Classification/.gitkeep Core/Queries/.gitkeep Core/Settings/.gitkeep Core/Support/.gitkeep
touch Features/MenuBar/.gitkeep Features/Dashboard/.gitkeep Features/Onboarding/.gitkeep Features/Settings/.gitkeep Resources/.gitkeep
```

- [ ] **Step 2: Add the folders as Xcode groups**

In the Xcode file navigator: right-click the `WatchingYou` yellow folder → `Add Files to "WatchingYou"…` → select the `Core` and `Features` folders → check **Create groups** (not folder references) → **Add**.

- [ ] **Step 3: Build to confirm Xcode picked them up**

⌘B → Build Succeeded.

- [ ] **Step 4: Commit**

```bash
cd /Users/andykim/Documents/watching-you
git add .
git commit -m "chore: scaffold Core and Features folder structure"
```

---

### Task 1.2: Add GRDB.swift via Swift Package Manager

**Files:** Xcode project settings only.

- [ ] **Step 1: Add the package**

`File → Add Package Dependencies…` → paste URL: `https://github.com/groue/GRDB.swift` → set **Dependency Rule** to `Up to Next Major Version` from `6.0.0` → click **Add Package** → in the next dialog, ensure `GRDB` is added to the `WatchingYou` target → **Add Package**.

- [ ] **Step 2: Verify it resolves and builds**

⌘B → Build Succeeded. Expect a brief "Resolving Packages" spinner first.

- [ ] **Step 3: Commit**

```bash
git add .
git commit -m "build: add GRDB.swift 6.x dependency"
```

---

### Task 1.3: Wire Date+DayRange helper

**Files:**
- Create: `WatchingYou/Core/Support/Date+DayRange.swift`

- [ ] **Step 1: Add the file in Xcode**

Right-click the `Support` group → `New File…` → `Swift File` → name `Date+DayRange.swift` → ensure target `WatchingYou` is checked → Create.

- [ ] **Step 2: Implement**

```swift
import Foundation

extension Date {
    /// Returns the half-open interval [startOfDay, startOfDay + 1 day) for this date
    /// in the current calendar.
    var dayRange: (start: Date, end: Date) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: self)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        return (start, end)
    }
}
```

- [ ] **Step 3: Build**

⌘B → Build Succeeded.

- [ ] **Step 4: Commit**

```bash
git add .
git commit -m "feat: Date.dayRange helper"
```

---

# Phase 2 — Data Layer (Models, Migration, Seeds)

**Goal of phase:** Open the DB, apply schema v1, insert seed rows idempotently, prove with a unit test.

### Task 2.1: Category model

**Files:**
- Create: `WatchingYou/Core/Models/Category.swift`

- [ ] **Step 1: Create the file**

Right-click `Models` group → New File → Swift File → `Category.swift` → Create.

- [ ] **Step 2: Implement**

```swift
import Foundation
import GRDB

struct Category: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var uuid: String
    var key: String                 // 'work' | 'play' | 'neutral'
    var displayName: String
    var color: String               // hex like '#4CAF50'
    var sortOrder: Int
    var isSystem: Bool
    var createdAt: Date
}

extension Category: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "categories"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let uuid = Column(CodingKeys.uuid)
        static let key = Column(CodingKeys.key)
        static let displayName = Column(CodingKeys.displayName)
        static let color = Column(CodingKeys.color)
        static let sortOrder = Column(CodingKeys.sortOrder)
        static let isSystem = Column(CodingKeys.isSystem)
        static let createdAt = Column(CodingKeys.createdAt)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension Category {
    enum SystemKey {
        static let work = "work"
        static let play = "play"
        static let neutral = "neutral"
    }
}
```

- [ ] **Step 3: Build**

⌘B → Build Succeeded.

- [ ] **Step 4: Commit**

```bash
git add .
git commit -m "feat(model): Category"
```

---

### Task 2.2: Activity model

**Files:**
- Create: `WatchingYou/Core/Models/Activity.swift`

- [ ] **Step 1: Create the file** under `Models` group.

- [ ] **Step 2: Implement**

```swift
import Foundation
import GRDB

struct Activity: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var uuid: String
    var bundleId: String
    var appName: String
    var windowTitle: String?
    var startTime: Date
    var endTime: Date?
    var isIdle: Bool
    var categoryId: Int64?
    var createdAt: Date
}

extension Activity: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "activities"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let uuid = Column(CodingKeys.uuid)
        static let bundleId = Column(CodingKeys.bundleId)
        static let appName = Column(CodingKeys.appName)
        static let windowTitle = Column(CodingKeys.windowTitle)
        static let startTime = Column(CodingKeys.startTime)
        static let endTime = Column(CodingKeys.endTime)
        static let isIdle = Column(CodingKeys.isIdle)
        static let categoryId = Column(CodingKeys.categoryId)
        static let createdAt = Column(CodingKeys.createdAt)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(model): Activity"
```

---

### Task 2.3: Rule model

**Files:**
- Create: `WatchingYou/Core/Models/Rule.swift`

- [ ] **Step 1: Create file → Step 2: Implement**

```swift
import Foundation
import GRDB

enum RuleMatchType: String, Codable {
    case app                // V1: bundleId equality
    case windowTitle        // V2: substring/regex
    case domain             // V2: from website_visits
    case combination        // V2: app + windowTitle
}

struct Rule: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var uuid: String
    var priority: Int
    var matchType: RuleMatchType
    var pattern: String
    var categoryId: Int64
    var enabled: Bool
    var isSeeded: Bool
    var createdAt: Date
    var updatedAt: Date
}

extension Rule: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "rules"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let priority = Column(CodingKeys.priority)
        static let matchType = Column(CodingKeys.matchType)
        static let pattern = Column(CodingKeys.pattern)
        static let categoryId = Column(CodingKeys.categoryId)
        static let enabled = Column(CodingKeys.enabled)
        static let isSeeded = Column(CodingKeys.isSeeded)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(model): Rule + RuleMatchType"
```

---

### Task 2.4: ExcludedApp model

**Files:**
- Create: `WatchingYou/Core/Models/ExcludedApp.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import GRDB

enum ExclusionReason: String, Codable {
    case system, sensitive, `self`, user
}

struct ExcludedApp: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var bundleId: String
    var reason: ExclusionReason
    var createdAt: Date
}

extension ExcludedApp: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "excluded_apps"

    enum Columns {
        static let bundleId = Column(CodingKeys.bundleId)
        static let reason = Column(CodingKeys.reason)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(model): ExcludedApp + ExclusionReason"
```

---

### Task 2.5: WebsiteVisit model (V1: empty table, future-reserved)

**Files:**
- Create: `WatchingYou/Core/Models/WebsiteVisit.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import GRDB

struct WebsiteVisit: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var uuid: String
    var activityId: Int64
    var url: String
    var domain: String
    var title: String?
    var startTime: Date
    var endTime: Date?
}

extension WebsiteVisit: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "website_visits"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(model): WebsiteVisit (V1 unused, schema reserved for V2)"
```

---

### Task 2.6: Migrations (schema v1)

**Files:**
- Create: `WatchingYou/Core/Database/Migrations.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import GRDB

enum Migrations {
    static func registerAll(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v1") { db in
            try db.create(table: "categories") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.column("key", .text).notNull().unique()
                t.column("displayName", .text).notNull()
                t.column("color", .text).notNull()
                t.column("sortOrder", .integer).notNull()
                t.column("isSystem", .boolean).notNull()
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "rules") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.column("priority", .integer).notNull()
                t.column("matchType", .text).notNull()
                t.column("pattern", .text).notNull()
                t.column("categoryId", .integer)
                    .notNull()
                    .references("categories", onDelete: .restrict)
                t.column("enabled", .boolean).notNull().defaults(to: true)
                t.column("isSeeded", .boolean).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
            }

            try db.create(table: "excluded_apps") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("bundleId", .text).notNull().unique()
                t.column("reason", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "activities") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.column("bundleId", .text).notNull()
                t.column("appName", .text).notNull()
                t.column("windowTitle", .text)
                t.column("startTime", .datetime).notNull()
                t.column("endTime", .datetime)
                t.column("isIdle", .boolean).notNull().defaults(to: false)
                t.column("categoryId", .integer)
                    .references("categories", onDelete: .setNull)
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "website_visits") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("uuid", .text).notNull().unique()
                t.column("activityId", .integer)
                    .notNull()
                    .references("activities", onDelete: .cascade)
                t.column("url", .text).notNull()
                t.column("domain", .text).notNull()
                t.column("title", .text)
                t.column("startTime", .datetime).notNull()
                t.column("endTime", .datetime)
            }

            try db.create(index: "idx_activities_startTime",
                          on: "activities", columns: ["startTime"])
            try db.create(index: "idx_activities_bundleId_start",
                          on: "activities", columns: ["bundleId", "startTime"])
            try db.create(index: "idx_activities_category_start",
                          on: "activities", columns: ["categoryId", "startTime"])
            try db.create(index: "idx_activities_endTime_null",
                          on: "activities", columns: ["endTime"],
                          condition: Column("endTime") == nil)
            try db.create(index: "idx_rules_priority_enabled",
                          on: "rules", columns: ["priority", "enabled"])
            try db.create(index: "idx_website_visits_domain_start",
                          on: "website_visits", columns: ["domain", "startTime"])
        }
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(db): register migration v1 (5 tables + 6 indexes)"
```

---

### Task 2.7: DatabaseManager

**Files:**
- Create: `WatchingYou/Core/Database/DatabaseManager.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import GRDB

final class DatabaseManager {
    static let shared = try! DatabaseManager()

    let dbPool: DatabasePool

    /// - Parameter location: pass `.inMemory` for tests, `.onDisk` otherwise.
    init(location: Location = .onDisk) throws {
        switch location {
        case .inMemory:
            self.dbPool = try DatabasePool(path: ":memory:")
        case .onDisk:
            let url = try Self.databaseFileURL()
            self.dbPool = try DatabasePool(path: url.path)
        }

        var migrator = DatabaseMigrator()
        Migrations.registerAll(in: &migrator)
        try migrator.migrate(dbPool)
    }

    enum Location {
        case inMemory
        case onDisk
    }

    static func databaseFileURL() throws -> URL {
        let fm = FileManager.default
        let support = try fm.url(for: .applicationSupportDirectory,
                                  in: .userDomainMask,
                                  appropriateFor: nil,
                                  create: true)
        let dir = support.appendingPathComponent("WatchingYou", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("watching-you.sqlite")
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(db): DatabaseManager with on-disk + in-memory modes"
```

---

### Task 2.8: Seeds (idempotent inserts) + tests

**Files:**
- Create: `WatchingYou/Core/Database/Seeds.swift`
- Create: `WatchingYouTests/DatabaseTests/SeedsTests.swift`

- [ ] **Step 1: Write the failing test first**

In Xcode: right-click the `WatchingYouTests` group → New Group → `DatabaseTests`. Right-click that → New File → Swift File → `SeedsTests.swift`. **Target membership: `WatchingYouTests` only** (uncheck the main app).

```swift
import XCTest
import GRDB
@testable import WatchingYou

final class SeedsTests: XCTestCase {
    var db: DatabaseManager!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
    }

    func test_runSeeds_insertsThreeCategories() throws {
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        let rows = try db.dbPool.read { try Category.fetchAll($0) }
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(Set(rows.map(\.key)), ["work", "play", "neutral"])
    }

    func test_runSeeds_isIdempotent() throws {
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        let cats = try db.dbPool.read { try Category.fetchAll($0) }
        let rules = try db.dbPool.read { try Rule.fetchAll($0) }
        let excluded = try db.dbPool.read { try ExcludedApp.fetchAll($0) }
        XCTAssertEqual(cats.count, 3)
        XCTAssertEqual(rules.count, 10)
        XCTAssertEqual(excluded.count, 6)
    }

    func test_runSeeds_includesSelfBundleIdInExcluded() throws {
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.WatchingYou")
        let excluded = try db.dbPool.read { try ExcludedApp.fetchAll($0) }
        XCTAssertTrue(excluded.contains { $0.bundleId == "ai.supahuman.WatchingYou"
                                          && $0.reason == .self })
    }
}
```

- [ ] **Step 2: Run the test — expect FAIL ("Cannot find 'Seeds' in scope")**

⌘U (or `Product → Test`). Expected: build error for `Seeds`.

- [ ] **Step 3: Implement `Seeds.swift`**

In `Core/Database/` group, create `Seeds.swift`:

```swift
import Foundation
import GRDB

enum Seeds {
    static func run(in dbPool: DatabasePool, selfBundleId: String) throws {
        try dbPool.write { db in
            try seedCategories(db)
            try seedRules(db)
            try seedExcludedApps(db, selfBundleId: selfBundleId)
        }
    }

    private static func seedCategories(_ db: Database) throws {
        let now = Date()
        let defaults: [(key: String, name: String, color: String, order: Int)] = [
            ("work",    "Work",    "#4CAF50", 0),
            ("play",    "Play",    "#FF9800", 1),
            ("neutral", "Neutral", "#9E9E9E", 2),
        ]
        for d in defaults {
            let exists = try Category
                .filter(Category.Columns.key == d.key)
                .fetchCount(db) > 0
            if exists { continue }
            var row = Category(id: nil,
                               uuid: UUID().uuidString,
                               key: d.key,
                               displayName: d.name,
                               color: d.color,
                               sortOrder: d.order,
                               isSystem: true,
                               createdAt: now)
            try row.insert(db)
        }
    }

    private static func seedRules(_ db: Database) throws {
        let now = Date()

        let workId = try Category
            .filter(Category.Columns.key == Category.SystemKey.work)
            .fetchOne(db)!.id!
        let playId = try Category
            .filter(Category.Columns.key == Category.SystemKey.play)
            .fetchOne(db)!.id!

        let defaults: [(priority: Int, bundleId: String, categoryId: Int64)] = [
            (10, "com.apple.dt.Xcode",            workId),
            (10, "com.microsoft.VSCode",          workId),
            (10, "com.todesktop.230313mzl4w4u92", workId),  // Cursor
            (10, "com.figma.Desktop",             workId),
            (10, "com.tinyspeck.slackmacgap",     workId),
            (10, "com.apple.Terminal",            workId),
            (10, "com.googlecode.iterm2",         workId),
            (20, "com.spotify.client",            playId),
            (20, "com.colliderli.iina",           playId),
            (20, "com.hnc.Discord",               playId),
        ]
        for d in defaults {
            let exists = try Rule
                .filter(Rule.Columns.pattern == d.bundleId)
                .filter(Rule.Columns.isSeeded == true)
                .fetchCount(db) > 0
            if exists { continue }
            var row = Rule(id: nil,
                           uuid: UUID().uuidString,
                           priority: d.priority,
                           matchType: .app,
                           pattern: d.bundleId,
                           categoryId: d.categoryId,
                           enabled: true,
                           isSeeded: true,
                           createdAt: now,
                           updatedAt: now)
            try row.insert(db)
        }
    }

    private static func seedExcludedApps(_ db: Database, selfBundleId: String) throws {
        let now = Date()
        let defaults: [(bundleId: String, reason: ExclusionReason)] = [
            ("com.1password.1password",      .sensitive),
            ("com.apple.keychainaccess",     .sensitive),
            ("com.apple.systempreferences",  .system),
            ("com.apple.ActivityMonitor",    .system),
            ("com.apple.loginwindow",        .system),
            (selfBundleId,                   .self),
        ]
        for d in defaults {
            let exists = try ExcludedApp
                .filter(ExcludedApp.Columns.bundleId == d.bundleId)
                .fetchCount(db) > 0
            if exists { continue }
            var row = ExcludedApp(id: nil,
                                  bundleId: d.bundleId,
                                  reason: d.reason,
                                  createdAt: now)
            try row.insert(db)
        }
    }
}
```

- [ ] **Step 4: Run tests — expect PASS**

⌘U. Expected: 3 green tests in `SeedsTests`.

- [ ] **Step 5: Commit**

```bash
git add .
git commit -m "feat(db): idempotent seed data (3 categories, 10 rules, 6 excluded apps)"
```

---

### Task 2.9: Wire seeds into DatabaseManager init

**Files:**
- Modify: `WatchingYou/Core/Database/DatabaseManager.swift`

- [ ] **Step 1: Add a seeding hook**

Replace the `init(location:)` body with:

```swift
init(location: Location = .onDisk) throws {
    switch location {
    case .inMemory:
        self.dbPool = try DatabasePool(path: ":memory:")
    case .onDisk:
        let url = try Self.databaseFileURL()
        self.dbPool = try DatabasePool(path: url.path)
    }

    var migrator = DatabaseMigrator()
    Migrations.registerAll(in: &migrator)
    try migrator.migrate(dbPool)

    // Seeds only run automatically for on-disk DBs. Tests call Seeds.run() explicitly.
    if case .onDisk = location {
        let selfId = Bundle.main.bundleIdentifier ?? "ai.supahuman.WatchingYou"
        try Seeds.run(in: dbPool, selfBundleId: selfId)
    }
}
```

- [ ] **Step 2: Build**

⌘B → Build Succeeded.

- [ ] **Step 3: Smoke-test by running the app**

⌘R. The first launch will create the DB and seed it. Quit. Verify the file exists:

```bash
ls -la "$HOME/Library/Application Support/WatchingYou/"
```

Expected output: `watching-you.sqlite` (non-zero size).

- [ ] **Step 4: Commit**

```bash
git add .
git commit -m "feat(db): auto-seed on-disk DB during DatabaseManager init"
```

---

# Phase 3 — Tracking Engine

**Goal of phase:** With permissions granted, `activities` rows accumulate as the user works. NSWorkspace notifications close pending sessions on sleep/lock. Crash recovery handles orphans.

### Task 3.1: AppMonitor protocol + NSWorkspace implementation

**Files:**
- Create: `WatchingYou/Core/Tracking/AppMonitor.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import AppKit

struct ActiveApp: Equatable {
    let bundleId: String
    let name: String
    let pid: pid_t
}

protocol AppMonitoring {
    func currentApp() -> ActiveApp?
}

final class AppMonitor: AppMonitoring {
    func currentApp() -> ActiveApp? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleId = app.bundleIdentifier else {
            return nil
        }
        return ActiveApp(
            bundleId: bundleId,
            name: app.localizedName ?? "Unknown",
            pid: app.processIdentifier
        )
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(tracking): AppMonitor via NSWorkspace.frontmostApplication"
```

---

### Task 3.2: IdleDetector (with injectable time source) + tests

**Files:**
- Create: `WatchingYou/Core/Tracking/IdleDetector.swift`
- Create: `WatchingYouTests/TrackingTests/IdleDetectorTests.swift`

- [ ] **Step 1: Failing test**

Create `WatchingYouTests/TrackingTests/IdleDetectorTests.swift`:

```swift
import XCTest
@testable import WatchingYou

final class IdleDetectorTests: XCTestCase {
    func test_isIdle_returnsTrue_whenSecondsExceedThreshold() {
        let detector = IdleDetector(provider: { 200 })
        XCTAssertTrue(detector.isIdle(threshold: 180))
    }

    func test_isIdle_returnsFalse_whenSecondsBelowThreshold() {
        let detector = IdleDetector(provider: { 5 })
        XCTAssertFalse(detector.isIdle(threshold: 180))
    }

    func test_isIdle_returnsFalse_whenExactlyAtThreshold() {
        // Threshold is "strictly greater than" — exactly at threshold is not idle yet
        let detector = IdleDetector(provider: { 180 })
        XCTAssertFalse(detector.isIdle(threshold: 180))
    }
}
```

- [ ] **Step 2: Run — expect FAIL** (`Cannot find 'IdleDetector' in scope`).

- [ ] **Step 3: Implement**

Create `WatchingYou/Core/Tracking/IdleDetector.swift`:

```swift
import Foundation
import CoreGraphics

protocol IdleDetecting {
    func idleSeconds() -> TimeInterval
    func isIdle(threshold: TimeInterval) -> Bool
}

final class IdleDetector: IdleDetecting {
    private let provider: () -> TimeInterval

    /// - Parameter provider: returns seconds since last user input. Defaults to CGEventSource.
    init(provider: @escaping () -> TimeInterval = IdleDetector.systemIdleSeconds) {
        self.provider = provider
    }

    func idleSeconds() -> TimeInterval { provider() }

    func isIdle(threshold: TimeInterval) -> Bool { provider() > threshold }

    static func systemIdleSeconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .init(~0))
    }
}
```

- [ ] **Step 4: Run — expect PASS**.

- [ ] **Step 5: Commit**

```bash
git add .
git commit -m "feat(tracking): IdleDetector with injectable provider"
```

---

### Task 3.3: PermissionsManager (Accessibility trust check)

**Files:**
- Create: `WatchingYou/Core/Tracking/PermissionsManager.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import ApplicationServices

enum PermissionStatus: Equatable {
    case granted
    case denied
}

@MainActor
final class PermissionsManager: ObservableObject {
    @Published private(set) var accessibility: PermissionStatus = .denied

    init() {
        refresh()
    }

    func refresh() {
        accessibility = AXIsProcessTrusted() ? .granted : .denied
    }

    /// Prompts the user and opens System Settings → Privacy → Accessibility.
    func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(opts as CFDictionary)
    }

    /// Poll-based: call from a Timer to detect grant after the user returns from settings.
    @discardableResult
    func pollAndUpdate() -> PermissionStatus {
        let newStatus: PermissionStatus = AXIsProcessTrusted() ? .granted : .denied
        if newStatus != accessibility {
            accessibility = newStatus
        }
        return newStatus
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(tracking): PermissionsManager (AX trust check + observable status)"
```

---

### Task 3.4: WindowMonitor (AX API)

**Files:**
- Create: `WatchingYou/Core/Tracking/WindowMonitor.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import ApplicationServices

protocol WindowMonitoring {
    func windowTitle(forPID pid: pid_t) -> String?
}

final class WindowMonitor: WindowMonitoring {
    func windowTitle(forPID pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)

        var focusedWindow: CFTypeRef?
        let windowResult = AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedWindowAttribute as CFString,
            &focusedWindow
        )
        guard windowResult == .success,
              let windowRef = focusedWindow else {
            return nil
        }
        let window = windowRef as! AXUIElement

        var title: CFTypeRef?
        let titleResult = AXUIElementCopyAttributeValue(
            window,
            kAXTitleAttribute as CFString,
            &title
        )
        guard titleResult == .success,
              let titleStr = title as? String,
              !titleStr.isEmpty else {
            return nil
        }
        return titleStr
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(tracking): WindowMonitor via AX focused window title"
```

---

### Task 3.5: SessionRecorder + comprehensive tests (TDD)

**Files:**
- Create: `WatchingYou/Core/Tracking/SessionRecorder.swift`
- Create: `WatchingYouTests/TrackingTests/SessionRecorderTests.swift`

- [ ] **Step 1: Failing tests**

```swift
import XCTest
import GRDB
@testable import WatchingYou

final class SessionRecorderTests: XCTestCase {
    var db: DatabaseManager!
    var recorder: SessionRecorder!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        let workId = try db.dbPool.read {
            try Category.filter(Category.Columns.key == "work").fetchOne($0)
        }!.id!
        let neutralId = try db.dbPool.read {
            try Category.filter(Category.Columns.key == "neutral").fetchOne($0)
        }!.id!
        let classifier: (String, String?) -> Int64? = { bundleId, _ in
            bundleId == "com.apple.dt.Xcode" ? workId : neutralId
        }
        recorder = SessionRecorder(dbPool: db.dbPool, classify: classifier)
    }

    private func activeApp(_ bundleId: String) -> ActiveApp {
        ActiveApp(bundleId: bundleId, name: bundleId, pid: 1)
    }

    func test_record_createsFirstSession_whenNoneExists() throws {
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "ContentView.swift",
                            now: Date())
        let rows = try db.dbPool.read { try Activity.fetchAll($0) }
        XCTAssertEqual(rows.count, 1)
        XCTAssertNil(rows[0].endTime)
        XCTAssertEqual(rows[0].bundleId, "com.apple.dt.Xcode")
        XCTAssertEqual(rows[0].windowTitle, "ContentView.swift")
    }

    func test_record_isNoop_whenSameAppAndWindow() throws {
        let t = Date()
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "ContentView.swift", now: t)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "ContentView.swift",
                            now: t.addingTimeInterval(5))
        let rows = try db.dbPool.read { try Activity.fetchAll($0) }
        XCTAssertEqual(rows.count, 1)
        XCTAssertNil(rows[0].endTime)
    }

    func test_record_closesPreviousAndOpensNew_whenAppChanges() throws {
        let t0 = Date()
        let t1 = t0.addingTimeInterval(10)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "A.swift", now: t0)
        try recorder.record(app: activeApp("com.spotify.client"),
                            windowTitle: nil, now: t1)
        let rows = try db.dbPool.read {
            try Activity.order(Activity.Columns.id).fetchAll($0)
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].endTime, t1)
        XCTAssertNil(rows[1].endTime)
    }

    func test_record_closesPreviousAndOpensNew_whenWindowTitleChanges() throws {
        let t0 = Date()
        let t1 = t0.addingTimeInterval(5)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "A.swift", now: t0)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "B.swift", now: t1)
        let rows = try db.dbPool.read {
            try Activity.order(Activity.Columns.id).fetchAll($0)
        }
        XCTAssertEqual(rows.count, 2)
    }

    func test_closePending_marksIdle_andLeavesNoOpenSession() throws {
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "A.swift", now: Date())
        try recorder.closePending(now: Date().addingTimeInterval(60), isIdle: true)
        let pending = try db.dbPool.read {
            try Activity.filter(Activity.Columns.endTime == nil).fetchCount($0)
        }
        XCTAssertEqual(pending, 0)
        let idle = try db.dbPool.read {
            try Activity.filter(Activity.Columns.isIdle == true).fetchCount($0)
        }
        XCTAssertEqual(idle, 1)
    }

    func test_cleanupOrphaned_setsFallbackEndTime() throws {
        let t0 = Date(timeIntervalSinceReferenceDate: 100_000)
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: "A.swift", now: t0)
        // Simulate crash: pending session exists. Now run cleanup.
        try recorder.cleanupOrphaned()
        let rows = try db.dbPool.read { try Activity.fetchAll($0) }
        XCTAssertEqual(rows.count, 1)
        let r = rows[0]
        XCTAssertNotNil(r.endTime)
        XCTAssertEqual(r.endTime, r.startTime.addingTimeInterval(300))
        XCTAssertTrue(r.isIdle)
    }

    func test_record_classifiesNewSession() throws {
        try recorder.record(app: activeApp("com.apple.dt.Xcode"),
                            windowTitle: nil, now: Date())
        let r = try db.dbPool.read { try Activity.fetchOne($0) }!
        let workId = try db.dbPool.read {
            try Category.filter(Category.Columns.key == "work").fetchOne($0)
        }!.id!
        XCTAssertEqual(r.categoryId, workId)
    }
}
```

- [ ] **Step 2: Run — expect FAIL** (`Cannot find 'SessionRecorder' in scope`).

- [ ] **Step 3: Implement**

```swift
import Foundation
import GRDB

final class SessionRecorder {
    private let dbPool: DatabasePool
    private let classify: (String, String?) -> Int64?

    init(dbPool: DatabasePool, classify: @escaping (String, String?) -> Int64?) {
        self.dbPool = dbPool
        self.classify = classify
    }

    func record(app: ActiveApp, windowTitle: String?, now: Date = Date()) throws {
        try dbPool.write { db in
            let current = try Activity
                .filter(Activity.Columns.endTime == nil)
                .fetchOne(db)

            if let cur = current,
               cur.bundleId == app.bundleId,
               cur.windowTitle == windowTitle {
                return
            }

            if var cur = current {
                cur.endTime = now
                try cur.update(db)
            }

            var row = Activity(
                id: nil,
                uuid: UUID().uuidString,
                bundleId: app.bundleId,
                appName: app.name,
                windowTitle: windowTitle,
                startTime: now,
                endTime: nil,
                isIdle: false,
                categoryId: self.classify(app.bundleId, windowTitle),
                createdAt: now
            )
            try row.insert(db)
        }
    }

    func closePending(now: Date = Date(), isIdle: Bool = false) throws {
        try dbPool.write { db in
            guard var cur = try Activity
                .filter(Activity.Columns.endTime == nil)
                .fetchOne(db) else { return }
            cur.endTime = now
            cur.isIdle = isIdle
            try cur.update(db)
        }
    }

    /// Closes any orphaned sessions left by a previous crash with a 5-minute fallback.
    func cleanupOrphaned() throws {
        try dbPool.write { db in
            let pending = try Activity
                .filter(Activity.Columns.endTime == nil)
                .fetchAll(db)
            for var row in pending {
                row.endTime = row.startTime.addingTimeInterval(300)
                row.isIdle = true
                try row.update(db)
            }
        }
    }
}
```

- [ ] **Step 4: Run — expect ALL TESTS PASS**.

- [ ] **Step 5: Commit**

```bash
git add .
git commit -m "feat(tracking): SessionRecorder (atomic close+insert, idle, orphan cleanup)"
```

---

### Task 3.6: ActivityTracker (orchestrator + Timer + NSWorkspace hooks)

**Files:**
- Create: `WatchingYou/Core/Tracking/ActivityTracker.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import AppKit
import Combine
import GRDB

@MainActor
final class ActivityTracker: ObservableObject {
    static let shared: ActivityTracker = {
        ActivityTracker(
            dbPool: DatabaseManager.shared.dbPool,
            appMonitor: AppMonitor(),
            windowMonitor: WindowMonitor(),
            idleDetector: IdleDetector(),
            permissions: PermissionsManager()
        )
    }()

    enum Status: Equatable {
        case stopped
        case running
        case pausedByUser
        case pausedNoPermission
        case pausedDeveloperMode
        case error(String)
    }

    @Published private(set) var status: Status = .stopped
    @Published var isPaused: Bool = false {
        didSet { updateStatus() }
    }
    @Published var developerMode: Bool = false {
        didSet { updateStatus() }
    }

    let permissions: PermissionsManager

    private let dbPool: DatabasePool
    private let appMonitor: AppMonitoring
    private let windowMonitor: WindowMonitoring
    private let idleDetector: IdleDetecting
    private let recorder: SessionRecorder

    private var pollTimer: Timer?
    private var permissionTimer: Timer?
    private var notificationTokens: [NSObjectProtocol] = []

    var pollingInterval: TimeInterval = 5.0
    var idleThreshold: TimeInterval = 180.0

    init(dbPool: DatabasePool,
         appMonitor: AppMonitoring,
         windowMonitor: WindowMonitoring,
         idleDetector: IdleDetecting,
         permissions: PermissionsManager) {
        self.dbPool = dbPool
        self.appMonitor = appMonitor
        self.windowMonitor = windowMonitor
        self.idleDetector = idleDetector
        self.permissions = permissions
        self.recorder = SessionRecorder(
            dbPool: dbPool,
            classify: { _, _ in nil }   // wired in Phase 4
        )
    }

    func start() {
        do {
            try recorder.cleanupOrphaned()
        } catch {
            status = .error("Cleanup failed: \(error.localizedDescription)")
            return
        }

        subscribeToWorkspaceNotifications()
        schedulePolling()
        schedulePermissionCheck()
        updateStatus()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        permissionTimer?.invalidate()
        permissionTimer = nil
        notificationTokens.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        notificationTokens.removeAll()
        try? recorder.closePending()
        status = .stopped
    }

    // MARK: - Status

    private func updateStatus() {
        if pollTimer == nil { status = .stopped; return }
        if developerMode { status = .pausedDeveloperMode; return }
        if isPaused { status = .pausedByUser; return }
        if permissions.accessibility != .granted { status = .pausedNoPermission; return }
        status = .running
    }

    // MARK: - Polling

    private func schedulePolling() {
        pollTimer = Timer.scheduledTimer(
            withTimeInterval: pollingInterval,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(pollTimer!, forMode: .common)
    }

    private func schedulePermissionCheck() {
        permissionTimer = Timer.scheduledTimer(
            withTimeInterval: 2.0,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                self?.permissions.pollAndUpdate()
                self?.updateStatus()
            }
        }
    }

    func tick() {
        guard !developerMode, !isPaused else { return }
        guard permissions.accessibility == .granted else { return }

        if idleDetector.isIdle(threshold: idleThreshold) {
            try? recorder.closePending(isIdle: true)
            return
        }

        guard let app = appMonitor.currentApp() else { return }

        do {
            if try isExcluded(bundleId: app.bundleId) {
                try recorder.closePending()
                return
            }
        } catch {
            status = .error("Exclusion check failed: \(error.localizedDescription)")
            return
        }

        let title = windowMonitor.windowTitle(forPID: app.pid)

        do {
            try recorder.record(app: app, windowTitle: title)
        } catch {
            status = .error("Record failed: \(error.localizedDescription)")
        }
    }

    private func isExcluded(bundleId: String) throws -> Bool {
        try dbPool.read { db in
            try ExcludedApp
                .filter(ExcludedApp.Columns.bundleId == bundleId)
                .fetchCount(db) > 0
        }
    }

    // MARK: - Workspace notifications

    private func subscribeToWorkspaceNotifications() {
        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        for name in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                try? self?.recorder.closePending()
            }
            notificationTokens.append(token)
        }
        let wakeToken = nc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in /* next tick handles it */ }
        notificationTokens.append(wakeToken)
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(tracking): ActivityTracker (Timer + NSWorkspace hooks + status)"
```

---

### Task 3.7: Onboarding PermissionsView

**Files:**
- Create: `WatchingYou/Features/Onboarding/PermissionsView.swift`

- [ ] **Step 1 → 2:**

```swift
import SwiftUI

struct PermissionsView: View {
    @ObservedObject var permissions: PermissionsManager

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "lock.shield")
                .font(.system(size: 36))
                .foregroundStyle(.tint)

            Text("Watching You needs Accessibility access")
                .font(.title2)
                .bold()

            Text("This lets the app see which application is currently active and read its window title. Without it, tracking cannot run.")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Text("How to enable")
                    .font(.headline)
                Text("1. Click **Open System Settings** below.")
                Text("2. Find **WatchingYou** in the list and toggle it ON.")
                Text("3. Return here — tracking starts automatically.")
            }
            .padding(.top, 4)

            HStack {
                Button("Open System Settings") {
                    permissions.requestAccessibility()
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .keyboardShortcut(.defaultAction)

                Button("Refresh status") {
                    permissions.refresh()
                }
            }

            HStack {
                Circle()
                    .fill(permissions.accessibility == .granted ? .green : .orange)
                    .frame(width: 10, height: 10)
                Text(permissions.accessibility == .granted ? "Granted" : "Not granted")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(onboarding): PermissionsView with deep-link to System Settings"
```

---

### Task 3.8: Wire tracker into the app entrypoint

**Files:**
- Modify: `WatchingYou/WatchingYouApp.swift`

- [ ] **Step 1: Replace `WatchingYouApp.swift` contents**

```swift
import SwiftUI

@main
struct WatchingYouApp: App {
    @StateObject private var tracker = ActivityTracker.shared

    var body: some Scene {
        MenuBarExtra("Watching You", systemImage: menuBarSymbol) {
            MinimalMenuBarView(tracker: tracker)
        }
        .menuBarExtraStyle(.window)

        WindowGroup("Permissions", id: "permissions") {
            PermissionsView(permissions: tracker.permissions)
        }
        .defaultSize(width: 460, height: 360)
    }

    private var menuBarSymbol: String {
        switch tracker.status {
        case .running: return "clock.fill"
        case .pausedByUser, .pausedDeveloperMode: return "pause.circle.fill"
        case .pausedNoPermission: return "exclamationmark.triangle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .stopped: return "clock"
        }
    }
}

struct MinimalMenuBarView: View {
    @ObservedObject var tracker: ActivityTracker
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Watching You").font(.headline)
                Spacer()
                Text(statusLabel).font(.caption).foregroundStyle(.secondary)
            }
            Divider()

            if tracker.permissions.accessibility != .granted {
                Button("Grant Accessibility Permission") {
                    openWindow(id: "permissions")
                }
            } else {
                Button(tracker.isPaused ? "Resume Tracking" : "Pause Tracking") {
                    tracker.isPaused.toggle()
                }
            }

            Button("Quit") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 240)
        .onAppear { tracker.start() }
    }

    private var statusLabel: String {
        switch tracker.status {
        case .running: return "Tracking"
        case .pausedByUser: return "Paused"
        case .pausedDeveloperMode: return "Dev mode"
        case .pausedNoPermission: return "Needs permission"
        case .stopped: return "Stopped"
        case .error(let msg): return "Error: \(msg)"
        }
    }
}
```

- [ ] **Step 2: Run the app**

⌘R. On first launch:
- Menu-bar shows ⚠️ icon (permission missing).
- Click → click "Grant Accessibility Permission" → System Settings opens.
- Toggle WatchingYou ON, return — within 2 seconds status changes to "Tracking".
- Switch between apps — verify rows appear:

```bash
sqlite3 "$HOME/Library/Application Support/WatchingYou/watching-you.sqlite" \
  "SELECT id, bundleId, windowTitle, startTime, endTime FROM activities ORDER BY id DESC LIMIT 5;"
```

Expect recent activity rows with `endTime` populated for closed sessions.

- [ ] **Step 3: Commit**

```bash
git add .
git commit -m "feat(app): wire ActivityTracker + onboarding into MenuBarExtra"
```

---

# Phase 4 — Classification

**Goal of phase:** Activities get a `categoryId` assigned at insert time based on seeded rules. Quick-classify creates new rules.

### Task 4.1: RuleEngine + tests (TDD)

**Files:**
- Create: `WatchingYou/Core/Classification/RuleEngine.swift`
- Create: `WatchingYouTests/ClassificationTests/RuleEngineTests.swift`

- [ ] **Step 1: Failing test**

```swift
import XCTest
import GRDB
@testable import WatchingYou

final class RuleEngineTests: XCTestCase {
    var db: DatabaseManager!
    var engine: RuleEngine!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        engine = RuleEngine(dbPool: db.dbPool)
    }

    private func categoryId(for key: String) throws -> Int64 {
        try db.dbPool.read {
            try Category.filter(Category.Columns.key == key).fetchOne($0)!.id!
        }
    }

    func test_classify_returnsWork_forSeededXcode() throws {
        let id = engine.classify(bundleId: "com.apple.dt.Xcode", windowTitle: nil)
        XCTAssertEqual(id, try categoryId(for: "work"))
    }

    func test_classify_returnsPlay_forSeededSpotify() throws {
        let id = engine.classify(bundleId: "com.spotify.client", windowTitle: nil)
        XCTAssertEqual(id, try categoryId(for: "play"))
    }

    func test_classify_returnsNeutral_forUnknownApp() throws {
        let id = engine.classify(bundleId: "com.example.unknown", windowTitle: nil)
        XCTAssertEqual(id, try categoryId(for: "neutral"))
    }

    func test_classify_disabledRule_isIgnored() throws {
        try db.dbPool.write { db in
            try db.execute(sql: "UPDATE rules SET enabled = 0 WHERE pattern = ?",
                           arguments: ["com.apple.dt.Xcode"])
        }
        let id = engine.classify(bundleId: "com.apple.dt.Xcode", windowTitle: nil)
        XCTAssertEqual(id, try categoryId(for: "neutral"))
    }

    func test_classify_lowerPriorityWins() throws {
        let neutralId = try categoryId(for: "neutral")
        try db.dbPool.write { db in
            // Add a higher-priority (lower number) override rule for Xcode → neutral
            var rule = Rule(id: nil,
                            uuid: UUID().uuidString,
                            priority: 1,
                            matchType: .app,
                            pattern: "com.apple.dt.Xcode",
                            categoryId: neutralId,
                            enabled: true,
                            isSeeded: false,
                            createdAt: Date(),
                            updatedAt: Date())
            try rule.insert(db)
        }
        let id = engine.classify(bundleId: "com.apple.dt.Xcode", windowTitle: nil)
        XCTAssertEqual(id, neutralId)
    }
}
```

- [ ] **Step 2: Run — expect FAIL**.

- [ ] **Step 3: Implement**

```swift
import Foundation
import GRDB

final class RuleEngine {
    private let dbPool: DatabasePool

    init(dbPool: DatabasePool) {
        self.dbPool = dbPool
    }

    /// V1: bundleId equality match on enabled rules, lowest priority wins.
    /// Falls back to the `neutral` category if no rule matches.
    func classify(bundleId: String, windowTitle: String?) -> Int64? {
        do {
            return try dbPool.read { db -> Int64? in
                if let matched = try Rule
                    .filter(Rule.Columns.enabled == true)
                    .filter(Rule.Columns.matchType == RuleMatchType.app.rawValue)
                    .filter(Rule.Columns.pattern == bundleId)
                    .order(Rule.Columns.priority)
                    .fetchOne(db) {
                    return matched.categoryId
                }
                return try Category
                    .filter(Category.Columns.key == Category.SystemKey.neutral)
                    .fetchOne(db)?.id
            }
        } catch {
            return nil
        }
    }
}
```

- [ ] **Step 4: Run — all tests PASS**.

- [ ] **Step 5: Commit**

```bash
git add .
git commit -m "feat(classification): RuleEngine (priority + enabled + neutral fallback)"
```

---

### Task 4.2: Wire RuleEngine into ActivityTracker / SessionRecorder

**Files:**
- Modify: `WatchingYou/Core/Tracking/ActivityTracker.swift`

- [ ] **Step 1: Replace the `recorder` initialization in `init`**

Find this line in `ActivityTracker.init`:

```swift
self.recorder = SessionRecorder(
    dbPool: dbPool,
    classify: { _, _ in nil }   // wired in Phase 4
)
```

Replace with:

```swift
let engine = RuleEngine(dbPool: dbPool)
self.recorder = SessionRecorder(
    dbPool: dbPool,
    classify: { bundleId, title in
        engine.classify(bundleId: bundleId, windowTitle: title)
    }
)
```

- [ ] **Step 2: Build → ⌘R → switch apps → verify categoryId is populated**

```bash
sqlite3 "$HOME/Library/Application Support/WatchingYou/watching-you.sqlite" \
  "SELECT bundleId, categoryId FROM activities ORDER BY id DESC LIMIT 5;"
```

Expected: every recent row has a non-null `categoryId`.

- [ ] **Step 3: Commit**

```bash
git add .
git commit -m "feat(tracking): plug RuleEngine into SessionRecorder"
```

---

### Task 4.3: Quick-classify auto-rule helper

**Files:**
- Create: `WatchingYou/Core/Classification/QuickClassify.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import GRDB

enum QuickClassify {
    /// Creates a high-priority user rule (priority 5) for the given bundleId,
    /// and re-classifies all existing activities with that bundleId across all time.
    static func assign(bundleId: String,
                       to categoryId: Int64,
                       in dbPool: DatabasePool) throws {
        try dbPool.write { db in
            let now = Date()

            // Upsert: if a non-seeded rule for this app already exists, update it; else insert.
            if var existing = try Rule
                .filter(Rule.Columns.pattern == bundleId)
                .filter(Rule.Columns.isSeeded == false)
                .filter(Rule.Columns.matchType == RuleMatchType.app.rawValue)
                .fetchOne(db) {
                existing.categoryId = categoryId
                existing.enabled = true
                existing.updatedAt = now
                try existing.update(db)
            } else {
                var rule = Rule(id: nil,
                                uuid: UUID().uuidString,
                                priority: 5,
                                matchType: .app,
                                pattern: bundleId,
                                categoryId: categoryId,
                                enabled: true,
                                isSeeded: false,
                                createdAt: now,
                                updatedAt: now)
                try rule.insert(db)
            }

            try db.execute(
                sql: "UPDATE activities SET categoryId = ? WHERE bundleId = ?",
                arguments: [categoryId, bundleId]
            )
        }
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(classification): QuickClassify.assign (priority-5 user rule + backfill)"
```

---

# Phase 5 — Dashboard & UI

**Goal of phase:** A working dashboard window showing today's summary, top apps, and unclassified list with quick-classify. Menu-bar popover shows today's category totals.

### Task 5.1: DashboardQueries.summary + tests (TDD)

**Files:**
- Create: `WatchingYou/Core/Queries/DashboardQueries.swift`
- Create: `WatchingYouTests/QueriesTests/DashboardQueriesTests.swift`

- [ ] **Step 1: Failing test**

```swift
import XCTest
import GRDB
@testable import WatchingYou

final class DashboardQueriesTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!
    var playId: Int64!
    var neutralId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId    = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
            playId    = try Category.filter(Category.Columns.key == "play").fetchOne(db)!.id!
            neutralId = try Category.filter(Category.Columns.key == "neutral").fetchOne(db)!.id!
        }
    }

    private func insertActivity(bundleId: String,
                                category: Int64?,
                                start: Date,
                                end: Date) throws {
        try db.dbPool.write { db in
            var row = Activity(id: nil,
                               uuid: UUID().uuidString,
                               bundleId: bundleId,
                               appName: bundleId,
                               windowTitle: nil,
                               startTime: start,
                               endTime: end,
                               isIdle: false,
                               categoryId: category,
                               createdAt: start)
            try row.insert(db)
        }
    }

    func test_summary_sumsSecondsPerCategoryWithinRange() throws {
        let day = Calendar.current.startOfDay(for: Date())
        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: day.addingTimeInterval(3600),
                           end:   day.addingTimeInterval(3600 + 1800)) // 30 min work
        try insertActivity(bundleId: "com.spotify.client",
                           category: playId,
                           start: day.addingTimeInterval(7200),
                           end:   day.addingTimeInterval(7200 + 600))  // 10 min play

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: day)
        }
        XCTAssertEqual(summary.byCategory[workId], 1800)
        XCTAssertEqual(summary.byCategory[playId], 600)
        XCTAssertNil(summary.byCategory[neutralId])
    }

    func test_summary_excludesActivitiesOutsideDay() throws {
        let day = Calendar.current.startOfDay(for: Date())
        let yesterday = day.addingTimeInterval(-3600)
        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: yesterday,
                           end:   yesterday.addingTimeInterval(1800))

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: day)
        }
        XCTAssertNil(summary.byCategory[workId])
    }

    func test_summary_clipsActivityToDayBoundary() throws {
        let day = Calendar.current.startOfDay(for: Date())
        // Activity starts 10 min before midnight, ends 10 min after — only 10 min counts today.
        let start = day.addingTimeInterval(-600)
        let end = day.addingTimeInterval(600)
        try insertActivity(bundleId: "com.apple.dt.Xcode",
                           category: workId,
                           start: start,
                           end: end)

        let summary = try db.dbPool.read { db in
            try DashboardQueries.summary(db, day: day)
        }
        XCTAssertEqual(summary.byCategory[workId], 600)
    }

    func test_topApps_orderedByDurationDescending() throws {
        let day = Calendar.current.startOfDay(for: Date())
        try insertActivity(bundleId: "a",
                           category: workId,
                           start: day, end: day.addingTimeInterval(100))
        try insertActivity(bundleId: "b",
                           category: workId,
                           start: day.addingTimeInterval(200),
                           end: day.addingTimeInterval(500)) // 300 sec
        try insertActivity(bundleId: "c",
                           category: workId,
                           start: day.addingTimeInterval(600),
                           end: day.addingTimeInterval(800)) // 200 sec

        let apps = try db.dbPool.read { db in
            try DashboardQueries.topApps(db, day: day, limit: 10)
        }
        XCTAssertEqual(apps.map(\.bundleId), ["b", "c", "a"])
        XCTAssertEqual(apps[0].seconds, 300)
    }

    func test_unclassifiedApps_returnsActivitiesWithNullCategory() throws {
        let day = Calendar.current.startOfDay(for: Date())
        try insertActivity(bundleId: "com.unknown.App",
                           category: nil,
                           start: day, end: day.addingTimeInterval(60))

        let rows = try db.dbPool.read { db in
            try DashboardQueries.unclassifiedApps(db, day: day)
        }
        XCTAssertEqual(rows.first?.bundleId, "com.unknown.App")
    }
}
```

- [ ] **Step 2: Run — expect FAIL**.

- [ ] **Step 3: Implement**

Create `WatchingYou/Core/Queries/DashboardQueries.swift`:

```swift
import Foundation
import GRDB

struct DaySummary: Equatable {
    var byCategory: [Int64: TimeInterval] = [:]
    var totalSeconds: TimeInterval { byCategory.values.reduce(0, +) }
    static let empty = DaySummary()
}

struct AppUsage: Equatable, Identifiable {
    var id: String { bundleId }
    let bundleId: String
    let appName: String
    let seconds: TimeInterval
    let categoryId: Int64?
}

enum DashboardQueries {
    /// Returns total seconds spent today per categoryId, clipped to the day's bounds.
    static func summary(_ db: Database, day: Date) throws -> DaySummary {
        let (start, end) = day.dayRange
        let sql = """
        SELECT categoryId,
               SUM(
                 MIN(?, COALESCE(endTime, ?)) - MAX(?, startTime)
               ) AS seconds
        FROM activities
        WHERE startTime < ? AND COALESCE(endTime, ?) > ?
        GROUP BY categoryId
        """
        let rows = try Row.fetchAll(db, sql: sql, arguments: [
            end, end, start,    // MIN/MAX clipping
            end, end, start,    // WHERE overlap
        ])
        var summary = DaySummary()
        for row in rows {
            guard let categoryId: Int64 = row["categoryId"] else { continue }
            let seconds: TimeInterval = row["seconds"] ?? 0
            guard seconds > 0 else { continue }
            summary.byCategory[categoryId] = seconds
        }
        return summary
    }

    /// Apps ranked by total seconds within the day; top `limit` results.
    static func topApps(_ db: Database, day: Date, limit: Int) throws -> [AppUsage] {
        let (start, end) = day.dayRange
        let sql = """
        SELECT bundleId,
               MAX(appName) AS appName,
               MAX(categoryId) AS categoryId,
               SUM(
                 MIN(?, COALESCE(endTime, ?)) - MAX(?, startTime)
               ) AS seconds
        FROM activities
        WHERE startTime < ? AND COALESCE(endTime, ?) > ?
        GROUP BY bundleId
        HAVING seconds > 0
        ORDER BY seconds DESC
        LIMIT ?
        """
        let rows = try Row.fetchAll(db, sql: sql, arguments: [
            end, end, start,
            end, end, start,
            limit,
        ])
        return rows.map { r in
            AppUsage(bundleId: r["bundleId"] ?? "",
                     appName: r["appName"] ?? "",
                     seconds: r["seconds"] ?? 0,
                     categoryId: r["categoryId"])
        }
    }

    /// Activities with NULL categoryId in the given day, grouped by app.
    static func unclassifiedApps(_ db: Database, day: Date) throws -> [AppUsage] {
        let (start, end) = day.dayRange
        let sql = """
        SELECT bundleId,
               MAX(appName) AS appName,
               SUM(
                 MIN(?, COALESCE(endTime, ?)) - MAX(?, startTime)
               ) AS seconds
        FROM activities
        WHERE categoryId IS NULL
          AND startTime < ? AND COALESCE(endTime, ?) > ?
        GROUP BY bundleId
        HAVING seconds > 0
        ORDER BY seconds DESC
        """
        let rows = try Row.fetchAll(db, sql: sql, arguments: [
            end, end, start,
            end, end, start,
        ])
        return rows.map { r in
            AppUsage(bundleId: r["bundleId"] ?? "",
                     appName: r["appName"] ?? "",
                     seconds: r["seconds"] ?? 0,
                     categoryId: nil)
        }
    }
}
```

- [ ] **Step 4: Run tests — expect PASS**.

- [ ] **Step 5: Commit**

```bash
git add .
git commit -m "feat(queries): DashboardQueries (summary + topApps + unclassified)"
```

---

### Task 5.2: DashboardViewModel

**Files:**
- Create: `WatchingYou/Features/Dashboard/DashboardViewModel.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import Combine
import GRDB

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var date: Date = Date()
    @Published var summary: DaySummary = .empty
    @Published var topApps: [AppUsage] = []
    @Published var unclassified: [AppUsage] = []
    @Published var categories: [Category] = []

    private let dbPool: DatabasePool
    private var cancellable: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool
        subscribe()
    }

    func setDate(_ newDate: Date) {
        date = newDate
        subscribe()
    }

    func goToPreviousDay() { setDate(Calendar.current.date(byAdding: .day, value: -1, to: date)!) }
    func goToNextDay()     { setDate(Calendar.current.date(byAdding: .day, value:  1, to: date)!) }
    func goToToday()       { setDate(Date()) }

    func category(for id: Int64?) -> Category? {
        guard let id else { return nil }
        return categories.first(where: { $0.id == id })
    }

    func quickClassify(bundleId: String, to categoryId: Int64) {
        do {
            try QuickClassify.assign(bundleId: bundleId, to: categoryId, in: dbPool)
        } catch {
            print("QuickClassify failed: \(error)")
        }
    }

    private func subscribe() {
        let day = date
        let observation = ValueObservation.tracking { db -> (DaySummary, [AppUsage], [AppUsage], [Category]) in
            let s = try DashboardQueries.summary(db, day: day)
            let top = try DashboardQueries.topApps(db, day: day, limit: 10)
            let unc = try DashboardQueries.unclassifiedApps(db, day: day)
            let cats = try Category.order(Category.Columns.sortOrder).fetchAll(db)
            return (s, top, unc, cats)
        }

        cancellable = observation
            .publisher(in: dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] (s, top, unc, cats) in
                      self?.summary = s
                      self?.topApps = top
                      self?.unclassified = unc
                      self?.categories = cats
                  })
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(dashboard): DashboardViewModel with ValueObservation"
```

---

### Task 5.3: TodaySummaryView, AppRankingView, UnclassifiedListView

**Files:**
- Create: `WatchingYou/Features/Dashboard/TodaySummaryView.swift`
- Create: `WatchingYou/Features/Dashboard/AppRankingView.swift`
- Create: `WatchingYou/Features/Dashboard/UnclassifiedListView.swift`

- [ ] **Step 1: Create `TodaySummaryView.swift`**

```swift
import SwiftUI

struct TodaySummaryView: View {
    let summary: DaySummary
    let categories: [Category]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(categories) { cat in
                summaryCard(cat: cat,
                            seconds: summary.byCategory[cat.id ?? -1] ?? 0)
            }
        }
    }

    private func summaryCard(cat: Category, seconds: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(cat.displayName.uppercased())
                .font(.caption)
                .fontWeight(.bold)
                .foregroundStyle(Color(hex: cat.color))
            Text(formatDuration(seconds))
                .font(.title)
                .fontWeight(.semibold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(hex: cat.color).opacity(0.1))
        .cornerRadius(10)
    }
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let h = Int(seconds) / 3600
    let m = (Int(seconds) % 3600) / 60
    return String(format: "%dh %02dm", h, m)
}

extension Color {
    init(hex: String) {
        var s = hex.uppercased()
        if s.hasPrefix("#") { s.removeFirst() }
        var rgb: UInt64 = 0
        Scanner(string: s).scanHexInt64(&rgb)
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >>  8) & 0xFF) / 255.0
        let b = Double( rgb        & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
```

- [ ] **Step 2: Create `AppRankingView.swift`**

```swift
import SwiftUI

struct AppRankingView: View {
    let apps: [AppUsage]
    let categories: [Category]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Top Apps").font(.headline)
            ForEach(apps) { app in
                row(for: app)
            }
        }
    }

    private func row(for app: AppUsage) -> some View {
        let cat = categories.first(where: { $0.id == app.categoryId })
        let totalMax = apps.first?.seconds ?? 1
        let fraction = app.seconds / max(totalMax, 1)

        return HStack(spacing: 12) {
            Text(app.appName).frame(width: 140, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(hex: cat?.color ?? "#9E9E9E"))
                        .frame(width: max(2, geo.size.width * fraction))
                }
            }
            .frame(height: 10)
            Text(formatDuration(app.seconds))
                .frame(width: 72, alignment: .trailing)
                .monospacedDigit()
            Text(cat?.displayName.lowercased() ?? "—")
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
        }
        .font(.system(size: 12))
    }
}
```

- [ ] **Step 3: Create `UnclassifiedListView.swift`**

```swift
import SwiftUI

struct UnclassifiedListView: View {
    let apps: [AppUsage]
    let categories: [Category]
    let onPick: (_ bundleId: String, _ categoryId: Int64) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Unclassified (\(apps.count))").font(.headline)
                Spacer()
            }
            if apps.isEmpty {
                Text("Nothing pending — everything is classified.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(apps) { app in
                    HStack(spacing: 12) {
                        Text(app.appName).frame(width: 200, alignment: .leading)
                        Text(formatDuration(app.seconds))
                            .frame(width: 80, alignment: .leading)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Menu {
                            ForEach(categories) { cat in
                                Button(cat.displayName) {
                                    if let cid = cat.id { onPick(app.bundleId, cid) }
                                }
                            }
                        } label: {
                            Text("Classify")
                        }
                        .frame(width: 120)
                    }
                    .font(.system(size: 12))
                }
            }
        }
    }
}
```

- [ ] **Step 4: Build & Commit**

```bash
git add .
git commit -m "feat(dashboard): TodaySummary / AppRanking / UnclassifiedList views"
```

---

### Task 5.4: DashboardView assembly

**Files:**
- Create: `WatchingYou/Features/Dashboard/DashboardView.swift`

- [ ] **Step 1 → 2:**

```swift
import SwiftUI

struct DashboardView: View {
    @StateObject private var vm = DashboardViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                dateNav
                TodaySummaryView(summary: vm.summary, categories: vm.categories)
                Divider()
                AppRankingView(apps: vm.topApps, categories: vm.categories)
                Divider()
                UnclassifiedListView(
                    apps: vm.unclassified,
                    categories: vm.categories,
                    onPick: { bundleId, categoryId in
                        vm.quickClassify(bundleId: bundleId, to: categoryId)
                    }
                )
            }
            .padding(24)
        }
        .frame(minWidth: 900, minHeight: 600)
    }

    private var dateNav: some View {
        HStack {
            Button(action: vm.goToPreviousDay) { Image(systemName: "chevron.left") }
            Text(dateLabel).font(.title3).frame(minWidth: 220)
            Button(action: vm.goToNextDay) { Image(systemName: "chevron.right") }
                .disabled(Calendar.current.isDateInToday(vm.date))
            Spacer()
            Button("Today", action: vm.goToToday)
                .disabled(Calendar.current.isDateInToday(vm.date))
        }
    }

    private var dateLabel: String {
        let df = DateFormatter()
        df.dateStyle = .long
        let suffix = Calendar.current.isDateInToday(vm.date) ? " (Today)" : ""
        return df.string(from: vm.date) + suffix
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(dashboard): DashboardView (date nav + summary + ranking + unclassified)"
```

---

### Task 5.5: MenuBarViewModel

**Files:**
- Create: `WatchingYou/Features/MenuBar/MenuBarViewModel.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import Combine
import GRDB

@MainActor
final class MenuBarViewModel: ObservableObject {
    @Published var summary: DaySummary = .empty
    @Published var categories: [Category] = []

    private let dbPool: DatabasePool
    private var cancellable: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool
        let today = Date()
        cancellable = ValueObservation
            .tracking { db -> (DaySummary, [Category]) in
                let s = try DashboardQueries.summary(db, day: today)
                let c = try Category.order(Category.Columns.sortOrder).fetchAll(db)
                return (s, c)
            }
            .publisher(in: dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] (s, c) in
                      self?.summary = s
                      self?.categories = c
                  })
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(menubar): MenuBarViewModel (today summary live updates)"
```

---

### Task 5.6: MenuBarView (full popover)

**Files:**
- Create: `WatchingYou/Features/MenuBar/MenuBarView.swift`

- [ ] **Step 1 → 2:**

```swift
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var tracker: ActivityTracker
    @StateObject private var vm = MenuBarViewModel()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            statusRow
            Divider()
            todayBlock
            Divider()
            actions
        }
        .padding(12)
        .frame(width: 260)
        .onAppear { tracker.start() }
    }

    private var statusRow: some View {
        HStack {
            Circle().fill(statusColor).frame(width: 8, height: 8)
            Text(statusText).font(.subheadline)
            Spacer()
            if tracker.permissions.accessibility == .granted {
                Button {
                    tracker.isPaused.toggle()
                } label: {
                    Image(systemName: tracker.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var statusColor: Color {
        switch tracker.status {
        case .running: return .green
        case .pausedByUser, .pausedDeveloperMode: return .orange
        case .pausedNoPermission, .error: return .red
        case .stopped: return .gray
        }
    }

    private var statusText: String {
        switch tracker.status {
        case .running: return "Tracking"
        case .pausedByUser: return "Paused"
        case .pausedDeveloperMode: return "Developer mode"
        case .pausedNoPermission: return "Permission needed"
        case .stopped: return "Stopped"
        case .error(let msg): return msg
        }
    }

    private var todayBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Today").font(.caption).foregroundStyle(.secondary)
            ForEach(vm.categories) { cat in
                HStack {
                    Rectangle()
                        .fill(Color(hex: cat.color))
                        .frame(width: 4, height: 16)
                    Text(cat.displayName).frame(width: 80, alignment: .leading)
                    Spacer()
                    Text(formatDuration(vm.summary.byCategory[cat.id ?? -1] ?? 0))
                        .monospacedDigit()
                }
                .font(.callout)
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 4) {
            if tracker.permissions.accessibility != .granted {
                Button("Grant Accessibility Permission…") {
                    openWindow(id: "permissions")
                }
            }
            Button("Open Dashboard") {
                openWindow(id: "dashboard")
            }
            .keyboardShortcut("d", modifiers: .command)

            Button("Settings…") {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
            .keyboardShortcut(",", modifiers: .command)

            Button("Quit Watching You") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(menubar): MenuBarView (status, today, dashboard/settings/quit)"
```

---

### Task 5.7: Mount Dashboard window in `WatchingYouApp`

**Files:**
- Modify: `WatchingYou/WatchingYouApp.swift`

- [ ] **Step 1: Replace contents**

```swift
import SwiftUI

@main
struct WatchingYouApp: App {
    @StateObject private var tracker = ActivityTracker.shared

    var body: some Scene {
        MenuBarExtra("Watching You", systemImage: menuBarSymbol) {
            MenuBarView(tracker: tracker)
        }
        .menuBarExtraStyle(.window)

        Window("Dashboard", id: "dashboard") {
            DashboardView()
        }
        .defaultSize(width: 900, height: 600)

        WindowGroup("Permissions", id: "permissions") {
            PermissionsView(permissions: tracker.permissions)
        }
        .defaultSize(width: 460, height: 360)
    }

    private var menuBarSymbol: String {
        switch tracker.status {
        case .running: return "clock.fill"
        case .pausedByUser, .pausedDeveloperMode: return "pause.circle.fill"
        case .pausedNoPermission: return "exclamationmark.triangle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .stopped: return "clock"
        }
    }
}
```

- [ ] **Step 2: Run the app**

⌘R. From menu-bar popover → **Open Dashboard**. Verify:
- Date label shows today.
- Summary cards render (may be empty on fresh DB; let it run 30 seconds while switching apps).
- Top apps list populates.
- Unclassified shows any apps without matching rules.

- [ ] **Step 3: Quick-classify smoke test**

Switch to an app not in seed rules (e.g. Notes). After a poll cycle, it should appear in the Unclassified list. Click `Classify → Work`. It moves to Top Apps under `work` immediately (ValueObservation).

- [ ] **Step 4: Commit**

```bash
git add .
git commit -m "feat(app): mount Dashboard window scene + wire MenuBarView"
```

---

# Phase 6 — Settings

**Goal of phase:** Surface configurable knobs (tracking params, categories, excluded apps, developer mode) through the macOS `Settings` scene.

### Task 6.1: AppSettings (UserDefaults wrapper)

**Files:**
- Create: `WatchingYou/Core/Settings/AppSettings.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import Combine

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var pollingInterval: TimeInterval {
        didSet { UserDefaults.standard.set(pollingInterval, forKey: Keys.polling) }
    }
    @Published var idleThreshold: TimeInterval {
        didSet { UserDefaults.standard.set(idleThreshold, forKey: Keys.idle) }
    }
    @Published var developerMode: Bool {
        didSet { UserDefaults.standard.set(developerMode, forKey: Keys.devMode) }
    }

    private init() {
        let d = UserDefaults.standard
        let storedPolling = d.double(forKey: Keys.polling)
        let storedIdle = d.double(forKey: Keys.idle)
        self.pollingInterval = storedPolling == 0 ? 5.0 : storedPolling
        self.idleThreshold = storedIdle == 0 ? 180.0 : storedIdle
        self.developerMode = d.bool(forKey: Keys.devMode)
    }

    private enum Keys {
        static let polling = "settings.pollingInterval"
        static let idle = "settings.idleThreshold"
        static let devMode = "settings.developerMode"
    }
}
```

- [ ] **Step 3: Apply settings to the tracker on launch**

Modify `ActivityTracker.start()` — at the top, before `subscribeToWorkspaceNotifications()`:

```swift
let settings = AppSettings.shared
pollingInterval = settings.pollingInterval
idleThreshold = settings.idleThreshold
developerMode = settings.developerMode
```

- [ ] **Step 4: Build & Commit**

```bash
git add .
git commit -m "feat(settings): AppSettings (UserDefaults wrapper) + apply on tracker start"
```

---

### Task 6.2: SettingsViewModel

**Files:**
- Create: `WatchingYou/Features/Settings/SettingsViewModel.swift`

- [ ] **Step 1 → 2:**

```swift
import Foundation
import Combine
import GRDB

@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var categories: [Category] = []
    @Published var excluded: [ExcludedApp] = []

    private let dbPool: DatabasePool
    private var cancellable: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool
        cancellable = ValueObservation
            .tracking { db -> ([Category], [ExcludedApp]) in
                let cats = try Category.order(Category.Columns.sortOrder).fetchAll(db)
                let exc = try ExcludedApp.order(ExcludedApp.Columns.bundleId).fetchAll(db)
                return (cats, exc)
            }
            .publisher(in: dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] (c, e) in
                      self?.categories = c
                      self?.excluded = e
                  })
    }

    func updateCategory(_ category: Category) {
        do {
            try dbPool.write { db in
                var c = category
                try c.update(db)
            }
        } catch {
            print("updateCategory error: \(error)")
        }
    }

    func removeExcluded(_ app: ExcludedApp) {
        guard app.reason == .user else { return }     // never delete system entries
        do {
            try dbPool.write { db in
                _ = try app.delete(db)
            }
        } catch {
            print("removeExcluded error: \(error)")
        }
    }

    func addExcluded(bundleId: String) {
        let trimmed = bundleId.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        do {
            try dbPool.write { db in
                let exists = try ExcludedApp
                    .filter(ExcludedApp.Columns.bundleId == trimmed)
                    .fetchCount(db) > 0
                if exists { return }
                var row = ExcludedApp(id: nil,
                                      bundleId: trimmed,
                                      reason: .user,
                                      createdAt: Date())
                try row.insert(db)
            }
        } catch {
            print("addExcluded error: \(error)")
        }
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(settings): SettingsViewModel (categories + excluded apps CRUD)"
```

---

### Task 6.3: SettingsView

**Files:**
- Create: `WatchingYou/Features/Settings/SettingsView.swift`

- [ ] **Step 1 → 2:**

```swift
import SwiftUI

struct SettingsView: View {
    @ObservedObject var tracker: ActivityTracker
    @ObservedObject var settings: AppSettings
    @StateObject private var vm = SettingsViewModel()

    var body: some View {
        TabView {
            generalTab.tabItem { Label("General", systemImage: "gear") }
            trackingTab.tabItem { Label("Tracking", systemImage: "clock") }
            categoriesTab.tabItem { Label("Categories", systemImage: "tag") }
            excludedTab.tabItem { Label("Excluded", systemImage: "eye.slash") }
            dataTab.tabItem { Label("Data", systemImage: "folder") }
        }
        .frame(width: 560, height: 460)
    }

    // MARK: General

    private var generalTab: some View {
        Form {
            Toggle("Pause tracking", isOn: $tracker.isPaused)
            Toggle("Developer mode (no data recorded)", isOn: Binding(
                get: { settings.developerMode },
                set: { newValue in
                    settings.developerMode = newValue
                    tracker.developerMode = newValue
                }
            ))
            Text("Auto-start on login is coming in a future version.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
    }

    // MARK: Tracking

    private var trackingTab: some View {
        Form {
            Section("Polling interval") {
                HStack {
                    Slider(value: Binding(
                        get: { settings.pollingInterval },
                        set: { newValue in
                            settings.pollingInterval = newValue
                            tracker.pollingInterval = newValue
                        }
                    ), in: 3...30, step: 1)
                    Text("\(Int(settings.pollingInterval))s")
                        .frame(width: 36, alignment: .trailing).monospacedDigit()
                }
            }
            Section("Idle threshold") {
                HStack {
                    Slider(value: Binding(
                        get: { settings.idleThreshold / 60 },
                        set: { newValue in
                            settings.idleThreshold = newValue * 60
                            tracker.idleThreshold = newValue * 60
                        }
                    ), in: 1...10, step: 1)
                    Text("\(Int(settings.idleThreshold / 60))m")
                        .frame(width: 36, alignment: .trailing).monospacedDigit()
                }
            }
            Text("Tracker restart is not required — changes apply at the next poll.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
    }

    // MARK: Categories

    private var categoriesTab: some View {
        VStack(alignment: .leading) {
            Text("Category names and colours are editable. Adding or removing categories will be available in a future version.")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.bottom, 8)
            ForEach($vm.categories) { $category in
                HStack(spacing: 12) {
                    ColorPickerHex(hex: Binding(
                        get: { category.color },
                        set: { category.color = $0; vm.updateCategory(category) }
                    ))
                    .frame(width: 30, height: 24)
                    TextField("Name", text: Binding(
                        get: { category.displayName },
                        set: { category.displayName = $0; vm.updateCategory(category) }
                    ))
                    Spacer()
                    Text(category.key).foregroundStyle(.secondary)
                        .font(.system(.caption, design: .monospaced))
                }
            }
            Spacer()
        }
        .padding()
    }

    // MARK: Excluded

    @State private var newExcludeText: String = ""
    private var excludedTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("com.example.app", text: $newExcludeText)
                Button("Add") {
                    vm.addExcluded(bundleId: newExcludeText)
                    newExcludeText = ""
                }
                .disabled(newExcludeText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            List {
                ForEach(vm.excluded) { app in
                    HStack {
                        Text(app.bundleId)
                        Spacer()
                        Text(app.reason.rawValue)
                            .foregroundStyle(.secondary).font(.caption)
                        if app.reason == .user {
                            Button(role: .destructive) {
                                vm.removeExcluded(app)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .padding()
    }

    // MARK: Data

    private var dataTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Database file")
                .font(.headline)
            if let url = try? DatabaseManager.databaseFileURL() {
                Text(url.path)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            } else {
                Text("Unable to locate database file.")
            }
            Spacer()
        }
        .padding()
    }
}

private struct ColorPickerHex: View {
    @Binding var hex: String

    var body: some View {
        ColorPicker("", selection: Binding(
            get: { Color(hex: hex) },
            set: { newColor in
                if let h = newColor.toHex() { hex = h }
            }
        ), supportsOpacity: false)
        .labelsHidden()
    }
}

private extension Color {
    func toHex() -> String? {
        let ns = NSColor(self).usingColorSpace(.deviceRGB)
        guard let ns else { return nil }
        let r = Int(round(ns.redComponent * 255))
        let g = Int(round(ns.greenComponent * 255))
        let b = Int(round(ns.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
```

- [ ] **Step 3: Build & Commit**

```bash
git add .
git commit -m "feat(settings): SettingsView (General / Tracking / Categories / Excluded / Data)"
```

---

### Task 6.4: Mount Settings scene in `WatchingYouApp`

**Files:**
- Modify: `WatchingYou/WatchingYouApp.swift`

- [ ] **Step 1: Add the Settings scene and inject dependencies**

Replace `body` in `WatchingYouApp`:

```swift
var body: some Scene {
    MenuBarExtra("Watching You", systemImage: menuBarSymbol) {
        MenuBarView(tracker: tracker)
    }
    .menuBarExtraStyle(.window)

    Window("Dashboard", id: "dashboard") {
        DashboardView()
    }
    .defaultSize(width: 900, height: 600)

    WindowGroup("Permissions", id: "permissions") {
        PermissionsView(permissions: tracker.permissions)
    }
    .defaultSize(width: 460, height: 360)

    Settings {
        SettingsView(tracker: tracker, settings: AppSettings.shared)
    }
}
```

- [ ] **Step 2: Run the app and verify**

⌘R. From the menu-bar popover → **Settings…** (⌘,). Verify all five tabs render. Edit:
- General → toggle Developer mode → quit Xcode and switch apps → verify NO new rows appear in `activities` while developer mode is on. Toggle off → new rows resume.
- Tracking → slide polling to 10s → confirm next polls are 10s apart (watch DB rows).
- Categories → change "Work" displayName to "Deep Work" → confirm Dashboard summary card label updates immediately (ValueObservation).
- Excluded → add `com.apple.Safari` → switch to Safari → verify no new rows.
- Data → "Reveal in Finder" opens correct folder.

- [ ] **Step 3: Commit**

```bash
git add .
git commit -m "feat(app): mount Settings scene"
```

---

# Phase 7 — V1 Acceptance & Wrap-up

### Task 7.1: Run full test suite

- [ ] **Step 1: Run all tests**

`Product → Test` (⌘U). All targets must be green:
- `DatabaseTests.SeedsTests` (3)
- `ClassificationTests.RuleEngineTests` (5)
- `TrackingTests.IdleDetectorTests` (3)
- `TrackingTests.SessionRecorderTests` (7)
- `QueriesTests.DashboardQueriesTests` (5)

Total ≈ **23 tests**, all passing.

- [ ] **Step 2: If any fail**, fix the failing test or implementation. Do not skip.

### Task 7.2: Manual acceptance script

Run through these scenarios on a fresh DB (delete `~/Library/Application Support/WatchingYou/watching-you.sqlite` first):

- [ ] **First launch**
  - App opens, menu-bar shows ⚠️ icon.
  - Click → "Grant Accessibility Permission" opens the right System Settings pane.
  - Toggle WatchingYou ON in settings → menu-bar icon turns into clock within 2 sec.

- [ ] **Tracking**
  - Switch between Xcode and Safari over ~1 minute.
  - DB query confirms: each app→app switch creates a closed prior row + new pending row.
  - Idle for 4 minutes → pending session closes with `isIdle = 1`.

- [ ] **Dashboard**
  - Open Dashboard (⌘D from menu bar).
  - Summary cards reflect current totals.
  - Top apps lists Xcode + Safari with correct durations.
  - Safari shows under `neutral`.
  - Navigate to "yesterday" → "Today" button enables.

- [ ] **Quick-classify**
  - Use an app not in seed rules (e.g. Notes) → appears in Unclassified.
  - Pick "Work" → it moves to Top Apps under `work` immediately.
  - Confirmed in DB: new row in `rules` with priority 5, isSeeded=0.

- [ ] **Settings**
  - Toggle Developer Mode → no new rows.
  - Change polling to 3s → faster row creation.
  - Rename "Work" → "Deep Work" → updates everywhere.
  - Add Safari to Excluded → no new Safari rows.

- [ ] **Quit and relaunch**
  - Force-quit while a session is pending.
  - Relaunch → confirm `cleanupOrphaned` closed the pending row (endTime ≈ startTime + 5min, isIdle=1).

### Task 7.3: Final commit

- [ ] **Step 1: Tag V1**

```bash
git tag -a v1.0.0 -m "Watching You V1: personal-use MVP"
```

- [ ] **Step 2: Push (optional, if remote configured)**

```bash
git log --oneline | head -20    # sanity-check history
```

---

## Self-Review Summary

**Spec coverage check:**

| Spec requirement | Covered by |
|---|---|
| Menu-bar resident, LSUIElement | 0.3, 5.7 |
| 5s polling + 3min idle | 3.6, 6.3 |
| App / window tracking | 3.1, 3.4, 3.6 |
| Idle close + sleep/lock hooks | 3.6, 3.5 |
| Permission flow | 3.3, 3.7, 3.8 |
| Categories `work/play/neutral`, displayName editable | 2.1, 2.8, 6.3 |
| Blacklist + seeded exclusions + self-exclude | 2.4, 2.8, 6.2 |
| Event-based sessions, exactly one pending | 3.5 |
| Crash recovery | 3.5, 3.6 |
| RuleEngine + classification | 4.1, 4.2 |
| Quick-classify with auto-rule | 4.3, 5.3 |
| Today summary in menu bar | 5.5, 5.6 |
| Dashboard (today summary, top apps, unclassified, date nav) | 5.1–5.4, 5.7 |
| Settings (polling, idle, dev mode, categories, excluded, data path) | 6.1, 6.3, 6.4 |
| Tests: RuleEngine, SessionRecorder, queries, idle | 4.1, 3.5, 5.1, 3.2 |
| `website_visits` reserved table | 2.5, 2.6 |
| GRDB on disk + in-memory test mode | 2.7 |

No gaps identified.

**Placeholders:** Scanned — no `TBD` / `TODO` / "implement later". Bundle ID `ai.supahuman.WatchingYou` is the working value, not a placeholder.

**Type consistency:** `SessionRecorder.record(app:windowTitle:now:)`, `closePending(now:isIdle:)`, `cleanupOrphaned()` are referenced consistently in tests, tracker, and orphan-cleanup. `DashboardQueries.summary/topApps/unclassifiedApps` signatures match between tests and ViewModels. `Activity.endTime: Date?`, `Activity.categoryId: Int64?` consistent across model, queries, tracker.
