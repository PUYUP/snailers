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
        if required:
            schema["required"] = sorted(required)
    return result
