"""My answers to suggestions (rule 7): a "no" is kept and synced, a "yes" to a transfer links
two halves that both came from a source, and unlinking takes that "yes" back."""

from uuid import UUID, uuid7

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, DismissedSuggestion, Event, Movement, User
from spiccioli.domain.account import AccountType, Feed
from spiccioli.domain.movement import Origin
from spiccioli.domain.suggestions import SuggestionKind
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import (
    DismissSuggestion,
    LinkTransfer,
    Outcome,
    Rejection,
    UnlinkTransfer,
)
from tests.services.test_push import push
from tests.services.test_push_manual import bank_account, from_bank
from tests.services.test_push_transfers import paypal


def revolut(db: Session, user: User) -> Account:
    account = Account(
        user_id=user.id, name="Revolut", type=AccountType.CURRENT, feed=Feed.BANK, currency="EUR"
    )
    db.add(account)
    db.flush()
    return account


def pair(a: Movement, b: Movement) -> tuple[UUID, UUID]:
    return (a.id, b.id) if a.id.int < b.id.int else (b.id, a.id)


def dismiss(
    a: UUID, b: UUID, *, kind: SuggestionKind = SuggestionKind.MERGE, suggestion: UUID | None = None
) -> DismissSuggestion:
    return DismissSuggestion(uuid7(), suggestion or uuid7(), kind, a, b)


def dismissed(db: Session, user: User) -> list[DismissedSuggestion]:
    return list(
        db.scalars(select(DismissedSuggestion).where(DismissedSuggestion.user_id == user.id))
    )


# --- saying no ----------------------------------------------------------------------------------


def test_a_no_is_kept_and_reaches_the_devices(db: Session, user: User) -> None:
    account = bank_account(db, user)
    a, b = pair(from_bank(db, user, account), from_bank(db, user, account))
    suggestion = uuid7()

    [result] = push(db, user, dismiss(a, b, suggestion=suggestion))

    assert result.outcome is Outcome.APPLIED
    [pulled] = pull_changes(db, user, since=0, limit=500).dismissed_suggestions
    assert (pulled.id, pulled.kind, pulled.a, pulled.b) == (suggestion, SuggestionKind.MERGE, a, b)


def test_saying_no_twice_is_harmless(db: Session, user: User) -> None:
    account = bank_account(db, user)
    a, b = pair(from_bank(db, user, account), from_bank(db, user, account))
    suggestion = uuid7()

    results = push(db, user, dismiss(a, b, suggestion=suggestion))
    results += push(db, user, dismiss(a, b, suggestion=suggestion))

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    assert len(dismissed(db, user)) == 1


def test_the_other_device_saying_the_same_no_is_harmless(db: Session, user: User) -> None:
    account = bank_account(db, user)
    a, b = pair(from_bank(db, user, account), from_bank(db, user, account))

    results = push(db, user, dismiss(a, b), dismiss(a, b))

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    assert len(dismissed(db, user)) == 1


def test_the_same_pair_of_another_kind_is_another_no(db: Session, user: User) -> None:
    account = bank_account(db, user)
    a, b = pair(from_bank(db, user, account), from_bank(db, user, account))

    push(db, user, dismiss(a, b), dismiss(a, b, kind=SuggestionKind.TRANSFER))

    assert {d.kind for d in dismissed(db, user)} == {
        SuggestionKind.MERGE,
        SuggestionKind.TRANSFER,
    }


def test_a_no_to_a_refund_names_the_expense_split(db: Session, user: User) -> None:
    account = bank_account(db, user)
    back = from_bank(db, user, account, "25.00")
    [dinner] = from_bank(db, user, account, "-100.00").splits
    a, b = sorted([back.id, dinner.id], key=lambda u: u.int)

    [result] = push(db, user, dismiss(a, b, kind=SuggestionKind.REFUND))

    assert result.outcome is Outcome.APPLIED
    [no] = dismissed(db, user)
    assert (no.kind, no.a, no.b) == (SuggestionKind.REFUND, a, b)


def event(db: Session, user: User, name: str = "Amsterdam") -> Event:
    trip = Event(user_id=user.id, name=name)
    db.add(trip)
    db.flush()
    return trip


def test_a_no_to_an_event_names_the_movement_and_the_event(db: Session, user: User) -> None:
    dinner = from_bank(db, user, bank_account(db, user), "-40.00")
    a, b = sorted([dinner.id, event(db, user).id], key=lambda u: u.int)

    results = push(db, user, dismiss(a, b, kind=SuggestionKind.EVENT))
    results += push(db, user, dismiss(a, b, kind=SuggestionKind.EVENT))

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    [no] = dismissed(db, user)
    assert (no.kind, no.a, no.b) == (SuggestionKind.EVENT, a, b)


def test_a_no_to_someone_elses_event_is_refused(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    dinner = from_bank(db, user, bank_account(db, user), "-40.00")
    a, b = sorted([dinner.id, event(db, other).id], key=lambda u: u.int)

    [result] = push(db, user, dismiss(a, b, kind=SuggestionKind.EVENT))

    assert result.rejection is Rejection.NOT_FOUND
    assert dismissed(db, user) == []


def test_a_no_to_paying_with_paypal_names_the_two_movements(db: Session, user: User) -> None:
    card = from_bank(db, user, bank_account(db, user), "-30.00")
    shop = from_bank(db, user, paypal(db, user), "-30.00")
    a, b = pair(card, shop)

    [result] = push(db, user, dismiss(a, b, kind=SuggestionKind.FUNDING))

    assert result.outcome is Outcome.APPLIED
    [no] = dismissed(db, user)
    assert (no.kind, no.a, no.b) == (SuggestionKind.FUNDING, a, b)


def test_a_no_to_paying_with_paypal_out_of_order_is_refused(db: Session, user: User) -> None:
    card = from_bank(db, user, bank_account(db, user), "-30.00")
    shop = from_bank(db, user, paypal(db, user), "-30.00")
    a, b = pair(card, shop)

    [result] = push(db, user, dismiss(b, a, kind=SuggestionKind.FUNDING))

    assert result.rejection is Rejection.BAD_PAIR
    assert dismissed(db, user) == []


def test_a_no_to_a_trip_names_two_payments_abroad(db: Session, user: User) -> None:
    account = bank_account(db, user)
    a, b = pair(from_bank(db, user, account, "-20.00"), from_bank(db, user, account, "-35.00"))

    [result] = push(db, user, dismiss(a, b, kind=SuggestionKind.TRIP))

    assert result.outcome is Outcome.APPLIED
    [no] = dismissed(db, user)
    assert (no.kind, no.a, no.b) == (SuggestionKind.TRIP, a, b)
    [pulled] = pull_changes(db, user, since=0, limit=500).dismissed_suggestions
    assert (pulled.kind, pulled.a, pulled.b) == (SuggestionKind.TRIP, a, b)


def test_a_no_to_a_trip_with_payments_that_are_not_mine_is_refused(db: Session, user: User) -> None:
    mine = from_bank(db, user, bank_account(db, user))
    a, b = sorted([mine.id, uuid7()], key=lambda u: u.int)

    [result] = push(db, user, dismiss(a, b, kind=SuggestionKind.TRIP))

    assert result.rejection is Rejection.NOT_FOUND
    assert dismissed(db, user) == []


def test_a_pair_out_of_order_is_refused(db: Session, user: User) -> None:
    account = bank_account(db, user)
    a, b = pair(from_bank(db, user, account), from_bank(db, user, account))

    [backwards, same] = push(db, user, dismiss(b, a), dismiss(a, a))

    assert backwards.rejection is Rejection.BAD_PAIR
    assert same.rejection is Rejection.BAD_PAIR
    assert dismissed(db, user) == []


def test_a_pair_that_is_not_mine_is_refused(db: Session, user: User) -> None:
    a, b = sorted([uuid7(), uuid7()], key=lambda u: u.int)

    [result] = push(db, user, dismiss(a, b))

    assert result.rejection is Rejection.NOT_FOUND


# --- linking two halves -------------------------------------------------------------------------


def test_two_halves_from_the_bank_point_to_each_other(db: Session, user: User) -> None:
    # A top-up of Revolut from the bank: -100 € on one, +100 € on the other.
    out = from_bank(db, user, bank_account(db, user), "-100.00")
    into = from_bank(db, user, revolut(db, user), "100.00")

    results = push(db, user, LinkTransfer(uuid7(), out.id, into.id))
    results += push(db, user, LinkTransfer(uuid7(), out.id, into.id))  # sent twice

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    assert (out.transfer_with, into.transfer_with) == (into.id, out.id)


def test_halves_must_be_on_other_accounts_going_opposite_ways(db: Session, user: User) -> None:
    bank = bank_account(db, user)
    out = from_bank(db, user, bank, "-100.00")
    back = from_bank(db, user, bank, "100.00")
    also_out = from_bank(db, user, revolut(db, user), "-100.00")

    results = push(
        db,
        user,
        LinkTransfer(uuid7(), out.id, back.id),
        LinkTransfer(uuid7(), out.id, also_out.id),
    )

    assert [r.rejection for r in results] == [Rejection.NOT_LINKABLE, Rejection.NOT_LINKABLE]
    assert out.transfer_with is None


def test_a_generated_half_is_not_linked(db: Session, user: User) -> None:
    out = from_bank(db, user, bank_account(db, user), "-100.00")
    into = from_bank(db, user, revolut(db, user), "100.00")
    into.origin = Origin.GENERATED

    [result] = push(db, user, LinkTransfer(uuid7(), out.id, into.id))

    assert result.rejection is Rejection.NOT_LINKABLE


def test_a_half_already_linked_elsewhere_stays_as_it_is(db: Session, user: User) -> None:
    bank, other = bank_account(db, user), revolut(db, user)
    out = from_bank(db, user, bank, "-100.00")
    into = from_bank(db, user, other, "100.00")
    again = from_bank(db, user, other, "100.00")
    push(db, user, LinkTransfer(uuid7(), out.id, into.id))

    [result] = push(db, user, LinkTransfer(uuid7(), out.id, again.id))

    assert result.rejection is Rejection.ALREADY_LINKED
    assert out.transfer_with == into.id
    assert again.transfer_with is None


def test_linking_a_movement_that_is_gone_is_refused(db: Session, user: User) -> None:
    out = from_bank(db, user, bank_account(db, user), "-100.00")

    [result] = push(db, user, LinkTransfer(uuid7(), out.id, uuid7()))

    assert result.rejection is Rejection.NOT_FOUND


# --- unlinking two halves -----------------------------------------------------------------------


def test_two_halves_linked_by_mistake_stop_pointing_to_each_other(db: Session, user: User) -> None:
    out = from_bank(db, user, bank_account(db, user), "-100.00")
    into = from_bank(db, user, revolut(db, user), "100.00")
    push(db, user, LinkTransfer(uuid7(), out.id, into.id))

    results = push(db, user, UnlinkTransfer(uuid7(), into.id, out.id))
    results += push(db, user, UnlinkTransfer(uuid7(), into.id, out.id))  # sent twice

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    assert (out.transfer_with, into.transfer_with) == (None, None)
    pulled = {m.id: m for m in pull_changes(db, user, since=0, limit=500).movements}
    assert (pulled[out.id].transfer_with, pulled[into.id].transfer_with) == (None, None)


def test_unlinking_leaves_a_link_to_a_third_movement_alone(db: Session, user: User) -> None:
    # Another device already unlinked them and linked the right pair: that link stays.
    bank, other = bank_account(db, user), revolut(db, user)
    out = from_bank(db, user, bank, "-100.00")
    wrong = from_bank(db, user, other, "100.00")
    right = from_bank(db, user, other, "100.00")
    push(db, user, LinkTransfer(uuid7(), out.id, right.id))

    [result] = push(db, user, UnlinkTransfer(uuid7(), out.id, wrong.id))

    assert result.outcome is Outcome.APPLIED
    assert (out.transfer_with, right.transfer_with) == (right.id, out.id)


def test_a_generated_half_is_not_unlinked_here(db: Session, user: User) -> None:
    out = from_bank(db, user, bank_account(db, user), "-100.00")
    into = from_bank(db, user, revolut(db, user), "100.00")
    push(db, user, LinkTransfer(uuid7(), out.id, into.id))
    into.origin = Origin.GENERATED  # as if the Core had made it from out's transfer split

    [result] = push(db, user, UnlinkTransfer(uuid7(), out.id, into.id))

    assert result.rejection is Rejection.GENERATED
    assert out.transfer_with == into.id


def test_unlinking_a_movement_that_is_not_mine_is_refused(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    out = from_bank(db, user, bank_account(db, user), "-100.00")
    theirs = from_bank(db, other, bank_account(db, other), "100.00")

    results = push(
        db,
        user,
        UnlinkTransfer(uuid7(), out.id, theirs.id),
        UnlinkTransfer(uuid7(), out.id, uuid7()),
    )

    assert [r.rejection for r in results] == [Rejection.NOT_FOUND, Rejection.NOT_FOUND]
