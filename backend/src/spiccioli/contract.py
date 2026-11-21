"""The OpenAPI contract the Swift client is generated from (`make openapi`).

swift-openapi-generator silently drops properties written as `anyOf: [X, {"type": "null"}]`,
which is how FastAPI writes `X | None`. So the exported contract says the same thing in a way
the generator understands: such a property is X and not required (an optional in Swift, which
decodes a JSON null as nil), and such a query parameter is just X (it is already optional).
The served /docs are left as FastAPI makes them.
"""

import json
from typing import Any

from spiccioli.app import create_app
from spiccioli.config import Settings

type Schema = dict[str, Any]


def openapi_spec() -> Schema:
    """Independent of .env: the routes and schemas are the same in every setup."""
    spec = create_app(Settings(bank_provider="fake")).openapi()
    for schema in spec.get("components", {}).get("schemas", {}).values():
        _nullable_as_optional(schema)
    for operation in (op for path in spec["paths"].values() for op in path.values()):
        for parameter in operation.get("parameters", []):
            parameter["schema"] = _without_null(parameter["schema"]) or parameter["schema"]
    return spec


def openapi_json() -> str:
    return json.dumps(openapi_spec(), indent=2, ensure_ascii=False) + "\n"


def _nullable_as_optional(schema: Schema) -> None:
    properties: dict[str, Schema] = schema.get("properties", {})
    for name, prop in properties.items():
        if (optional := _without_null(prop)) is not None:
            properties[name] = optional
            if name in schema.get("required", []):
                schema["required"].remove(name)


def _without_null(schema: Schema) -> Schema | None:
    """`anyOf: [X, null]` (plus title, default...) → X with the same extras; else None."""
    variants = schema.get("anyOf", [])
    non_null = [v for v in variants if v.get("type") != "null"]
    if len(variants) != 2 or len(non_null) != 1:
        return None
    extras = {key: value for key, value in schema.items() if key != "anyOf"}
    return {**non_null[0], **extras}
