# Apple (iOS + macOS)

Swift 6.3 · Xcode 26 · SwiftUI · Swift Testing · XcodeGen · deployment target iOS 26 / macOS 26.

## Structure

```
Packages/SpiccioliCore/   pure logic: value types (struct/enum), no SwiftUI, no networking, no persistence.
                          Model/ = the data model's entities and enums (Movement, Split, Account...),
                          Money, CalendarDay, and the sync payloads (ChangePage, Mutation).
                          Rules/ = rule 1, applying a mutation, category tree rules and which
                          category fits a split; RuleEngine (classification rules, pure);
                          Reconciliation (sure merges) and Suggestions (doubtful merges, transfer
                          halves, refunds of an open advance: asked, a "no" is a
                          DismissedSuggestion; a refund's pair is movement + expense split); Inbox (what is not
                          seen yet, and what confirming it changes) and InboxQueue (what comes first:
                          suggestions, then movements; "Dopo" and the one brought up, by id, only while
                          the Inbox is open: never saved); Advances (my share of an
                          expense, rule 5: expected, refunded, settled, provisional, proposing how
                          a refund pays back several expenses; who owes me: each debtor's share,
                          written or equal, what they gave back, who probably sent a refund) and
                          RefundMatching (candidates, making a split a refund); Summary counts my
                          share, not what I paid, over a month or any run of days (a split's
                          `Accrual`, 2–24 months from the 1st: a month counts its part of my share,
                          cents left over on the first months; a week and an event count it whole
                          on its payment day; data model case 6), and says how much of each total is
                          meal vouchers (`mealVouchers:`, by account type; `net` is real money only);
                          WeekReview
                          (Chiudi la settimana: the steps to close a Monday–Sunday CalendarWeek,
                          read from the rules above; ClosedWeeks = the weeks closed and "no Satispay"
                          weeks, kept on the device in UserDefaults, not synced); RecentCategories (the
                          quick add's chips); CashCount (balance + gap, or the balance only);
                          AppLock (when the app locks: launch, or ≥ 1 minute in the background);
                          SyncNotices (sync problems → one banner per kind, offline first);
                          Model/AmountInput (an amount typed on the keypad, key by key). Model/BankIcon:
                          bank name → bundled app icon key (BankMark; `make bank-icons` downloads them). An Advance (with its debtors) lives on its
                          expense split, RefundAllocations and the sender (`personID`) on the
                          refund split: they travel inside `replaceSplits`, no mutation of their
                          own. People are synced on their own (`upsertPerson`), events too
                          (`upsertEvent`; `deleteEvent` also clears it from every split): a split's `eventID`, only on an expense or a refund;
                          Events counts an event's total (my share) with the summary's Tally;
                          EventSuggestions proposes the expenses paid in its days (pair = movement
                          + event, kind `event`), asked only in the event's detail, not the Inbox.
                          TripSuggestions proposes a new event from ≥3 payments in one currency ≠ base
                          (≤2 days apart, in no event's days); a "no" = kind `trip` per consecutive pair.
                          Funding (case 3, PayPal paid by card): two equal outflows, card + bank-fed
                          wallet; yes = the card's row a transfer to the wallet, whose half Transfers
                          generates (wallets get halves only for money going to them, in euro).
                          A transfer to a manual account in another currency says what arrived
                          (`Split.transferAmount`, in that account's currency): no half without it;
                          `Transfers.suggestedAmount` reads it from the bank's original amount.
                          Two bank halves in two currencies are suggested within 3% of base value.
                          HomeLayout (the Home's cards, in order; `Preferences.homeCards`, nil = the
                          app's own choice): a card = a HomeCard case + a view in App/Summary/Cards.
                          The month itself is no card: it is the Home's upper floor (MonthFloor).
                          Mosaic: lays out the month's tiles from the amounts, "Altro" last.
                          MonthInsights: a month's days (their sum is always the month's total),
                          several months, largest lines, merchants (by movement name).
                          TrackingWindow ("Traccio da…", `Preferences.trackingStart`): the only place
                          that cuts by payment day; lists, Inbox, Summary/Events/WeekReview (`window:`)
                          and suggestions (shown if one movement is tracked) leave older movements
                          out, while Advances, balances and lookups always see every movement.
Packages/SpiccioliStore/  the device's copy of the data: SQLite via GRDB, works offline. Tables hold
                          the server's truth only; edits wait in `outbox` and are laid over the
                          tables when reading (LocalStore). Advances are columns of `splits`,
                          allocations rows of `refund_allocations`, debtors of `advance_debtors`
                          (both deleted with their split); `people` holds the names.
                          `preferences`: one row at most (v15); its outbox target is a fixed id, so
                          one edit per field waits at most (tracking start, Home cards), and an
                          edit changes only its field; `visibleBlocks`/balances ignore it.
                          An outbox row targets a movement, a category, a person, an event, a
                          rule, an account, a balance or a suggestion (target_kind, target_id). Money = TEXT amount + currency columns.
                          SyncEngine (actor) pushes the outbox, pulls /v1/changes page by page, then
                          runs the rules (LocalStore.applyRules) and pushes what they changed;
                          the server sits behind the ChangesRemote protocol.
                          "Annulla": a confirm/category is put back by a new edit (Core's
                          MeaningChange → `undo`); deletions are HeldEdits, in the outbox but not
                          sent until the toast leaves (the server never un-deletes).
                          PendingUploads: shared files (Satispay exports) waiting on disk until
                          the server takes them, oldest first.
                          sync_state.owner_id = the server user the data belongs to:
                          `prepare(forOwner:)` empties the store (outbox too) for another user.
Packages/SpiccioliAPI/    talks to the server. openapi/ = the contract (exported by `make openapi`);
                          Sources/SpiccioliAPI/Generated/ = client generated from it, committed, never
                          edited; SpiccioliClient = the only public API (Money, CalendarDay, UUID, APIError).
                          DeviceAuth: a middleware adds `Authorization: Bearer <token>` to every
                          request and reports a 401 with the token it sent.
Tools/                    dev-only package that runs swift-openapi-generator (no build plugin in the app).
App/                      the SwiftUI app (one multiplatform target). Organized by feature as it grows:
                          App/Movements/, App/Banks/ ... each with views and an @Observable model.
                          App/Account: the device token (`make token`) pasted once, kept in the
                          Keychain (DeviceTokenStore); AuthModel signs in, out, and back to the
                          sign-in screen on a 401. Tabs and syncs run only when signed in.
                          App/Imports: Satispay .xlsx from "Apri in…" (onOpenURL, document type in
                          App/Info.plist) or the file picker in Tu → PendingUploads → server.
                          Tabs: Home · Inbox · Movimenti · Tu (AppTab), the system TabView (glass
                          bar on the iPhone, shrinks on scroll; badge tinted via UITabBarAppearance).
                          Movimenti's + opens Spesa rapida on the iPhone (QuickAddView, kept at the
                          app root, "Più dettagli" → TypedMovementView), the full form on the Mac
                          (also ⌘N); "Conta" opens CountCashView; both type on the Keypad component.
                          Tu (App/You) pushes Conti, Banche, Categorie, Regole, Eventi: values in
                          one stack are typed (AccountRoute, CategoryRoute, EventRoute), UUID =
                          a movement. An account opened from Tu's first rows is YouRoute.account
                          (it zooms), from Conti an AccountRoute (it does not).
                          Movements are read from the LocalStore (observed) and edited there, never
                          fetched from the server directly. App/Shared/ServerChanges hands the client
                          to the SyncEngine as its ChangesRemote. The SQLite file is
                          Application Support/Spiccioli/store.sqlite.
                          App/DesignSystem ("Due piani", dark "A notte", follows the system):
                          FloorScreen = a screen on two floors: the upper one (`Floor`: .month cobalt,
                          .category its colour, .plain) says what the screen is about, one sheet
                          slides over it with the details, no cards; title and buttons in the
                          system's bar, which keeps the floor's colour once covered. Done: Home,
                          category, cash, day and shop pages, Inbox (one thing at a time on the upper
                          floor: InboxTop; the rest in "Poi": InboxNext; InboxRow is the weekly
                          ritual's), Movimenti (accounts as filters on the upper floor, the system's
                          `.searchable` under the title), Tu (the balance on cobalt; accounts,
                          "Gestisci" and "Impostazioni" on the sheet, icons on coloured squares:
                          ActionIcon, while a category's badge is round). Pull to refresh =
                          `.refreshingBanks`, the system's spinner. A tab's movement opens with a
                          route of its own (ListedMovementRoute, InboxMovementRoute): only that page
                          zooms, an UUID pushed from inside it does not. Screens not redone yet still
                          use `.card()` (flat; on a sheet, `isOnSheet`, it is its content alone, so a
                          view can live on both).
                          Motion: `zoomStack` + `zoomSource`/`zoomDestination` (a page opens from its
                          row; plain push on the Mac), `.buttonStyle(.row)`, HeroAmount rolls its digits.
                          Palette (light/dark pairs by role: accent cobalt = my month and the
                          screen's one main action; selection = ink for selected chips and `.confirm`
                          (the "Sì" inside a card or on a category's floor, next to the quiet
                          `.buttonStyle(.floor)`); accentText as text, attention tangerine = waits
                          for me (CoinCount), positive lime = good news, onBright on full
                          lime/tangerine; CategoryPastel = the categories' tones, same in light and
                          dark under ink symbols, neutral grey = no category), Radius/Spacing,
                          Typography (Bricolage Grotesque + DM Sans, App/Resources/Fonts, listed in
                          Info.plist), components (buttons, Chip, Pill, CategoryBadge, MoneyText
                          `.plain`/`.flow`, PillSegmented, MovementRowContent, Banner:
                          offline/success/attention/calm, Toast: a `ToastCenter` in the environment,
                          shown by `.toastOverlay` on the root and on full screen covers; it also
                          plays the haptics), the mascot Spicciolo (welcome, empty states, week
                          closed). DesignGallery (Debug only, from sign-in and Tu) shows them all.
                          Screens use these, never raw colours or fonts. Category looks (tone +
                          symbol by default key): App/Categories/CategoryLooks.swift.
                          Amounts become text only through `Money.shown` (App/Shared/MoneyFormat), so
                          "Nascondi importi" (AmountPrivacy, the eye in Home and Tu, ⇧⌘H on the Mac)
                          hides them all; fields where one is typed stay readable.
                          App/Privacy (iPhone only): Face ID lock (AppLockModel, toggle in Tu) and the
                          cover, a UIWindow above sheets and alerts, also shown in the app switcher.
                          Every screen is in this style (first launch = Benvenuto + Codice only);
                          keep logic in the models and packages, not in views.
project.yml               XcodeGen spec. Edit this, never the generated .xcodeproj (gitignored).
.swift-format             formatting rules (4 spaces, 100 columns).
```

Dependency direction: App → API → Core and App → Store → Core. Core depends on nothing; Store
knows nothing about HTTP.

## Commands (from the repo root)

- `swift test --package-path apple/Packages/SpiccioliCore` — fast, no simulator. Prefer putting logic here so it is testable.
- `make test-store` — SpiccioliStore tests (SQLite in memory).
- `make test-api` — SpiccioliAPI tests with canned server answers (no server needed).
- `make openapi` — after any backend API change: exports the contract and regenerates the client. Commit both.
- `make app` — `xcodegen generate` + build for iOS simulator and macOS.
- `make lint-swift` — swift-format on hand-written code (Generated/ is excluded).
- To see the app: `make api` (fake bank works without .env except ENCRYPTION_KEY), `make app`, then launch
  `Spiccioli.app` from DerivedData on a booted iPhone simulator. The Debug build talks to
  http://localhost:8000; Release to https://spiccioli.fly.dev (`SPICCIOLI_SERVER_URL` in
  project.yml).
  The first screen asks for a code: `make token DEVICE=Simulatore`, then paste it.
- New source files under `App/` or a package are picked up automatically; rerun `xcodegen generate` after editing project.yml.
- After resetting the server database, make a new token: the device sees another user id and empties
  its store, so it downloads everything again instead of asking for changes after an old version.

## Conventions

- Swift 6 language mode, strict concurrency: types crossing actors are `Sendable`; UI state is `@MainActor`.
- Prefer value types; protocols only at boundaries (e.g. `ChangesRemote`, so the store does not know HTTP).
- Typed throws with small error enums (`throws(MoneyError)`).
- Money: `SpiccioliCore.Money`; JSON amounts are strings, never `Decimal` decoded from a number.
- `Category` clashes with the Objective-C runtime's `Category` (Foundation imports it): every module
  that uses it declares `typealias Category = SpiccioliCore.Category`; public signatures spell it out.
- Default category names: `App/Localizable.xcstrings`, key `category.<key>` (development language: it).
- Tests: Swift Testing (`@Test`, `#expect`, parameterized `arguments:`), one suite per type.
- Free Apple account (no paid Developer Program): no Sign in with Apple, no push notifications, the app
  on the iPhone expires after 7 days and is installed again. Bundle id `dev.spiccioli.app`.
