from drf_spectacular.extensions import OpenApiAuthenticationExtension


class AllauthJWTAuthenticationScheme(OpenApiAuthenticationExtension):
    target_class = "allauth.headless.contrib.rest_framework.authentication.JWTTokenAuthentication"
    name = "jwtAuth"

    def get_security_definition(self, auto_schema):
        return {
            "type": "http",
            "scheme": "bearer",
            "bearerFormat": "JWT",
            "description": "Access token issued by the allauth headless login/refresh endpoints.",
        }


def mark_response_fields_required(result, generator, request, public):
    """
    DRF always serializes every non-write-only field, so in *response* components every
    property is present (possibly null). Marking them required gives generated mobile
    clients non-optional types instead of `T?` everywhere.
    Request components (suffix `Request`, from COMPONENT_SPLIT_REQUEST) are left alone.

    Nullable nested objects are rejected (see `_reject_nullable_object`).

    `readOnly` is also dropped from response components: they are never sent, so the flag
    carries no information and only makes generators emit split `X$Request`/`X$Response`.
    """
    for name, schema in result.get("components", {}).get("schemas", {}).items():
        if name.endswith("Request") or schema.get("type") != "object":
            continue
        properties = schema.get("properties", {})
        for prop in properties.values():
            prop.pop("readOnly", None)
        required = set(schema.get("required", []))
        required |= {key for key, prop in properties.items() if not prop.get("writeOnly")}
        for key, prop in properties.items():
            _reject_nullable_object(name, key, prop)
        if required:
            schema["required"] = sorted(required)
    return result


def _reject_nullable_object(component: str, field: str, prop: dict) -> None:
    """Fail the export on a nullable nested object (`allOf: [$ref] + nullable: true`).

    Under OpenAPI 3.0.3 `nullable` doesn't loosen an `allOf`, so the generated Dart
    client gets a parser that crashes when the server sends null. Flatten such fields
    into scalars instead (e.g. `reversal` -> `reversed_at` + `reversal_note`).
    """
    if prop.get("nullable") and "allOf" in prop:
        raise ValueError(
            f"{component}.{field} is a nullable nested object; the Dart client can't parse "
            "null there. Expose it as nullable scalar fields instead."
        )


def keep_plain_lists_plain(result, generator, request, public):
    """
    A paginated answer gets a component of its own. `PlainListPagination` answers with
    nothing but the rows, so where it's used the answer is described as just that: a list.
    """
    schemas = result.get("components", {}).get("schemas", {})
    lists = [name for name, schema in schemas.items() if schema.get("type") == "array"]
    plain = {f"#/components/schemas/{name}": schemas.pop(name) for name in lists}
    for path in result.get("paths", {}).values():
        for operation in path.values():
            for response in operation.get("responses", {}).values():
                for content in response.get("content", {}).values():
                    if content["schema"].get("$ref") in plain:
                        content["schema"] = plain[content["schema"]["$ref"]]
    return result
