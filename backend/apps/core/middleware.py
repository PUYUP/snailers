from collections.abc import Callable

from django.http import HttpRequest, HttpResponse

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
