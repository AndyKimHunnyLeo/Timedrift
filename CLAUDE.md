# Timedrift — Project Rules

## Code signing

**Never use ad-hoc signing (`CODE_SIGN_IDENTITY: "-"`).**

macOS TCC trusts permissions by `(bundleID + signature)`. Ad-hoc signing
gives every build a new `cdHash`, so the OS treats each rebuild as a
different app — the user is forced to re-grant Accessibility, Apple
Events, etc. on every build, and System Settings fills up with stale
"Timedrift" toggles that read ON but actually grant nothing.

This project uses a **stable self-signed identity** (`"Timedrift Dev"`)
in `project.yml`:

```yaml
settings:
  base:
    CODE_SIGN_STYLE: Manual
    CODE_SIGN_IDENTITY: "Timedrift Dev"
```

**Do not change `CODE_SIGN_IDENTITY` back to `"-"`** — it will silently
recreate the every-build-asks-for-permission problem.

### First-time setup on a new machine

The cert lives only in the local keychain (not in the repo). On a fresh
checkout, run once:

```bash
./scripts/setup-codesign-identity.sh
```

The script is idempotent — re-running is safe. It creates a
`Timedrift Dev` cert valid for 10 years.

### When permissions still misbehave

If permissions break after a deliberate cert change or environment
change, force a clean TCC re-prompt:

```bash
RESET_TCC=1 ./scripts/install-and-run.sh
```

The TCC reset is **opt-in**, not the default — under stable signing
the default behaviour is "permissions persist across rebuilds".

## Build & run

Use the install script, never run from `~/Documents` directly (macOS
prompts for "Files and Folders" privacy on every launch from there):

```bash
./scripts/install-and-run.sh
```

Installs to `~/Applications/Timedrift.app` and launches.

## Project generation

Xcode project is generated from `project.yml` via XcodeGen. After
adding/removing files, run:

```bash
xcodegen generate
```

`Timedrift.xcodeproj/` is **gitignored** — `project.yml` is the source
of truth. Any fresh checkout (or subagent / CI) must run
`xcodegen generate` before building.

## Tests

In-memory DB via `DatabaseManager(location: .inMemory)`. Don't reach
for mocks — GRDB's in-memory pool is fast enough that real-DB tests
are the default. See `TimedriftTests/QueriesTests/*` for the pattern.
