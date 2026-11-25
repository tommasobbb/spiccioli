"""The value of a transfer's half in the base currency (Valute estere, part 3a).

Two halves the bank reports in different currencies (-100 € on the account, +108.10 USD on the
dollar pocket) are linked by a "yes". From then on the half receiving the money is worth what
left the other one, not the ECB's rate: the exchange cost what it cost, and the transfer adds up
to zero in the base currency. Unlinked, it is worth the ECB rate of its day again. The value is
a fact, so the server keeps it (rule 8).
"""

from decimal import Decimal

from sqlalchemy.orm import Session

from spiccioli.db.models import Movement
from spiccioli.domain.money import Money
from spiccioli.domain.movement import Origin
from spiccioli.domain.rates import to_base
from spiccioli.services.rates import rates_for


def receives_from(movement: Movement, other: Movement) -> bool:
    """Whether `movement` is the half receiving money that left `other` in another currency."""
    return movement.currency != other.currency and movement.amount > 0 > other.amount


def half_base_amount(
    session: Session, base_currency: str, movement: Movement, linked: Movement | None
) -> Decimal:
    """What `movement` is worth in `base_currency`, linked to `linked` or to nothing: the
    opposite of what left the other half when it receives money from another currency, else the
    ECB rate of its payment day (raises MissingRateError without one)."""
    if linked is not None and receives_from(movement, linked):
        return -linked.base_amount
    rates = rates_for(session, {movement.currency}, movement.date, movement.date)
    money = Money(movement.amount, movement.currency)
    return to_base(money, movement.date, base_currency, rates).amount


def mirror_linked(session: Session, base_currency: str, movement: Movement) -> None:
    """After `movement` was linked or the bank changed its amount: the receiving half of its
    pair, between two currencies, takes the value of what left the other one again. A generated
    half mirrors only its transfer split: the device writes it again (`push`)."""
    other = session.get(Movement, movement.transfer_with) if movement.transfer_with else None
    if other is None or other.transfer_with != movement.id:
        return
    if Origin.GENERATED in (movement.origin, other.origin):
        return
    for receiving, sending in ((movement, other), (other, movement)):
        if receives_from(receiving, sending):
            receiving.base_amount = half_base_amount(session, base_currency, receiving, sending)
