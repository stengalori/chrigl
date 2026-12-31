# chrigl — agent guide

Native macOS launcher (SwiftUI + AppKit) with exactly three capabilities: launch apps, math, time/date.
Application launching and calculations are implemented; time/date calculations are still to come.
`SPEC.md` is the product contract. Read it before adding anything; its out-of-scope list is binding, not advisory.

## Verify

```sh
xcodebuild -scheme chrigl -configuration Debug -destination 'platform=macOS' build
```

The built app lands in DerivedData: `open ~/Library/Developer/Xcode/DerivedData/chrigl-*/Build/Products/Debug/chrigl.app`.
There is no automated UI check — a GUI launcher can't be smoke-tested headlessly, so verify launcher behaviour by running it.

The project has a `chriglTests` unit-test target. Run a focused suite while developing, then the full suite:

```sh
xcodebuild test -scheme chrigl -destination 'platform=macOS' -only-testing:chriglTests/<Suite>
xcodebuild test -scheme chrigl -destination 'platform=macOS'
```

## The project file is not what you expect

- `chrigl.xcodeproj/project.xcproj` is **JSON** (Xcode 27 format), not `project.pbxproj`. Don't look for the old file format.
- `chrigl/` is a **buildable folder**: any new `.swift` file placed there compiles with no project edit. Adding a source file
  never requires touching the project. Only edit the JSON for a new target, build setting, or dependency.
- No SPM packages, no workspace-level dependencies. Keep it that way.

## Toolchain constraints

- Xcode 27.2, Swift 5 language mode, `MACOSX_DEPLOYMENT_TARGET = 26.7.2`. This is deliberate and newer than the
  "macOS 14" the spec was originally drafted against — do not lower it.
- `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`: every type and function is MainActor-isolated unless marked otherwise.
  Mark pure logic `nonisolated`/`Sendable` instead of sprinkling `@MainActor`. The calculation engine and the future date
  parser must not import AppKit or SwiftUI so they stay testable and cheap.
- App Sandbox is OFF (`ENABLE_APP_SANDBOX = NO`). chrigl scans the user's home folder for `.app` bundles, and App Sandbox
  would require a folder-permission prompt to read it. Never add a network call — that is a product rule with no sandbox
  or entitlement enforcing it. No capability keys (`ENABLE_*_NETWORK_CONNECTIONS`, `ENABLE_RESOURCE_ACCESS_*`) are set in
  `project.xcproj` (Xcode still reports their defaults as `NO`); don't add any.
- `DEVELOPMENT_TEAM` is empty: builds are ad-hoc signed. Don't add signing config to make a build pass.
- User-facing strings are extracted automatically; keep them as literals inside `Text(...)` so Xcode can find them.

## Hard rules (from SPEC.md)

- 100% offline and private: no networking, telemetry, analytics, accounts, or third-party SDKs.
- **Never evaluate arbitrary code.** Math and time input go through our own tokenizer/parser. `NSExpression` is a
  language evaluator (and a format-string hazard), so it is not an acceptable shortcut — same for AppleScript, shell, `eval`.
- Keyboard-first, one unified input field, most-relevant result first, `Escape` dismisses.
- No Dock icon by default (`LSUIElement` in Info.plist); the launcher is summoned by a global hotkey.
- No plugins, file/web search, clipboard history, window management, automation, or settings panels.

## Clean code

- Keep pure domain logic (`Calculations/`, application discovery/search) free of AppKit and SwiftUI.
- Depend on small protocols or injected values at the boundary when behaviour needs to be tested or replaced.
- One type or coherent feature per file; intention-revealing names; no feature-name `switch` statements in generic engines.
- Use typed errors instead of stringly-typed control flow. No force unwraps or crashes for user input.
- User-facing error text stays in the view layer as `Text` literals; the calculation engine returns typed failures.
- Keep pure types marked `nonisolated` and `Sendable` rather than adding `@MainActor` to them.
- Add focused unit tests for new pure logic before or alongside the implementation.

## Layout

- `chrigl/MyApp.swift` — `@main` AppKit entry point and app delegate. Owns the launcher panel controller and Carbon hotkey.
- `chrigl/AppMenu.swift` — hidden edit menu for standard text-field shortcuts.
- `chrigl/HotKey.swift` — Carbon `RegisterEventHotKey` wrapper (no Accessibility permission required).
- `chrigl/Launcher/` — `LauncherPanel` (AppKit panel + Cmd+C interception), `LauncherSurface` (SwiftUI presentation),
  `LauncherView` (catalog/calculation routing and navigation), `LauncherNavigationState`, `LauncherSession`
  (clipboard/copy state).
- `chrigl/Applications/` — application sources, scanner, curated system apps (`Finder`), search index, cache, launch history, and `NSWorkspace` launcher.
  The default scan covers `/System/Applications`, `/Applications`, and `~/Applications`; the home folder is resolved
  from the account database (`getpwuid`) and read directly because the app is unsandboxed.
- `chrigl/Calculations/` — pure calculation engine, feature packs, locale formatting. See
  [`docs/calculations.md`](docs/calculations.md) before changing math.
- `chrigl/Conversions/` — pure conversion engine, unit domains, special rules (colour),
  locale formatting. See [`docs/conversions.md`](docs/conversions.md).

### Calculations extension rule

The calculator is data-driven through `MathFeatureSet`. Adding a new constant, function, overload, or ordinary operator
that fits the existing grammar should touch **only its feature file** under `chrigl/Calculations/Features/`. Parser,
evaluator, formatter, and launcher stay untouched. Adding a new feature module is a new file plus one composition line in
`DefaultFeatureSet.swift`. Grammar changes that need new syntax are the documented exception.

Read `docs/calculations.md` for the full architecture, extension recipes, and calculation semantics.

## Git

Commits, branches, and pushes are entirely user-driven. Never run `git commit`, `git push`, `git branch`, `git checkout -b`,
or amend on your own initiative.

`chrigl.xcodeproj/xcuserdata/` is local Xcode state (it currently references a stale `MyApp` scheme) and is gitignored — leave it alone.
