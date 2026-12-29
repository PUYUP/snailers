import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Asks every so often whether the other side is still there: a phone that moved from Wi-Fi
/// to mobile data keeps a connection that looks open, and never hears anything on it.
WebSocketChannel connectLive(Uri address) => IOWebSocketChannel.connect(
  address,
  pingInterval: const Duration(seconds: 25),
  connectTimeout: const Duration(seconds: 15),
);
