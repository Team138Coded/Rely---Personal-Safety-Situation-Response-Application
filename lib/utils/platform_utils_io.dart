import 'dart:io' show Platform;

/// True only on a native Android build (false on iOS/desktop).
bool get isAndroid => Platform.isAndroid;

/// True only on a native iOS build.
bool get isIOS => Platform.isIOS;
