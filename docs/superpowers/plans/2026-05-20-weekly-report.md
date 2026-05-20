# Weekly Report + Heatmap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a persisted, retrospective weekly report (with reusable 7×24 heatmap) to Timedrift, surfaced through ambient unread dots only.

**Architecture:** New `reports` table (Migration v2) stores serialized `WeeklyReportPayload`. `ReportGenerator` composes pure `ReportQueries` into a payload. `ReportStore` persists rows and exposes `ValueObservation` for unread count + recent list. `ReportScheduler` runs backfill on launch and an hourly check. UI consists of `ReportArchiveView` + `WeeklyReportView` with reusable `HeatmapView` and 6 cards.

**Tech Stack:** Swift 5.10 / macOS 13+, SwiftUI, GRDB.swift ≥ 6.0, XCTest with `DatabaseManager(location: .inMemory)`.

**Spec:** `docs/superpowers/specs/2026-05-20-weekly-report-design.md`

---

## Phase 1 — Data Foundation

Sequential. Single PR at end. All TDD with GRDB in-memory.

### Task 1.1: Date.weekRange + Date.isReportReady

**Files:**
- Modify: `Timedrift/Core/Support/Date+DayRange.swift`
- Test: `TimedriftTests/SupportTests/DateWeekRangeTests.swift` (create)

- [ ] **Step 1: Write failing tests**

Create `TimedriftTests/SupportTests/DateWeekRangeTests.swift`:

```swift
import XCTest
@testable import Timedrift

final class DateWeekRangeTests: XCTestCase {
    // NB: these tests use Calendar.current, which on CI defaults to
    // the system locale. We assert structural properties (7-day span,
    // start-of-day) that hold regardless of firstWeekday.

    func test_weekRange_isExactlySevenDaysWide() {
        let anyDate = Date(timeIntervalSince1970: 1_715_000_000) // 2024-05-06
        let (start, end) = anyDate.weekRange
        XCTAssertEqual(end.timeIntervalSince(start), 7 * 86_400, accuracy: 3600)
        // ±1h tolerance for DST weeks
    }

    func test_weekRange_startIsAtMidnightLocal() {
        let anyDate = Date(timeIntervalSince1970: 1_715_000_000)
        let (start, _) = anyDate.weekRange
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: start)
        XCTAssertEqual(comps.hour, 0)
        XCTAssertEqual(comps.minute, 0)
        XCTAssertEqual(comps.second, 0)
    }

    func test_weekRange_startUsesFirstWeekdayOfCalendar() {
        let anyDate = Date(timeIntervalSince1970: 1_715_000_000)
        let (start, _) = anyDate.weekRange
        let weekday = Calendar.current.component(.weekday, from: start)
        XCTAssertEqual(weekday, Calendar.current.firstWeekday)
    }

    func test_isReportReady_falseBeforeFiveAMOnNextWeekStart() {
        let cal = Calendar.current
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let nextWeekStart = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let justBefore = cal.date(bySettingHour: 4, minute: 59, second: 0, of: nextWeekStart)!
        XCTAssertFalse(weekStart.isReportReady(now: justBefore))
    }

    func test_isReportReady_trueAtFiveAMOnNextWeekStart() {
        let cal = Calendar.current
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let nextWeekStart = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let justAt = cal.date(bySettingHour: 5, minute: 0, second: 0, of: nextWeekStart)!
        XCTAssertTrue(weekStart.isReportReady(now: justAt))
    }
}
```

- [ ] **Step 2: Run tests; verify they fail with "no member 'weekRange'" / "no member 'isReportReady'"**

Run from Xcode (⌘U) or:
```
xcodebuild test -scheme Timedrift -only-testing:TimedriftTests/DateWeekRangeTests
```

- [ ] **Step 3: Implement extensions**

Replace `Timedrift/Core/Support/Date+DayRange.swift` content with:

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

    /// Returns [weekStart, weekStart + 7 days) using Calendar.current
    /// (respects firstWeekday and timeZone).
    var weekRange: (start: Date, end: Date) {
        let cal = Calendar.current
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: self)
        let start = cal.date(from: comps)!
        let end = cal.date(byAdding: .day, value: 7, to: start)!
        return (start, end)
    }

    /// True if `now` is at or past 05:00 local on the start day of the week
    /// immediately AFTER the week containing `self`.
    func isReportReady(now: Date = Date()) -> Bool {
        let cal = Calendar.current
        let nextWeekStart = cal.date(byAdding: .day, value: 7, to: weekRange.start)!
        let readyAt = cal.date(bySettingHour: 5, minute: 0, second: 0, of: nextWeekStart)!
        return now >= readyAt
    }
}
```

- [ ] **Step 4: Run tests; verify all 5 pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Support/Date+DayRange.swift \
        TimedriftTests/SupportTests/DateWeekRangeTests.swift
git commit -m "feat(date): add Date.weekRange and isReportReady"
```

---

### Task 1.2: Migration v2 — reports table

**Files:**
- Modify: `Timedrift/Core/Database/Migrations.swift`
- Test: `TimedriftTests/DatabaseTests/MigrationsV2Tests.swift` (create)

- [ ] **Step 1: Write failing migration test**

Create `TimedriftTests/DatabaseTests/MigrationsV2Tests.swift`:

```swift
import XCTest
import GRDB
@testable import Timedrift

final class MigrationsV2Tests: XCTestCase {
    func test_v2_createsReportsTable() throws {
        let db = try DatabaseManager(location: .inMemory)
        try db.dbPool.read { db in
            let exists = try db.tableExists("reports")
            XCTAssertTrue(exists)
        }
    }

    func test_v2_reportsHasUniqueWeekStart() throws {
        let db = try DatabaseManager(location: .inMemory)
        let now = Date()
        try db.dbPool.write { db in
            try db.execute(sql: """
                INSERT INTO reports (uuid, weekStart, generatedAt, payload, createdAt)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: ["a", now, now, "{}", now])
        }
        XCTAssertThrowsError(try db.dbPool.write { db in
            try db.execute(sql: """
                INSERT INTO reports (uuid, weekStart, generatedAt, payload, createdAt)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: ["b", now, now, "{}", now])
        })
    }

    func test_v2_readAtNullable() throws {
        let db = try DatabaseManager(location: .inMemory)
        let now = Date()
        try db.dbPool.write { db in
            try db.execute(sql: """
                INSERT INTO reports (uuid, weekStart, generatedAt, readAt, payload, createdAt)
                VALUES (?, ?, ?, NULL, ?, ?)
                """, arguments: ["x", now, now, "{}", now])
            let readAt = try Date?.fetchOne(db, sql: "SELECT readAt FROM reports") ?? nil
            XCTAssertNil(readAt)
        }
    }
}
```

- [ ] **Step 2: Run tests; verify they fail with "no such table: reports"**

- [ ] **Step 3: Add v2 migration**

In `Timedrift/Core/Database/Migrations.swift`, after the `v1` block inside `registerAll`, add:

```swift
migrator.registerMigration("v2") { db in
    try db.create(table: "reports") { table in
        table.autoIncrementedPrimaryKey("id")
        table.column("uuid", .text).notNull().unique()
        table.column("weekStart", .datetime).notNull().unique()
        table.column("generatedAt", .datetime).notNull()
        table.column("readAt", .datetime)
        table.column("payload", .text).notNull()
        table.column("createdAt", .datetime).notNull()
    }
    try db.create(index: "idx_reports_weekStart",
                  on: "reports",
                  columns: ["weekStart"])
    try db.create(index: "idx_reports_readAt_null",
                  on: "reports",
                  columns: ["readAt"],
                  condition: Column("readAt") == nil)
}
```

- [ ] **Step 4: Run tests; verify pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Database/Migrations.swift \
        TimedriftTests/DatabaseTests/MigrationsV2Tests.swift
git commit -m "feat(db): migration v2 add reports table"
```

---

### Task 1.3: ReportRecord model

**Files:**
- Create: `Timedrift/Core/Models/ReportRecord.swift`
- Test: `TimedriftTests/DatabaseTests/ReportRecordTests.swift` (create)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportRecordTests: XCTestCase {
    func test_insertAndFetch_roundTrip() throws {
        let db = try DatabaseManager(location: .inMemory)
        let now = Date()
        let id: Int64 = try db.dbPool.write { db in
            var rec = ReportRecord(id: nil,
                                   uuid: "uid-1",
                                   weekStart: now,
                                   generatedAt: now,
                                   readAt: nil,
                                   payload: "{\"v\":1}",
                                   createdAt: now)
            try rec.insert(db)
            return rec.id!
        }
        let fetched = try db.dbPool.read { db in
            try ReportRecord.fetchOne(db, key: id)
        }
        XCTAssertEqual(fetched?.uuid, "uid-1")
        XCTAssertEqual(fetched?.payload, "{\"v\":1}")
        XCTAssertNil(fetched?.readAt)
    }
}
```

- [ ] **Step 2: Run; fails with "Use of unresolved identifier 'ReportRecord'"**

- [ ] **Step 3: Implement**

Create `Timedrift/Core/Models/ReportRecord.swift`:

```swift
import Foundation
import GRDB

struct ReportRecord: Codable, Identifiable, Equatable {
    var id: Int64?
    var uuid: String
    var weekStart: Date
    var generatedAt: Date
    var readAt: Date?
    var payload: String
    var createdAt: Date
}

extension ReportRecord: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "reports"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let uuid = Column(CodingKeys.uuid)
        static let weekStart = Column(CodingKeys.weekStart)
        static let generatedAt = Column(CodingKeys.generatedAt)
        static let readAt = Column(CodingKeys.readAt)
        static let payload = Column(CodingKeys.payload)
        static let createdAt = Column(CodingKeys.createdAt)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
```

- [ ] **Step 4: Run; pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Models/ReportRecord.swift \
        TimedriftTests/DatabaseTests/ReportRecordTests.swift
git commit -m "feat(model): add ReportRecord GRDB row mapping"
```

---

### Task 1.4: ReportQueries — payload types + totals

**Files:**
- Create: `Timedrift/Core/Queries/ReportQueries.swift`
- Test: `TimedriftTests/QueriesTests/ReportQueriesTotalsTests.swift` (create)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesTotalsTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!
    var playId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
            playId = try Category.filter(Category.Columns.key == "play").fetchOne(db)!.id!
        }
    }

    private func insert(bundle: String, category: Int64, start: Date, end: Date, idle: Bool = false) throws {
        try db.dbPool.write { db in
            var row = Activity(id: nil, uuid: UUID().uuidString,
                               bundleId: bundle, appName: bundle,
                               windowTitle: nil,
                               startTime: start, endTime: end,
                               isIdle: idle, categoryId: category,
                               createdAt: start)
            try row.insert(db)
        }
    }

    func test_totals_sumsByCategoryAcrossRange() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insert(bundle: "X", category: workId,
                   start: weekStart.addingTimeInterval(3600),
                   end: weekStart.addingTimeInterval(3600 + 1800))  // 30 min work
        try insert(bundle: "Y", category: playId,
                   start: weekStart.addingTimeInterval(86_400),
                   end: weekStart.addingTimeInterval(86_400 + 600)) // 10 min play

        let totals = try db.dbPool.read { db in
            try ReportQueries.totals(db,
                                     from: weekStart,
                                     to: weekStart.addingTimeInterval(7*86_400),
                                     workId: workId,
                                     playId: playId,
                                     neutralId: 999)
        }
        XCTAssertEqual(totals.workSeconds, 1800)
        XCTAssertEqual(totals.playSeconds, 600)
        XCTAssertEqual(totals.neutralSeconds, 0)
    }

    func test_totals_excludesIdle() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insert(bundle: "X", category: workId,
                   start: weekStart, end: weekStart.addingTimeInterval(3600), idle: true)

        let totals = try db.dbPool.read { db in
            try ReportQueries.totals(db,
                                     from: weekStart,
                                     to: weekStart.addingTimeInterval(7*86_400),
                                     workId: workId, playId: playId, neutralId: 999)
        }
        XCTAssertEqual(totals.workSeconds, 0)
    }

    func test_totals_clipsToRange() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        // 1h activity straddling week start: 30 min before, 30 min inside
        try insert(bundle: "X", category: workId,
                   start: weekStart.addingTimeInterval(-1800),
                   end: weekStart.addingTimeInterval(1800))

        let totals = try db.dbPool.read { db in
            try ReportQueries.totals(db,
                                     from: weekStart,
                                     to: weekStart.addingTimeInterval(7*86_400),
                                     workId: workId, playId: playId, neutralId: 999)
        }
        XCTAssertEqual(totals.workSeconds, 1800)
    }
}
```

- [ ] **Step 2: Run; fails (no ReportQueries)**

- [ ] **Step 3: Create skeleton with payload types + `totals`**

Create `Timedrift/Core/Queries/ReportQueries.swift`:

```swift
import Foundation
import GRDB

// MARK: - Payload types (all Codable for JSON round-trip)

struct CategoryTotals: Codable, Equatable {
    var workSeconds: Int
    var playSeconds: Int
    var neutralSeconds: Int
    var totalSeconds: Int { workSeconds + playSeconds + neutralSeconds }
    static let zero = CategoryTotals(workSeconds: 0, playSeconds: 0, neutralSeconds: 0)
}

struct HeatmapCell: Codable, Equatable {
    let dayIndex: Int        // 0 = firstWeekday
    let hour: Int            // 0–23
    let totalSeconds: Int
    let dominantCategoryId: Int64?
}

enum RankChange: Codable, Equatable {
    case new
    case out
    case up(Int)
    case down(Int)
    case same
}

struct RankedItem: Codable, Equatable, Identifiable {
    let identifier: String
    let displayName: String
    let categoryId: Int64?
    let totalSeconds: Int
    let rankChange: RankChange
    var id: String { identifier }
}

struct DeepWorkSession: Codable, Equatable, Identifiable {
    let startTime: Date
    let endTime: Date
    let bundleId: String
    let appName: String
    var durationSeconds: Int { Int(endTime.timeIntervalSince(startTime)) }
    var id: String { "\(bundleId)-\(startTime.timeIntervalSince1970)" }
}

enum ReportEntity: Codable, Equatable, Identifiable {
    case app(bundleId: String, appName: String)
    case site(domain: String)
    var id: String {
        switch self {
        case .app(let b, _): return "app:\(b)"
        case .site(let d): return "site:\(d)"
        }
    }
}

struct WeeklyReportPayload: Codable, Equatable {
    let totals: CategoryTotals
    let previousTotals: CategoryTotals
    let heatmap: [[HeatmapCell]]
    let topApps: [RankedItem]
    let topSites: [RankedItem]
    let deepWorkSessions: [DeepWorkSession]
    let fragmentationRatio: Double
    let newcomers: [ReportEntity]
    let departed: [ReportEntity]
    let dataDays: Int
}

// MARK: - Queries

enum ReportQueries {
    static func totals(_ db: Database,
                       from start: Date,
                       to end: Date,
                       workId: Int64,
                       playId: Int64,
                       neutralId: Int64) throws -> CategoryTotals {
        let acts = try Activity
            .filter(Activity.Columns.isIdle == false)
            .filter(Activity.Columns.startTime < end)
            .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > start)
            .fetchAll(db)

        var work = 0.0, play = 0.0, neutral = 0.0
        for a in acts {
            let clipStart = max(a.startTime, start)
            let clipEnd = min(a.endTime ?? end, end)
            let seconds = max(0, clipEnd.timeIntervalSince(clipStart))
            switch a.categoryId {
            case workId: work += seconds
            case playId: play += seconds
            case neutralId: neutral += seconds
            default: break  // nil or other → ignored from totals
            }
        }
        return CategoryTotals(workSeconds: Int(work),
                              playSeconds: Int(play),
                              neutralSeconds: Int(neutral))
    }
}
```

- [ ] **Step 4: Run; verify totals tests pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Queries/ReportQueries.swift \
        TimedriftTests/QueriesTests/ReportQueriesTotalsTests.swift
git commit -m "feat(queries): ReportQueries.totals with payload types"
```

---

### Task 1.5: ReportQueries — heatmap

**Files:**
- Modify: `Timedrift/Core/Queries/ReportQueries.swift`
- Test: `TimedriftTests/QueriesTests/ReportQueriesHeatmapTests.swift` (create)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesHeatmapTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
    }

    private func insert(_ start: Date, _ end: Date, category: Int64) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: "X", appName: "X", windowTitle: nil,
                             startTime: start, endTime: end,
                             isIdle: false, categoryId: category,
                             createdAt: start)
            try a.insert(db)
        }
    }

    func test_heatmap_has168Cells() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let heatmap = try db.dbPool.read { db in
            try ReportQueries.heatmap(db, weekStart: weekStart)
        }
        XCTAssertEqual(heatmap.count, 7)
        XCTAssertEqual(heatmap[0].count, 24)
    }

    func test_heatmap_singleHourActivityFillsOneCell() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        // Tuesday 10:00 → 11:00 (dayIndex depends on firstWeekday;
        // use day 1 from weekStart so we don't have to know the locale)
        let day1 = Calendar.current.date(byAdding: .day, value: 1, to: weekStart)!
        let s = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: day1)!
        let e = Calendar.current.date(bySettingHour: 11, minute: 0, second: 0, of: day1)!
        try insert(s, e, category: workId)

        let heatmap = try db.dbPool.read { db in
            try ReportQueries.heatmap(db, weekStart: weekStart)
        }
        XCTAssertEqual(heatmap[1][10].totalSeconds, 3600)
        XCTAssertEqual(heatmap[1][10].dominantCategoryId, workId)
    }

    func test_heatmap_splitsActivityAcrossHours() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let day1 = Calendar.current.date(byAdding: .day, value: 1, to: weekStart)!
        let s = Calendar.current.date(bySettingHour: 10, minute: 30, second: 0, of: day1)!
        let e = Calendar.current.date(bySettingHour: 11, minute: 30, second: 0, of: day1)!
        try insert(s, e, category: workId)

        let heatmap = try db.dbPool.read { db in
            try ReportQueries.heatmap(db, weekStart: weekStart)
        }
        XCTAssertEqual(heatmap[1][10].totalSeconds, 1800)
        XCTAssertEqual(heatmap[1][11].totalSeconds, 1800)
    }
}
```

- [ ] **Step 2: Run; fails**

- [ ] **Step 3: Implement heatmap**

Add to `ReportQueries`:

```swift
static func heatmap(_ db: Database, weekStart: Date) throws -> [[HeatmapCell]] {
    let cal = Calendar.current
    let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
    let acts = try Activity
        .filter(Activity.Columns.isIdle == false)
        .filter(Activity.Columns.startTime < weekEnd)
        .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > weekStart)
        .fetchAll(db)

    // 7 × 24 accumulators: (totalSeconds, categorySecondsByCategoryId)
    var totals = Array(repeating: Array(repeating: 0.0, count: 24), count: 7)
    var dominant = Array(repeating: Array(repeating: [Int64: Double](), count: 24), count: 7)

    for a in acts {
        let actStart = max(a.startTime, weekStart)
        let actEnd = min(a.endTime ?? weekEnd, weekEnd)
        guard actEnd > actStart else { continue }

        // Walk hour by hour
        var cursor = actStart
        while cursor < actEnd {
            let hourStart = cal.date(bySettingHour: cal.component(.hour, from: cursor),
                                     minute: 0, second: 0, of: cursor)!
            let nextHour = cal.date(byAdding: .hour, value: 1, to: hourStart)!
            let cellEnd = min(nextHour, actEnd)
            let seconds = cellEnd.timeIntervalSince(cursor)

            let dayIndex = cal.dateComponents([.day], from: weekStart, to: hourStart).day ?? 0
            let hour = cal.component(.hour, from: hourStart)
            guard dayIndex >= 0, dayIndex < 7, hour >= 0, hour < 24 else {
                cursor = cellEnd
                continue
            }
            totals[dayIndex][hour] += seconds
            if let cat = a.categoryId {
                dominant[dayIndex][hour][cat, default: 0] += seconds
            }
            cursor = cellEnd
        }
    }

    var grid: [[HeatmapCell]] = []
    for day in 0..<7 {
        var row: [HeatmapCell] = []
        for hour in 0..<24 {
            let total = Int(totals[day][hour])
            let dom = dominant[day][hour].max(by: { $0.value < $1.value })?.key
            row.append(HeatmapCell(dayIndex: day, hour: hour,
                                   totalSeconds: total,
                                   dominantCategoryId: dom))
        }
        grid.append(row)
    }
    return grid
}
```

- [ ] **Step 4: Run; tests pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Queries/ReportQueries.swift \
        TimedriftTests/QueriesTests/ReportQueriesHeatmapTests.swift
git commit -m "feat(queries): ReportQueries.heatmap (7x24)"
```

---

### Task 1.6: ReportQueries — topApps + topSites + rank change

**Files:**
- Modify: `Timedrift/Core/Queries/ReportQueries.swift`
- Test: `TimedriftTests/QueriesTests/ReportQueriesRankTests.swift` (create)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesRankTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
    }

    private func insertApp(_ bundle: String, _ name: String, seconds: Int, at start: Date) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: bundle, appName: name, windowTitle: nil,
                             startTime: start,
                             endTime: start.addingTimeInterval(TimeInterval(seconds)),
                             isIdle: false, categoryId: workId,
                             createdAt: start)
            try a.insert(db)
        }
    }

    func test_topApps_orderedBySecondsDesc() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insertApp("A", "Alpha", seconds: 600, at: weekStart.addingTimeInterval(3600))
        try insertApp("B", "Bravo", seconds: 1800, at: weekStart.addingTimeInterval(7200))

        let result = try db.dbPool.read { db in
            try ReportQueries.topApps(db, weekStart: weekStart, limit: 5)
        }
        XCTAssertEqual(result.first?.identifier, "B")
        XCTAssertEqual(result.first?.totalSeconds, 1800)
    }

    func test_topApps_rankChangeNewWhenAbsentInPreviousWeek() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insertApp("A", "Alpha", seconds: 600, at: weekStart.addingTimeInterval(3600))

        let result = try db.dbPool.read { db in
            try ReportQueries.topApps(db, weekStart: weekStart, limit: 5)
        }
        XCTAssertEqual(result.first?.rankChange, .new)
    }

    func test_topApps_rankChangeSameWhenIdenticalOrder() throws {
        let cal = Calendar.current
        let thisWeek = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let prevWeek = cal.date(byAdding: .day, value: -7, to: thisWeek)!
        try insertApp("A", "Alpha", seconds: 600, at: prevWeek.addingTimeInterval(3600))
        try insertApp("A", "Alpha", seconds: 600, at: thisWeek.addingTimeInterval(3600))

        let result = try db.dbPool.read { db in
            try ReportQueries.topApps(db, weekStart: thisWeek, limit: 5)
        }
        XCTAssertEqual(result.first?.rankChange, .same)
    }
}
```

- [ ] **Step 2: Run; fails**

- [ ] **Step 3: Implement topApps and topSites**

Add to `ReportQueries`:

```swift
static func topApps(_ db: Database, weekStart: Date, limit: Int) throws -> [RankedItem] {
    let cal = Calendar.current
    let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
    let prevStart = cal.date(byAdding: .day, value: -7, to: weekStart)!

    let this = try appAggregates(db, from: weekStart, to: weekEnd)
    let prev = try appAggregates(db, from: prevStart, to: weekStart)
    return rankedItems(current: this, previous: prev, limit: limit)
}

static func topSites(_ db: Database, weekStart: Date, limit: Int) throws -> [RankedItem] {
    let cal = Calendar.current
    let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
    let prevStart = cal.date(byAdding: .day, value: -7, to: weekStart)!

    let this = try domainAggregates(db, from: weekStart, to: weekEnd)
    let prev = try domainAggregates(db, from: prevStart, to: weekStart)
    return rankedItems(current: this, previous: prev, limit: limit)
}

// MARK: - Helpers

private struct Aggregate {
    let identifier: String
    let displayName: String
    let categoryId: Int64?
    let seconds: Double
}

private static func appAggregates(_ db: Database, from start: Date, to end: Date) throws -> [Aggregate] {
    let acts = try Activity
        .filter(Activity.Columns.isIdle == false)
        .filter(Activity.Columns.startTime < end)
        .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > start)
        .fetchAll(db)
    struct Acc { var name: String; var seconds: Double; var cat: Int64? }
    var by: [String: Acc] = [:]
    for a in acts {
        let s = max(0, min(a.endTime ?? end, end).timeIntervalSince(max(a.startTime, start)))
        guard s > 0 else { continue }
        if var x = by[a.bundleId] {
            x.seconds += s
            if x.cat == nil { x.cat = a.categoryId }
            by[a.bundleId] = x
        } else {
            by[a.bundleId] = Acc(name: a.appName, seconds: s, cat: a.categoryId)
        }
    }
    return by.map { Aggregate(identifier: $0.key, displayName: $0.value.name,
                              categoryId: $0.value.cat, seconds: $0.value.seconds) }
}

private static func domainAggregates(_ db: Database, from start: Date, to end: Date) throws -> [Aggregate] {
    let visits = try WebsiteVisit
        .filter(WebsiteVisit.Columns.startTime < end)
        .filter(WebsiteVisit.Columns.endTime == nil || WebsiteVisit.Columns.endTime > start)
        .fetchAll(db)
    var by: [String: Double] = [:]
    for v in visits {
        let s = max(0, min(v.endTime ?? end, end).timeIntervalSince(max(v.startTime, start)))
        guard s > 0 else { continue }
        by[v.domain, default: 0] += s
    }
    return by.map { Aggregate(identifier: $0.key, displayName: $0.key,
                              categoryId: nil, seconds: $0.value) }
}

private static func rankedItems(current: [Aggregate],
                                previous: [Aggregate],
                                limit: Int) -> [RankedItem] {
    let sortedNow = current.sorted {
        if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
        return $0.identifier < $1.identifier
    }
    let sortedPrev = previous.sorted {
        if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
        return $0.identifier < $1.identifier
    }
    let prevRank: [String: Int] = Dictionary(uniqueKeysWithValues:
        sortedPrev.enumerated().map { ($1.identifier, $0) })

    return sortedNow.prefix(limit).enumerated().map { idx, agg in
        let change: RankChange
        if let p = prevRank[agg.identifier] {
            if p == idx { change = .same }
            else if p > idx { change = .up(p - idx) }
            else { change = .down(idx - p) }
        } else {
            change = .new
        }
        return RankedItem(identifier: agg.identifier,
                          displayName: agg.displayName,
                          categoryId: agg.categoryId,
                          totalSeconds: Int(agg.seconds),
                          rankChange: change)
    }
}
```

- [ ] **Step 4: Run; tests pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Queries/ReportQueries.swift \
        TimedriftTests/QueriesTests/ReportQueriesRankTests.swift
git commit -m "feat(queries): ReportQueries.topApps/topSites with rank change"
```

---

### Task 1.7: ReportQueries — deepWorkSessions

**Files:**
- Modify: `Timedrift/Core/Queries/ReportQueries.swift`
- Test: `TimedriftTests/QueriesTests/ReportQueriesDeepWorkTests.swift` (create)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesDeepWorkTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!
    var playId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
            playId = try Category.filter(Category.Columns.key == "play").fetchOne(db)!.id!
        }
    }

    private func insert(_ bundle: String, _ start: Date, _ end: Date, cat: Int64, idle: Bool = false) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: bundle, appName: bundle, windowTitle: nil,
                             startTime: start, endTime: end,
                             isIdle: idle, categoryId: cat,
                             createdAt: start)
            try a.insert(db)
        }
    }

    func test_deepWork_singleSessionOverThreshold() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let s = weekStart.addingTimeInterval(3600)
        try insert("Xcode", s, s.addingTimeInterval(2400), cat: workId) // 40 min

        let result = try db.dbPool.read { db in
            try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                               workCategoryId: workId,
                                               minSeconds: 1800)
        }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].bundleId, "Xcode")
    }

    func test_deepWork_belowThresholdExcluded() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let s = weekStart.addingTimeInterval(3600)
        try insert("Xcode", s, s.addingTimeInterval(1500), cat: workId) // 25 min

        let result = try db.dbPool.read { db in
            try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                               workCategoryId: workId,
                                               minSeconds: 1800)
        }
        XCTAssertTrue(result.isEmpty)
    }

    func test_deepWork_bundleChangeBreaksSession() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let s = weekStart.addingTimeInterval(3600)
        try insert("Xcode", s, s.addingTimeInterval(900), cat: workId)
        try insert("VSCode", s.addingTimeInterval(900), s.addingTimeInterval(1800), cat: workId)

        let result = try db.dbPool.read { db in
            try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                               workCategoryId: workId,
                                               minSeconds: 1800)
        }
        XCTAssertTrue(result.isEmpty)
    }

    func test_deepWork_playInterruptionBreaksSession() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let s = weekStart.addingTimeInterval(3600)
        try insert("Xcode", s, s.addingTimeInterval(1000), cat: workId)
        try insert("Spotify", s.addingTimeInterval(1000), s.addingTimeInterval(1100), cat: playId)
        try insert("Xcode", s.addingTimeInterval(1100), s.addingTimeInterval(2900), cat: workId)

        let result = try db.dbPool.read { db in
            try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                               workCategoryId: workId,
                                               minSeconds: 1800)
        }
        XCTAssertTrue(result.isEmpty) // each Xcode segment too short
    }
}
```

- [ ] **Step 2: Run; fails**

- [ ] **Step 3: Implement deepWorkSessions**

Add to `ReportQueries`:

```swift
static func deepWorkSessions(_ db: Database,
                             weekStart: Date,
                             workCategoryId: Int64,
                             minSeconds: Int = 1800) throws -> [DeepWorkSession] {
    let cal = Calendar.current
    let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
    let acts = try Activity
        .filter(Activity.Columns.isIdle == false)
        .filter(Activity.Columns.startTime < weekEnd)
        .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > weekStart)
        .order(Activity.Columns.startTime)
        .fetchAll(db)

    var sessions: [DeepWorkSession] = []
    var run: (bundleId: String, appName: String, start: Date, end: Date)?

    for a in acts {
        let clipStart = max(a.startTime, weekStart)
        let clipEnd = min(a.endTime ?? weekEnd, weekEnd)
        guard clipEnd > clipStart else { continue }

        let isWork = a.categoryId == workCategoryId && !a.isIdle

        if isWork, var current = run, current.bundleId == a.bundleId, clipStart <= current.end {
            current.end = max(current.end, clipEnd)
            run = current
        } else {
            if let current = run, current.end.timeIntervalSince(current.start) >= Double(minSeconds) {
                sessions.append(DeepWorkSession(startTime: current.start,
                                                endTime: current.end,
                                                bundleId: current.bundleId,
                                                appName: current.appName))
            }
            run = isWork ? (a.bundleId, a.appName, clipStart, clipEnd) : nil
        }
    }
    if let current = run, current.end.timeIntervalSince(current.start) >= Double(minSeconds) {
        sessions.append(DeepWorkSession(startTime: current.start,
                                        endTime: current.end,
                                        bundleId: current.bundleId,
                                        appName: current.appName))
    }
    return sessions
}
```

- [ ] **Step 4: Run; tests pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Queries/ReportQueries.swift \
        TimedriftTests/QueriesTests/ReportQueriesDeepWorkTests.swift
git commit -m "feat(queries): ReportQueries.deepWorkSessions"
```

---

### Task 1.8: ReportQueries — fragmentationRatio + dataDays

**Files:**
- Modify: `Timedrift/Core/Queries/ReportQueries.swift`
- Test: `TimedriftTests/QueriesTests/ReportQueriesFragmentationTests.swift` (create)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesFragmentationTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
    }

    private func insert(_ start: Date, durationSec: Int) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: "X", appName: "X", windowTitle: nil,
                             startTime: start,
                             endTime: start.addingTimeInterval(TimeInterval(durationSec)),
                             isIdle: false, categoryId: workId,
                             createdAt: start)
            try a.insert(db)
        }
    }

    func test_fragmentation_zeroWhenNoData() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let ratio = try db.dbPool.read { db in
            try ReportQueries.fragmentationRatio(db, weekStart: weekStart, subSeconds: 300)
        }
        XCTAssertEqual(ratio, 0)
    }

    func test_fragmentation_halfWhenHalfTimeFragmented() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try insert(weekStart.addingTimeInterval(3600), durationSec: 120)   // <5m fragment
        try insert(weekStart.addingTimeInterval(7200), durationSec: 120)   // <5m fragment
        try insert(weekStart.addingTimeInterval(10800), durationSec: 240)  // total fragments = 480s
        try insert(weekStart.addingTimeInterval(20000), durationSec: 480)  // long session 480s

        let ratio = try db.dbPool.read { db in
            try ReportQueries.fragmentationRatio(db, weekStart: weekStart, subSeconds: 300)
        }
        XCTAssertEqual(ratio, 0.5, accuracy: 0.001)
    }

    func test_dataDays_countsDistinctLocalDays() throws {
        let weekStart = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let day0 = weekStart.addingTimeInterval(3600)
        let day2 = weekStart.addingTimeInterval(2 * 86_400 + 3600)
        let day5 = weekStart.addingTimeInterval(5 * 86_400 + 3600)
        try insert(day0, durationSec: 600)
        try insert(day2, durationSec: 600)
        try insert(day5, durationSec: 600)

        let days = try db.dbPool.read { db in
            try ReportQueries.dataDays(db, weekStart: weekStart)
        }
        XCTAssertEqual(days, 3)
    }
}
```

- [ ] **Step 2: Run; fails**

- [ ] **Step 3: Implement**

Add to `ReportQueries`:

```swift
static func fragmentationRatio(_ db: Database,
                               weekStart: Date,
                               subSeconds: Int = 300) throws -> Double {
    let cal = Calendar.current
    let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
    let acts = try Activity
        .filter(Activity.Columns.isIdle == false)
        .filter(Activity.Columns.startTime < weekEnd)
        .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > weekStart)
        .fetchAll(db)

    var totalSeconds = 0.0
    var fragmentSeconds = 0.0
    for a in acts {
        let s = max(0, min(a.endTime ?? weekEnd, weekEnd).timeIntervalSince(max(a.startTime, weekStart)))
        guard s > 0 else { continue }
        totalSeconds += s
        if s < Double(subSeconds) { fragmentSeconds += s }
    }
    return totalSeconds == 0 ? 0 : fragmentSeconds / totalSeconds
}

static func dataDays(_ db: Database, weekStart: Date) throws -> Int {
    let cal = Calendar.current
    let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
    let acts = try Activity
        .filter(Activity.Columns.isIdle == false)
        .filter(Activity.Columns.startTime < weekEnd)
        .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > weekStart)
        .fetchAll(db)

    var days = Set<Int>()
    for a in acts {
        let s = max(a.startTime, weekStart)
        let dayIndex = cal.dateComponents([.day], from: weekStart, to: s).day ?? 0
        if dayIndex >= 0 && dayIndex < 7 { days.insert(dayIndex) }
    }
    return days.count
}
```

- [ ] **Step 4: Run; tests pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Queries/ReportQueries.swift \
        TimedriftTests/QueriesTests/ReportQueriesFragmentationTests.swift
git commit -m "feat(queries): ReportQueries.fragmentationRatio + dataDays"
```

---

### Task 1.9: ReportQueries — newcomersAndDeparted + hourBreakdown

**Files:**
- Modify: `Timedrift/Core/Queries/ReportQueries.swift`
- Test: `TimedriftTests/QueriesTests/ReportQueriesChangesTests.swift` (create)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportQueriesChangesTests: XCTestCase {
    var db: DatabaseManager!
    var workId: Int64!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        try db.dbPool.read { db in
            workId = try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
    }

    private func insertApp(_ bundle: String, _ name: String, at: Date, dur: Int = 600) throws {
        try db.dbPool.write { db in
            var a = Activity(id: nil, uuid: UUID().uuidString,
                             bundleId: bundle, appName: name, windowTitle: nil,
                             startTime: at,
                             endTime: at.addingTimeInterval(TimeInterval(dur)),
                             isIdle: false, categoryId: workId,
                             createdAt: at)
            try a.insert(db)
        }
    }

    func test_newcomers_includeAppsFirstSeenThisWeek() throws {
        let cal = Calendar.current
        let thisWeek = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let prevWeek = cal.date(byAdding: .day, value: -7, to: thisWeek)!
        try insertApp("Old", "Old", at: prevWeek.addingTimeInterval(3600))
        try insertApp("Old", "Old", at: thisWeek.addingTimeInterval(3600))
        try insertApp("New", "New", at: thisWeek.addingTimeInterval(7200))

        let (newcomers, _) = try db.dbPool.read { db in
            try ReportQueries.newcomersAndDeparted(db, weekStart: thisWeek)
        }
        XCTAssertTrue(newcomers.contains(.app(bundleId: "New", appName: "New")))
        XCTAssertFalse(newcomers.contains(.app(bundleId: "Old", appName: "Old")))
    }

    func test_departed_includeAppsPresentLastWeekButNotThis() throws {
        let cal = Calendar.current
        let thisWeek = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let prevWeek = cal.date(byAdding: .day, value: -7, to: thisWeek)!
        try insertApp("Gone", "Gone", at: prevWeek.addingTimeInterval(3600))

        let (_, departed) = try db.dbPool.read { db in
            try ReportQueries.newcomersAndDeparted(db, weekStart: thisWeek)
        }
        XCTAssertTrue(departed.contains(.app(bundleId: "Gone", appName: "Gone")))
    }
}
```

- [ ] **Step 2: Run; fails**

- [ ] **Step 3: Implement**

Add to `ReportQueries`:

```swift
static func newcomersAndDeparted(_ db: Database, weekStart: Date)
    throws -> (newcomers: [ReportEntity], departed: [ReportEntity])
{
    let cal = Calendar.current
    let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
    let prevStart = cal.date(byAdding: .day, value: -7, to: weekStart)!

    let thisApps = try appsAndDomains(db, from: weekStart, to: weekEnd)
    let prevApps = try appsAndDomains(db, from: prevStart, to: weekStart)

    let thisIds = Set(thisApps.map(\.id))
    let prevIds = Set(prevApps.map(\.id))

    let newIds = thisIds.subtracting(prevIds)
    let outIds = prevIds.subtracting(thisIds)

    let newcomers = thisApps.filter { newIds.contains($0.id) }
    let departed = prevApps.filter { outIds.contains($0.id) }
    return (newcomers, departed)
}

private static func appsAndDomains(_ db: Database, from start: Date, to end: Date) throws -> [ReportEntity] {
    let acts = try Activity
        .filter(Activity.Columns.isIdle == false)
        .filter(Activity.Columns.startTime < end)
        .filter(Activity.Columns.endTime == nil || Activity.Columns.endTime > start)
        .fetchAll(db)
    var appsBy: [String: String] = [:]
    for a in acts { appsBy[a.bundleId] = a.appName }

    let visits = try WebsiteVisit
        .filter(WebsiteVisit.Columns.startTime < end)
        .filter(WebsiteVisit.Columns.endTime == nil || WebsiteVisit.Columns.endTime > start)
        .fetchAll(db)
    var domains = Set<String>()
    for v in visits { domains.insert(v.domain) }

    let appEntities = appsBy.map { ReportEntity.app(bundleId: $0.key, appName: $0.value) }
    let siteEntities = domains.map { ReportEntity.site(domain: $0) }
    return appEntities + siteEntities
}

static func hourBreakdown(_ db: Database,
                          weekStart: Date,
                          dayIndex: Int,
                          hour: Int,
                          limit: Int = 2) throws -> [RankedItem] {
    let cal = Calendar.current
    guard let dayStart = cal.date(byAdding: .day, value: dayIndex, to: weekStart),
          let hourStart = cal.date(bySettingHour: hour, minute: 0, second: 0, of: dayStart) else {
        return []
    }
    let hourEnd = cal.date(byAdding: .hour, value: 1, to: hourStart)!
    let aggs = try appAggregates(db, from: hourStart, to: hourEnd)
    return rankedItems(current: aggs, previous: [], limit: limit)
}
```

- [ ] **Step 4: Run; tests pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Queries/ReportQueries.swift \
        TimedriftTests/QueriesTests/ReportQueriesChangesTests.swift
git commit -m "feat(queries): newcomersAndDeparted + hourBreakdown"
```

---

## Phase 2 — Generation Pipeline

### Task 2.1: ReportGenerator

**Files:**
- Create: `Timedrift/Core/Reports/ReportGenerator.swift`
- Test: `TimedriftTests/ReportTests/ReportGeneratorTests.swift` (create folder)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportGeneratorTests: XCTestCase {
    var db: DatabaseManager!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
    }

    func test_returnsNil_whenWeekNotReady() throws {
        let nextWeek = Date().weekRange.start.addingTimeInterval(7 * 86_400)
        let gen = ReportGenerator()
        let result = try db.dbPool.read { db in
            try gen.generate(weekStart: nextWeek, in: db, now: Date())
        }
        XCTAssertNil(result)
    }

    func test_returnsNil_whenDataDaysBelow3() throws {
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: Date().weekRange.start)!
        // No inserts → 0 dataDays
        let gen = ReportGenerator()
        let result = try db.dbPool.read { db in
            try gen.generate(weekStart: lastWeek, in: db, now: Date())
        }
        XCTAssertNil(result)
    }

    func test_returnsPayload_whenReadyAndEnoughData() throws {
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: Date().weekRange.start)!
        let workId = try db.dbPool.read { db in
            try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
        for i in 0..<3 {
            let s = lastWeek.addingTimeInterval(Double(i) * 86_400 + 3600)
            try db.dbPool.write { db in
                var a = Activity(id: nil, uuid: UUID().uuidString,
                                 bundleId: "X", appName: "X", windowTitle: nil,
                                 startTime: s, endTime: s.addingTimeInterval(600),
                                 isIdle: false, categoryId: workId, createdAt: s)
                try a.insert(db)
            }
        }
        let gen = ReportGenerator()
        let result = try db.dbPool.read { db in
            try gen.generate(weekStart: lastWeek, in: db, now: Date())
        }
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.dataDays, 3)
    }
}
```

- [ ] **Step 2: Run; fails**

- [ ] **Step 3: Implement**

Create `Timedrift/Core/Reports/ReportGenerator.swift`:

```swift
import Foundation
import GRDB

final class ReportGenerator {
    func generate(weekStart: Date, in db: Database, now: Date = Date()) throws -> WeeklyReportPayload? {
        guard weekStart.isReportReady(now: now) else { return nil }

        let dataDays = try ReportQueries.dataDays(db, weekStart: weekStart)
        guard dataDays >= 3 else { return nil }

        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let prevStart = cal.date(byAdding: .day, value: -7, to: weekStart)!

        let work = try Category.filter(Category.Columns.key == "work").fetchOne(db)
        let play = try Category.filter(Category.Columns.key == "play").fetchOne(db)
        let neutral = try Category.filter(Category.Columns.key == "neutral").fetchOne(db)
        guard let workId = work?.id, let playId = play?.id, let neutralId = neutral?.id else {
            return nil
        }

        let totals = try ReportQueries.totals(db, from: weekStart, to: weekEnd,
                                              workId: workId, playId: playId, neutralId: neutralId)
        let prevTotals = try ReportQueries.totals(db, from: prevStart, to: weekStart,
                                                  workId: workId, playId: playId, neutralId: neutralId)
        let heat = try ReportQueries.heatmap(db, weekStart: weekStart)
        let apps = try ReportQueries.topApps(db, weekStart: weekStart, limit: 5)
        let sites = try ReportQueries.topSites(db, weekStart: weekStart, limit: 5)
        let deep = try ReportQueries.deepWorkSessions(db, weekStart: weekStart,
                                                      workCategoryId: workId)
        let frag = try ReportQueries.fragmentationRatio(db, weekStart: weekStart)
        let (newcomers, departed) = try ReportQueries.newcomersAndDeparted(db, weekStart: weekStart)

        return WeeklyReportPayload(totals: totals,
                                   previousTotals: prevTotals,
                                   heatmap: heat,
                                   topApps: apps,
                                   topSites: sites,
                                   deepWorkSessions: deep,
                                   fragmentationRatio: frag,
                                   newcomers: newcomers,
                                   departed: departed,
                                   dataDays: dataDays)
    }
}
```

- [ ] **Step 4: Run; tests pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Reports/ReportGenerator.swift \
        TimedriftTests/ReportTests/ReportGeneratorTests.swift
git commit -m "feat(reports): ReportGenerator composes queries into payload"
```

---

### Task 2.2: ReportStore — save/load/recent

**Files:**
- Create: `Timedrift/Core/Reports/ReportStore.swift`
- Test: `TimedriftTests/ReportTests/ReportStoreTests.swift` (create)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportStoreTests: XCTestCase {
    var db: DatabaseManager!
    var store: ReportStore!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        store = ReportStore(dbPool: db.dbPool)
    }

    private func makePayload() -> WeeklyReportPayload {
        WeeklyReportPayload(totals: .zero, previousTotals: .zero,
                            heatmap: Array(repeating: Array(repeating:
                                HeatmapCell(dayIndex: 0, hour: 0, totalSeconds: 0, dominantCategoryId: nil),
                                count: 24), count: 7),
                            topApps: [], topSites: [], deepWorkSessions: [],
                            fragmentationRatio: 0, newcomers: [], departed: [], dataDays: 0)
    }

    func test_save_thenLoad_roundTrip() throws {
        let week = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try store.save(makePayload(), weekStart: week, now: Date())

        let loaded = store.load(weekStart: week)
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.weekStart, week)
        XCTAssertTrue(loaded!.isUnread)
    }

    func test_save_isUpsertByWeekStart() throws {
        let week = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        try store.save(makePayload(), weekStart: week, now: Date())
        try store.save(makePayload(), weekStart: week, now: Date())

        let count = try db.dbPool.read { db in
            try ReportRecord.fetchCount(db)
        }
        XCTAssertEqual(count, 1)
    }

    func test_recent_returnsDesc() throws {
        let cal = Calendar.current
        let w0 = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
        let w1 = cal.date(byAdding: .day, value: -7, to: w0)!
        let w2 = cal.date(byAdding: .day, value: -14, to: w0)!
        try store.save(makePayload(), weekStart: w1, now: Date())
        try store.save(makePayload(), weekStart: w0, now: Date())
        try store.save(makePayload(), weekStart: w2, now: Date())

        let r = store.recent(limit: 10)
        XCTAssertEqual(r.map(\.weekStart), [w0, w1, w2])
    }
}
```

- [ ] **Step 2: Run; fails**

- [ ] **Step 3: Implement**

Create `Timedrift/Core/Reports/ReportStore.swift`:

```swift
import Foundation
import GRDB
import Combine

final class ReportStore {
    let dbPool: DatabasePool
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(dbPool: DatabasePool) {
        self.dbPool = dbPool
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        self.encoder = enc
        self.decoder = dec
    }

    func save(_ payload: WeeklyReportPayload, weekStart: Date, now: Date = Date()) throws {
        let json = try encoder.encode(payload)
        let payloadString = String(data: json, encoding: .utf8) ?? "{}"
        try dbPool.write { db in
            if var existing = try ReportRecord
                .filter(ReportRecord.Columns.weekStart == weekStart)
                .fetchOne(db) {
                existing.payload = payloadString
                existing.generatedAt = now
                try existing.update(db)
            } else {
                var rec = ReportRecord(id: nil,
                                       uuid: UUID().uuidString,
                                       weekStart: weekStart,
                                       generatedAt: now,
                                       readAt: nil,
                                       payload: payloadString,
                                       createdAt: now)
                try rec.insert(db)
            }
        }
    }

    func load(weekStart: Date) -> WeeklyReport? {
        try? dbPool.read { db in
            guard let rec = try ReportRecord
                .filter(ReportRecord.Columns.weekStart == weekStart)
                .fetchOne(db) else { return nil }
            return try hydrate(rec)
        } ?? nil
    }

    func recent(limit: Int) -> [WeeklyReport] {
        (try? dbPool.read { db in
            try ReportRecord
                .order(ReportRecord.Columns.weekStart.desc)
                .limit(limit)
                .fetchAll(db)
                .compactMap { try? self.hydrate($0) }
        }) ?? []
    }

    private func hydrate(_ rec: ReportRecord) throws -> WeeklyReport {
        let data = rec.payload.data(using: .utf8) ?? Data()
        let payload = try decoder.decode(WeeklyReportPayload.self, from: data)
        return WeeklyReport(weekStart: rec.weekStart,
                            generatedAt: rec.generatedAt,
                            readAt: rec.readAt,
                            payload: payload)
    }
}

struct WeeklyReport: Equatable {
    let weekStart: Date
    let generatedAt: Date
    let readAt: Date?
    let payload: WeeklyReportPayload
    var isUnread: Bool { readAt == nil }
}
```

- [ ] **Step 4: Run; tests pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Reports/ReportStore.swift \
        TimedriftTests/ReportTests/ReportStoreTests.swift
git commit -m "feat(reports): ReportStore save/load/recent with JSON payload"
```

---

### Task 2.3: ReportStore — markRead + unread observation

**Files:**
- Modify: `Timedrift/Core/Reports/ReportStore.swift`
- Modify: `TimedriftTests/ReportTests/ReportStoreTests.swift`

- [ ] **Step 1: Add failing tests**

Append to `ReportStoreTests`:

```swift
func test_markRead_setsReadAt() throws {
    let week = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
    try store.save(makePayload(), weekStart: week, now: Date())
    try store.markRead(weekStart: week, now: Date())

    let loaded = store.load(weekStart: week)
    XCTAssertNotNil(loaded?.readAt)
    XCTAssertFalse(loaded!.isUnread)
}

func test_unreadCount_reflectsState() throws {
    let cal = Calendar.current
    let w0 = Date(timeIntervalSince1970: 1_715_000_000).weekRange.start
    let w1 = cal.date(byAdding: .day, value: -7, to: w0)!
    try store.save(makePayload(), weekStart: w0, now: Date())
    try store.save(makePayload(), weekStart: w1, now: Date())
    XCTAssertEqual(store.unreadCount(), 2)
    try store.markRead(weekStart: w0, now: Date())
    XCTAssertEqual(store.unreadCount(), 1)
}
```

- [ ] **Step 2: Run; fails**

- [ ] **Step 3: Implement**

Add to `ReportStore`:

```swift
func markRead(weekStart: Date, now: Date = Date()) throws {
    try dbPool.write { db in
        try db.execute(sql: """
            UPDATE reports SET readAt = ? WHERE weekStart = ? AND readAt IS NULL
            """, arguments: [now, weekStart])
    }
}

func unreadCount() -> Int {
    (try? dbPool.read { db in
        try ReportRecord
            .filter(ReportRecord.Columns.readAt == nil)
            .fetchCount(db)
    }) ?? 0
}

func observeUnreadCount() -> AnyPublisher<Int, Never> {
    ValueObservation
        .tracking { db in
            try ReportRecord
                .filter(ReportRecord.Columns.readAt == nil)
                .fetchCount(db)
        }
        .publisher(in: dbPool)
        .replaceError(with: 0)
        .eraseToAnyPublisher()
}

func observeRecent(limit: Int) -> AnyPublisher<[WeeklyReport], Never> {
    let decoder = self.decoder
    return ValueObservation
        .tracking { db -> [WeeklyReport] in
            let recs = try ReportRecord
                .order(ReportRecord.Columns.weekStart.desc)
                .limit(limit)
                .fetchAll(db)
            return recs.compactMap { rec -> WeeklyReport? in
                guard let data = rec.payload.data(using: .utf8),
                      let payload = try? decoder.decode(WeeklyReportPayload.self, from: data)
                else { return nil }
                return WeeklyReport(weekStart: rec.weekStart,
                                    generatedAt: rec.generatedAt,
                                    readAt: rec.readAt,
                                    payload: payload)
            }
        }
        .publisher(in: dbPool)
        .replaceError(with: [])
        .eraseToAnyPublisher()
}
```

- [ ] **Step 4: Run; pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Reports/ReportStore.swift \
        TimedriftTests/ReportTests/ReportStoreTests.swift
git commit -m "feat(reports): ReportStore markRead + ValueObservation publishers"
```

---

### Task 2.4: ReportScheduler — backfill

**Files:**
- Create: `Timedrift/Core/Reports/ReportScheduler.swift`
- Test: `TimedriftTests/ReportTests/ReportSchedulerTests.swift` (create)

- [ ] **Step 1: Write failing test**

```swift
import XCTest
import GRDB
@testable import Timedrift

final class ReportSchedulerTests: XCTestCase {
    var db: DatabaseManager!
    var store: ReportStore!
    var generator: ReportGenerator!

    override func setUpWithError() throws {
        db = try DatabaseManager(location: .inMemory)
        try Seeds.run(in: db.dbPool, selfBundleId: "ai.supahuman.Tests")
        store = ReportStore(dbPool: db.dbPool)
        generator = ReportGenerator()
    }

    private func insertWorkAcrossDays(weekStart: Date, days: Int, workId: Int64) throws {
        for i in 0..<days {
            let s = weekStart.addingTimeInterval(Double(i) * 86_400 + 3600)
            try db.dbPool.write { db in
                var a = Activity(id: nil, uuid: UUID().uuidString,
                                 bundleId: "X", appName: "X", windowTitle: nil,
                                 startTime: s, endTime: s.addingTimeInterval(600),
                                 isIdle: false, categoryId: workId, createdAt: s)
                try a.insert(db)
            }
        }
    }

    func test_backfill_insertsRowForReadyWeekWithEnoughData() async throws {
        let workId = try db.dbPool.read { db in
            try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: Date().weekRange.start)!
        try insertWorkAcrossDays(weekStart: lastWeek, days: 4, workId: workId)

        let sched = ReportScheduler(store: store, generator: generator,
                                    dbPool: db.dbPool, clock: { Date() })
        try await sched.backfillOnLaunch()

        XCTAssertNotNil(store.load(weekStart: lastWeek))
    }

    func test_backfill_isIdempotent() async throws {
        let workId = try db.dbPool.read { db in
            try Category.filter(Category.Columns.key == "work").fetchOne(db)!.id!
        }
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: Date().weekRange.start)!
        try insertWorkAcrossDays(weekStart: lastWeek, days: 4, workId: workId)

        let sched = ReportScheduler(store: store, generator: generator,
                                    dbPool: db.dbPool, clock: { Date() })
        try await sched.backfillOnLaunch()
        try await sched.backfillOnLaunch()

        let count = try db.dbPool.read { db in try ReportRecord.fetchCount(db) }
        XCTAssertEqual(count, 1)
    }
}
```

- [ ] **Step 2: Run; fails**

- [ ] **Step 3: Implement**

Create `Timedrift/Core/Reports/ReportScheduler.swift`:

```swift
import Foundation
import GRDB
import AppKit

final class ReportScheduler {
    private let store: ReportStore
    private let generator: ReportGenerator
    private let dbPool: DatabasePool
    private let clock: () -> Date

    static let retentionDays = 365
    private var timer: Timer?

    init(store: ReportStore,
         generator: ReportGenerator,
         dbPool: DatabasePool,
         clock: @escaping () -> Date = Date.init) {
        self.store = store
        self.generator = generator
        self.dbPool = dbPool
        self.clock = clock
    }

    func backfillOnLaunch() async throws {
        let now = clock()
        let cal = Calendar.current
        let cutoff = now.addingTimeInterval(-Double(Self.retentionDays) * 86_400)

        var weekStart = cal.date(byAdding: .day, value: -7, to: now.weekRange.start)!
        while weekStart >= cutoff {
            if store.load(weekStart: weekStart) == nil {
                try await tryGenerate(weekStart: weekStart, now: now)
            }
            weekStart = cal.date(byAdding: .day, value: -7, to: weekStart)!
        }
    }

    private func tryGenerate(weekStart: Date, now: Date) async throws {
        guard weekStart.isReportReady(now: now) else { return }
        let payload = try dbPool.read { db in
            try self.generator.generate(weekStart: weekStart, in: db, now: now)
        }
        guard let payload else { return }
        try store.save(payload, weekStart: weekStart, now: now)
    }

    @MainActor
    func startHourlyCheck() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { try? await self.runOnce() }
        }
        NotificationCenter.default.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { try? await self?.runOnce() }
        }
    }

    func runOnce() async throws {
        let now = clock()
        let cal = Calendar.current
        let lastWeek = cal.date(byAdding: .day, value: -7, to: now.weekRange.start)!
        if store.load(weekStart: lastWeek) == nil {
            try await tryGenerate(weekStart: lastWeek, now: now)
        }
    }
}
```

- [ ] **Step 4: Run; tests pass**

- [ ] **Step 5: Commit**
```
git add Timedrift/Core/Reports/ReportScheduler.swift \
        TimedriftTests/ReportTests/ReportSchedulerTests.swift
git commit -m "feat(reports): ReportScheduler with backfill + hourly check"
```

---

### Task 2.5: Wire ReportScheduler into TimedriftApp

**Files:**
- Modify: `Timedrift/TimedriftApp.swift`

- [ ] **Step 1: Modify AppDelegate.applicationDidFinishLaunching**

In `TimedriftApp.swift`, add at top of `AppDelegate`:

```swift
private var reportScheduler: ReportScheduler?
```

In `applicationDidFinishLaunching` after `tracker.start()`, before the `if tracker.permissions.accessibility != .granted` check:

```swift
let store = ReportStore(dbPool: DatabaseManager.shared.dbPool)
let scheduler = ReportScheduler(store: store,
                                generator: ReportGenerator(),
                                dbPool: DatabaseManager.shared.dbPool)
reportScheduler = scheduler
scheduler.startHourlyCheck()
Task { try? await scheduler.backfillOnLaunch() }
```

- [ ] **Step 2: Build the app from Xcode (⌘B) and verify no compile errors**

- [ ] **Step 3: Run the app once, leave it for ≥ 1 second, then quit. Check the log doesn't have crashes.**

- [ ] **Step 4: Commit**
```
git add Timedrift/TimedriftApp.swift
git commit -m "feat(app): wire ReportScheduler at launch"
```

---

## Phase 3 — UI Building Blocks

Two parallel tracks. Manual QA — verify visually with seeded data.

### Task 3.1 (Track A): HeatmapView component

**Files:**
- Create: `Timedrift/Features/Report/HeatmapView.swift`

- [ ] **Step 1: Implement**

```swift
import SwiftUI

struct HeatmapView: View {
    let cells: [[HeatmapCell]]
    let categoryColors: [Int64: Color]
    let weekStart: Date
    var onHover: ((HeatmapCell) -> Void)? = nil

    private let hours = Array(0..<24)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            hourAxis
            ForEach(0..<7, id: \.self) { day in
                HStack(spacing: 2) {
                    Text(weekdayLabel(day))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 32, alignment: .trailing)
                    ForEach(hours, id: \.self) { hour in
                        let cell = cells[safe: day]?[safe: hour]
                            ?? HeatmapCell(dayIndex: day, hour: hour,
                                           totalSeconds: 0, dominantCategoryId: nil)
                        cellView(cell)
                    }
                }
            }
        }
    }

    private var hourAxis: some View {
        HStack(spacing: 2) {
            Spacer().frame(width: 32)
            ForEach(hours, id: \.self) { hour in
                Group {
                    if hour % 3 == 0 {
                        Text("\(hour)")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("")
                    }
                }
                .frame(width: 14, height: 10)
            }
        }
    }

    private func cellView(_ cell: HeatmapCell) -> some View {
        let base = cell.dominantCategoryId.flatMap { categoryColors[$0] }
            ?? Color.secondary.opacity(0.08)
        let opacity = max(0.10, min(1.0, Double(cell.totalSeconds) / 3600.0))
        return RoundedRectangle(cornerRadius: 2)
            .fill(base.opacity(cell.dominantCategoryId == nil ? 1.0 : opacity))
            .frame(width: 14, height: 14)
            .onHover { hovering in if hovering { onHover?(cell) } }
    }

    private func weekdayLabel(_ dayIndex: Int) -> String {
        let cal = Calendar.current
        let date = cal.date(byAdding: .day, value: dayIndex, to: weekStart) ?? weekStart
        let fmt = DateFormatter(); fmt.dateFormat = "EE"
        return fmt.string(from: date)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
```

- [ ] **Step 2: Add Xcode preview**

Append:
```swift
#Preview {
    let sample: [[HeatmapCell]] = (0..<7).map { d in
        (0..<24).map { h in
            HeatmapCell(dayIndex: d, hour: h,
                        totalSeconds: Int.random(in: 0...3600),
                        dominantCategoryId: 1)
        }
    }
    return HeatmapView(cells: sample,
                       categoryColors: [1: .green],
                       weekStart: Date().weekRange.start)
        .padding(20)
}
```

- [ ] **Step 3: Verify preview renders in Xcode**

- [ ] **Step 4: Commit**
```
git add Timedrift/Features/Report/HeatmapView.swift
git commit -m "feat(ui): HeatmapView reusable 7x24 component"
```

---

### Task 3.2 (Track B): Six cards

**Files (create each):**
- `Timedrift/Features/Report/Cards/WeekSummaryCard.swift`
- `Timedrift/Features/Report/Cards/HeatmapCard.swift`
- `Timedrift/Features/Report/Cards/TopRankCard.swift`
- `Timedrift/Features/Report/Cards/DeepWorkCard.swift`
- `Timedrift/Features/Report/Cards/FragmentationCard.swift`
- `Timedrift/Features/Report/Cards/ChangesCard.swift`

- [ ] **Step 1: Create a shared `CardContainer`**

`Timedrift/Features/Report/Cards/CardContainer.swift`:

```swift
import SwiftUI

struct CardContainer<Content: View>: View {
    let title: String
    let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(NSColor.controlBackgroundColor))
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
```

- [ ] **Step 2: WeekSummaryCard**

```swift
import SwiftUI

struct WeekSummaryCard: View {
    let totals: CategoryTotals
    let previous: CategoryTotals
    let categoryNames: [String]  // ["Work", "Play", "Neutral"]

    var body: some View {
        CardContainer("Week summary") {
            VStack(alignment: .leading, spacing: 6) {
                row(categoryNames[0], totals.workSeconds, previous.workSeconds)
                row(categoryNames[1], totals.playSeconds, previous.playSeconds)
                row(categoryNames[2], totals.neutralSeconds, previous.neutralSeconds)
            }
        }
    }

    private func row(_ label: String, _ now: Int, _ prev: Int) -> some View {
        let delta = now - prev
        return HStack {
            Text(label).frame(width: 80, alignment: .leading)
            Text(format(now)).monospacedDigit().frame(width: 80, alignment: .leading)
            if delta != 0 {
                Text(deltaText(delta))
                    .font(.caption)
                    .foregroundStyle(delta > 0 ? .green : .secondary)
            }
        }
    }

    private func format(_ s: Int) -> String {
        let h = s / 3600, m = (s % 3600) / 60
        return "\(h)h \(String(format: "%02d", m))m"
    }

    private func deltaText(_ d: Int) -> String {
        let sign = d > 0 ? "▲" : "▼"
        return "\(sign) \(format(abs(d))) vs last week"
    }
}
```

- [ ] **Step 3: HeatmapCard**

```swift
import SwiftUI

struct HeatmapCard: View {
    let cells: [[HeatmapCell]]
    let weekStart: Date
    let categoryColors: [Int64: Color]

    var body: some View {
        CardContainer("When did you spend your time") {
            HeatmapView(cells: cells,
                        categoryColors: categoryColors,
                        weekStart: weekStart)
        }
    }
}
```

- [ ] **Step 4: TopRankCard**

```swift
import SwiftUI

struct TopRankCard: View {
    let title: String
    let items: [RankedItem]

    var body: some View {
        CardContainer(title) {
            if items.isEmpty {
                Text("No data").foregroundStyle(.secondary).font(.callout)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items.indices, id: \.self) { i in
                        row(i + 1, items[i])
                    }
                }
            }
        }
    }

    private func row(_ rank: Int, _ item: RankedItem) -> some View {
        HStack {
            Text("\(rank).").frame(width: 24, alignment: .trailing)
            Text(item.displayName).lineLimit(1)
            Spacer()
            Text(formatDuration(item.totalSeconds))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            badge(item.rankChange)
        }
    }

    private func badge(_ change: RankChange) -> some View {
        Group {
            switch change {
            case .new:       Text("NEW").font(.caption2).foregroundStyle(.green)
            case .up(let n): Text("▲\(n)").font(.caption2).foregroundStyle(.green)
            case .down(let n): Text("▼\(n)").font(.caption2).foregroundStyle(.orange)
            case .same:      EmptyView()
            case .out:       Text("OUT").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 32, alignment: .trailing)
    }

    private func formatDuration(_ s: Int) -> String {
        let h = s / 3600, m = (s % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}
```

- [ ] **Step 5: DeepWorkCard**

```swift
import SwiftUI

struct DeepWorkCard: View {
    let sessions: [DeepWorkSession]

    var body: some View {
        CardContainer("Deep-work moments (≥ 30 min)") {
            if sessions.isEmpty {
                Text("No uninterrupted work sessions this week.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(sessions) { s in row(s) }
                }
            }
        }
    }

    private func row(_ s: DeepWorkSession) -> some View {
        let fmt = DateFormatter(); fmt.dateFormat = "EEE, MMM d · HH:mm"
        return HStack {
            Text(fmt.string(from: s.startTime))
            Text("→")
            let endFmt = DateFormatter(); endFmt.dateFormat = "HH:mm"
            Text(endFmt.string(from: s.endTime))
            Text("(\(durationText(s.durationSeconds)))").foregroundStyle(.secondary)
            Spacer()
            Text(s.appName).font(.callout)
        }
    }

    private func durationText(_ s: Int) -> String {
        let h = s / 3600, m = (s % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}
```

- [ ] **Step 6: FragmentationCard**

```swift
import SwiftUI

struct FragmentationCard: View {
    let ratio: Double  // 0–1

    var body: some View {
        CardContainer("Fragmented time") {
            Text("\(Int(ratio * 100))% of activity was in sessions under 5 minutes")
                .foregroundStyle(ratio > 0.3 ? .orange : .primary)
        }
    }
}
```

- [ ] **Step 7: ChangesCard**

```swift
import SwiftUI

struct ChangesCard: View {
    let newcomers: [ReportEntity]
    let departed: [ReportEntity]

    var body: some View {
        CardContainer("What changed") {
            VStack(alignment: .leading, spacing: 8) {
                line("New this week:", newcomers)
                line("Not seen:", departed)
            }
        }
    }

    private func line(_ label: String, _ items: [ReportEntity]) -> some View {
        HStack(alignment: .top) {
            Text(label).frame(width: 110, alignment: .leading).foregroundStyle(.secondary)
            Text(items.isEmpty ? "—" : items.map(name).joined(separator: ", "))
        }
    }

    private func name(_ e: ReportEntity) -> String {
        switch e {
        case .app(_, let name): return name
        case .site(let domain): return domain
        }
    }
}
```

- [ ] **Step 8: Add `#Preview` to each card with seeded sample data and verify in Xcode.**

- [ ] **Step 9: Commit**
```
git add Timedrift/Features/Report/Cards/
git commit -m "feat(ui): six Weekly Report cards"
```

---

## Phase 4 — Screens + Ambient Signals

### Task 4.1: WeeklyReportViewModel

**Files:**
- Create: `Timedrift/Features/Report/WeeklyReportViewModel.swift`

- [ ] **Step 1: Implement**

```swift
import Foundation
import Combine
import GRDB

enum ReportEmptyReason: Equatable {
    case currentWeekNotReady(readyAt: Date)
    case insufficientData
}

@MainActor
final class WeeklyReportViewModel: ObservableObject {
    @Published private(set) var report: WeeklyReport?
    @Published private(set) var emptyReason: ReportEmptyReason?
    @Published private(set) var weekStart: Date

    private let store: ReportStore

    init(store: ReportStore, weekStart: Date = Date().weekRange.start) {
        self.store = store
        self.weekStart = weekStart
        reload()
    }

    func reload(now: Date = Date()) {
        if let r = store.load(weekStart: weekStart) {
            report = r
            emptyReason = nil
        } else {
            report = nil
            if !weekStart.isReportReady(now: now) {
                let cal = Calendar.current
                let nextStart = cal.date(byAdding: .day, value: 7, to: weekStart)!
                let readyAt = cal.date(bySettingHour: 5, minute: 0, second: 0, of: nextStart)!
                emptyReason = .currentWeekNotReady(readyAt: readyAt)
            } else {
                emptyReason = .insufficientData
            }
        }
    }

    func onAppear() {
        if let r = report, r.isUnread {
            try? store.markRead(weekStart: weekStart)
            reload()
        }
    }

    func goPrevious() {
        weekStart = Calendar.current.date(byAdding: .day, value: -7, to: weekStart)!
        reload()
    }

    func goNext() {
        let candidate = Calendar.current.date(byAdding: .day, value: 7, to: weekStart)!
        let currentWeek = Date().weekRange.start
        guard candidate <= currentWeek else { return }
        weekStart = candidate
        reload()
    }

    func goCurrent() {
        weekStart = Date().weekRange.start
        reload()
    }
}
```

- [ ] **Step 2: Build (⌘B) and verify no errors**

- [ ] **Step 3: Commit**
```
git add Timedrift/Features/Report/WeeklyReportViewModel.swift
git commit -m "feat(ui): WeeklyReportViewModel"
```

---

### Task 4.2: WeeklyReportView

**Files:**
- Create: `Timedrift/Features/Report/WeeklyReportView.swift`

- [ ] **Step 1: Implement**

```swift
import SwiftUI
import GRDB

struct WeeklyReportView: View {
    @StateObject var vm: WeeklyReportViewModel
    @State private var categoryColors: [Int64: Color] = [:]
    @State private var categoryNames: [String] = ["Work", "Play", "Neutral"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let report = vm.report {
                    contentCards(for: report)
                } else if let reason = vm.emptyReason {
                    emptyState(for: reason)
                }
            }
            .padding(20)
        }
        .onAppear {
            vm.onAppear()
            loadCategoryColors()
        }
    }

    private var header: some View {
        HStack {
            Button { vm.goPrevious() } label: { Image(systemName: "chevron.left") }
            Text(weekTitle).font(.title3).bold()
            Button { vm.goNext() } label: { Image(systemName: "chevron.right") }
            Spacer()
            Button("This Week") { vm.goCurrent() }
        }
    }

    private var weekTitle: String {
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 6, to: vm.weekStart)!
        let fmt = DateFormatter(); fmt.dateFormat = "MMM d"
        let endFmt = DateFormatter(); endFmt.dateFormat = "MMM d, yyyy"
        return "\(fmt.string(from: vm.weekStart)) – \(endFmt.string(from: end))"
    }

    @ViewBuilder
    private func contentCards(for r: WeeklyReport) -> some View {
        WeekSummaryCard(totals: r.payload.totals,
                        previous: r.payload.previousTotals,
                        categoryNames: categoryNames)
        HeatmapCard(cells: r.payload.heatmap,
                    weekStart: r.weekStart,
                    categoryColors: categoryColors)
        HStack(alignment: .top, spacing: 16) {
            TopRankCard(title: "Top apps", items: r.payload.topApps)
            TopRankCard(title: "Top sites", items: r.payload.topSites)
        }
        DeepWorkCard(sessions: r.payload.deepWorkSessions)
        FragmentationCard(ratio: r.payload.fragmentationRatio)
        ChangesCard(newcomers: r.payload.newcomers, departed: r.payload.departed)
    }

    @ViewBuilder
    private func emptyState(for reason: ReportEmptyReason) -> some View {
        CardContainer("Not available yet") {
            switch reason {
            case .currentWeekNotReady(let readyAt):
                let fmt = DateFormatter(); fmt.dateStyle = .full; fmt.timeStyle = .short
                Text("This week's report will be ready at \(fmt.string(from: readyAt)).")
            case .insufficientData:
                Text("Not enough tracking data for this week (need at least 3 days).")
            }
        }
    }

    private func loadCategoryColors() {
        let dbPool = DatabaseManager.shared.dbPool
        try? dbPool.read { db in
            let cats = try Category.fetchAll(db)
            var dict: [Int64: Color] = [:]
            var names = ["Work", "Play", "Neutral"]
            for c in cats {
                if let id = c.id { dict[id] = Color(hex: c.color) ?? .secondary }
                if c.key == "work", names.indices.contains(0) { names[0] = c.displayName }
                if c.key == "play", names.indices.contains(1) { names[1] = c.displayName }
                if c.key == "neutral", names.indices.contains(2) { names[2] = c.displayName }
            }
            DispatchQueue.main.async {
                self.categoryColors = dict
                self.categoryNames = names
            }
        }
    }
}

private extension Color {
    init?(hex: String) {
        var s = hex; if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xff) / 255.0,
                  green: Double((v >> 8) & 0xff) / 255.0,
                  blue: Double(v & 0xff) / 255.0)
    }
}
```

- [ ] **Step 2: Build; manual QA — open Xcode preview, verify layout with seeded data**

- [ ] **Step 3: Commit**
```
git add Timedrift/Features/Report/WeeklyReportView.swift
git commit -m "feat(ui): WeeklyReportView assembling all cards"
```

---

### Task 4.3: ReportArchiveView

**Files:**
- Create: `Timedrift/Features/Report/ReportArchiveView.swift`

- [ ] **Step 1: Implement**

```swift
import SwiftUI
import Combine

@MainActor
final class ReportArchiveViewModel: ObservableObject {
    @Published private(set) var reports: [WeeklyReport] = []
    private var cancellable: AnyCancellable?
    let store: ReportStore

    init(store: ReportStore) {
        self.store = store
        cancellable = store.observeRecent(limit: 52)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.reports = $0 }
    }
}

struct ReportArchiveView: View {
    @StateObject var vm: ReportArchiveViewModel
    @State private var selectedWeek: Date?

    var body: some View {
        NavigationStack {
            if vm.reports.isEmpty {
                ContentUnavailableView("No reports yet",
                                       systemImage: "calendar",
                                       description: Text("Your first report will appear after your first full week of tracking."))
            } else {
                List(vm.reports, id: \.weekStart) { r in
                    NavigationLink(value: r.weekStart) {
                        row(r)
                    }
                }
                .navigationDestination(for: Date.self) { week in
                    WeeklyReportView(vm: WeeklyReportViewModel(store: vm.store,
                                                               weekStart: week))
                }
            }
        }
    }

    private func row(_ r: WeeklyReport) -> some View {
        HStack {
            if r.isUnread {
                Circle().fill(Color.accentColor).frame(width: 6, height: 6)
            } else {
                Spacer().frame(width: 6, height: 6)
            }
            Text(weekRangeText(r.weekStart))
            Spacer()
            if r.isUnread {
                Text("unread").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func weekRangeText(_ start: Date) -> String {
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 6, to: start)!
        let fmt = DateFormatter(); fmt.dateFormat = "MMM d"
        let endFmt = DateFormatter(); endFmt.dateFormat = "MMM d, yyyy"
        return "\(fmt.string(from: start)) – \(endFmt.string(from: end))"
    }
}
```

- [ ] **Step 2: Build; manual QA via preview**

- [ ] **Step 3: Commit**
```
git add Timedrift/Features/Report/ReportArchiveView.swift
git commit -m "feat(ui): ReportArchiveView with unread row indicator"
```

---

### Task 4.4: Dashboard sidebar entry + Window registration

**Files:**
- Modify: `Timedrift/Features/Dashboard/DashboardView.swift`
- Modify: `Timedrift/TimedriftApp.swift`

- [ ] **Step 1: Read existing DashboardView to see sidebar structure**

```
open Timedrift/Features/Dashboard/DashboardView.swift in Xcode
```

- [ ] **Step 2: Add a "Reports" tab/section to the sidebar**

In `DashboardView.swift`, locate the tab/section list and add a new entry that links to `ReportArchiveView`. Pass `ReportStore(dbPool: DatabaseManager.shared.dbPool)` to its view model.

Show an unread dot beside the "Reports" label when `unreadCount > 0`. Subscribe via:

```swift
@State private var unreadCount = 0
// in .onAppear, set up:
let store = ReportStore(dbPool: DatabaseManager.shared.dbPool)
cancellable = store.observeUnreadCount()
    .receive(on: DispatchQueue.main)
    .sink { unreadCount = $0 }
```

Render:
```swift
HStack {
    Text("Reports")
    if unreadCount > 0 {
        Circle().fill(Color.accentColor).frame(width: 6, height: 6)
    }
}
```

- [ ] **Step 3: Build, run, click "Reports" — verify archive opens and back-navigation works**

- [ ] **Step 4: Commit**
```
git add Timedrift/Features/Dashboard/DashboardView.swift \
        Timedrift/TimedriftApp.swift
git commit -m "feat(ui): Dashboard sidebar Reports entry with unread dot"
```

---

### Task 4.5: Menu-bar icon dot overlay

**Files:**
- Modify: `Timedrift/TimedriftApp.swift`

- [ ] **Step 1: Modify `menuBarLabel` to overlay a dot**

Add state to `TimedriftApp`:

```swift
@StateObject private var menuBarReports = MenuBarReportsObserver()
```

Wrap the existing icon image in a `ZStack`:

```swift
@ViewBuilder
private var menuBarLabel: some View {
    ZStack(alignment: .topTrailing) {
        baseIcon
        if menuBarReports.unreadCount > 0 {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 6, height: 6)
                .offset(x: 2, y: -2)
        }
    }
}

@ViewBuilder
private var baseIcon: some View {
    switch tracker.status {
    case .running: Image("MenuBarIcon")
    case .stopped: Image("MenuBarIcon").opacity(0.45)
    case .pausedByUser, .pausedDeveloperMode: Image(systemName: "pause.circle.fill")
    case .pausedNoPermission, .error: Image(systemName: "exclamationmark.triangle.fill")
    }
}
```

Create observer class in the same file:

```swift
@MainActor
final class MenuBarReportsObserver: ObservableObject {
    @Published var unreadCount = 0
    private var cancellable: AnyCancellable?

    init() {
        let store = ReportStore(dbPool: DatabaseManager.shared.dbPool)
        cancellable = store.observeUnreadCount()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.unreadCount = $0 }
    }
}
```

- [ ] **Step 2: Build and run; verify the dot appears on the menu-bar icon when an unread report exists, and disappears after opening it from the dashboard**

- [ ] **Step 3: Commit**
```
git add Timedrift/TimedriftApp.swift
git commit -m "feat(ui): menu-bar icon dot for unread reports"
```

---

## Phase 5 — Notifications (Optional)

Defer if not needed. Independent of Phase 1–4.

### Task 5.1: Settings toggle

**Files:**
- Modify: `Timedrift/Core/Settings/AppSettings.swift`
- Modify: `Timedrift/Features/Settings/SettingsView.swift`

- [ ] **Step 1: Add `weeklyReportNotificationEnabled: Bool` (default false) to `AppSettings`**

- [ ] **Step 2: Add a `Toggle("Weekly report notification", isOn: $settings.weeklyReportNotificationEnabled)` row to `SettingsView`**

- [ ] **Step 3: Commit**
```
git commit -m "feat(settings): weekly report notification toggle"
```

---

### Task 5.2: NSUserNotification on generation

**Files:**
- Modify: `Timedrift/Core/Reports/ReportScheduler.swift`
- Modify: `Timedrift/Resources/Info.plist`

- [ ] **Step 1: Add `NSUserNotificationsUsageDescription` to `Info.plist`**

- [ ] **Step 2: In `ReportScheduler.tryGenerate`, after `try store.save(...)`, if `AppSettings.shared.weeklyReportNotificationEnabled`, post a `UNUserNotificationCenter` notification: "Your weekly report is ready"**

- [ ] **Step 3: Test by enabling the toggle, then manually triggering `runOnce()` via the debugger; verify notification appears**

- [ ] **Step 4: Commit**
```
git commit -m "feat(reports): post NSUserNotification on report ready (opt-in)"
```

---

## Self-Review Notes

- All spec requirements (§§1–10) are covered by tasks above.
- No placeholders or "TBD"s in code blocks.
- Type names match across tasks: `WeeklyReportPayload`, `WeeklyReport`, `ReportRecord`, `ReportStore`, `ReportGenerator`, `ReportScheduler`, `CategoryTotals`, `HeatmapCell`, `RankedItem`, `RankChange`, `DeepWorkSession`, `ReportEntity`, `ReportEmptyReason`.
- `Date.isReportReady(now:)` signature consistent (testable).
- `ReportStore.save(_:weekStart:now:)` consistent in tests and call sites.
- Phase 4 UI tasks use the cards from Phase 3 directly; no missing dependencies.
- Phase 5 is clearly optional and isolated.
