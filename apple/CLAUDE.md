# Apple (iOS + macOS)

Swift 6.3 · Xcode 26 · SwiftUI · Swift Testing · XcodeGen · deployment target iOS 26 / macOS 26.

## Structure

```
Packages/SpiccioliCore/   pure logic: value types (struct/enum), no SwiftUI, no networking, no persistence.
                          Money, CalendarDay; splits, rules, advances, matching, suggestions live here.
Packages/SpiccioliAPI/    talks to the server. openapi/ = the contract (exported by `make openapi`);
                          Sources/SpiccioliAPI/Generated/ = client generated from it, committed, never
                          edited; SpiccioliClient = the only public API (Money, CalendarDay, UUID, APIError).
Tools/                    dev-only package that runs swift-openapi-generator (no build plugin in the app).
App/                      the SwiftUI app (one multiplatform target). Organized by feature as it grows:
                          App/Movements/, App/Banks/ ... each with views and an @Observable model.
                          Current screens are development UI (system components only): the real
                          design comes later, so keep logic in the models and packages, not in views.
project.yml               XcodeGen spec. Edit this, never the generated .xcodeproj (gitignored).
.swift-format             formatting rules (4 spaces, 100 columns).
```

Planned: a persistence package once device sync is decided.
Dependency direction: App → API → Core. Core depends on nothing.

## Commands (from the repo root)

- `swift test --package-path apple/Packages/SpiccioliCore` — fast, no simulator. Prefer putting logic here so it is testable.
- `make test-api` — SpiccioliAPI tests with canned server answers (no server needed).
- `make openapi` — after any backend API change: exports the contract and regenerates the client. Commit both.
- `make app` — `xcodegen generate` + build for iOS simulator and macOS.
- `make lint-swift` — swift-format on hand-written code (Generated/ is excluded).
- To see the app: `make api` (fake bank works without .env except ENCRYPTION_KEY), `make app`, then launch
  `Spiccioli.app` from DerivedData on a booted iPhone simulator. It talks to http://localhost:8000.
- New source files under `App/` or a package are picked up automatically; rerun `xcodegen generate` after editing project.yml.

## Conventions

- Swift 6 language mode, strict concurrency: types crossing actors are `Sendable`; UI state is `@MainActor`.
- Prefer value types; protocols only at boundaries (e.g. a future `MovementStore`).
- Typed throws with small error enums (`throws(MoneyError)`).
- Money: `SpiccioliCore.Money`; JSON amounts are strings, never `Decimal` decoded from a number.
- Tests: Swift Testing (`@Test`, `#expect`, parameterized `arguments:`), one suite per type.
- Bundle id `dev.spiccioli.app` is a placeholder until the Apple Developer account exists.
