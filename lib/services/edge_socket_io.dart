import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Native websocket connection for the Edge neural TTS endpoint.
///
/// The endpoint expects browser-extension style headers for reliable access.
/// Browsers cannot set these headers on WebSocket, so the Web implementation
/// connects with the query-string token only.
WebSocketChannel connectEdgeSocket(Uri uri) {
  return IOWebSocketChannel.connect(
    uri,
    headers: const {
      'Pragma': 'no-cache',
      'Cache-Control': 'no-cache',
      'Origin': 'chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold',
      'Accept-Encoding': 'gzip, deflate, br',
      'Accept-Language': 'en-US,en;q=0.9',
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 14; Redmi 13) '
          'AppleWebKit/537.36 (KHTML, like Gecko) '
          'Chrome/130.0.0.0 Safari/537.36 Edg/130.0.0.0',
    },
  );
}
