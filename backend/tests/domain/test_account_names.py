import pytest

from spiccioli.domain.account import bank_account_name


@pytest.mark.parametrize(
    ("product", "currency", "expected"),
    [
        ("Conto Isybank", "EUR", "Conto Isybank"),
        ("CONTO CORRENTE", "EUR", "CONTO CORRENTE"),
        (None, "EUR", "Revolut"),
        (None, "CHF", "Revolut CHF"),
        ("", "TRY", "Revolut TRY"),
        ("PAYPAL_PREMIER_ACCOUNT", "XXX", "Revolut"),
        ("PAYPAL_PREMIER_ACCOUNT", "USD", "Revolut USD"),
    ],
)
def test_a_bank_account_is_named_after_its_product_or_its_bank(
    product: str | None, currency: str, expected: str
) -> None:
    name = bank_account_name(
        product=product, institution="Revolut", currency=currency, base_currency="EUR"
    )

    assert name == expected
