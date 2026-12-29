"""
ASGI entry: HTTP (the same Django app as WSGI) and WebSockets for live sessions.

In production the HTTP API keeps running on gunicorn (WSGI, threads); this ASGI app is
served separately by uvicorn as the `realtime` service, and Caddy sends `/ws/*` there.
"""

import os

from django.core.asgi import get_asgi_application

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings.production")

django_asgi = get_asgi_application()  # before importing anything that touches models

from channels.routing import ProtocolTypeRouter, URLRouter  # noqa: E402

from apps.core.ws_auth import JWTAuthMiddleware  # noqa: E402
from apps.live.routing import websocket_urlpatterns as live  # noqa: E402
from apps.sound.routing import websocket_urlpatterns as sound  # noqa: E402

application = ProtocolTypeRouter(
    {
        "http": django_asgi,
        # Signed in by token, not cookies, so no origin check is needed against CSWSH.
        "websocket": JWTAuthMiddleware(URLRouter([*live, *sound])),
    }
)
