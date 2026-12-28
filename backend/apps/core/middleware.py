from collections.abc import Callable

from django.http import HttpRequest, HttpResponse
from django.utils import translation
from django.utils.cache import patch_vary_headers

from apps.core import views

_PROBES: dict[str, Callable[[HttpRequest], HttpResponse]] = {
    "/healthz": views.liveness,
    "/readyz": views.readiness,
}


class HealthCheckMiddleware:
    """
    Answer health probes before anything calls `request.get_host()`.

    Probes come from the container runtime / load balancer with the container IP as Host
    (e.g. `127.0.0.1:8000`), which ALLOWED_HOSTS rightly rejects with 400. They also
    arrive over plain HTTP, so they must bypass the HTTPS redirect. Must be first in
    MIDDLEWARE.
    """

    def __init__(self, get_response: Callable[[HttpRequest], HttpResponse]) -> None:
        self.get_response = get_response

    def __call__(self, request: HttpRequest) -> HttpResponse:
        if (probe := _PROBES.get(request.path_info)) is not None:
            return probe(request)
        return self.get_response(request)


class AppLanguageMiddleware:
    """
    Speak the app's language in what the app asks for: errors, the inbox, and the emails
    with a code; and the browser's on the pages that people share (`/u/` and `/s/`). The admin
    and the legal pages are in English, whatever the browser prefers.
    """

    def __init__(self, get_response: Callable[[HttpRequest], HttpResponse]) -> None:
        self.get_response = get_response

    def __call__(self, request: HttpRequest) -> HttpResponse:
        shared = request.path_info.startswith(("/u/", "/s/"))
        if not shared and not request.path_info.startswith(("/api/", "/_allauth/")):
            return self.get_response(request)
        with translation.override(translation.get_language_from_request(request)):
            response = self.get_response(request)
        if shared:
            patch_vary_headers(response, ["Accept-Language"])
        return response
