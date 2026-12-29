import hashlib
import re
import time
from collections.abc import Callable

from django.core.cache import cache
from django.http import HttpRequest, HttpResponse, JsonResponse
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


class NoNullsMiddleware:
    """Refuse an address with a NUL in it. No app or browser sends one, and Postgres has no
    room for it in a text: whatever looks for it there would fail."""

    def __init__(self, get_response: Callable[[HttpRequest], HttpResponse]) -> None:
        self.get_response = get_response

    def __call__(self, request: HttpRequest) -> HttpResponse:
        if "\x00" in request.path_info or "%00" in request.META.get("QUERY_STRING", ""):
            return JsonResponse({"detail": "Not an address."}, status=400)
        return self.get_response(request)


class OnceMiddleware:
    """
    A phone sends something, the answer gets lost on its way back, and the phone sends it
    again. The second time it's given the answer of the first, instead of a second sheet of
    stickers in the collection or another "used 1".

    The app names what it sends in `Idempotency-Key`: a random name, and the same one when it
    sends the same thing again. Only what worked is remembered, for as long as anybody would
    still try again.
    """

    _NAME = re.compile(r"[0-9a-f-]{36}")
    _REMEMBERED = 15 * 60  # seconds
    _BUSY = 60  # after this the first try is thought to have died
    _MOST = 256 * 1024  # bytes
    _WAITS = (0.1, 0.2, 0.4, 0.8, 1.5, 2.0)

    def __init__(self, get_response: Callable[[HttpRequest], HttpResponse]) -> None:
        self.get_response = get_response

    def __call__(self, request: HttpRequest) -> HttpResponse:
        name = request.headers.get("Idempotency-Key", "")
        if (
            request.method != "POST"
            or not request.path_info.startswith("/api/")
            or not self._NAME.fullmatch(name)
        ):
            return self.get_response(request)
        digest = hashlib.sha256(f"{name} {request.path_info}".encode()).hexdigest()
        answer_key, busy_key = f"once:{digest}", f"once:{digest}:busy"
        for wait in (*self._WAITS, None):
            if (answer := cache.get(answer_key)) is not None:
                return self._again(answer)
            if cache.add(busy_key, 1, self._BUSY):
                break
            if wait is None:
                # The first try is still at it.
                return JsonResponse(
                    {"detail": "Still busy with it."},
                    status=503,
                    headers={"Retry-After": "2"},
                )
            time.sleep(wait)
        try:
            # It may have been done between the two questions above.
            if (answer := cache.get(answer_key)) is not None:
                return self._again(answer)
            response = self.get_response(request)
            if (
                200 <= response.status_code < 300
                and not response.streaming
                and len(response.content) <= self._MOST
            ):
                kind = response.headers.get("Content-Type", "")
                cache.set(
                    answer_key,
                    (response.status_code, kind, bytes(response.content)),
                    self._REMEMBERED,
                )
            return response
        finally:
            cache.delete(busy_key)

    @staticmethod
    def _again(answer: tuple[int, str, bytes]) -> HttpResponse:
        status, kind, content = answer
        return HttpResponse(content, status=status, content_type=kind or None)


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
