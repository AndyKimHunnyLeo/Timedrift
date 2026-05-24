# Launch at Login — Design

**Date:** 2026-05-25
**Status:** Approved

## Goal

Let the user opt in to having Timedrift auto-start on macOS login from
the Settings → General tab. Replace the existing placeholder caption
("Auto-start on login is coming in a future version.") with a real
toggle backed by `SMAppService.mainApp`.

## Non-Goals

- Helper-bundle architecture (not needed — main app launches itself).
- A LaunchAgent `.plist` fallback for macOS < 13. Project's deployment
  target is macOS 13+; `SMAppService` is available and sufficient.
- Showing the user which install location will launch (`~/Applications`
  vs build folder). Noise > value for a personal-use tool.
- Tests. `SMAppService` reads/writes real system state with no
  injectable seam — manual QA only.

## Architecture

`SMAppService.mainApp` is the single source of truth for the
registration state. `AppSettings` mirrors it into a `@Published`
property so SwiftUI can bind a toggle, but never persists it to
`UserDefaults`. On launch, `AppSettings.init` reads the current
`SMAppService.mainApp.status` and sets the published value accordingly.

When the user flips the toggle:
- `true`  → `try SMAppService.mainApp.register()`
- `false` → `try SMAppService.mainApp.unregister()`

If the call throws — or completes without changing the status into the
expected post-state (`.enabled` / `.requiresApproval` after register,
`.notRegistered` / `.notFound` after unregister) — revert the published
value to the pre-flip state. There's no user-actionable recovery for
arbitrary `SMAppService` errors, and the toggle visibly snapping back
communicates failure.

If the post-register status is `.requiresApproval`, the toggle stays
`true` but a caption appears explaining that the user must approve in
System Settings → General → Login Items. A button next to the caption
opens that pane via `NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)`.

## Files

- **Modify** `Timedrift/Core/Settings/AppSettings.swift`
  - Add `import ServiceManagement`
  - Add `@Published var launchAtLogin: Bool` with a `didSet` that calls
    `register()` / `unregister()` and reverts on throw or
    `.notFound`-style negative status.
  - In `init()`, set `launchAtLogin = (SMAppService.mainApp.status == .enabled)`.
  - Add a public method `refreshLaunchAtLoginStatus()` callable from
    the view on appear (status can change behind our back if the user
    edits Login Items in System Settings).
  - Add a public computed property `launchAtLoginRequiresApproval: Bool`
    returning `SMAppService.mainApp.status == .requiresApproval`.

- **Modify** `Timedrift/Features/Settings/SettingsView.swift`
  - In `generalTab`, replace the placeholder `Text("Auto-start on login is coming in a future version.")` line with:
    - `Toggle("Launch at login", isOn: $settings.launchAtLogin)`
    - A conditional caption + "Open Login Items" button shown when
      `settings.launchAtLoginRequiresApproval` is true.
  - Add `.onAppear { settings.refreshLaunchAtLoginStatus() }` on the
    General tab so toggling System Settings out of band updates the UI.

## Manual QA

1. Build & install via `./scripts/install-and-run.sh`.
2. Open Settings → General. Toggle "Launch at login" on. Confirm
   it stays on after closing/reopening Settings.
3. `killall Timedrift`, then log out and log back in. Confirm
   Timedrift launches automatically (menu-bar icon appears).
4. Toggle off. Confirm Login Items in System Settings no longer
   lists Timedrift.
5. Toggle on, then go to System Settings → General → Login Items
   and remove Timedrift manually. Re-open Settings → General.
   Confirm toggle reflects the new (off) state.

## Risks

- Stable code-signing (`"Timedrift Dev"` per CLAUDE.md) is a hard
  prerequisite. Without it, every rebuild would invalidate the
  registration. CLAUDE.md already enforces this — no extra guard
  needed here.
- `SMAppService.mainApp` registers whatever app bundle is currently
  running. If the user runs the build-folder binary, that path is
  what gets registered. Mitigated socially via the install script;
  not worth a UI guard.
