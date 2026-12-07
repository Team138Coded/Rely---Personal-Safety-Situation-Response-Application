// Platform-specific websocket factory for the online neural TTS engine.
// `dart:io`/`IOWebSocketChannel` is unavailable on Web, so the browser build
// uses the standard WebSocketChannel constructor.
export 'edge_socket_web.dart'
    if (dart.library.io) 'edge_socket_io.dart';
