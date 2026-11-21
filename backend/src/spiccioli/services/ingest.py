"""From bank rows to source records, movements and their first split.

Level 1 of deduplication (data model, "Doppioni e sincronizzazione"): "have I seen
this row already?". A row is the same as a stored one when it has the same provider
id (`entry_reference`) or, without one, the same fingerprint. Facts of booked rows
are never touched again; pending rows are updated in place and settle into the same
movement when they get booked.
"""

import datetime as dt
from collections.abc import Sequence
from dataclasses import dataclass
from uuid import UUID

from sqlalchemy import or_, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, Movement, SourceRecord, Split
from spiccioli.domain.bank_row import BankRow, RowStatus
from spiccioli.domain.fingerprint import fingerprints
from spiccioli.domain.money import Money
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Origin, Review
from spiccioli.domain.pending import PendingMovement, is_stale, match_pending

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
) -> IngestResult:
    batch = _Batch(session, account, rows, now)
    batch.match_known_rows()
    batch.add_new_rows()
    batch.remove_stale_pending(date_from)
    return batch.result


class _Batch:
    """One fetch for one account. Keeps the lookups shared by the three phases."""

    def __init__(
        self, session: Session, account: Account, rows: Sequence[BankRow], now: dt.datetime
    ) -> None:
        self.session = session
        self.account = account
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
        movement = self.movements.get(record.id)
        record.raw = dict(row.raw)
        record.status = row.status
        if by_fingerprint.get(fingerprint, record) is record:
            record.fingerprint = fingerprint
        if movement is None:
            return
        if row.status is RowStatus.REJECTED:
            movement.deleted_at = self.now
            self.result.removed += 1
        elif _write_facts(movement, row):
            self.result.updated += 1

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
        """Pending movements the bank did not send in this fetch under their own key."""
        return [
            PendingMovement(id=m.id, amount=_money(m), date=m.date)
            for record_id, m in self.movements.items()
            if m.status is MovementStatus.PENDING and record_id not in self.seen
        ]

    def _settle(self, movement_id: UUID, row: BankRow, fingerprint: str) -> None:
        """A booked row with a new key settles a pending movement: same movement, new facts."""
        movement = next(m for m in self.movements.values() if m.id == movement_id)
        record = next(r for r in self.records if r.id == movement.source_record_id)
        record.raw = dict(row.raw)
        record.status = RowStatus.BOOKED
        record.entry_reference = row.entry_reference
        record.fingerprint = fingerprint
        record.last_seen_at = self.now
        self.seen.add(record.id)
        _write_facts(movement, row)
        self.result.updated += 1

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
        if row.status is RowStatus.REJECTED:
            return
        movement = Movement(
            user_id=self.account.user_id,
            account_id=self.account.id,
            source_record_id=record_id,
            origin=Origin.SOURCE,
            review=Review.NEW,
        )
        _write_facts(movement, row)
        # Every movement is born with one neutral split: "not classified yet" (rule 1).
        movement.splits.append(
            Split(
                user_id=self.account.user_id,
                amount=row.amount.amount,
                currency=row.amount.currency,
                kind=None,
                classified_by=ClassifiedBy.AUTO,
            )
        )
        self.session.add(movement)
        self.result.new += 1

    # --- phase 3: holds the bank stopped sending ----------------------------------------

    def remove_stale_pending(self, date_from: dt.date) -> None:
        for record in self.records:
            movement = self.movements.get(record.id)
            if (
                record.status is RowStatus.PENDING
                and record.id not in self.seen
                and movement is not None
                and movement.deleted_at is None
                and movement.date >= date_from
                and is_stale(record.last_seen_at, self.now)
            ):
                movement.deleted_at = self.now
                self.result.removed += 1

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

    def _load_movements(self) -> dict[UUID, Movement]:
        record_ids = [r.id for r in self.records]
        movements = self.session.scalars(
            select(Movement).where(
                Movement.source_record_id.in_(record_ids), Movement.deleted_at.is_(None)
            )
        )
        return {m.source_record_id: m for m in movements if m.source_record_id is not None}


def _write_facts(movement: Movement, row: BankRow) -> bool:
    """Copy the source's facts onto the movement. Returns whether anything changed."""
    facts = {
        "date": row.date,
        "booking_date": row.booking_date,
        "amount": row.amount.amount,
        "currency": row.amount.currency,
        "base_amount": row.amount.amount,  # base currency only, until foreign currencies
        "counterparty": row.counterparty,
        "description": row.description,
        "status": _MOVEMENT_STATUS[row.status],
    }
    changed = False
    for name, value in facts.items():
        if getattr(movement, name, None) != value:
            setattr(movement, name, value)
            changed = True
    return changed


def _money(movement: Movement) -> Money:
    return Money(movement.amount, movement.currency)
