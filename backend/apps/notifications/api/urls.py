"""
The notifications app's REST API, one URL module per version (`api/v1/`, `api/v2/`, ...).

`config/api_urls.py` mounts `VERSIONS[version]` under `/api/<version>/`.
"""

VERSIONS: dict[str, str] = {
    "v1": "apps.notifications.api.v1.urls",
}
