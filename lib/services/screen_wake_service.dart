import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:relyapp/utils/platform_utils.dart' as platform;

/// Turns the Android screen on and shows the Rely activity over the keyguard
/// without asking the user to unlock.
///
/// `WakelockPlus.enable()` only keeps an already-awake screen on; waking a
/// truly off display needs the PowerManager/Window flags handled natively.
/// Every method is a no-op outside Android.
class ScreenWakeService {
  ScreenWakeService._();

  static final ScreenWakeService instance = ScreenWakeService._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.relyapp/screen_wake',
  );

  static bool get _isAndroid => !kIsWeb && platform.isAndroid;

  /// Wakes the display and lets this activity render over the lock screen.
  Future<bool> wake() async {
    if (!_isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>('wake');
      return result ?? true;
    } on PlatformException catch (e) {
      debugPrint('ScreenWakeService: wake failed: ${e.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Restores normal screen sleep and lock-screen behaviour.
  Future<void> release() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('release');
    } on PlatformException catch (e) {
      debugPrint('ScreenWakeService: release failed: ${e.message}');
    } on MissingPluginException {
      // Non-Android host.
    }
  }
}
