# Spiccioli

*Spiccioli* is Italian for "loose change". It is an iPhone and Mac app that
gathers bank, Satispay and cash movements and shows where the money really goes.

<p align="center">
  <img src="docs/screenshots/home.png" width="250" alt="Home: spent so far this month, income, what is left and the pace of the month">
  <img src="docs/screenshots/inbox.png" width="250" alt="Inbox: two transfers between accounts to confirm, then movements to categorise">
  <img src="docs/screenshots/movements.png" width="250" alt="Movements by day, each with its category">
</p>
<p align="center"><sub>Home · Inbox · Movements, with invented data</sub></p>

## Why

A bank statement is not a spending report. Moving money between your own
accounts is not spending, and a €100 dinner split four ways cost you €25.
Spiccioli keeps the bank's facts intact and adds what they mean:

- **Transfers** between your accounts are linked, not counted twice
- **Shared expenses**: your share, who owes you, and refunds matched to them
- **Splits, rules and categories**, plus costs spread over several months
- **Events** such as trips, and a short **weekly review**
- **Cash and Satispay** next to your bank accounts

## How it works

| Part | Role | Built with |
| --- | --- | --- |
| `backend/` | **Facts**: bank sync, imports, exchange rates | Python, FastAPI, SQLAlchemy, Postgres |
| `apple/Packages/SpiccioliCore` | **Meaning**: rules, matching, suggestions | Pure Swift, no UI or network |
| `apple/App` | The app | SwiftUI, iOS and macOS 26 |

The backend and the app share one OpenAPI contract. Money is never floating
point: it is `Decimal` in code, `numeric` in Postgres and a string in JSON.

## Try it without a bank

You need Docker, [uv](https://docs.astral.sh/uv/), Xcode 26 and
[XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cp .env.example .env     # then set ENCRYPTION_KEY and INITIAL_HISTORY_DAYS=60
make db
make migrate
make token DEVICE=iPhone # prints the code the app asks for
make api
```

The bank is a fake one by default, with three months of invented movements;
`INITIAL_HISTORY_DAYS` says how many days of them to import.

Then run `make app` in another terminal, open `apple/Spiccioli.xcodeproj` and
run it on an iPhone simulator. Paste the code and connect "Fake Bank".
Debug builds talk to `localhost:8000`; Release builds point to the author's own
server, so change `SPICCIOLI_SERVER_URL` in `apple/project.yml` to use yours.

`make test` runs all the tests, `make lint` the linters and type checks.

## Status

A personal project, built for one user. The interface is in Italian.
It is not a hosted service and not financial advice.

Bank names and logos belong to their owners. Spiccioli is not affiliated with
or endorsed by them.

## License

[MIT](LICENSE). The fonts in `apple/App/Resources/Fonts` are under the SIL Open
Font License; the bank logos are not covered by either.
