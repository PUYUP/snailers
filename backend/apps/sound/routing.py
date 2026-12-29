from django.urls import path

from apps.sound.consumers import RoomConsumer

websocket_urlpatterns = [path("ws/sound/", RoomConsumer.as_asgi())]
