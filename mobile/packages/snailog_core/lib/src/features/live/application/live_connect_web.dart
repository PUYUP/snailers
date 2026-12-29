import 'package:web_socket_channel/web_socket_channel.dart';

/// A browser notices by itself when the other side is gone.
WebSocketChannel connectLive(Uri address) => WebSocketChannel.connect(address);
