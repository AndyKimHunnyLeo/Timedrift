# Watching You — V2+ Backlog

**Date:** 2026-05-13
**Status:** Living document — append as ideas surface

Items deferred from V1 (`2026-05-13-watching-you-design.md`). Group, not strict priority.

---

## V2 — Standard usability (after V1 personal use validates the loop)

### Tracking
- **Browser URL / domain tracking**
  - Safari, Chrome, Arc via AppleScript
  - Populate `website_visits` table (schema already exists in V1)
  - Per-browser script; Automation permission flow
- **Rule matchType expansion**
  - `windowTitle` (substring/regex)
  - `domain` (browser visits)
  - `combination` (app + windowTitle)

### UI
- **Timeline view** — 24h Gantt-style strip
- **Weekly view** — Swift Charts bar chart
- **Monthly view** — Swift Charts donut + heatmap
- **Activity detail drawer** — click row to see windowTitle history, related visits
- **Rule editor GUI** — full CRUD with priority drag-to-reorder
- **Quick-classify UX upgrade** — drag-and-drop from unclassified list

### Data
- **Add/remove user categories** (V1 has fixed 3 system categories)
- **Per-rule isSystem flag** so user rules can be reset to seed defaults
- **Manual sensitive masking** — track time but not windowTitle/URL for flagged apps (hybrid mode from Q4)

---

## V3 — Release readiness

- Auto-start on login via `SMAppService`
- Data export (CSV, JSON)
- Data retention policy + cleanup job
- App icon design
- About screen, version info
- "Reset all data" option
- `.dmg` build pipeline
- Notarization (requires paid Apple Developer account)
- Sparkle for auto-update
- Crash reporting (Sentry or similar)

---

## Future (post-launch)

- **Server sync** — optional account, multi-device merge
- **Goals & alerts** — "Stop me if I exceed 1h of Play before noon"
- **Pomodoro / focus mode** — start tracked deep-work sessions
- **Calendar integration** — overlay meetings on timeline
- **AI categorisation** — suggest categories for unclassified apps via on-device model
- **Global keyboard shortcuts** — KeyboardShortcuts package, e.g. open dashboard
- **Reports** — weekly email/summary

---

## Tech debt / improvements to revisit

- Switch `Activity.windowTitle` matching to a tokenized full-text index if `windowTitle` rule volume grows
- Consider 1-minute pre-aggregated bucket table once chart queries get slow (>50k activities)
- Replace polling Timer with `AXObserver` for instant window-change events (lower CPU)
