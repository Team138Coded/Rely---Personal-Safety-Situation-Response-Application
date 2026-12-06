// Platform probes that are safe to reference from every target, including Web.
//
// `dart:io` is unavailable on Web, so the concrete implementation is chosen at
// compile time: native builds use `Platform.*`, Web always reports `false`.
export 'platform_utils_web.dart'
    if (dart.library.io) 'platform_utils_io.dart';
