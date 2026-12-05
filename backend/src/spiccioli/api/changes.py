"""Device sync: devices pull what changed after the version they have, and push their edits."""

from decimal import Decimal
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query

from spiccioli.api.deps import NowDep, SessionDep, UserDep
from spiccioli.api.schemas import (
    AddBalanceSnapshotIn,
    AdvanceIn,
    AllocationIn,
    ChangesOut,
    DebtorIn,
    DeleteEventIn,
    DeleteMovementIn,
    DeleteRuleIn,
    DismissSuggestionIn,
    LinkTransferIn,
    MergeMovementsIn,
    MutationIn,
    MutationResultOut,
    PushIn,
    PushOut,
    RenameAccountIn,
    SetHomeCardsIn,
    SetReviewIn,
    SetTitleIn,
    SetTrackingStartIn,
    SplitIn,
    SyncedAccount,
    SyncedAccrual,
    SyncedAdvance,
    SyncedAllocation,
    SyncedBalance,
    SyncedCategory,
    SyncedConnection,
    SyncedDebtor,
    SyncedDismissedSuggestion,
    SyncedEvent,
    SyncedMerge,
    SyncedMovement,
    SyncedPerson,
    SyncedPreferences,
    SyncedRule,
    SyncedSplit,
    UnlinkTransferIn,
    UnmergeMovementsIn,
    UpsertAccountIn,
    UpsertCategoryIn,
    UpsertEventIn,
    UpsertGeneratedMovementIn,
    UpsertManualMovementIn,
    UpsertPersonIn,
    UpsertRuleIn,
    amount_str,
)
from spiccioli.db.models import (
    Account,
    AdvanceDebtor,
    BalanceSnapshot,
    Category,
    Connection,
    DismissedSuggestion,
    Event,
    Movement,
    Person,
    Preferences,
    RefundAllocation,
    Rule,
    Split,
)
from spiccioli.domain.accrual import Accrual
from spiccioli.domain.advances import Advance, Allocation, Debtor
from spiccioli.services.changes import MergedPart, pull_changes
from spiccioli.services.mutations import (
    AddBalanceSnapshot,
    DeleteEvent,
    DeleteMovement,
    DeleteRule,
    DismissSuggestion,
    LinkTransfer,
    ManualFacts,
    MergeMovements,
    Mutation,
    RenameAccount,
    ReplaceSplits,
    SetHomeCards,
    SetReview,
    SetTitle,
    SetTrackingStart,
    SplitDraft,
    UnlinkTransfer,
    UnmergeMovements,
    UpsertAccount,
    UpsertCategory,
    UpsertEvent,
    UpsertGeneratedMovement,
    UpsertManualMovement,
    UpsertPerson,
    UpsertRule,
)
from spiccioli.services.push import apply_mutations

router = APIRouter(tags=["sync"])


@router.get("/changes")
def get_changes(
    session: SessionDep,
    user: UserDep,
    since: Annotated[int, Query(ge=0)] = 0,
    limit: Annotated[int, Query(ge=1, le=1000)] = 500,
) -> ChangesOut:
    """Rows changed after version `since`, deleted ones included. Start from 0; keep calling
    with `since=until` while `has_more`. A movement always arrives with all its splits."""
    changes = pull_changes(session, user, since=since, limit=limit)
    return ChangesOut(
        until=changes.until,
        has_more=changes.has_more,
        connections=[_connection(c) for c in changes.connections],
        accounts=[_account(a) for a in changes.accounts],
        balances=[_balance(b) for b in changes.balances],
        categories=[_category(c) for c in changes.categories],
        people=[_person(p) for p in changes.people],
        events=[_event(e) for e in changes.events],
        rules=[_rule(r) for r in changes.rules],
        dismissed_suggestions=[_dismissed(d) for d in changes.dismissed_suggestions],
        preferences=_preferences(changes.preferences) if changes.preferences else None,
        movements=[
            _movement(
                m,
                changes.splits.get(m.id, []),
                changes.splits_version.get(m.id, 0),
                user.base_currency,
                changes.merges.get(m.id),
                changes.allocations,
                changes.debtors,
            )
            for m in changes.movements
        ],
    )


@router.post("/changes")
def push_changes(body: PushIn, session: SessionDep, user: UserDep, now: NowDep) -> PushOut:
    """Apply a device's edits in order. Each one is `applied`, a `conflict` (another device
    changed it first: drop the edit, the next pull brings the winner) or `rejected` (it can never
    apply: drop it). Sending the same batch again is safe."""
    results = apply_mutations(session, user, [_mutation(m) for m in body.mutations], now=now)
    return PushOut(
        results=[
            MutationResultOut(
                id=r.id, outcome=r.outcome, rejection=r.rejection, splits_version=r.splits_version
            )
            for r in results
        ]
    )


def _mutation(m: MutationIn) -> Mutation:
    match m:
        case SetTitleIn():
            return SetTitle(m.id, m.movement_id, m.title)
        case SetReviewIn():
            return SetReview(m.id, m.movement_id, m.review)
        case UpsertPersonIn():
            return UpsertPerson(m.id, m.person_id, m.name)
        case UpsertEventIn():
            return UpsertEvent(m.id, m.event_id, m.name, m.start_date, m.end_date, m.archived)
        case UpsertCategoryIn():
            return UpsertCategory(
                m.id,
                m.category_id,
                m.parent_id,
                m.kind,
                m.name,
                m.position,
                m.archived,
                symbol=m.symbol,
                color=m.color,
            )
        case UpsertRuleIn():
            return UpsertRule(
                m.id,
                m.rule_id,
                m.position,
                m.text,
                m.account_id,
                m.direction,
                _decimal(m.amount_min),
                _decimal(m.amount_max),
                m.kind,
                m.category_id,
                m.transfer_account_id,
                m.sure,
            )
        case DeleteEventIn():
            return DeleteEvent(m.id, m.event_id)
        case DeleteRuleIn():
            return DeleteRule(m.id, m.rule_id)
        case UpsertAccountIn():
            return UpsertAccount(
                m.id, m.account_id, m.name, m.account_type, m.archived, m.tracked, m.currency
            )
        case RenameAccountIn():
            return RenameAccount(m.id, m.account_id, m.name)
        case UpsertManualMovementIn():
            return UpsertManualMovement(
                m.id,
                m.movement_id,
                ManualFacts(m.account_id, m.date, Decimal(m.amount), m.counterparty, m.description),
                m.base_splits_version,
                _drafts(m.splits),
            )
        case UpsertGeneratedMovementIn():
            return UpsertGeneratedMovement(
                m.id,
                m.movement_id,
                m.transfer_with,
                ManualFacts(m.account_id, m.date, Decimal(m.amount), m.counterparty, m.description),
                m.base_splits_version,
                _drafts(m.splits),
            )
        case DeleteMovementIn():
            return DeleteMovement(m.id, m.movement_id)
        case AddBalanceSnapshotIn():
            return AddBalanceSnapshot(
                m.id, m.snapshot_id, m.account_id, Decimal(m.amount), m.observed_at
            )
        case MergeMovementsIn():
            return MergeMovements(m.id, m.survivor_id, m.merged_id)
        case UnmergeMovementsIn():
            return UnmergeMovements(
                m.id,
                m.survivor_id,
                m.merged_id,
                m.base_splits_version,
                _drafts(m.survivor_splits),
                _drafts(m.merged_splits),
            )
        case DismissSuggestionIn():
            return DismissSuggestion(m.id, m.suggestion_id, m.kind, m.a, m.b)
        case LinkTransferIn():
            return LinkTransfer(m.id, m.a, m.b)
        case UnlinkTransferIn():
            return UnlinkTransfer(m.id, m.a, m.b)
        case SetTrackingStartIn():
            return SetTrackingStart(m.id, m.tracking_start)
        case SetHomeCardsIn():
            return SetHomeCards(m.id, m.home_cards)
        case _:
            return ReplaceSplits(m.id, m.movement_id, m.base_splits_version, _drafts(m.splits))


def _drafts(splits: list[SplitIn]) -> tuple[SplitDraft, ...]:
    return tuple(
        SplitDraft(
            s.id,
            Decimal(s.amount),
            s.kind,
            s.classified_by,
            s.category_id,
            s.transfer_account_id,
            _advance_in(s.advance) if s.advance is not None else None,
            tuple(_allocation_in(a) for a in s.allocations),
            s.person_id,
            s.event_id,
            Decimal(s.transfer_amount) if s.transfer_amount is not None else None,
            Accrual(s.accrual.start, s.accrual.months) if s.accrual is not None else None,
        )
        for s in splits
    )


def _advance_in(a: AdvanceIn) -> Advance:
    debtors = tuple(_debtor_in(d) for d in a.debtors)
    return Advance(a.mode, a.parts, _decimal(a.my_part), a.closed_on, debtors)


def _debtor_in(d: DebtorIn) -> Debtor:
    return Debtor(d.person_id, _decimal(d.expected_share))


def _allocation_in(a: AllocationIn) -> Allocation:
    return Allocation(a.expense_split_id, Decimal(a.amount))


def _allocation_out(a: RefundAllocation) -> SyncedAllocation:
    return SyncedAllocation(expense_split_id=a.expense_split_id, amount=amount_str(a.amount))


def _advance_out(s: Split, debtors: list[AdvanceDebtor]) -> SyncedAdvance | None:
    if s.advance_mode is None:
        return None
    return SyncedAdvance(
        mode=s.advance_mode,
        parts=s.advance_parts,
        my_part=_optional_amount(s.advance_my_part),
        closed_on=s.advance_closed_on,
        debtors=[
            SyncedDebtor(person_id=d.person_id, expected_share=_optional_amount(d.expected_share))
            for d in debtors
        ],
    )


def _accrual_out(s: Split) -> SyncedAccrual | None:
    if s.accrual_start is None or s.accrual_months is None:
        return None
    return SyncedAccrual(start=s.accrual_start, months=s.accrual_months)


def _decimal(value: str | None) -> Decimal | None:
    return Decimal(value) if value is not None else None


def _optional_amount(value: Decimal | None) -> str | None:
    return amount_str(value) if value is not None else None


def _rule(r: Rule) -> SyncedRule:
    return SyncedRule(
        id=r.id,
        position=r.position,
        text=r.text,
        account_id=r.account_id,
        direction=r.direction,
        amount_min=_optional_amount(r.amount_min),
        amount_max=_optional_amount(r.amount_max),
        kind=r.kind,
        category_id=r.category_id,
        transfer_account_id=r.transfer_account_id,
        sure=r.sure,
        version=r.version,
        deleted_at=r.deleted_at,
    )


def _dismissed(d: DismissedSuggestion) -> SyncedDismissedSuggestion:
    return SyncedDismissedSuggestion(
        id=d.id, kind=d.kind, a=d.a, b=d.b, version=d.version, deleted_at=d.deleted_at
    )


def _connection(c: Connection) -> SyncedConnection:
    return SyncedConnection(
        id=c.id,
        institution=c.institution,
        country=c.country,
        status=c.status,
        expires_at=c.expires_at,
        last_synced_at=c.last_synced_at,
        version=c.version,
        deleted_at=c.deleted_at,
    )


def _account(a: Account) -> SyncedAccount:
    return SyncedAccount(
        id=a.id,
        connection_id=a.connection_id,
        key=a.key,
        name=a.name,
        type=a.type,
        feed=a.feed,
        currency=a.currency,
        archived_at=a.archived_at,
        tracked=a.tracked,
        version=a.version,
        deleted_at=a.deleted_at,
    )


def _balance(b: BalanceSnapshot) -> SyncedBalance:
    return SyncedBalance(
        id=b.id,
        account_id=b.account_id,
        amount=amount_str(b.amount),
        currency=b.currency,
        balance_type=b.balance_type,
        observed_at=b.observed_at,
        version=b.version,
        deleted_at=b.deleted_at,
    )


def _person(p: Person) -> SyncedPerson:
    return SyncedPerson(id=p.id, name=p.name, version=p.version, deleted_at=p.deleted_at)


def _preferences(p: Preferences) -> SyncedPreferences:
    return SyncedPreferences(
        id=p.id, tracking_start=p.tracking_start, home_cards=p.home_cards, version=p.version
    )


def _event(e: Event) -> SyncedEvent:
    return SyncedEvent(
        id=e.id,
        name=e.name,
        start_date=e.start_date,
        end_date=e.end_date,
        archived_at=e.archived_at,
        version=e.version,
        deleted_at=e.deleted_at,
    )


def _category(c: Category) -> SyncedCategory:
    return SyncedCategory(
        id=c.id,
        parent_id=c.parent_id,
        kind=c.kind,
        key=c.key,
        name=c.name,
        position=c.position,
        archived_at=c.archived_at,
        symbol=c.symbol,
        color=c.color,
        version=c.version,
        deleted_at=c.deleted_at,
    )


def _movement(
    m: Movement,
    splits: list[Split],
    splits_version: int,
    base_currency: str,
    merge: MergedPart | None,
    allocations: dict[UUID, list[RefundAllocation]],
    debtors: dict[UUID, list[AdvanceDebtor]],
) -> SyncedMovement:
    return SyncedMovement(
        id=m.id,
        account_id=m.account_id,
        source_record_id=m.source_record_id,
        date=m.date,
        booking_date=m.booking_date,
        amount=amount_str(m.amount),
        currency=m.currency,
        original_amount=amount_str(m.original_amount) if m.original_amount is not None else None,
        original_currency=m.original_currency,
        base_amount=amount_str(m.base_amount),
        base_currency=base_currency,
        counterparty=m.counterparty,
        description=m.description,
        title=m.title,
        status=m.status,
        origin=m.origin,
        review=m.review,
        merged_into=m.merged_into,
        merge=_merge(merge) if merge is not None else None,
        transfer_with=m.transfer_with,
        created_at=m.created_at,
        splits=[
            SyncedSplit(
                id=s.id,
                amount=amount_str(s.amount),
                currency=s.currency,
                kind=s.kind,
                classified_by=s.classified_by,
                category_id=s.category_id,
                transfer_account_id=s.transfer_account_id,
                transfer_amount=(
                    amount_str(s.transfer_amount) if s.transfer_amount is not None else None
                ),
                advance=_advance_out(s, debtors.get(s.id, [])),
                allocations=[_allocation_out(a) for a in allocations.get(s.id, [])],
                person_id=s.person_id,
                event_id=s.event_id,
                accrual=_accrual_out(s),
            )
            for s in splits
        ],
        splits_version=splits_version,
        version=m.version,
        deleted_at=m.deleted_at,
    )


def _merge(part: MergedPart) -> SyncedMerge:
    return SyncedMerge(
        merged_id=part.merged_id,
        date=part.date,
        amount=amount_str(part.amount),
        counterparty=part.counterparty,
        description=part.description,
    )
