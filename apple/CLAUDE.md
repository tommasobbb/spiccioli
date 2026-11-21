# Apple (iOS + macOS)

Swift 6.3 · Xcode 26 · SwiftUI · Swift Testing · XcodeGen · deployment target iOS 26 / macOS 26.

## Structure

```
Packages/SpiccioliCore/   pure logic: value types (struct/enum), no SwiftUI, no networking, no persistence.
                          Splits, rules, advances, matching, suggestions live here.
App/                      the SwiftUI app (one multiplatform target). Organized by feature as it grows:
                          App/Movements/, App/Inbox/ ... each with views and an @Observable model.
project.yml               XcodeGen spec. Edit this, never the generated .xcodeproj (gitignored).
.swift-format             formatting rules (4 spaces, 100 columns).
```

Planned packages: `SpiccioliAPI` (client generated from the backend OpenAPI), persistence once device sync is decided.
Dependency direction: App → Core (and later App → API). Core depends on nothing.

## Commands (from the repo root)

- `swift test --package-path apple/Packages/SpiccioliCore` — fast, no simulator. Prefer putting logic here so it is testable.
- `make app` — `xcodegen generate` + build for iOS simulator and macOS.
- `xcrun swift-format lint --strict -r apple/App apple/Packages/SpiccioliCore`
- To see the app: build, then launch `Spiccioli.app` from DerivedData on a booted iPhone simulator.
- New source files under `App/` or a package are picked up automatically; rerun `xcodegen generate` after editing project.yml.

## Conventions

- Swift 6 language mode, strict concurrency: types crossing actors are `Sendable`; UI state is `@MainActor`.
- Prefer value types; protocols only at boundaries (e.g. a future `MovementStore`).
- Typed throws with small error enums (`throws(MoneyError)`).
- Money: `SpiccioliCore.Money`; JSON amounts are strings, never `Decimal` decoded from a number.
- Tests: Swift Testing (`@Test`, `#expect`, parameterized `arguments:`), one suite per type.
- Bundle id `dev.spiccioli.app` is a placeholder until the Apple Developer account exists.
