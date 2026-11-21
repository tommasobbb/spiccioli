"""The Swift client is generated from a committed copy of the OpenAPI contract.

If this fails, the API changed: run `make openapi` and commit the new spec with the change.
"""

from pathlib import Path

from spiccioli.contract import openapi_json, openapi_spec

SPEC = Path(__file__).resolve().parents[2] / "apple/Packages/SpiccioliAPI/openapi/openapi.json"


def test_committed_spec_matches_the_api() -> None:
    assert SPEC.read_text() == openapi_json(), "API changed: run `make openapi`"


def test_operation_ids_are_the_endpoint_names() -> None:
    assert '"operationId": "get_movements"' in openapi_json()


def test_bank_callback_is_not_part_of_the_contract() -> None:
    assert "/connections/callback" not in openapi_json()


def test_nullable_fields_become_optional_for_the_swift_generator() -> None:
    page = openapi_spec()["components"]["schemas"]["MovementPage"]

    assert page["properties"]["next_cursor"] == {"type": "string", "title": "Next Cursor"}
    assert page["required"] == ["items"]


def test_nullable_reference_keeps_the_reference() -> None:
    connection = openapi_spec()["components"]["schemas"]["ConnectionOut"]

    assert connection["properties"]["consent"]["$ref"] == "#/components/schemas/ConsentStatus"
    assert "consent" not in connection["required"]


def test_nullable_query_parameter_keeps_its_type() -> None:
    operation = openapi_spec()["paths"]["/v1/movements"]["get"]
    cursor = next(p for p in operation["parameters"] if p["name"] == "cursor")

    assert cursor["schema"] == {"type": "string", "title": "Cursor"}
