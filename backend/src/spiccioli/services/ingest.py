"""From bank rows to source records, movements and their first split.

Level 1 of deduplication (data model, "Doppioni e sincronizzazione"): "have I seen
this row already?". A row is the same as a stored one when it has the same provider
id (`entry_reference`) or, without one, the same fingerprint. Facts of booked rows
are never touched again; pending rows are updated in place and settle into the same
movement when they get booked.

A row usually makes one movement on its account. A Satispay row paid partly with meal vouchers
makes two from the same source record (data model, case 5): its own part on the Satispay account,
the voucher part on the meal-voucher account. Counts are in movements.

A movement's value in the user's base currency is fixed when it is born, with the rate of its
payment date (domain/rates.py); it changes only if the bank changes the amount.
"""

import datetime as dt
from collections.abc import Sequence
from dataclasses import dataclass
from decimal import Decimal
from uuid import UUID

from sqlalchemy import or_, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, Movement, SourceRecord, Split, User
from spiccioli.domain.bank_row import BankRow, RowStatus
from spiccioli.domain.fingerprint import fingerprints
from spiccioli.domain.money import Money
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Origin, Review
from spiccioli.domain.pending import PendingMovement, is_stale, match_pending
from spiccioli.domain.rates import Rates, to_base
from spiccioli.services.halves import mirror_linked
from spiccioli.services.rates import rates_for

_MOVEMENT_STATUS = {
    RowStatus.PENDING: MovementStatus.PENDING,
    RowStatus.BOOKED: MovementStatus.BOOKED,
}


@dataclass
class IngestResult:
    new: int = 0
    updated: int = 0
    removed: int = 0


def ingest_rows(
    session: Session,
    account: Account,
    rows: Sequence[BankRow],
    *,
    date_from: dt.date,
    now: dt.datetime,
    meal_voucher_account: Account | None = None,
) -> IngestResult:
    """`meal_voucher_account` receives the meal-voucher part of the rows that have one.

    Raises MissingRateError, before writing anything, when a row in a foreign currency has no
    exchange rate for its day."""
    if meal_voucher_account is None and any(row.meal_vouchers for row in rows):
        raise ValueError("rows paid with meal vouchers need a meal-voucher account")
    to_base = _BaseValue(session, account.user_id, rows)
    batch = _Batch(session, account, rows, now, meal_voucher_account, to_base)
    batch.match_known_rows()
    batch.add_new_rows()
    batch.remove_stale_pending(date_from)
    return batch.result


class _Batch:
    """One fetch for one account. Keeps the lookups shared by the three phases."""

    def __init__(
        self,
        session: Session,
        account: Account,
        rows: Sequence[BankRow],
        now: dt.datetime,
        meal_voucher_account: Account | None,
        to_base: _BaseValue,
    ) -> None:
        self.session = session
        self.to_base = to_base
        self.account = account
        self.meal_voucher_account = meal_voucher_account
        self.now = now
        self.result = IngestResult()
        self.items = list(zip(rows, fingerprints(str(account.id), rows), strict=True))
        self.seen: set[UUID] = set()
        self.unknown: list[tuple[BankRow, str]] = []
        self.records = self._load_records()
        self.movements = self._load_movements()

    # --- phase 1: rows we already know ------------------------------------------------

    def match_known_rows(self) -> None:
        by_reference = {r.entry_reference: r for r in self.records if r.entry_reference}
        by_fingerprint = {r.fingerprint: r for r in self.records}
        for row, fingerprint in self.items:
            record = (
                by_reference.get(row.entry_reference) if row.entry_reference else None
            ) or by_fingerprint.get(fingerprint)
            if record is None or record.id in self.seen:
                self.unknown.append((row, fingerprint))
                continue
            self.seen.add(record.id)
            record.last_seen_at = self.now
            if record.status is RowStatus.PENDING:
                self._update_pending(record, row, fingerprint, by_fingerprint)

    def _update_pending(
        self,
        record: SourceRecord,
        row: BankRow,
        fingerprint: str,
        by_fingerprint: dict[str, SourceRecord],
    ) -> None:
        record.raw = dict(row.raw)
        record.status = row.status
        if by_fingerprint.get(fingerprint, record) is record:
            record.fingerprint = fingerprint
        if not self.movements.get(record.id):  # rejected before, or deleted
            return
        if row.status is RowStatus.REJECTED:
            self._remove_movements(record.id)
        else:
            self._write_movements(record.id, row)

    # --- phase 2: rows never seen ----------------------------------------------------

    def add_new_rows(self) -> None:
        pending = self._unseen_pending()
        for row, fingerprint in self.unknown:
            if row.status is RowStatus.BOOKED:
                settled = match_pending(row, pending)
                if settled is not None:
                    pending = [p for p in pending if p.id != settled]
                    self._settle(settled, row, fingerprint)
                    continue
            self._insert(row, fingerprint)

    def _unseen_pending(self) -> list[PendingMovement]:
        """Pending movements the bank did not send in this fetch under their own key.

        The id is the source record's; the amount is the record's whole amount, over its accounts.
        """
        return [
            PendingMovement(id=record_id, amount=_total(movements), date=movements[0].date)
            for record_id, movements in self.movements.items()
            if movements
            and movements[0].status is MovementStatus.PENDING
            and record_id not in self.seen
        ]

    def _settle(self, record_id: UUID, row: BankRow, fingerprint: str) -> None:
        """A booked row with a new key settles a pending movement: same movement, new facts."""
        record = next(r for r in self.records if r.id == record_id)
        record.raw = dict(row.raw)
        record.status = RowStatus.BOOKED
        record.entry_reference = row.entry_reference
        record.fingerprint = fingerprint
        record.last_seen_at = self.now
        self.seen.add(record.id)
        self._write_movements(record.id, row)

    def _insert(self, row: BankRow, fingerprint: str) -> None:
        record_id = self.session.scalar(
            insert(SourceRecord)
            .values(
                user_id=self.account.user_id,
                account_id=self.account.id,
                raw=dict(row.raw),
                entry_reference=row.entry_reference,
                fingerprint=fingerprint,
                status=row.status,
                first_seen_at=self.now,
                last_seen_at=self.now,
            )
            .on_conflict_do_nothing()
            .returning(SourceRecord.id)
        )
        if record_id is None:  # same key twice in one fetch: the first one wins
            return
        self.seen.add(record_id)
        if row.status is not RowStatus.REJECTED:
            self._write_movements(record_id, row)

    # --- the movements of one source record -------------------------------------------

    def _parts(self, row: BankRow) -> dict[UUID, Money]:
        """Where the row's money goes: {account id: amount}. A part of zero makes no movement,
        unless it is the whole row."""
        if not row.meal_vouchers:
            return {self.account.id: row.amount}
        assert self.meal_voucher_account is not None  # checked by ingest_rows
        parts = {self.meal_voucher_account.id: row.meal_vouchers}
        if row.own_amount.amount:
            parts[self.account.id] = row.own_amount
        return parts

    def _write_movements(self, record_id: UUID, row: BankRow) -> None:
        """Bring the record's movements in line with the row: one per part, a part that is gone
        is removed. Never touches the splits of an existing movement."""
        current = {m.account_id: m for m in self.movements.get(record_id, [])}
        for account_id, amount in self._parts(row).items():
            movement = current.pop(account_id, None)
            if movement is None:
                self._add_movement(record_id, account_id, row, amount)
            elif _write_facts(movement, row, amount, self.to_base(amount, row.date)):
                # A half linked between two currencies keeps what it cost, not the ECB's value.
                mirror_linked(self.session, self.to_base.base_currency, movement)
                self.result.updated += 1
        for movement in current.values():
            movement.deleted_at = self.now
            self.result.removed += 1

    def _add_movement(self, record_id: UUID, account_id: UUID, row: BankRow, amount: Money) -> None:
        movement = Movement(
            user_id=self.account.user_id,
            account_id=account_id,
            source_record_id=record_id,
            origin=Origin.SOURCE,
            review=Review.NEW,
        )
        _write_facts(movement, row, amount, self.to_base(amount, row.date))
        # Every movement is born with one neutral split: "not classified yet" (rule 1).
        movement.splits.append(
            Split(
                user_id=self.account.user_id,
                amount=amount.amount,
                currency=amount.currency,
                kind=None,
                classified_by=ClassifiedBy.AUTO,
            )
        )
        self.session.add(movement)
        self.movements.setdefault(record_id, []).append(movement)
        self.result.new += 1

    def _remove_movements(self, record_id: UUID) -> None:
        for movement in self.movements.get(record_id, []):
            movement.deleted_at = self.now
            self.result.removed += 1

    # --- phase 3: holds the bank stopped sending ----------------------------------------

    def remove_stale_pending(self, date_from: dt.date) -> None:
        for record in self.records:
            movements = [m for m in self.movements.get(record.id, []) if m.deleted_at is None]
            if (
                record.status is RowStatus.PENDING
                and record.id not in self.seen
                and movements
                and movements[0].date >= date_from
                and is_stale(record.last_seen_at, self.now)
            ):
                self._remove_movements(record.id)

    # --- lookups ----------------------------------------------------------------------

    def _load_records(self) -> list[SourceRecord]:
        references = [row.entry_reference for row, _ in self.items if row.entry_reference]
        prints = [fingerprint for _, fingerprint in self.items]
        return list(
            self.session.scalars(
                select(SourceRecord).where(
                    SourceRecord.account_id == self.account.id,
                    or_(
                        SourceRecord.status == RowStatus.PENDING,
                        SourceRecord.entry_reference.in_(references),
                        SourceRecord.fingerprint.in_(prints),
                    ),
                )
            )
        )

    def _load_movements(self) -> dict[UUID, list[Movement]]:
        """The live movements of each record, on any account (a record may feed two)."""
        record_ids = [r.id for r in self.records]
        movements = self.session.scalars(
            select(Movement)
            .where(Movement.source_record_id.in_(record_ids), Movement.deleted_at.is_(None))
            .order_by(Movement.id)
        )
        by_record: dict[UUID, list[Movement]] = {}
        for movement in movements:
            if movement.source_record_id is not None:
                by_record.setdefault(movement.source_record_id, []).append(movement)
        return by_record


class _BaseValue:
    """What an amount of the batch is worth in the user's base currency. Loads the rates of the
    batch's days once, and checks that every row has one before anything is written."""

    def __init__(self, session: Session, user_id: UUID, rows: Sequence[BankRow]) -> None:
        self.base_currency = session.get_one(User, user_id).base_currency
        foreign = [row for row in rows if row.amount.currency != self.base_currency]
        self.rates = (
            rates_for(
                session,
                {row.amount.currency for row in foreign},
                min(row.date for row in foreign),
                max(row.date for row in foreign),
            )
            if foreign
            else Rates()
        )
        for row in foreign:
            if row.status is not RowStatus.REJECTED:
                self(row.amount, row.date)

    def __call__(self, amount: Money, on: dt.date) -> Decimal:
        return to_base(amount, on, self.base_currency, self.rates).amount


def _write_facts(movement: Movement, row: BankRow, amount: Money, base_amount: Decimal) -> bool:
    """Copy the source's facts onto the movement, with the part of the amount it carries.
    `base_amount` is written only when the movement is born or its amount changes: a bank that
    rewrites a row does not move its value to another day's rate. Returns whether anything
    changed."""
    facts: dict[str, object] = {
        "date": row.date,
        "booking_date": row.booking_date,
        "amount": amount.amount,
        "currency": amount.currency,
        "original_amount": row.original_amount.amount if row.original_amount else None,
        "original_currency": row.original_amount.currency if row.original_amount else None,
        "counterparty": row.counterparty,
        "description": row.description,
        "status": _MOVEMENT_STATUS[row.status],
    }
    if (movement.amount, movement.currency) != (amount.amount, amount.currency):
        facts["base_amount"] = base_amount
    changed = False
    for name, value in facts.items():
        if getattr(movement, name, None) != value:
            setattr(movement, name, value)
            changed = True
    return changed


def _total(movements: Sequence[Movement]) -> Money:
    total = Money(movements[0].amount, movements[0].currency)
    for movement in movements[1:]:
        total += Money(movement.amount, movement.currency)
    return total
