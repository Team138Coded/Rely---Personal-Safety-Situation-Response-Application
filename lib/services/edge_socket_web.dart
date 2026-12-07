import 'package:web_socket_channel/web_socket_channel.dart';

/// Web websocket connection for the Edge neural TTS endpoint.
///
/// Browsers forbid custom headers on WebSocket connections, so the endpoint is
/// reached with the Sec-MS-GEC query token only.
WebSocketChannel connectEdgeSocket(Uri uri) {
  return WebSocketChannel.connect(uri);
}
