"""
The collection app's REST API, one URL module per version (`api/v1/`, `api/v2/`, ...).

`config/api_urls.py` mounts `VERSIONS[version]` under `/api/<version>/`. A version that
changes nothing in this app reuses the previous module:

    VERSIONS = {"v1": "apps.collection.api.v1.urls", "v2": "apps.collection.api.v1.urls"}
"""

VERSIONS: dict[str, str] = {
    "v1": "apps.collection.api.v1.urls",
}
